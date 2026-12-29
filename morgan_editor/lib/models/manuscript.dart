import 'book_pages.dart';
import 'contract.dart';

/// The text of a book as a file for a word processor or text editor, in the simple marks of Markdown: "# Title" starts a
/// chapter, an empty line a paragraph, and ![caption](name) on a line of its own is an illustration, the background
/// of that name. A line that ends with two blanks is broken there; other lines of a paragraph belong together.
///
/// Above each chapter, text and illustration stands its mark, a comment like <!-- text 2.1 k3x9 -->: its place in the
/// book, and a number made from its German words. A translation finds its way back by it.
abstract class Manuscript {
  static final RegExp _heading = RegExp(r'^#{1,6}(?:\s+(.*?)\s*#*)?$');
  static final RegExp _picture = RegExp(r'^!\[(.*)\]\(([^)]*)\)$');
  static final RegExp _comment = RegExp(r'^<!--.*-->$');
  static final RegExp _mark = RegExp(r'^<!--\s*(chapter|text|picture)\s+([\d.]+)\s+(\w+)\s*-->$');

  static String of(Json book, {bool english = false}) {
    final out = StringBuffer();
    void mark(String kind, String place, String german) => out.write('<!-- $kind $place ${_printOf(german)} -->\n');
    for (final (i, chapter) in listOf(book['chapters']).map(mapOf).indexed) {
      mark('chapter', '${i + 1}', '${chapter['title'] ?? ''}');
      out.write('# ${_line(ownText(chapter, 'title', english))}'.trimRight());
      out.write('\n\n');
      for (final (k, part) in listOf(chapter['parts']).map(mapOf).indexed) {
        if ('${part['picture'] ?? ''}'.isNotEmpty) {
          mark('picture', '${i + 1}.${k + 1}', '${part['picture']} ${part['caption'] ?? ''}');
          out.write('![${_line(ownText(part, 'caption', english))}](${part['picture']})\n\n');
        }
        final text = ownText(part, 'text', english).trim();
        if (text.isEmpty) continue;
        mark('text', '${i + 1}.${k + 1}', '${part['text'] ?? ''}');
        for (final paragraph in text.split(RegExp(r'\n[ \t]*\n+'))) {
          final lines = paragraph.split('\n').map((l) => l.trim()).where((l) => l.isNotEmpty);
          // A line that looks like a mark is none.
          out.write(lines.map((l) => l.startsWith('#') || l.startsWith('<!--') || _picture.hasMatch(l) ? '\\$l' : l).join('  \n'));
          out.write('\n\n');
        }
      }
    }
    return '${out.toString().trimRight()}\n';
  }

  static String _line(String text) => text.replaceAll('\n', ' ');

  /// A short number of the words of a text, whatever stands between them.
  static String _printOf(String text) => text
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .join(' ')
      .codeUnits
      .fold(7, (h, c) => (h * 31 + c) % 1000000007)
      .toRadixString(36);

  /// The chapters of a text; what stands before the first heading is a chapter without a title.
  static List<Json> chapters(String text) => [
        for (final c in _read(text))
          {
            if (c.title.isNotEmpty) 'title': c.title,
            'parts': <dynamic>[
              for (final b in c.blocks)
                b.picture == null ? <String, dynamic>{'text': b.text} : <String, dynamic>{'picture': b.picture, if (b.text.isNotEmpty) 'caption': b.text},
            ],
          },
      ];

  static List<_Chapter> _read(String text) {
    final out = <_Chapter>[];
    final paragraphs = <String>[];
    var lines = StringBuffer();
    // The mark that waits for what stands below it.
    String? mark;

    String? takeMark(String kind) {
      final now = mark;
      if (now == null || !now.startsWith(kind)) return null;
      mark = null;
      return now;
    }

    List<_Block> blocks() {
      if (out.isEmpty) out.add(_Chapter('', null));
      return out.last.blocks;
    }

    void endParagraph() {
      final paragraph = lines.toString().trim();
      if (paragraph.isNotEmpty) paragraphs.add(paragraph);
      lines = StringBuffer();
    }

    void endText() {
      endParagraph();
      if (paragraphs.isNotEmpty) blocks().add((text: paragraphs.join('\n\n'), picture: null, mark: takeMark('text')));
      paragraphs.clear();
    }

    for (final raw in text.replaceFirst('\uFEFF', '').replaceAll('\r\n', '\n').replaceAll('\r', '\n').split('\n')) {
      final line = raw.trim();
      if (line.isEmpty) {
        endParagraph();
      } else if (_mark.firstMatch(line) case final found?) {
        endText();
        mark = '${found[1]} ${found[2]} ${found[3]}';
      } else if (_comment.hasMatch(line)) {
        endParagraph();
      } else if (_heading.firstMatch(line) case final heading?) {
        endText();
        out.add(_Chapter(heading[1] ?? '', takeMark('chapter')));
      } else if (_picture.firstMatch(line) case final picture?) {
        endText();
        blocks().add((text: picture[1]!, picture: picture[2]!.trim(), mark: takeMark('picture')));
      } else {
        final broken = raw.endsWith('  ') || line.endsWith(r'\');
        final words = line.endsWith(r'\') ? line.substring(0, line.length - 1).trimRight() : line;
        lines.write(const [r'\#', r'\!', r'\<!--'].any(words.startsWith) ? words.substring(1) : words);
        lines.write(broken ? '\n' : ' ');
      }
    }
    endText();
    return out;
  }

  /// Looks for the places an English text of a book belongs to, by its marks, or by the order alone when it has none.
  static BookTranslation translation(Json book, String text) {
    final german = _placesOf(book);
    final english = _read(text);
    final plan = BookTranslation._(byOrder: !english.any((c) => c.mark != null || c.blocks.any((b) => b.mark != null)));
    final open = [...german];

    void put(_Place place, String now, MatchKind kind, {List<_Place> candidates = const []}) {
      open.remove(place);
      final before = place.english;
      // A text that was not translated stands in the file in German.
      if (now.isEmpty || (before.isEmpty && _printOf(now) == _printOf(place.german))) return plan._empty.add(place);
      if (now == before) return;
      BookMatch match(_Place to, List<BookMatch> candidates) =>
          BookMatch(to.chapter, to.part, to.field, label: to.label, german: to.german, before: to.english, now: now, kind: kind, candidates: candidates);
      plan.matches.add(match(place, [for (final c in candidates) match(c, const [])]));
    }

    void leave(String now) => now.isEmpty ? null : plan.unmatched.add(now);

    if (plan.byOrder) {
      final count = listOf(book['chapters']).length;
      for (final (i, c) in english.indexed) {
        final here = german.where((x) => x.chapter == i).toList();
        final title = here.where((x) => x.field == 'title').firstOrNull;
        if (i >= count || title == null) {
          [c.title, for (final b in c.blocks) b.text].forEach(leave);
          continue;
        }
        put(title, c.title, MatchKind.position);
        final texts = here.where((x) => x.field == 'text').toList();
        final pictures = here.where((x) => x.field == 'caption').toList();
        final own = c.blocks.where((b) => b.picture == null).toList();
        if (texts.length == 1 && own.length > 1) {
          // One German text can hold what the English one has in several.
          put(texts.single, own.map((b) => b.text).join('\n\n'), MatchKind.position);
        } else {
          for (final (k, b) in own.indexed) {
            k < texts.length ? put(texts[k], b.text, MatchKind.position) : leave(b.text);
          }
        }
        for (final (k, b) in c.blocks.where((b) => b.picture != null).indexed) {
          k < pictures.length ? put(pictures[k], b.text, MatchKind.position) : leave(b.text);
        }
      }
      plan._finish(open);
      return plan;
    }

    // Those whose German words are still the same come first, at their place or elsewhere; the others by their place.
    var all = [
      for (final c in english) ...[(c.mark, c.title), for (final b in c.blocks) (b.mark, b.text)],
    ];
    for (final (mark, now) in all) {
      if (mark == null) leave(now);
    }
    all = [for (final x in all) if (x.$1 != null) x];
    void round(bool Function(String kind, String place, String print, String now) isPut) => all = [
          for (final (mark, now) in all)
            if (mark!.split(' ') case [final kind, final place, final print] when !isPut(kind, place, print, now)) (mark, now),
        ];

    final repeated = <String, Repeated>{};
    for (final (mark, now) in all) {
      final [kind, place, print] = mark!.split(' ');
      (repeated['$kind $print'] ??= Repeated([for (final x in german) if (x.kind == kind && x.print == print) x.place])).add(place, now);
    }
    for (final elsewhere in const [false, true]) {
      round((kind, place, print, now) {
        final to = open.where((x) => x.kind == kind && x.print == print && (elsewhere || x.place == place)).firstOrNull;
        if (to == null) return false;
        repeated['$kind $print']!.isSure
            ? put(to, now, MatchKind.exact)
            : put(to, now, MatchKind.ambiguous, candidates: [for (final x in german) if (x.kind == kind && x.print == print) x]);
        return true;
      });
    }
    round((kind, place, _, now) {
      final there = open.where((x) => x.kind == kind && x.place == place).firstOrNull;
      there == null ? leave(now) : put(there, now, MatchKind.position);
      return true;
    });
    plan._finish(open);
    return plan;
  }

  static List<_Place> _placesOf(Json book) => [
        for (final (i, chapter) in listOf(book['chapters']).map(mapOf).indexed) ...[
          _Place('chapter', '${i + 1}', i, null, 'title', chapter, 'Chapter ${i + 1}, title', '${chapter['title'] ?? ''}'),
          for (final (k, part) in listOf(chapter['parts']).map(mapOf).indexed) ...[
            if ('${part['picture'] ?? ''}'.isNotEmpty)
              _Place('picture', '${i + 1}.${k + 1}', i, k, 'caption', part, 'Chapter ${i + 1}, part ${k + 1}, caption', '${part['caption'] ?? ''}'),
            if ('${part['text'] ?? ''}'.isNotEmpty) _Place('text', '${i + 1}.${k + 1}', i, k, 'text', part, 'Chapter ${i + 1}, part ${k + 1}', '${part['text']}'),
          ],
        ],
      ];
}

typedef _Block = ({String text, String? picture, String? mark});

class _Chapter {
  final String title;
  final String? mark;
  final List<_Block> blocks = [];
  _Chapter(this.title, this.mark);
}

/// A German text of a book that can have an English one.
class _Place {
  final String kind;

  /// "2" or "2.1", as the marks count.
  final String place;
  final int chapter;
  final int? part;
  final String field;
  final Json record;
  final String label;
  final String german;
  _Place(this.kind, this.place, this.chapter, this.part, this.field, this.record, this.label, this.german);

  String get english => '${record['${field}_en'] ?? ''}';
  late final String print = Manuscript._printOf(kind == 'picture' ? '${record['picture']} $german' : german);
}

/// How sure it is where an English text belongs: its German text is still there, once or at all the same places; it is
/// there several times, and not where it was; or only the place is the same, and the German text is another one or unknown.
enum MatchKind { exact, ambiguous, position }

/// A German text with the places it has in the campaign, and those it had in a file with its English ones.
class Repeated {
  final List<String> now;
  final Set<String> _then = {};
  final Set<String> _english = {};
  Repeated(this.now);

  void add(String place, String english) {
    _then.add(place);
    _english.add(english);
  }

  /// Each English text can go to one place only: there is no other, or the places are still the same ones, or all of them
  /// get the same words.
  bool get isSure => now.length <= _then.length && (_english.length == 1 || now.length == _then.length && _then.containsAll(now));
}

/// One English text of a file and the German one it belongs to. [before] is the one it replaces.
abstract class TranslationMatch {
  /// The field in the campaign it goes to.
  String get place;
  final String label;
  final String german;
  final String before;
  final String now;
  final MatchKind kind;

  /// Of an ambiguous one: the same English text at every place it can belong to.
  final List<TranslationMatch> candidates;
  const TranslationMatch({required this.label, required this.german, required this.before, required this.now, required this.kind, this.candidates = const []});
}

class BookMatch extends TranslationMatch {
  final int chapter;
  final int? part;
  final String field;
  const BookMatch(this.chapter, this.part, this.field, {required super.label, required super.german, required super.before, required super.now, required super.kind, super.candidates});

  @override
  String get place => '$chapter/$part/$field';
}

/// What a file with English texts would change.
class Translation<T extends TranslationMatch> {
  /// It has no marks: its texts are matched by their order, which can be wrong.
  final bool byOrder;
  final List<T> matches = [];

  /// English texts without a place, and German ones that have no English text then.
  final List<String> unmatched = [];
  final List<String> missing = [];
  Translation({this.byOrder = false});
}

/// What an English manuscript would change in a book.
class BookTranslation extends Translation<BookMatch> {
  final List<_Place> _empty = [];
  BookTranslation._({required super.byOrder});

  void _finish(List<_Place> open) {
    matches.sort((a, b) => a.chapter != b.chapter ? a.chapter - b.chapter : (a.part ?? -1) - (b.part ?? -1));
    missing.addAll([for (final x in [...open, ..._empty]) if (x.german.isNotEmpty && x.english.isEmpty) x.label]);
  }

  /// Puts the [chosen] texts into the book.
  static void apply(Json book, Iterable<BookMatch> chosen) {
    for (final m in chosen) {
      final chapter = mapOf(listOf(book['chapters'])[m.chapter]);
      final Json record = m.part == null ? chapter : mapOf(listOf(chapter['parts'])[m.part!]);
      record['${m.field}_en'] = m.now;
    }
  }
}
