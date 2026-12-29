import 'bitmap_font.dart';
import 'campaign_edits.dart';
import 'spot.dart';
import 'studio_project.dart';
import 'table_records.dart';

/// One text the player reads, in both languages, and where it stands in the campaign.
class CampaignText {
  /// What it belongs to ("3  Die Brücke", "Dialogue abschied") and what it is there ("Briefing, goal").
  final String group;
  final String label;
  final Spot spot;

  /// The way to its record from the campaign, and its field there. A page of a story is a line of the list [field].
  final List<Object> path;
  final String field;
  final int? page;

  /// The window it stands in; null where any length will do.
  final TextRoom? room;

  /// The name of a leader or record. Its English form is in the campaign's list of translations.
  final bool isName;

  /// The speaker in front of it, in both languages.
  final (String, String) speaker;

  final String german;
  final String english;

  const CampaignText._(this.group, this.label, this.spot, this.path, this.field, this.german, this.english,
      {this.page, this.room, this.isName = false, this.speaker = ('', '')});

  String get id => [...path, field, ?page].join('/');
  String of(bool english) => english ? this.english : german;
  bool get isTranslated => german.isEmpty || (english.isNotEmpty && !isCopy);

  /// Both languages have the same sentence: one of them still waits for its translation.
  bool get isCopy => german == english && !canStay;

  /// Short enough to be a name, which can be the same in both languages.
  bool get canStay => german.length <= 24 || !german.contains(' ');

  /// The lines a language has too many of for its window, 0 when it fits.
  int linesOver(BitmapFont font, {required bool english}) {
    final text = of(english);
    if (room == null || text.isEmpty || font.glyphs.isEmpty) return 0;
    final shown = room == TextRoom.dialogue ? speechText(english && speaker.$2.isNotEmpty ? speaker.$2 : speaker.$1, text) : text;
    final over = font.wrap(shown, room!.width).length - room!.lines;
    return over > 0 ? over : 0;
  }
}

/// All texts of a campaign: to look through, to search, to change and to translate.
extension CampaignTexts on StudioProject {
  List<CampaignText> get allTexts {
    final out = <CampaignText>[];
    void add(String group, String label, Spot spot, List<Object> path, String field, Json record, {TextRoom? room, (String, String) speaker = ('', '')}) {
      final (german, english) = ('${record[field] ?? ''}', '${record['${field}_en'] ?? ''}');
      if (german.isEmpty && english.isEmpty) return;
      out.add(CampaignText._(group, label, spot, path, field, german, english, room: room, speaker: speaker));
    }

    void pages(String group, List<Object> path, List<dynamic> list, Spot Function(int i, String field) spot, {TextRoom? room = TextRoom.dialogue}) {
      for (final (i, page) in list.map(mapOf).indexed) {
        add(group, 'Page ${i + 1}, name', spot(i, 'name'), [...path, i], 'name', page);
        add(group, 'Page ${i + 1}', spot(i, 'text'), [...path, i], 'text', page, room: room, speaker: ('${page['name'] ?? ''}', '${page['name_en'] ?? ''}'));
      }
    }

    const campaign = 'Campaign';
    add(campaign, 'Name', const Spot(Area.campaign, list: 'name', field: 'campaign/name'), const [], 'name', doc, room: TextRoom.title);
    add(campaign, 'Description', const Spot(Area.campaign, list: 'name', field: 'campaign/description'), const [], 'description', doc);
    for (final (field, label) in const [('title', 'Title before the first mission'), ('subtitle', 'Subtitle')]) {
      add(campaign, label, Spot(Area.campaign, list: 'intro', field: 'intro/$field'), const ['intro'], field, mapOf(doc['intro']));
    }
    add(campaign, 'Text before the first mission', const Spot(Area.campaign, list: 'intro', field: 'intro/text'), const ['intro'], 'text', mapOf(doc['intro']),
        room: TextRoom.intro);
    if (doc['opening'] case final List<dynamic> opening) {
      pages('Opening', const ['opening'], opening, (i, f) => Spot(Area.campaign, list: 'opening', index: i, field: 'opening/$i/$f'));
    }
    pages('Ending', const ['ending', 'pages'], listOf(mapOf(doc['ending'])['pages']),
        (i, f) => Spot(Area.campaign, list: 'ending', index: i, field: 'ending/pages/$i/$f'), room: null);

    for (final m in file.listed) {
      for (final part in partsOf(m)) {
        _missionTexts(part, add, out);
      }
    }
    for (final MapEntry(:key, :value) in mapOf(doc['dialogues']).entries) {
      pages('Dialogue $key', ['dialogues', key, 'pages'], listOf(mapOf(value)['pages']),
          (i, f) => Spot(Area.dialogues, list: 'dialogues', key: key, index: i, field: 'pages/$i/$f'));
    }
    for (final MapEntry(:key, :value) in mapOf(doc['texts']).entries) {
      final text = mapOf(value);
      Spot spot(String field) => Spot(Area.dialogues, list: 'texts', key: key, field: field);
      add('Text $key', 'Information', spot('info'), ['texts', key], 'info', text, room: TextRoom.dialogue);
      add('Text $key', 'Name', spot('name'), ['texts', key], 'name', text);
      add('Text $key', 'Last words', spot('last_words'), ['texts', key], 'last_words', text,
          room: TextRoom.dialogue, speaker: ('${text['name'] ?? ''}', '${text['name_en'] ?? ''}'));
    }
    for (final MapEntry(:key, :value) in mapOf(doc['books']).entries) {
      _bookTexts(key, mapOf(value), add);
    }
    _names(out);
    return out;
  }

  void _missionTexts(Json m, void Function(String, String, Spot, List<Object>, String, Json, {TextRoom? room, (String, String) speaker}) add, List<CampaignText> out) {
    final level = intOf(m['level']);
    final group = missionLabel(m);
    final path = <Object>['missions', file.missions.indexOf(m)];
    if (!m.containsKey('second_map_of')) {
      add(group, 'Title', Spot(Area.mission, level: level, list: 'title', field: 'title'), path, 'title', m, room: TextRoom.title);
      for (final (field, label, room) in const [('taunt', 'taunt', TextRoom.taunt), ('goal', 'goal', TextRoom.goal), ('defeat', 'defeat', TextRoom.goal)]) {
        add(group, 'Briefing, $label', Spot(Area.mission, level: level, list: 'briefing', field: 'briefing/$field'), [...path, 'briefing'], field, mapOf(m['briefing']), room: room);
      }
      final (german, english) = (listOf(mapOf(m['story'])['pages']), listOf(mapOf(m['story'])['pages_en']));
      for (var i = 0; i < german.length || i < english.length; i++) {
        final (de, en) = ('${german.elementAtOrNull(i) ?? ''}', '${english.elementAtOrNull(i) ?? ''}');
        if (de.isEmpty && en.isEmpty) continue;
        out.add(CampaignText._(group, 'Story, page ${i + 1}', Spot(Area.mission, level: level, list: 'story', index: i, field: 'pages/$i'), [...path, 'story'], 'pages', de, en,
            page: i, room: TextRoom.story));
      }
    }
    for (final (i, rule) in listOf(m['defeat']).map(mapOf).indexed) {
      add(group, 'Text of defeat ${i + 1}', Spot(Area.events, level: level, list: 'defeat', index: i, field: 'text'), [...path, 'defeat', i], 'text', rule, room: TextRoom.defeat);
    }
    for (final (i, e) in listOf(m['events']).map(mapOf).indexed) {
      for (final (k, a) in listOf(e['do']).map(mapOf).indexed.where((x) => x.$2['type'] == 'lose')) {
        add(group, 'Text of defeat, event "${e['name'] ?? e['id']}"', Spot(Area.events, level: level, list: 'events', index: i, action: k, field: 'text'),
            [...path, 'events', i, 'do', k], 'text', a, room: TextRoom.defeat);
      }
    }
  }

  void _bookTexts(String key, Json book, void Function(String, String, Spot, List<Object>, String, Json, {TextRoom? room, (String, String) speaker}) add) {
    final group = 'Book ${book['title'] ?? key}';
    add(group, 'Title', Spot(Area.books, key: key, field: '$key/title'), ['books', key], 'title', book);
    for (final (i, chapter) in listOf(book['chapters']).map(mapOf).indexed) {
      add(group, 'Chapter ${i + 1}, title', Spot(Area.books, key: key, index: i, field: 'chapters/$i/title'), ['books', key, 'chapters', i], 'title', chapter);
      for (final (k, part) in listOf(chapter['parts']).map(mapOf).indexed) {
        for (final (field, what) in const [('caption', ', caption'), ('text', '')]) {
          add(group, 'Chapter ${i + 1}, part ${k + 1}$what', Spot(Area.books, key: key, index: i, field: 'parts/$k/$field'), ['books', key, 'chapters', i, 'parts', k], field, part);
        }
      }
    }
  }

  /// The names of the leaders and of the records the campaign has added or renamed, each once.
  void _names(List<CampaignText> out) {
    final seen = <String>{};
    void add(Json record, String field, String label, Spot spot, List<Object> path) {
      final name = '${record[field] ?? ''}';
      if (name.isEmpty || !seen.add(name)) return;
      out.add(CampaignText._('Names', label, spot, path, field, name, english(name), isName: true));
    }

    for (final (n, m) in file.missions.indexed) {
      final level = intOf(m['level']);
      for (final (i, l) in listOf(m['army']).indexed) {
        if (l is! Json) continue;
        for (final field in const ['name', 'title']) {
          add(l, field, 'Leader, ${missionLabel(m)}', Spot(Area.army, level: level, list: 'army', index: i, field: field), ['missions', n, 'army', i]);
        }
      }
      for (final MapEntry(:key, :value) in mapOf(m['reserve']).entries) {
        for (final field in const ['name', 'title']) {
          add(mapOf(value), field, 'Reserve, ${missionLabel(m)}', Spot(Area.army, level: level, list: 'reserve', key: key, field: field), ['missions', n, 'reserve', key]);
        }
      }
    }
    for (final table in kCampaignTables.where(hasOwnTable)) {
      final own = recordsOf(table, this.table(table));
      final original = recordsOf(table, originals.tables[table]);
      final kind = TableRecords.nameOfKind(table);
      for (final (i, r) in own.indexed) {
        for (final field in {TableRecords.nameFieldOf(table), if (table == 'start_armies') 'title'}) {
          if (r is! Json || r[field] is! String || mapOf(original.elementAtOrNull(i))[field] == r[field]) continue;
          add(r, field, '${kind[0].toUpperCase()}${kind.substring(1)} $i', Spot(Area.tables, list: table, index: i, field: field),
              ['tables', table, ?kInnerLists[table], i]);
        }
      }
    }
  }

  /// Changes one language of a text; typing in one text is one step of undo.
  void changeText(CampaignText t, {required bool english, required String to, String? merge}) => edit(() {
        Object? at = doc;
        for (final step in t.path) {
          at = step is int ? (at as List)[step] : (at as Json).putIfAbsent('$step', () => <String, dynamic>{});
        }
        final record = at as Json;
        if (t.isName) return _changeName(record, t.field, english, to);
        final field = english ? '${t.field}_en' : t.field;
        if (t.page case final page?) {
          final list = record.putIfAbsent(field, () => <dynamic>[]) as List;
          while (list.length <= page) {
            list.add('');
          }
          list[page] = to;
        } else {
          to.isEmpty && english ? record.remove(field) : record[field] = to;
          // The lines of an original chapter card stand for the old title.
          if (!english && t.field == 'title' && t.path.length == 2 && t.path.first == 'missions') record.remove('card');
        }
      }, merge: merge, name: 'Edit text');

  /// A renamed thing keeps its English name.
  void _changeName(Json record, String field, bool english, String to) {
    final before = '${record[field] ?? ''}';
    final own = doc.putIfAbsent('translations', () => <String, dynamic>{}) as Json;
    if (english) {
      to.isEmpty ? own.remove(before) : own[before] = to;
    } else {
      final other = this.english(before);
      record[field] = to;
      if (own.containsKey(before) && !isNamed(before)) own.remove(before);
      if (other.isNotEmpty && to.isNotEmpty && this.english(to).isEmpty) own[to] = other;
    }
    if (own.isEmpty) doc.remove('translations');
  }
}

/// Words to look for in texts.
class TextSearch {
  final RegExp? _words;
  final bool matchCase;
  TextSearch(String query, {this.matchCase = false, bool wholeWord = false})
      : _words = query.isEmpty
            ? null
            : RegExp(wholeWord ? '(?<![\\p{L}\\p{N}_])${RegExp.escape(query)}(?![\\p{L}\\p{N}_])' : RegExp.escape(query), caseSensitive: matchCase, unicode: true);

  bool get isEmpty => _words == null;

  /// Where the words are in a text.
  List<({int start, int end})> find(String text) => _words == null ? const [] : [for (final m in _words.allMatches(text)) (start: m.start, end: m.end)];

  /// What stands in place of [found]. Without a difference between small and capital letters its first letter is as large
  /// as that of the found word: "Heerestuch" becomes "Heeresstoff", "Tuch" becomes "Stoff".
  String inPlaceOf(String found, String by) {
    if (matchCase || by.isEmpty) return by;
    final first = found[0];
    if (first.toLowerCase() == first.toUpperCase()) return by;
    return (first == first.toUpperCase() ? by[0].toUpperCase() : by[0].toLowerCase()) + by.substring(1);
  }

  String replace(String text, String by) => _words == null ? text : text.replaceAllMapped(_words, (m) => inPlaceOf(m[0]!, by));
}

/// Which German text an English one was made for. An English text is known by its words, so it may move in the
/// campaign; the editor keeps this, not the campaign.
class TranslationWatch {
  /// {English text: the German ones it belongs to}, both as short numbers.
  final Json kept;
  TranslationWatch(Object? kept) : kept = <String, dynamic>{...mapOf(kept)};

  static String _printOf(String text) => text.codeUnits.fold(7, (h, c) => (h * 31 + c) % 1000000007).toRadixString(36);

  /// Takes in the texts as they are now: an English text that is new belongs to the German one beside it. Returns
  /// whether something is new.
  bool follow(Iterable<CampaignText> texts) {
    final now = <String, dynamic>{};
    for (final t in texts) {
      if (t.isName || t.english.isEmpty) continue;
      final key = _printOf(t.english);
      final old = listOf(kept[key]);
      final list = now[key] ??= <dynamic>[...old];
      if (old.isEmpty && !(list as List).contains(_printOf(t.german))) list.add(_printOf(t.german));
    }
    final differs = now.length != kept.length || now.entries.any((e) => listOf(kept[e.key]).length != (e.value as List).length);
    kept
      ..clear()
      ..addAll(now);
    return differs;
  }

  /// The German text is not the one that was translated any more.
  bool isOutdated(CampaignText t) {
    if (t.isName || t.english.isEmpty) return false;
    final known = listOf(kept[_printOf(t.english)]);
    return known.isNotEmpty && !known.contains(_printOf(t.german));
  }

  /// The English text is right for the German one as it is now.
  void confirm(CampaignText t) => (kept[_printOf(t.english)] ??= <dynamic>[]).add(_printOf(t.german));
}
