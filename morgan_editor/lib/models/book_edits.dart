import 'picture_edits.dart';
import 'scene.dart';
import 'spot.dart';
import 'studio_project.dart';

/// The books a campaign brings ("books" in its file).
extension BookEdits on StudioProject {
  Json get books => mapOf(doc['books']);
  Json book(String key) => mapOf(books[key]);
  List<Json> chaptersOf(String key) => listOf(book(key)['chapters']).cast<Json>();

  static Json newChapter() => {
        'title': '',
        'parts': <dynamic>[
          <String, dynamic>{'text': ''},
        ],
      };

  /// "2  Der Fall der Brücke"
  static String chapterLabel(Json chapter, int index) => '${index + 1}  ${'${chapter['title'] ?? ''}'.isEmpty ? 'No title' : chapter['title']}';

  /// Adds a book with these chapters, or with an empty one; returns its key.
  String addBook(String title, {List<Json>? chapters}) => _add(title, {
        'title': title,
        'chapters': <dynamic>[...?chapters, if (chapters == null || chapters.isEmpty) newChapter()],
      });

  String copyBook(String key) => _add('${book(key)['title']}', deepCopy(book(key)) as Json);

  String _add(String title, Json made) {
    final key = CampaignEdits.free(CampaignEdits.keyOf(title, 'book'), (k) => books.containsKey(k) || CampaignEdits.mentions(doc['missions'], k));
    edit(() => (doc.putIfAbsent('books', () => <String, dynamic>{}) as Json)[key] = made, rebuild: true, name: 'Add the book $title');
    return key;
  }

  void removeBook(String key) => edit(() {
        mapOf(doc['books']).remove(key);
        if (books.isEmpty) doc.remove('books');
      }, rebuild: true, name: 'Delete book');

  /// Puts chapters behind those a book has; one that is still empty is replaced.
  void addChapters(String key, List<Json> chapters) => edit(() {
        final all = book(key).putIfAbsent('chapters', () => <dynamic>[]) as List;
        if (all.length == 1 && _isEmpty(mapOf(all.single))) all.clear();
        all.addAll(chapters);
      }, rebuild: true, name: 'Add chapters');

  static bool _isEmpty(Json chapter) =>
      '${chapter['title'] ?? ''}'.isEmpty && listOf(chapter['parts']).every((p) => '${mapOf(p)['text'] ?? ''}'.isEmpty && !mapOf(p).containsKey('picture'));

  /// Events that open a chapter find it at its new place.
  void moveChapter(String key, int from, int to) => edit(() {
        final all = book(key)['chapters'] as List;
        if (to < 0 || to >= all.length) return;
        all.insert(to, all.removeAt(from));
        _renumber(key, (n) => n == from ? to : (n > from ? n - 1 : n) + ((n > from ? n - 1 : n) >= to ? 1 : 0));
      }, rebuild: true, name: 'Move chapter');

  void addChapter(String key, int at) => edit(() {
        (book(key).putIfAbsent('chapters', () => <dynamic>[]) as List).insert(at, newChapter());
        _renumber(key, (n) => n >= at ? n + 1 : n);
      }, rebuild: true, name: 'Add chapter');

  /// An event that opens the chapter opens the one in its place then, or the last one.
  void removeChapter(String key, int at) => edit(() {
        final all = book(key)['chapters'] as List..removeAt(at);
        _renumber(key, (n) => (n > at ? n - 1 : n).clamp(0, all.isEmpty ? 0 : all.length - 1));
      }, rebuild: true, name: 'Delete chapter');

  void _renumber(String key, int Function(int index) now) {
    for (final a in file.missions.expand(actionsOf)) {
      if (a['type'] == 'book' && a['book'] == key) a['chapter'] = now(intOf(a['chapter'], 1) - 1) + 1;
    }
  }

  /// Puts a part into a chapter: at the end of a paragraph of the text [part] around [offset], which is split there,
  /// or behind that part when no place in it is given. Returns the place of the new part.
  int insertPart(String key, int chapter, Json made, {int? part, int? offset, bool english = false}) {
    var at = 0;
    edit(() {
      final parts = chaptersOf(key)[chapter].putIfAbsent('parts', () => <dynamic>[]) as List;
      at = part == null || part >= parts.length ? parts.length : part + 1;
      if (part != null && part < parts.length && offset != null) {
        final now = parts[part] as Json;
        final (before, after) = _split('${now[english ? 'text_en' : 'text'] ?? ''}', offset);
        if (after.isNotEmpty) {
          final count = before.isEmpty ? 0 : _paragraphs(before).length;
          final rest = <String, dynamic>{};
          for (final field in const ['text', 'text_en']) {
            final all = _paragraphs('${now[field] ?? ''}');
            if (all.isEmpty) continue;
            // The other language is split behind the same paragraph.
            now[field] = all.take(count).join('\n\n');
            if (all.length > count) rest[field] = all.skip(count).join('\n\n');
          }
          parts.insert(at, rest);
          if ('${now['text'] ?? ''}${now['text_en'] ?? ''}'.isEmpty && !now.containsKey('picture')) parts.removeAt(--at);
        }
      }
      parts.insert(at, made);
    }, rebuild: true, name: made.containsKey('picture') ? 'Add illustration' : 'Add text');
    return at;
  }

  static List<String> _paragraphs(String text) => text.trim().isEmpty ? [] : text.trim().split(RegExp(r'\n[ \t]*\n\s*'));

  /// The paragraphs up to the one [offset] is in, and those behind it; at the very start nothing is before.
  static (String, String) _split(String text, int offset) {
    if (text.substring(0, offset.clamp(0, text.length)).trim().isEmpty) return ('', text.trim());
    final end = RegExp(r'\n[ \t]*\n').allMatches(text).where((m) => m.start >= offset).firstOrNull;
    return end == null ? (text, '') : (text.substring(0, end.start), text.substring(end.end).trim());
  }

  /// Words of a chapter.
  static int wordsIn(Json chapter, {bool english = false}) => [
        for (final p in listOf(chapter['parts']).map(mapOf)) '${p[english ? 'text_en' : 'text'] ?? ''}',
      ].fold(0, (n, text) => n + RegExp(r'\S+').allMatches(text).length);

  /// Where missions open a book.
  List<Use> usesOfBook(String key) => [
        for (final m in file.missions)
          for (final (i, e) in listOf(m['events']).indexed)
            for (final (k, a) in listOf(e['do']).indexed)
              if (a['type'] == 'book' && a['book'] == key)
                (
                  text: '${missionLabel(m)}: ${nameOf(m, sel('events', i))}, chapter ${intOf(a['chapter'], 1)}',
                  spot: Spot(Area.events, level: intOf(m['level']), list: 'events', index: i, action: k)
                ),
      ];
}
