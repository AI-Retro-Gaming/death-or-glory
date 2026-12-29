import 'studio_project.dart';
import 'transfer.dart';

export 'transfer.dart';

/// Why something read from a file cannot be opened as an own campaign, or ''. What is only unfinished can; the
/// checker names it, as the game refuses it (CampaignLibrary.check). The changed values of the file become whole
/// tables.
String campaignProblem(Object? doc, Originals originals) {
  if (doc is! Json || doc['format'] != kFormat || doc['missions'] is! List) return 'This is not a campaign file';
  if (intOf(doc['version'], 99) > 1) return 'This file is made for a newer version';
  final id = '${doc['id'] ?? ''}';
  if (id == kOriginalId) return 'The original campaign is already here';
  if (!RegExp('^[a-z0-9][a-z0-9_-]{0,$kMaxKeyTail}\$').hasMatch(id)) return 'The key of the campaign, "$id", must be made of small letters, digits, _ and -';
  final wrong = RecordValues.expand(doc, originals.tables);
  if (wrong.isNotEmpty) return 'Not as the format says: $wrong';
  final faults = originals.schema.faults(doc, draft: true);
  if (faults.isNotEmpty) return 'Not as the format says: ${faults.take(3).join('; ')}';
  final levels = <int>{};
  for (final m in doc['missions'] as List) {
    if (m is! Json || m['level'] is! num || !levels.add(intOf(m['level']))) return 'A mission has no number of its own';
    final (width, height) = (intOf(m['width']), intOf(m['height']));
    final complete = width >= kMinSize && width <= kMaxWidth && height >= kMinSize && height <= kMaxHeight && TileGrid.isMap(m['map']);
    if (!complete) return 'Mission ${intOf(m['level'])} has no map';
  }
  for (final m in (doc['missions'] as List).cast<Json>().where((m) => m.containsKey('second_map_of'))) {
    final main = (doc['missions'] as List).where((x) => x['level'] == m['second_map_of']).firstOrNull as Json?;
    if (main == null || main.containsKey('second_map_of')) return 'Mission ${intOf(m['level'])} is the second map of no mission';
  }
  return '';
}

/// Campaigns, missions, leaders, events and dialogues made new or copied.
extension CampaignEdits on StudioProject {
  // ------------------------------------------------------------ campaigns

  String freeId(String name) => free(keyOf(name, 'campaign'), (id) => files.any((f) => f.id == id));

  /// A key made of a name, [otherwise] when nothing of it is left.
  static String keyOf(String name, String otherwise) {
    final key = name
        .toLowerCase()
        .replaceAll('ä', 'ae')
        .replaceAll('ö', 'oe')
        .replaceAll('ü', 'ue')
        .replaceAll('ß', 'ss')
        .replaceAll(RegExp('[^a-z0-9]+'), '-')
        .replaceAll(RegExp(r'^-+|-+$'), '');
    return key.isEmpty ? otherwise : key.substring(0, key.length.clamp(0, kMaxKeyTail - 10));
  }

  /// [base], or with a number behind it the first key that is not [taken].
  static String free(String base, bool Function(String) taken) {
    var key = base;
    for (var n = 2; taken(key); n++) {
      key = '$base-$n';
    }
    return key;
  }

  /// Some value inside [node] is this one. A key that is still named somewhere is not given to something new.
  static bool mentions(Object? node, Object value) => switch (node) {
        final Json map => map.values.any((v) => mentions(v, value)),
        final List<dynamic> list => list.any((v) => mentions(v, value)),
        _ => node == value,
      };

  /// A new campaign, empty or a copy of [from].
  void addCampaign(String name, {CampaignFile? from}) {
    final copy = from == null ? <String, dynamic>{'starting_gold': 300, 'missions': <dynamic>[]} : deepCopy(from.doc) as Json;
    _addFile({
      'format': kFormat,
      'version': 1,
      ...copy,
      'id': freeId(name),
      'name': name,
    }..remove('name_en'));
  }

  /// A campaign from a file; it takes the place of one with the same id, as a step that can be undone. Returns why
  /// not, or ''. Fields the game passes over do not come along; [leftOut] hears their places.
  String importCampaign(Object? doc, {List<String>? leftOut}) {
    final problem = campaignProblem(doc, originals);
    if (problem.isNotEmpty) return problem;
    for (final f in originals.schema.strays(doc)) {
      f.owner.remove(f.key);
      leftOut?.add(f.at);
    }
    _addFile(doc as Json);
    return '';
  }

  /// What the import of a file says of the fields it has left out, '' when there are none.
  static String leftOutText(List<String> places) => places.isEmpty
      ? ''
      : '\nLeft out, because the format has no such field: ${places.take(5).join('; ')}${places.length > 5 ? ' and ${places.length - 5} more' : ''}';

  void _addFile(Json doc) {
    final i = files.indexWhere((f) => f.id == doc['id']);
    if (i < 0) {
      files.add(CampaignFile(doc, dirty: true));
      return select(files.length - 1);
    }
    select(i);
    edit(() => file.doc = doc, rebuild: true);
  }

  // ------------------------------------------------------------- missions

  int freeLevel() {
    var n = 1;
    while (missionOf(n) != null) {
      n++;
    }
    return n;
  }

  /// The tile the original missions with this tile set use most where figures can walk; 0 for a set none of them uses.
  int usualGround(int tileSet) {
    final uses = <int, int>{};
    for (final m in listOf(originals.campaign['missions']).cast<Json>().where((m) => m['tile_set'] == tileSet)) {
      final grid = TileGrid.ofMission(m);
      for (var y = 0; y < grid.height; y++) {
        for (var x = 0; x < grid.width; x++) {
          uses.update(grid.tile(x, y), (n) => n + 1, ifAbsent: () => 1);
        }
      }
      uses.removeWhere((tile, _) => moveCost(m, tile, 0) >= kImpassable);
    }
    return uses.isEmpty ? 0 : uses.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// A new mission, or a second map of the mission [secondOf], whose army and texts it shares.
  void addMission({required String title, required int width, required int height, required int tileSet, required int ground, int? secondOf}) {
    if (secondOf != null && (missionOf(secondOf)?.containsKey('second_map_of') ?? true)) return;
    final level = freeLevel();
    edit(() {
      (doc['missions'] as List).add(<String, dynamic>{
        'level': level,
        'second_map_of': ?secondOf,
        'title': title,
        'width': width.clamp(kMinSize, kMaxWidth),
        'height': height.clamp(kMinSize, kMaxHeight),
        'tile_set': tileSet,
        'map': TileGrid.filled(ground),
        'battle_background': 0,
        'make_room': true,
        'own_heroes': <dynamic>[
          <String, dynamic>{'hero': 'Raven', 'x': 3, 'y': 3},
        ],
        if (secondOf == null) ...<String, dynamic>{
          'must_survive': <dynamic>['Raven'],
          'army': <dynamic>[],
        },
        'initial_enemies': <dynamic>[],
        'enemy_targets': <dynamic>[],
        'events': <dynamic>[],
        'victory': <dynamic>[
          <String, dynamic>{
            'if': <String, dynamic>{'type': 'enemies_gone'},
          },
        ],
        'defeat': <dynamic>[],
      });
    }, name: 'Add mission');
    selectLevel(level);
  }

  /// Something of the campaign has this name.
  bool isNamed(String name) => doc.entries.any((e) => e.key != 'translations' && mentions(e.value, name));

  /// Removes a mission with its second maps.
  void removeMission(int level) {
    edit(() {
      (doc['missions'] as List).removeWhere((m) => m['level'] == level || m['second_map_of'] == level);
    }, name: 'Delete mission');
    final left = file.listed;
    selectLevel(left.isEmpty ? 1 : intOf(left.first['level']));
  }

  /// Moves a mission to another place of the order; the second maps stand behind all of them.
  void moveMission(int from, int to) {
    final order = file.listed;
    final moved = order.removeAt(from);
    order.insert(to.clamp(0, order.length), moved);
    edit(() {
      doc['missions'] = <dynamic>[...order, ...file.missions.where((m) => m.containsKey('second_map_of'))];
    }, name: 'Move mission');
  }

  // ------------------------------------------------------- leaders, texts

  /// A leader as the army page starts one.
  static Json newLeader() => {
        'name': 'Anführer', 'title': '', 'initials': 'AN', 'faction': 2, 'tactic': 2, 'le': 9, 'rank': 1, //
        'bb_or_ai': 0, 'mv': 0, 'ap': 14, 'vp': 11, 'bw': 6, 'a_plus': 2, 'v_plus': 1, 'mp': 0, 'max_mp': 0,
        'spell_mask_hex': '0x00000000', 'equip_slots': <dynamic>[0, 0, 0],
        'leader_move_type': 0, 'portrait_id': 101, 'portrait': 'unter', 'info_text': 0, 'death_text': 0, 'combat_archetype': 0,
        'squad': <String, dynamic>{'name': 'Räuber', 'ap': 12, 'vp': 8, 'bw': 6, 'move_type': 0},
        'rewards': <String, dynamic>{'unit_xp': 1, 'leader_xp': 5, 'unit_gold': 5, 'leader_gold': 50},
        'squad_count': 6,
      };

  /// Puts a copy of a record (of the campaign [from]) into an army slot; null empties it and takes him off the map.
  void setLeader(int slot, Json? record, {CampaignFile? from, Map<String, String> answers = const {}}) {
    edit(() {
      final army = armyMission!.putIfAbsent('army', () => <dynamic>[]) as List;
      while (army.length <= slot) {
        army.add(null);
      }
      army[slot] = record == null ? null : adopted(record, from ?? file, answers);
      if (record == null) {
        for (final m in partsOf(armyMission!)) {
          if (m['initial_enemies'] is List) (m['initial_enemies'] as List).removeWhere((e) => intOf(e['slot']) == slot);
        }
      }
      while (army.isNotEmpty && army.last == null) {
        army.removeLast();
      }
    }, rebuild: true, name: record == null ? 'Empty slot ${slot + 1}' : 'Add ${record['name']}');
  }

  /// Puts a copy of a record into the reserve, the armies that events bring into a slot; returns its key.
  String addReserve(Json record, {CampaignFile? from, Map<String, String> answers = const {}}) {
    final reserve = mapOf(armyMission!['reserve']);
    final key = free('army', (k) => reserve.containsKey(k) || mentions(partsOf(armyMission!), k));
    edit(() {
      (armyMission!.putIfAbsent('reserve', () => <String, dynamic>{}) as Json)[key] = adopted(record, from ?? file, answers);
    }, rebuild: true, name: 'Add ${record['name']}');
    return key;
  }

  /// Adds a text about a leader and returns its number. Only inside [edit].
  int addText(Json text) {
    final texts = doc.putIfAbsent('texts', () => <String, dynamic>{}) as Json;
    var id = kFirstOwnText;
    while (texts.containsKey('$id') || _hasText(doc, id)) {
      id++;
    }
    texts['$id'] = text;
    return id;
  }

  /// A leader inside [node] names this text.
  static bool _hasText(Object? node, int id) => switch (node) {
        final Json map => map['info_text'] == id || map['death_text'] == id || map.values.any((v) => _hasText(v, id)),
        final List<dynamic> list => list.any((v) => _hasText(v, id)),
        _ => false,
      };

  // ------------------------------------------------------------- dialogues

  Json newPage() => {'speaker': 'hero:Raven', 'name': whoName('hero:Raven'), 'text': ''};

  /// Adds an own dialogue, empty or a copy, and returns its key.
  String addDialogue({String? copyOf}) {
    final own = mapOf(doc['dialogues']);
    final key = free(copyOf == null ? 'dialogue' : 'own-$copyOf', (k) => own.containsKey(k) || mentions(doc['missions'], k));
    edit(() {
      (doc.putIfAbsent('dialogues', () => <String, dynamic>{}) as Json)[key] = <String, dynamic>{
        'pages': copyOf == null ? <dynamic>[newPage()] : dialoguePages(copyOf),
      };
    }, name: 'Add dialogue');
    return key;
  }

  /// Gives the campaign its own version of an original dialogue: everything that shows it shows this one.
  void ownDialogue(String key) => edit(() {
        (doc.putIfAbsent('dialogues', () => <String, dynamic>{}) as Json)[key] = <String, dynamic>{'pages': dialoguePages(key)};
      }, rebuild: true, name: 'Customise dialogue');

  /// The pages of a dialogue in the form of an own one.
  List<dynamic> dialoguePages(String key) {
    final own = mapOf(mapOf(doc['dialogues'])[key]);
    if (own.isNotEmpty) return deepCopy(own['pages']) as List;
    final de = originals.dialogue(key, english: false);
    final en = originals.dialogue(key, english: true);
    return <dynamic>[for (var i = 0; i < de.length; i++) _ownPage(de[i], en[i])];
  }

  /// The game shows the speaker's portrait; the names in the original pages are not those of its files.
  static Json _ownPage(Json de, Json en) {
    final (name, text) = _spoken('${de['text']}');
    final (nameEn, textEn) = _spoken('${en['text']}');
    final speaker = speakerOf(intOf(de['unit_id']));
    return {
      if (speaker.isNotEmpty) 'speaker': speaker,
      'name': name,
      if (nameEn != name) 'name_en': nameEn,
      'text': text,
      if (textEn != text) 'text_en': textEn,
    };
  }

  /// Name and words of (Name) "words".
  static (String, String) _spoken(String text) {
    final m = RegExp(r'^\(([^)]*)\)\s*"?([\s\S]*?)"?$').firstMatch(text);
    return m == null ? ('', text.replaceAll('"', '')) : (m[1]!, m[2]!);
  }

  /// "hero:KEY" or "slot:N" of a figure's number in the original dialogues, '' for others.
  static String speakerOf(int unitId) {
    final hero = kHeroFigures.indexOf(unitId);
    if (hero >= 0) return 'hero:${kHeroKeys[hero]}';
    return unitId >= 80 && unitId <= 150 && unitId % 10 == 0 ? 'slot:${(unitId - 80) ~/ 10}' : '';
  }

  // ---------------------------------------------------------- what is where

  /// Events are known by their keys on all maps of a mission.
  String freeEventId(Json mission) => free('event', (k) => mentions(partsOf(mission), k));

  String freeFloodId(Json mission) => free('flood', (k) => mapOf(mission['floods']).containsKey(k) || mentions(mission['events'], k));

  /// Gives an army of the reserve another key, in its place and where events name it; false if the key is taken.
  bool renameReserve(String from, String to) {
    final reserve = mapOf(armyMission!['reserve']);
    if (to == from) return true;
    if (to.isEmpty || reserve.containsKey(to)) return false;
    edit(() {
      armyMission!['reserve'] = <String, dynamic>{for (final e in reserve.entries) e.key == from ? to : e.key: e.value};
      for (final a in partsOf(armyMission!).expand(actionsOf)) {
        if (a['army'] == from) a['army'] = to;
      }
    }, merge: 'reserve name');
    return true;
  }

  /// A mission with its second maps.
  List<Json> partsOf(Json mission) {
    final main = intOf(mission['second_map_of'], intOf(mission['level']));
    return file.missions.where((m) => intOf(m['level']) == main || m['second_map_of'] == main).toList();
  }

  /// The actions of the events of a map.
  Iterable<Json> actionsOf(Json mission) sync* {
    for (final e in listOf(mission['events'])) {
      yield* listOf(e['do']).cast<Json>();
    }
  }

  /// Everybody gets a place in the missions [levels]: the game looks for one near the leader.
  void makeRoom(Set<int> levels) => edit(() {
        for (final m in file.missions.where((m) => levels.contains(intOf(m['level'])))) {
          m['make_room'] = true;
        }
      }, rebuild: true, name: 'Everybody gets a place');

  /// Heroes who take part in a mission from the start or by an event.
  Set<String> heroesOf(Json mission) => {
        for (final m in partsOf(mission)) ...[
          for (final h in listOf(m['own_heroes'])) '${h['hero']}',
          for (final a in actionsOf(m))
            if (a['type'] == 'appear' && a['hero'] != null) '${a['hero']}',
        ],
      };
}

/// Cells of the units around their leader (DogData.FORMATION_OFFSETS), and in the close formation
/// (DogArmies.COMPACT_OFFSETS).
const List<(int, int)> kFormation = [(-1, -1), (1, 1), (-1, 1), (1, -1), (0, -2), (0, 2), (-2, 0), (2, 0)];
const List<(int, int)> kCompact = [(-1, -1), (1, 1), (-1, 1), (1, -1), (0, -1), (0, 1), (-1, 0), (1, 0)];

/// The value of "from" of a chapter that can be read once the campaign has been won; otherwise it is the number of a mission.
const String kAfterVictory = 'end';

/// Cells of a leader and [count] units as a placement puts them on the map, the leader first. Of the cells it names for
/// the units it takes as many as it says, or all.
List<(int, int)> placementCells(Json spec, int count, {bool compact = false}) {
  final cells = cellsOf(spec['cells']);
  if (cells.isNotEmpty) return cells;
  final (x, y) = (intOf(spec['x']), intOf(spec['y']));
  final units = cellsOf(spec['units']);
  if (spec['units'] is List) return [(x, y), ...units.take(intOf(spec['squad_count'], units.length))];
  final offsets = compact || spec['compact'] == true ? kCompact : kFormation;
  return [(x, y), for (final (dx, dy) in offsets.take(count)) (x + dx, y + dy)];
}
