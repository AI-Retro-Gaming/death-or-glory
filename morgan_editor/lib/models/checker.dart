import 'dart:collection';
import 'audio.dart';
import 'bitmap_font.dart';
import 'book_pages.dart';
import 'event_order.dart';
import 'picture_edits.dart';
import '../graphics/picture_head.dart';
import 'scene.dart';
import 'spot.dart';
import 'studio_project.dart';
import 'table_records.dart';
import 'window_layout.dart';

export 'spot.dart';

/// Looks a campaign through for what would not work in the game, or not as meant.
class Checker {
  final StudioProject p;
  final BitmapFont font;
  final List<Finding> found = [];
  Checker._(this.p, this.font);

  static List<Finding> run(StudioProject p, BitmapFont font) => (Checker._(p, font).._campaign()).found;

  /// The findings the original campaign has as well, as [mark] writes them: what the original does is meant so.
  static Set<String> ofOriginal(Originals originals, BitmapFont font) {
    final p = StudioProject()..open(originals, []);
    return {for (final f in run(p, font)) mark(p, f)};
  }

  static String mark(StudioProject p, Finding f) => '${f.level == null ? '' : p.missionOf(f.level!)?['title']}|${f.text}';

  /// The place that is looked at, more exact than the area.
  ({String list, int? index, int? action, String condition, String? key, (int, int)? cell}) _spot =
      (list: '', index: null, action: null, condition: '', key: null, cell: null);

  /// Looks at one place: what [work] finds belongs there.
  void _at(void Function() work, {String list = '', int? index, int? action, String condition = '', String? key, (int, int)? cell}) {
    final before = _spot;
    _spot = (list: list, index: index, action: action, condition: condition, key: key, cell: cell);
    work();
    _spot = before;
  }

  /// [field] is the value that is wrong, as [Spot.field] names it.
  void _find(String text, int? level, Area area, {String field = '', bool error = false, String cause = '', FindingKind? kind, bool needsRoom = false}) => found.add(Finding(
      text,
      Spot(area,
          level: level, list: _spot.list, index: _spot.index, action: _spot.action, condition: _spot.condition, field: field, key: _spot.key, cell: _spot.cell),
      error: error,
      cause: cause,
      needsRoom: needsRoom,
      kind: kind ??
          switch (area) { Area.pictures || Area.audio => FindingKind.assets, Area.dialogues || Area.books => FindingKind.text, _ => FindingKind.gameplay }));
  static const String _outOfReach = 'A hero cannot get to the chosen cells';

  void _warn(String text, int? level, Area area, {String field = '', String cause = '', FindingKind? kind, bool needsRoom = false}) =>
      _find(text, level, area, field: field, cause: cause, kind: kind, needsRoom: needsRoom);
  void _error(String text, int? level, Area area, {String field = ''}) => _find(text, level, area, field: field, error: true);

  void _campaign() {
    final doc = p.doc;
    if (p.file.listed.isEmpty) _error('The campaign has no mission', null, Area.campaign);
    if ('${doc['name'] ?? ''}'.isEmpty) _at(() => _error('The campaign has no name', null, Area.campaign, field: 'campaign/name'), list: 'name');
    _format(doc);
    _names(doc);
    for (final u in p.missingHeroes) {
      found.add(Finding(u.text, u.spot, error: true));
    }
    for (final (id, u) in p.missingAudio) {
      found.add(Finding(u.text, u.spot, error: true, kind: FindingKind.assets, cause: 'There is no ${CampaignAudio.kindOf(id).name} "${id.substring(6)}"', audio: id));
    }
    _pictures();
    _audio();
    _tables(doc);
    _at(() => _pair(doc, 'name', 'Name of the campaign', null, Area.campaign, TextRoom.title, at: 'campaign/'), list: 'name');
    _at(() => _pair(mapOf(doc['intro']), 'text', 'Intro text', null, Area.campaign, TextRoom.intro, at: 'intro/'), list: 'intro');
    for (final MapEntry(:key, :value) in mapOf(doc['texts']).entries) {
      _at(list: 'texts', key: key, () {
        for (final (field, what) in const [('info', 'Information'), ('last_words', 'Last words')]) {
          _pair(mapOf(value), field, 'Text $key, $what', null, Area.dialogues, TextRoom.dialogue);
        }
      });
    }
    for (final e in mapOf(doc['dialogues']).entries) {
      _pages(listOf(e.value['pages']), 'Dialogue "${e.key}"', Area.dialogues, 'pages', list: 'dialogues', key: e.key);
    }
    for (final MapEntry(:key, :value) in mapOf(doc['books']).entries) {
      _book(key, mapOf(value));
    }
    if (doc['opening'] is List) _pages(listOf(doc['opening']), 'Opening', Area.campaign, 'opening', list: 'opening');
    for (final m in p.file.missions) {
      _mission(m);
    }
    final seen = <String>{};
    for (final m in p.file.listed) {
      _mayBeDead(m, seen);
      seen.addAll(p.heroesOf(m));
    }
  }

  /// The game refuses a campaign with any of these.
  void _format(Json doc) {
    if (CompactCodec.tooDeep(doc) case final way?) {
      final level = way.first == 'missions' ? intOf(p.file.missions[way[1] as int]['level']) : null;
      final (list, index) = level != null && way.length > 3 && way[3] is int ? ('${way[2]}', way[3] as int) : ('', null);
      _at(() => _error('Parts lie too deep in one another: such a campaign cannot be kept or written', level, _areaOf(list, level), field: list.isEmpty ? '' : way.skip(4).takeWhile((s) => s != 'who' && s != 'cells').join('/')),
          list: list, index: index);
    }
    for (final f in p.originals.schema.strays(doc)) {
      _inFormat(f.at, 'The format has no field "${f.key}", and the game passes over it');
    }
    for (final place in p.originals.schema.faults(doc)) {
      _inFormat(place);
    }
  }

  /// Finds a place the schema names; without [stray] the game refuses the campaign for it.
  void _inFormat(String place, [String stray = '']) {
    void say(String where, int? level, Area area) => stray.isEmpty
        ? _error('The game refuses the campaign for: $where', level, area, field: _fieldOf(where))
        : _warn('$stray: $where', level, area, field: _fieldOf(where), cause: stray);
    final inMission = RegExp(r'^missions (\d+) / (.+)$').firstMatch(place);
    final level = inMission == null ? null : intOf(p.file.missions[int.parse(inMission[1]!) - 1]['level']);
    final where = inMission?[2] ?? place;
    final inBook = RegExp(r'^books / (.+?)(?: / chapters (\d+).*)?$').firstMatch(where);
    if (level == null && inBook != null) {
      final chapter = int.tryParse(inBook[2] ?? '');
      return _at(() => say(where, null, Area.books), key: inBook[1], index: chapter == null ? null : chapter - 1);
    }
    final entry = RegExp(r'^(\w+) (\d+)').firstMatch(where);
    _at(() => say(where, level, _areaOf(where, level)), list: entry?[1] ?? '', index: entry == null ? null : int.parse(entry[2]!) - 1);
  }

  /// The field a place like "briefing / goal" or "own_heroes 2 / x" is about, with counts from 0.
  static String _fieldOf(String place) {
    final steps = place.split(' / ');
    if (steps.length > 1 && RegExp(r' \d+$').hasMatch(steps.first)) steps.removeAt(0);
    return steps.join('/').replaceAllMapped(RegExp(r' (\d+)(?=/|$)'), (m) => '/${int.parse(m[1]!) - 1}');
  }

  /// Pictures, sounds and figures the game does not have: it shows or plays another one, or none, without a word.
  void _names(Json doc) {
    final portraits = p.pictureNames(PictureKind.portrait).toSet();
    final pictures = p.pictureNames(PictureKind.screen).toSet();
    bool figure(String sheet, num row) => row >= 0 && p.pictureExists(PictureId.figure(sheet, row.toInt()));

    void look(Object? node, String at, int? level, {bool leader = false}) {
      if (node is List) {
        for (final (i, v) in node.indexed) {
          look(v, '$at ${i + 1}', level, leader: leader);
        }
        return;
      }
      if (node is! Json) return;
      node.forEach((key, value) {
        final under = at.isEmpty ? key : '$at / $key';
        void wrong(String what) => _named(at, level, () => _error('${at.isEmpty ? 'The campaign' : at}: $what', level, _areaOf(at, level), field: _fieldOf(under)));
        switch ((key, value)) {
          case ('portrait', final String name) when !portraits.contains(name):
            wrong('there is no portrait "$name"');
          case ('picture' || 'background', final String name) when !pictures.contains(name):
            wrong('there is no picture "$name"');
          case ('sheet', final String sheet) when !kFigureCounts.containsKey(sheet):
            wrong('there is no sheet of figures "$sheet"');
          case ('row', final num row) when kFigureCounts.containsKey(node['sheet']) && !figure('${node['sheet']}', row):
            wrong('the sheet "${node['sheet']}" has no row ${row.toInt()}');
          case ('portrait_id', final num id) when leader && !figure('el', id - 100):
            wrong('there is no figure ${id.toInt()} for a leader (100 to ${99 + kFigureCounts['el']!})');
          case ('combat_archetype', final num row) when leader && !figure('ea', row):
            wrong('there is no figure ${row.toInt()} for units (0 to ${kFigureCounts['ea']! - 1})');
          default:
            look(value, under, level, leader: leader || const ['army', 'reserve', 'do'].contains(key));
        }
      });
    }

    look({for (final e in doc.entries) if (e.key != 'missions' && e.key != 'books') e.key: e.value}, '', null);
    for (final m in p.file.missions) {
      look(m, '', intOf(m['level']));
    }
  }

  /// Leads to the entry a place like "army 2 / portrait" is in, while [work] is done.
  void _named(String at, int? level, void Function() work) {
    final entry = RegExp(r'^(\w+) (\d+)').firstMatch(at);
    final action = RegExp(r'^events \d+ / do (\d+)').firstMatch(at);
    final keyed = RegExp(r'^(reserve|speakers|dialogues) / (.+?)(?: / |$)').firstMatch(at);
    final page = keyed == null ? null : RegExp(r' / pages (\d+)').firstMatch(at);
    _at(work,
        list: keyed?[1] ?? entry?[1] ?? '',
        key: keyed?[2],
        index: page != null ? int.parse(page[1]!) - 1 : (entry == null ? null : int.parse(entry[2]!) - 1),
        action: action == null ? null : int.parse(action[1]!) - 1);
  }

  /// The game refuses a picture with an unknown name, and one that is damaged or has another size.
  void _pictures() {
    for (final MapEntry(key: name, value: record) in p.pictures.entries) {
      _at(() {
        final id = PictureId.parse(name);
        if (id == null) return _error('"$name" names no picture of the game', null, Area.pictures);
        final picture = mapOf(record);
        if (Look.values.every((look) => !picture.containsKey(look.name))) return _error('${id.label} has no picture', null, Area.pictures);
        for (final look in Look.values.where((look) => picture.containsKey(look.name))) {
          final what = '${id.label}, ${look.label.toLowerCase()} picture';
          final head = pictureHeadOf(picture[look.name]);
          final (w, h) = (id.width * look.scale, id.height * look.scale);
          if (head == null) {
            _error('$what: it is damaged, or neither PNG nor WebP', null, Area.pictures);
          } else if (head.webp && look == Look.pixel) {
            _error('$what: it must be a PNG, not a WebP', null, Area.pictures);
          } else if (head.width != w || head.height != h) {
            _error('$what has ${head.width} x ${head.height} pixels and needs $w x $h', null, Area.pictures);
          }
        }
        if (id.isEnglish && !p.pictureExists(id.german)) _warn('${id.label} belongs to no picture', null, Area.pictures);
      }, key: name);
    }
  }

  /// The game refuses a recording it cannot play, and a campaign that is too large.
  void _audio() {
    final known = RegExp(r'^(sound/[A-Za-z0-9_-]{1,40}|music/([0-9]|[1-5][0-9]|6[0-3]))$');
    for (final id in p.ownAudio.keys) {
      _at(() {
        if (!known.hasMatch(id)) {
          _error('"$id" is no sound or piece of music', null, Area.audio);
        } else if (p.recordingOf(id) == null) {
          _error('"${p.audioName(id)}" is no recording the game can play', null, Area.audio);
        }
      }, key: id);
    }
    final size = [...p.ownAudio.values.map((a) => mapOf(a)['data']), for (final v in mapOf(p.doc['pictures']).values) ...[mapOf(v)['pixel'], mapOf(v)['modern']]]
        .whereType<String>()
        .fold(0, (n, s) => n + s.length * 3 ~/ 4);
    if (size > CampaignCodec.maxSize * 0.9) _error('Pictures and recordings are too large together: ${size >> 20} MB, at most ${CampaignCodec.maxSize >> 20}', null, Area.audio);
  }

  static Area _areaOf(String place, int? level) => switch (place.split(RegExp(r'[ /]')).first) {
        'army' || 'reserve' => Area.army,
        'events' || 'victory' || 'defeat' => Area.events,
        'map' || 'width' || 'height' || 'chests' || 'floods' || 'waypoint' || 'closed_cells' || 'initial_enemies' => Area.map,
        'tables' => Area.tables,
        'dialogues' || 'texts' || 'translations' => Area.dialogues,
        'pictures' => Area.pictures,
        'audio' => Area.audio,
        'books' => Area.books,
        _ => level == null ? Area.campaign : Area.mission,
      };

  void _tables(Json doc) {
    const page = Area.tables;
    for (final (i, c) in p.classes.indexed) {
      final at = 'Class ${c['title']}';
      _at(list: 'classes', index: i, () {
        _classes(c['next_classes'], at, null, page);
        _units([for (final u in listOf(c['recruit_types'])) mapOf(u)['unit_id']], at, null, page);
        _strengths(c, at, null, page);
      });
    }
    for (final (i, key) in kHeroKeys.indexed.where((k) => p.heroKeys.contains(k.$2))) {
      final hero = p.hero(key);
      _at(list: 'start_armies', index: i, () {
        _classes(hero['next_classes'], key, null, page);
        _units(hero['recruit_types'], key, null, page);
        _strengths(hero, key, null, page);
        for (final (slot, item) in listOf(hero['equip_slots']).indexed) {
          _item(item, key, null, page, 'equip_slots/$slot');
        }
        _leaderTexts(hero, key, null, page);
      });
    }
  }

  void _item(Object? id, String at, int? level, Area page, String field) {
    if (id != null && intOf(id) >= p.items.length) _error('$at: there is no item ${intOf(id)}', level, page, field: field);
  }

  void _classes(Object? ids, String at, int? level, Area page) {
    for (final id in listOf(ids).map(intOf).where((id) => id >= p.classes.length)) {
      _error('$at leads to the class $id, which does not exist', level, page, field: 'next_classes');
    }
  }

  void _units(Object? ids, String at, int? level, Area page, {String field = 'recruit_types'}) {
    for (final id in listOf(ids).map(intOf).where((id) => id >= p.units.length)) {
      _error('$at buys the unit $id, which does not exist', level, page, field: field);
    }
  }

  /// A spell known at a strength it does not have is cast at the next lower one.
  void _strengths(Json rec, String at, int? level, Area page) {
    final mask = maskOf(rec['spell_mask_hex']);
    for (var id = 0; id < kSpellCount && id < p.spells.length; id++) {
      final st = spellSt(mask, id);
      if (st > 0 && !p.strengthsOf(id).contains(st)) _warn('$at knows ${p.spells[id]['name']} at ST $st, which does not exist', level, page, field: 'spell_mask_hex');
    }
  }

  void _leaderTexts(Json rec, String at, int? level, Area page) {
    for (final (key, what) in const [('info_text', 'information'), ('death_text', 'last words')]) {
      final id = intOf(rec[key]);
      if (id >= kFirstOwnText && !mapOf(p.doc['texts']).containsKey('$id')) _error('$at: the text $id of his $what does not exist', level, page, field: key);
    }
  }

  /// The pages of a dialogue; [field] is the list they stand in.
  void _pages(List<dynamic> pages, String what, Area where, String field, {required String list, String? key}) {
    if (pages.isEmpty) _at(() => _warn('$what has no page', null, where), list: list, key: key);
    for (var i = 0; i < pages.length; i++) {
      final page = pages[i] as Json;
      final at = '$what, page ${i + 1}';
      _at(list: list, key: key, index: i, () {
        if ('${page['text'] ?? ''}'.isEmpty) _warn('$at has no text', null, where, field: '$field/$i/text');
        _text(speechText('${page['name'] ?? ''}', '${page['text'] ?? ''}'), at, null, where, TextRoom.dialogue, field: '$field/$i/text');
        if (page['text_en'] != null) {
          _text(speechText('${page['name_en'] ?? page['name'] ?? ''}', '${page['text_en']}'), at, null, where, TextRoom.dialogue, field: '$field/$i/text_en', english: true);
        }
      });
    }
  }

  void _book(String key, Json book) {
    const page = Area.books;
    final name = 'Book "${book['title'] ?? key}"';
    void words(Json rec, String field, String at, {String under = ''}) {
      for (final english in const [false, true]) {
        final key = english ? '${field}_en' : field;
        final missing = font.missing('${rec[key] ?? ''}');
        if (missing.isNotEmpty) _warn('$at${english ? ' (English)' : ''}: the font has no $missing', null, page, field: '$under$key', cause: 'The font has no $missing');
      }
    }

    void picture(Object? screen, String at, String field) {
      if (screen is String && !p.pictureExists(PictureId.screen(screen))) _error('$at: there is no picture "$screen"', null, page, field: field);
    }

    void inList(Json rec, String list, String at, {required String under, String before = ''}) {
      for (final english in const [false, true]) {
        if (font.width('$before${ownText(rec, 'title', english)}') <= BookPages.widthInList) continue;
        _warn('$at: the title is cut off in the list of $list${english ? ' (English)' : ''}', null, page, field: '$under${english ? 'title_en' : 'title'}',
            cause: 'The title is cut off in the list of $list');
      }
    }

    _at(key: key, () {
      words(book, 'title', name, under: '$key/');
      inList(book, 'books', name, under: '$key/');
      words(book, 'author', name, under: '$key/');
      picture(book['cover'], name, 'cover');
    });
    for (final (i, chapter) in listOf(book['chapters']).map(mapOf).indexed) {
      final at = '$name, chapter ${i + 1}';
      _at(key: key, index: i, () {
        final from = chapter['from'];
        if (from != null && from != kAfterVictory && !p.file.listed.any((m) => m['level'] == from)) _error('$at opens with a mission that does not exist', null, page, field: 'from');
        words(chapter, 'title', at, under: 'chapters/$i/');
        inList(chapter, 'chapters', at, under: 'chapters/$i/', before: '${i + 1}.  ');
        var empty = true;
        for (final (k, part) in listOf(chapter['parts']).map(mapOf).indexed) {
          words(part, 'text', '$at, part ${k + 1}', under: 'parts/$k/');
          words(part, 'caption', '$at, part ${k + 1}', under: 'parts/$k/');
          picture(part['picture'], '$at, part ${k + 1}', 'parts/$k/picture');
          empty &= part['picture'] == null && '${part['text'] ?? ''}'.trim().isEmpty;
        }
        if (empty) _warn('$at is empty', null, page);
      });
    }
  }

  void _text(String text, String what, int? level, Area page, TextRoom room, {required String field, bool english = false}) {
    final at = english ? '$what (English)' : what;
    final missing = font.missing(text);
    if (missing.isNotEmpty) _warn('$at: the font has no $missing', level, page, field: field, cause: 'The font has no $missing', kind: FindingKind.text);
    if (font.glyphs.isNotEmpty && font.wrap(text, room.width).length > room.lines) {
      _warn('$at is longer than its window (${room.lines} ${room.lines == 1 ? 'line' : 'lines'})', level, page, field: field,
          cause: 'The text is longer than its window', kind: FindingKind.text);
    }
  }

  /// Both languages of a text; [at] is the way to its record.
  void _pair(Json rec, String key, String what, int? level, Area page, TextRoom room, {String at = ''}) {
    _text('${rec[key] ?? ''}', what, level, page, room, field: '$at$key');
    _text('${rec['${key}_en'] ?? ''}', what, level, page, room, field: '$at${key}_en', english: true);
  }

  // ------------------------------------------------------------- a mission

  void _mission(Json m) {
    final level = intOf(m['level']);
    final main = p.missionOf(intOf(m['second_map_of'], level));
    if (main == null) return _error('The mission of this second map does not exist', level, Area.mission);
    final grid = TileGrid.ofMission(m);
    if (!m.containsKey('second_map_of')) _texts(m, level);
    _placements(m, main, grid, level);
    _events(m, main, grid, level);
    if (main == m) _army(m, level);
    if (listOf(m['initial_enemies']).isEmpty && p.arrivalsOf(m).isEmpty) {
      for (final (i, v) in listOf(m['victory']).indexed) {
        if (mapOf(v['if'])['type'] == 'enemies_gone') {
          _at(() => _warn('The mission is won as soon as it starts: no enemy is on the map', level, Area.events), list: 'victory', index: i);
        }
      }
    }
    _item(m['reward_item'], 'The item for the victory', level, Area.mission, 'reward_item');
    for (final e in mapOf(m['terrain']).entries) {
      if (intOf(e.value) >= p.terrain.length) _error('Tile ${e.key} has a terrain that does not exist', level, Area.mission, field: 'terrain/${e.key}');
    }
    final set = intOf(m['tile_set'], 1);
    final strange = {
      for (final t in grid.shownTiles)
        if (t >= kTilesPerSet && !p.hasPicture(PictureId.tile(set, t))) t,
    };
    for (final t in strange) {
      _warn('Tile $t has no picture: the game shows tile ${t % kTilesPerSet} in its place', level, Area.map, cause: 'Tiles without a picture', kind: FindingKind.assets);
    }
    final empty = grid.emptyEdge;
    for (final (isEmpty, what, cell) in [(empty.right, 'column ${grid.width}', (grid.width, grid.height ~/ 2)), (empty.bottom, 'row ${grid.height}', (grid.width ~/ 2, grid.height))]) {
      if (isEmpty) _at(() => _warn('The game also draws $what, behind the last cells, and it holds only tile 0', level, Area.map, cause: 'The edge of the map is empty'), cell: cell);
    }
    if (mapOf(m['fog']).containsKey('open') && listOf(m['fog']['open']).length != 2) {
      _error('Fog: choose both tiles without fog, or none', level, Area.mission, field: 'fog/open');
    }
    for (final key in listOf(m['must_survive'])) {
      final slot = RegExp(r'^EN\[(\d)\]$').firstMatch('$key');
      if (slot != null && _slot(main, int.parse(slot[1]!)) == null) {
        _error('Slot ${int.parse(slot[1]!) + 1} must survive but is empty', level, Area.mission, field: 'must_survive');
      }
    }
    for (final key in listOf(m['start_dialogues'])) {
      _at(() => _dialogue('$key', level, 'start_dialogues', area: Area.mission), list: 'start_dialogues');
    }
  }

  void _army(Json m, int level) {
    const page = Area.army;
    void look(Json l) {
      final name = '${l['name']}';
      _item(l['drop_item'], name, level, page, 'drop_item');
      _strengths(l, name, level, page);
      _leaderTexts(l, name, level, page);
      final (id, _) = firstSpell(maskOf(l['spell_mask_hex']));
      if (id >= 0 && id < p.spells.length && intOf(l['faction'], 2) > 1 && kOwnSideEffects.contains(intOf(p.spells[id]['effect_type'], 1))) {
        _warn('$name uses ${p.spells[id]['name']}, which works for the player\'s side only', level, page, field: 'spell_mask_hex');
      }
    }

    for (final (i, l) in listOf(m['army']).indexed) {
      if (l is Json) _at(() => look(l), list: 'army', index: i);
    }
    for (final e in mapOf(m['reserve']).entries) {
      _at(() => look(mapOf(e.value)), list: 'reserve', key: e.key);
    }
  }

  void _texts(Json m, int level) {
    const page = Area.mission;
    _at(list: 'title', () {
      if ('${m['title'] ?? ''}'.isEmpty) _warn('The mission has no title', level, page, field: 'title', kind: FindingKind.text);
      _pair(m, 'title', 'Title', level, page, TextRoom.title);
    });
    final b = mapOf(m['briefing']);
    _at(list: 'briefing', () {
      _pair(b, 'taunt', 'Briefing, taunt', level, page, TextRoom.taunt, at: 'briefing/');
      _pair(b, 'goal', 'Briefing, goal', level, page, TextRoom.goal, at: 'briefing/');
      _pair(b, 'defeat', 'Briefing, defeat', level, page, TextRoom.goal, at: 'briefing/');
      for (final english in [false, if ('${b['goal_en'] ?? ''}${b['defeat_en'] ?? ''}'.isNotEmpty) true]) {
        int lines(String field) => font.wrap(WindowLayout.briefingText(p, m, field, english: english), TextRoom.goal.width).length;
        if (font.glyphs.isNotEmpty && lines('goal') + lines('defeat') > WindowLayout.briefingLines) {
          _warn('Briefing${english ? ' (English)' : ''}: goal and defeat are longer than their window together (${WindowLayout.briefingLines} lines)', level, page,
              field: 'briefing/goal${english ? '_en' : ''}', cause: 'The text is longer than its window', kind: FindingKind.text);
        }
      }
    });
    for (final (key, english) in [('pages', false), ('pages_en', true)]) {
      for (final (i, text) in listOf(mapOf(m['story'])[key]).indexed) {
        _at(() => _text('$text', 'Story, page ${i + 1}', level, page, TextRoom.story, field: '$key/$i', english: english), list: 'story', index: i);
      }
    }
    final won = p.partsOf(m).any((x) => listOf(x['victory']).isNotEmpty || p.actionsOf(x).any((a) => a['type'] == 'win'));
    if (!won) _error('The mission cannot be won', level, Area.events);
  }

  /// A hero who must survive here can have fallen in an earlier mission.
  void _mayBeDead(Json m, Set<String> earlier) {
    for (final key in listOf(m['must_survive'])) {
      if (!kHeroKeys.contains(key) || !earlier.contains(key)) continue;
      for (final before in p.file.listed.takeWhile((x) => x != m)) {
        if (p.heroesOf(before).contains(key) && !listOf(before['must_survive']).contains(key)) {
          _warn('${p.whoName('hero:$key')} must survive here but can have fallen in mission ${p.missionLabel(before)}', intOf(m['level']), Area.mission,
              field: 'must_survive', cause: 'Must survive but can have fallen before');
          break;
        }
      }
    }
  }

  static Json? _slot(Json main, int slot) {
    final army = listOf(main['army']);
    return slot >= 0 && slot < army.length ? army[slot] as Json? : null;
  }

  void _placements(Json m, Json main, TileGrid grid, int level) {
    final taken = <(int, int), String>{};
    final closed = cellsOf(m['closed_cells']).toSet();
    final second = m.containsKey('second_map_of');

    bool hasPlace(Json spec) => cellsOf(spec['cells']).isNotEmpty || (spec['x'] is num && spec['y'] is num);

    final makesRoom = m['make_room'] == true;
    final placed = p.musterOf(m).starts;
    final before = p.musterBefore(m).starts;

    /// In a mission that makes room only who has no free cell in reach is left out.
    void room(String who, Json spec, List<(int, int)?> figures, int unitMove) {
      final (x, y) = placementCells(spec, 0).first;
      final at = figures.first;
      if (!grid.isField(x, y)) return _error('$who starts outside the map', level, Area.map);
      if (at == null) return _error('$who has no free cell in reach of ($x, $y): he is left out', level, Area.map);
      if (!grid.isShown(at.$1, at.$2)) _warn('$who stands in the border the game does not show (${at.$1}, ${at.$2})', level, Area.map);
      _area(m, spec, who, level, Area.map);
      // Units take the cells of an area without a look at the ground.
      for (final c in cellsOf(spec['cells']).isEmpty ? const <(int, int)>[] : figures.skip(1).nonNulls) {
        if (!p.canStand(m, c, unitMove)) _warn('A unit of $who starts where he cannot walk (${c.$1}, ${c.$2})', level, Area.map, cause: 'Starts where he cannot walk');
      }
      final left = figures.where((c) => c == null).length;
      if (left > 0) _warn('$left of the ${figures.length - 1} units of $who have no free cell in reach and are left out', level, Area.map, cause: 'Units without a free cell are left out');
    }

    /// [maybe]: units he does not bring can have been bought before.
    void place(String who, Sel s, Json spec, int leaderMove, int unitMove, {bool maybe = false}) {
      final figures = placed[s]!;
      if (makesRoom) return room(who, spec, figures, unitMove);
      final area = cellsOf(spec['cells']).isNotEmpty;
      final (at, wish) = (figures.first, placementCells(spec, 0).first);
      if (!grid.isField(wish.$1, wish.$2)) return _error('$who starts outside the map', level, Area.map);
      if (!area && at != wish) {
        final instead = at == null ? 'no other is free in reach, and he is left out' : 'the game puts him on (${at.$1}, ${at.$2})${before[s]!.first == at ? '' : ' once the squads are full'}';
        _warn('$who starts on the cell of ${taken[wish]} (${wish.$1}, ${wish.$2}): $instead', level, Area.map, cause: 'Starts on the cell of somebody else', needsRoom: true);
      }
      if (at != null && !grid.isShown(at.$1, at.$2)) _warn('$who stands in the border the game does not show (${at.$1}, ${at.$2})', level, Area.map);
      for (final (i, c) in figures.indexed) {
        if (c == null) continue;
        taken[c] = i == 0 ? who : 'a unit of $who';
        if (maybe && i >= before[s]!.length) continue;
        final (figure, at) = (i == 0 ? who : 'A unit of $who', '(${c.$1}, ${c.$2})');
        if (!p.canStand(m, c, i == 0 ? leaderMove : unitMove)) _warn('$figure starts where he cannot walk $at', level, Area.map, cause: 'Starts where he cannot walk', needsRoom: true);
        if (closed.contains(c)) _warn('$figure starts on a closed cell $at', level, Area.map, cause: 'Starts on a closed cell');
      }
      final left = figures.where((c) => c == null).length;
      if (left == 0) return;
      if (area) {
        _warn('The area of $who has room for ${figures.length - left} of ${figures.length} figures', level, Area.army, needsRoom: true);
      } else if (at != null) {
        _warn('$left of the ${figures.length - 1} units of $who have no free cell and are left out', level, Area.map, cause: 'Units without a free cell are left out', needsRoom: true);
      }
    }

    final heroes = listOf(m['own_heroes']).cast<Json>();
    for (final (i, h) in heroes.indexed) {
      final hero = p.hero('${h['hero']}');
      final move = intOf(hero['leader_move_type']);
      _at(() => place(p.whoName('hero:${h['hero']}'), sel('own_heroes', i), h, move, intOf(mapOf(hero['squad'])['move_type']), maybe: p.heroUnits(m, h).$2),
          list: 'own_heroes', index: i);
    }
    if (!second && heroes.every((h) => intOf(h['faction']) != 0)) _error('No hero of the player takes part', level, Area.mission);
    void enemy(int i, Json e) {
      final slot = intOf(e['slot']);
      final l = _slot(main, slot);
      if (l == null) return _error('Slot ${slot + 1} is on the map but empty', level, Area.army);
      if (!hasPlace(e)) return _error('${l['name']} has no cell to start on', level, Area.army, field: 'x');
      place('${l['name']}', sel('initial_enemies', i), e, intOf(l['leader_move_type']), intOf(mapOf(l['squad'])['move_type']));
    }

    for (final (i, e) in listOf(m['initial_enemies']).indexed) {
      _at(() => enemy(i, e as Json), list: 'initial_enemies', index: i);
    }
    for (final (i, c) in listOf(m['chests']).indexed) {
      _at(list: 'chests', index: i, () {
        if (!grid.isField(intOf(c['x']), intOf(c['y']))) _error('A chest is outside the map', level, Area.map);
        _item(mapOf(c)['item_id'], 'A chest', level, Area.map, 'item_id');
      });
    }
  }

  /// Cells an event or a flood gives another tile.
  Set<(int, int)> _changing(Json m) => {
        for (final a in p.actionsOf(m)) ...cellsOf(a['tiles']),
        for (final f in mapOf(m['floods']).values)
          for (final wave in listOf(f['waves'])) ...cellsOf(wave),
      };

  /// Cells of the area a leader comes to that he cannot stand on.
  void _area(Json m, Json spec, String who, int level, Area page) {
    final changing = _changing(m);
    final (move, _) = p.waysOf(m, spec);
    final closed = [for (final c in cellsOf(spec['cells'])) if (!changing.contains(c) && !p.canStand(m, c, move)) '(${c.$1}, ${c.$2})'];
    if (closed.isEmpty) return;
    final shown = '${closed.take(6).join(', ')}${closed.length > 6 ? ' and ${closed.length - 6} more' : ''}';
    _warn('The area of $who has ${closed.length == 1 ? 'a cell' : '${closed.length} cells'} he cannot stand on: $shown', level, page,
        field: 'cells', cause: 'An area has cells its leader cannot stand on');
  }

  // ---------------------------------------------------------------- events

  void _events(Json m, Json main, TileGrid grid, int level) {
    const page = Area.events;
    final parts = p.partsOf(m);
    final events = listOf(m['events']).cast<Json>();
    final ids = [
      for (final x in parts)
        for (final e in listOf(x['events'])) '${e['id']}',
    ];
    for (final (i, e) in events.indexed) {
      if (ids.where((id) => id == '${e['id']}').length > 1) {
        _at(() => _error('The key "${e['id']}" belongs to more than one event of the mission and its second maps', level, page), list: 'events', index: i);
      }
    }
    final appearing = {
      for (final x in parts) ...[
        for (final e in listOf(x['initial_enemies'])) 'slot:${intOf(e['slot'])}',
        for (final a in p.actionsOf(x))
          if (a['type'] == 'appear' && a['slot'] != null && a['here'] != true) 'slot:${intOf(a['slot'])}',
      ],
    };
    final heroes = p.heroesOf(m);

    /// [field] holds the names.
    void who(Object? value, String at, {String field = 'who'}) {
      for (final w in value is List ? value : [value]) {
        final leader = '$w'.replaceFirst('squad:', 'slot:');
        if (leader.startsWith('hero:') && !heroes.contains(leader.substring(5))) {
          _warn('$at names ${p.whoName(leader)}, who does not take part', level, page, field: field, cause: 'Names somebody who does not take part');
        }
        if (leader.startsWith('slot:') && !appearing.contains(leader)) _warn('$at names ${p.whoName(leader)}, who never appears', level, page, field: field, cause: 'Names somebody who never appears');
      }
    }

    void condition(Json c, String at, String list, int index, [String path = 'if']) => _at(list: list, index: index, condition: path, () {
      for (final (i, part) in listOf(c['all']).indexed) {
        condition(mapOf(part), at, list, index, '$path/all/$i');
      }
      // Of several ways to meet a condition one that can be walked is enough.
      final first = found.length;
      var open = false;
      for (final (i, part) in listOf(c['any']).indexed) {
        final from = found.length;
        condition(mapOf(part), at, list, index, '$path/any/$i');
        open |= !found.skip(from).any((f) => f.cause == _outOfReach);
      }
      if (open) found.replaceRange(first, found.length, [for (final f in found.skip(first)) if (f.cause != _outOfReach) f]);
      if (c['not'] != null) condition(mapOf(c['not']), at, list, index, '$path/not');
      if (c.containsKey('not') && mapOf(c['not']).isEmpty) _warn('$at: "not always" is never met', level, page);
      if (const ['all', 'any'].any((k) => c.containsKey(k) && listOf(c[k]).isEmpty)) _error('$at: a group of conditions is empty', level, page);
      if (const ['at', 'dead', 'le'].contains(c['type']) && (c['who'] ?? const []) is List && listOf(c['who']).isEmpty) {
        _error('$at: nobody is chosen', level, page, field: 'who');
      }
      switch (c['type']) {
        case 'event':
          if (!ids.contains('${c['event']}')) _error('$at waits for the event "${c['event']}", which does not exist', level, page, field: 'event');
        case 'at':
          who(c['who'], at);
          final cells = cellsOf(c['cells']);
          if (cells.isNotEmpty) {
            _reachable(m, grid, c, cells, at, level);
          } else if (c['rect'] == null && c['north_of'] == null && c['south_of'] == null) {
            _error('$at: no place is chosen', level, page, field: 'cells');
          }
        case 'dead' || 'le':
          who(c['who'], at);
      }
    });

    void action(Json a, String at) {
      if (a['who'] != null) {
        who(a['who'], at);
        if (a['who'] is List && listOf(a['who']).isEmpty) _error('$at: nobody is chosen', level, page, field: 'who');
      }
      switch (a['type']) {
        case 'appear':
          final slot = intOf(a['slot'], -1);
          if (a['army'] != null) {
            if (!mapOf(main['reserve']).containsKey('${a['army']}')) _error('$at: the reserve has no "${a['army']}"', level, page, field: 'army');
          } else if (a['hero'] == null && _slot(main, slot) == null) {
            _error('$at: slot ${slot + 1} is empty', level, page, field: 'slot');
          }
          if (a['here'] == true && a['hero'] == null && a['slot'] != null) {
            if (cellsOf(a['cells']).isNotEmpty) _error('$at: an army that is replaced where it stands has no cells of its own', level, page, field: 'cells');
            if (slot >= 0 && !appearing.contains('slot:$slot')) _warn('$at replaces the army of slot ${slot + 1}, which never appears', level, page, field: 'slot');
          } else if (cellsOf(a['cells']).isEmpty && !grid.isField(intOf(a['x'], -1), intOf(a['y'], -1))) {
            _error('$at: the place to appear is missing', level, page, field: 'x');
          } else {
            _area(m, a, a['hero'] != null ? p.whoName('hero:${a['hero']}') : '${mapOf(a['army'] != null ? mapOf(main['reserve'])['${a['army']}'] : _slot(main, slot))['name'] ?? 'slot ${slot + 1}'}', level, page);
          }
          if (a['unit_type'] != null) _units([a['unit_type']], at, level, page, field: 'unit_type');
        case 'treasure':
          _item(a['item_id'], at, level, page, 'item_id');
        case 'spell':
          final spell = intOf(a['spell'], -1);
          if (!p.strengthsOf(spell).contains(intOf(a['st'], 1))) _warn('$at: the spell does not exist at ST ${intOf(a['st'], 1)}', level, page, field: 'st');
        case 'dialogue':
          _dialogue('${a['dialogue']}', level, 'dialogue');
        case 'book':
          final chapters = listOf(mapOf(mapOf(p.doc['books'])['${a['book']}'])['chapters']).length;
          if (chapters == 0) {
            _error('$at: there is no book "${a['book']}"', level, page, field: 'book');
          } else if (intOf(a['chapter'], 1) > chapters) {
            _error('$at: the book "${a['book']}" has only $chapters ${chapters == 1 ? 'chapter' : 'chapters'}', level, page, field: 'chapter');
          }
        case 'flood':
          if (!mapOf(m['floods']).containsKey('${a['flood']}')) _error('$at starts the flood "${a['flood']}", which this map does not have', level, page, field: 'flood');
        case 'lose':
          _pair(a, 'text', '$at, text of the defeat', level, page, TextRoom.defeat);
        case 'map':
          final to = p.missionOf(intOf(a['map'], -1));
          if (to == null || to['second_map_of'] != main['level']) _error('$at goes to a map that is no second map of this mission', level, page, field: 'map');
      }
    }

    final order = EventOrder([m]);
    for (final (i, e) in events.indexed) {
      final at = 'Event "${e['name'] ?? e['id']}"';
      final actions = listOf(e['do']).cast<Json>();
      condition(mapOf(e['if']), at, 'events', i);
      _at(list: 'events', index: i, () {
        if (actions.isEmpty) _warn('$at does nothing', level, page);
        if (order.isTooLate('${e['id']}')) _warn('$at never happens: the mission ends on the same condition, which is looked at first', level, page, field: 'at');
        if (order.isAfterEnd('${e['id']}')) _warn('$at never happens: the mission is always over before', level, page, field: 'if');
      });
      for (final (k, a) in actions.indexed) {
        _at(() => action(a, at), list: 'events', index: i, action: k);
      }
    }
    for (final (list, name) in [('victory', 'Victory'), ('defeat', 'Defeat')]) {
      for (final (i, entry) in listOf(m[list]).cast<Json>().indexed) {
        _at(list: list, index: i, () {
          if (mapOf(entry['if']).isEmpty) _error('$name without a condition is met at once', level, page);
          condition(mapOf(entry['if']), name, list, i);
          for (final d in listOf(entry['dialogues'])) {
            _dialogue('$d', level, 'dialogues');
          }
          if (list == 'defeat') _pair(entry, 'text', 'Text of the defeat', level, page, TextRoom.defeat);
        });
      }
    }
  }

  void _dialogue(String key, int level, String field, {Area area = Area.events}) {
    if (p.dialogueKeys.contains(key)) return;
    // The original calls some dialogues that are not among its files.
    if (RegExp(r'^stseq\d+$').hasMatch(key)) {
      _warn('The original has no dialogue "$key": nothing is shown', level, area, field: field);
    } else {
      _error('The dialogue "$key" does not exist', level, area, field: field);
    }
  }

  /// A hero must be able to get to one of the cells. Tiles that events or floods change count as passable.
  void _reachable(Json m, TileGrid grid, Json c, List<(int, int)> goals, String at, int level) {
    final closed = cellsOf(m['closed_cells']).toSet();
    if (goals.every((g) => !grid.isField(g.$1, g.$2) || closed.contains(g))) {
      return _error('$at: nobody can stand on the chosen cells', level, Area.events, field: 'cells');
    }
    final changing = _changing(m);
    for (final who in listOf(c['who'])) {
      final key = '$who'.replaceFirst('hero:', '');
      final start = listOf(m['own_heroes']).where((h) => h['hero'] == key).firstOrNull;
      if (start == null) continue;
      final moves = {
        intOf(p.hero(key)['leader_move_type']),
        for (final id in _classesOf(key)) intOf(p.classes[id]['move_type']),
      };
      bool open((int, int) at) =>
          grid.isField(at.$1, at.$2) && (changing.contains(at) || moves.any((move) => p.moveCost(m, grid.tile(at.$1, at.$2), move) < kImpassable));
      final seen = {(intOf(start['x']), intOf(start['y']))};
      final next = Queue<(int, int)>.of(seen);
      while (next.isNotEmpty) {
        final (x, y) = next.removeFirst();
        for (final n in [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)]) {
          if (open(n) && seen.add(n)) next.add(n);
        }
      }
      if (!goals.any(seen.contains)) _warn('$at: ${p.whoName('hero:$key')} cannot get to the chosen cells', level, Area.events, field: 'cells', cause: _outOfReach);
    }
  }

  /// All classes a hero can reach by promotions.
  Set<int> _classesOf(String hero) {
    final out = <int>{};
    void add(Object? next) {
      for (final id in listOf(next).map(intOf)) {
        if (id < p.classes.length && out.add(id)) add(p.classes[id]['next_classes']);
      }
    }

    add(p.hero(hero)['next_classes']);
    return out;
  }
}
