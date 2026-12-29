import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'contract.dart';
import 'originals.dart';
import 'record_values.dart';
import 'tile_grid.dart';

export 'contract.dart';
export 'originals.dart';
export 'record_values.dart';
export 'tile_grid.dart';

const String kFormat = 'morgan-campaign';
const String kOriginalId = 'original';

/// A copy of maps and lists; texts, however long, are shared.
dynamic deepCopy(Object? value) => switch (value) {
      final Map<dynamic, dynamic> map => <String, dynamic>{for (final e in map.entries) '${e.key}': deepCopy(e.value)},
      final List<dynamic> list => <dynamic>[for (final v in list) deepCopy(v)],
      _ => value,
    };

/// The same content; the order of the fields does not count.
bool sameJson(Object? a, Object? b) {
  if (identical(a, b)) return true;
  if (a is Map && b is Map) return a.length == b.length && a.entries.every((e) => b.containsKey(e.key) && sameJson(e.value, b[e.key]));
  if (a is List && b is List) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!sameJson(a[i], b[i])) return false;
    }
    return true;
  }
  return a == b;
}

/// A step that can be undone: what it was called and the campaign before it.
typedef Step = ({String name, Json doc, int state});

/// A campaign file as it is written: one line per value of the campaign and per mission.
String encodeCampaign(Json doc) {
  String entry(String key, Object? value) {
    if (key == 'missions' && value is List) {
      return '"missions": [\n${value.map((m) => '  ${jsonEncode(m)}').join(',\n')}\n ]';
    }
    return '${jsonEncode(key)}: ${jsonEncode(value)}';
  }

  return '{\n${doc.entries.map((e) => ' ${entry(e.key, e.value)}').join(',\n')}\n}\n';
}

/// A campaign open in the editor.
class CampaignFile {
  Json doc;

  /// Its file in the folder of the campaigns, '' before the first save, and what the editor last read or wrote there.
  String savedAs;
  String savedText;

  /// Browser: what the browser gave to write to that file again.
  Object? get handle => _handle;
  set handle(Object? to) {
    _handle = to;
    link++;
  }

  Object? _handle;

  /// Differs once the campaign belongs to another file than before.
  int link = 0;
  final List<Step> _undo = [];
  final List<Step> _redo = [];

  /// The number of the state the campaign is in: an undo goes back to that of the earlier state. [_saved] is the one
  /// that is on disk.
  int changes = 0;
  int _newest = 0;
  int _saved;

  /// Differs after every change, undo and redo included, from what it was before; also between two campaigns that
  /// had the same key one after the other.
  int stamp = ++_stamps;
  static int _stamps = 0;

  CampaignFile(this.doc, {this.savedAs = '', this.savedText = '', bool dirty = false}) : _saved = dirty ? -1 : 0;

  void _changed([int? state]) {
    changes = state ?? ++_newest;
    stamp = ++_stamps;
  }

  bool get dirty => changes != _saved;

  /// The state before the last step, null before the first change.
  Json? get before => _undo.lastOrNull?.doc;
  String get id => '${doc['id']}';

  /// The original one stays as it is: its first change makes an own version of it ([StudioProject.edit]).
  bool get locked => id == kOriginalId;

  /// Its name, or its key while it has none.
  String get name => '${doc['name'] ?? ''}'.isEmpty ? id : '${doc['name']}';
  List<Json> get missions => listOf(doc['missions']).cast<Json>();

  /// The missions the player goes through; second maps belong to one of them.
  List<Json> get listed => missions.where((m) => !m.containsKey('second_map_of')).toList();
}

/// Everything the editor has open: the original data, the campaigns, what is selected, undo and redo.
class StudioProject extends ChangeNotifier {
  static const int maxUndo = 100;

  Originals originals = Originals({}, {'id': kOriginalId, 'name': 'Das Erbe von Morgan', 'missions': []});
  List<CampaignFile> files = [];
  String dataRoot = '';
  int _file = 0;
  int _level = 1;

  /// Counts changes that replace what the forms show (other selection, undo); forms start anew with it.
  int revision = 0;
  String? _merge;
  bool _editing = false;
  bool _rebuild = false;
  final Map<int, TileGrid> _grids = {};

  void open(Originals data, List<CampaignFile> campaigns, {String root = ''}) {
    originals = data;
    dataRoot = root;
    files = [
      CampaignFile(data.campaign..['id'] = kOriginalId),
      ...campaigns,
    ];
    select(files.length > 1 ? 1 : 0);
  }

  // ------------------------------------------------------------- selection

  CampaignFile get file => files[_file];
  Json get doc => file.doc;
  bool get locked => file.locked;
  bool get dirty => files.any((f) => f.dirty);
  int get level => _level;

  Json? missionOf(int level) {
    for (final m in file.missions) {
      if (intOf(m['level']) == level) return m;
    }
    return null;
  }

  Json? get mission => missionOf(_level);

  /// The mission whose army fights here: for a second map the one it belongs to.
  Json? get armyMission {
    final m = mission;
    return m == null ? null : missionOf(intOf(m['second_map_of'], _level));
  }

  /// "3 Title" as the player sees it; a second map has the number of its mission.
  String missionLabel(Json m) {
    final parent = m['second_map_of'];
    return '${numberOf(m)}${parent == null ? '' : 'b'}  ${m['title'] ?? ''}';
  }

  void select(int index) {
    _file = index.clamp(0, files.length - 1);
    final missions = file.listed;
    _level = missions.isEmpty ? 1 : intOf(missions.first['level']);
    _reset();
  }

  void selectId(String id) {
    final i = files.indexWhere((f) => f.id == id);
    if (i >= 0) select(i);
  }

  /// Closes the open campaign.
  void closeFile() {
    if (locked) return;
    files.removeAt(_file);
    select(_file < files.length ? _file : files.length - 1);
  }

  /// Closes a campaign, whether it is the open one or not.
  void closeId(String id) {
    final now = file;
    final i = files.indexWhere((f) => f.id == id && !f.locked);
    if (i < 0) return;
    files.removeAt(i);
    final at = files.indexOf(now);
    select(at >= 0 ? at : i.clamp(0, files.length - 1));
  }

  void selectLevel(int level) {
    _level = level;
    _reset();
  }

  void _reset() {
    _merge = null;
    _grids.clear();
    revision++;
    notifyListeners();
  }

  // ------------------------------------------------------------ editing

  /// One step of editing, called [name] in the history. Steps with the same [merge] name in a row are undone together
  /// (typing, a stroke); an edit inside another one belongs to that one. In the original it makes an own version first.
  void edit(VoidCallback change, {String? merge, bool rebuild = false, String name = 'Change'}) {
    if (locked) _ownVersion();
    if (_editing) {
      _rebuild |= rebuild;
      return change();
    }
    if (merge == null || merge != _merge) {
      file._undo.add((name: name, doc: deepCopy(doc) as Json, state: file.changes));
      if (file._undo.length > maxUndo) file._undo.removeAt(0);
      file._redo.clear();
    }
    _merge = merge;
    _editing = true;
    _rebuild = rebuild;
    try {
      change();
    } finally {
      _editing = false;
    }
    file._changed();
    if (mission == null && file.listed.isNotEmpty) _level = intOf(file.listed.first['level']);
    if (_rebuild) {
      _reset();
    } else {
      notifyListeners();
    }
  }

  /// Hears of the own version the first change to the original made.
  void Function(CampaignFile made) onOwnVersion = (_) {};

  /// What the window shows of the original becomes an own campaign, and a copy takes the place of the original: the
  /// forms and documents that are open belong to the own version from now on.
  void _ownVersion() {
    final made = file;
    final original = deepCopy(made.doc) as Json;
    originals.campaign = original;
    files[_file] = CampaignFile(original);
    files.add(made);
    _file = files.length - 1;
    var n = 2;
    while (files.any((f) => f.name == '${original['name']} $n' || f.id == 'das-erbe-$n')) {
      n++;
    }
    made.doc = {
      ...made.doc,
      'id': 'das-erbe-$n',
      'name': '${original['name']} $n',
    }..remove('name_en');
    made._saved = -1;
    onOwnVersion(made);
  }

  /// Another state of [f], as a step that can be undone.
  void replace(CampaignFile f, Json doc, String name) {
    f._undo.add((name: name, doc: f.doc, state: f.changes));
    f._redo.clear();
    f.doc = doc;
    f._changed();
    if (identical(f, file) && mission == null && f.listed.isNotEmpty) _level = intOf(f.listed.first['level']);
    _reset();
  }

  /// The next step is undone alone, also with the same name.
  void endMerge() => _merge = null;

  bool get canUndo => file._undo.isNotEmpty;
  bool get canRedo => file._redo.isNotEmpty;

  /// The steps that can be undone, the last one first, and those that can be done again, the next one first.
  Iterable<String> get undoSteps => file._undo.reversed.map((s) => s.name);
  Iterable<String> get redoSteps => file._redo.reversed.map((s) => s.name);

  /// The state of the open campaign [steps] steps ago; the oldest one that is known with -1.
  Json earlier(int steps) => steps < 0 ? file._undo.first.doc : file._undo[file._undo.length - steps].doc;

  void undo() => _travel(file._undo, file._redo);
  void redo() => _travel(file._redo, file._undo);

  void _travel(List<Step> from, List<Step> to) {
    if (from.isEmpty) return;
    final step = from.removeLast();
    to.add((name: step.name, doc: doc, state: file.changes));
    file.doc = step.doc;
    file._changed(step.state);
    if (mission == null && file.listed.isNotEmpty) _level = intOf(file.listed.first['level']);
    _reset();
  }

  /// The state after [changes] changes is in the file [name].
  void markSaved(CampaignFile f, String name, String text, int changes) {
    f
      ..savedAs = name
      ..savedText = text
      .._saved = changes;
    notifyListeners();
  }

  /// The state after [changes] changes has been written to the file [name] of the browser, begun when [CampaignFile.link]
  /// was [link]. A campaign that has come from another file since is not tied to this one.
  void written(CampaignFile f, String name, Object? handle, {required int changes, required int link}) {
    if (f.link != link) return;
    if (handle != null) f.handle = handle;
    markSaved(f, name, '', changes);
  }

  // ---------------------------------------------------------------- maps

  TileGrid grid(int level) => _grids.putIfAbsent(level, () => TileGrid.ofMission(missionOf(level)!));

  void editGrid(int level, void Function(TileGrid grid) change, {String? merge, String name = 'Paint tiles'}) {
    edit(() {
      final g = grid(level);
      change(g);
      missionOf(level)!['map'] = g.encode();
    }, merge: merge, name: name);
  }

  void resize(int level, int width, int height) {
    edit(() {
      final (w, h) = (width.clamp(kMinSize, kMaxWidth), height.clamp(kMinSize, kMaxHeight));
      missionOf(level)!
        ..['map'] = grid(level).resized(w, h).encode()
        ..['width'] = w
        ..['height'] = h;
    }, rebuild: true, name: 'Resize map');
  }

  /// A campaign as it is written: with only those records of the tables that differ from the original ones.
  Json slim(Json doc) {
    final tables = <String, dynamic>{};
    final values = <String, dynamic>{};
    for (final MapEntry(key: name, value: table) in mapOf(doc['tables']).entries) {
      if (sameJson(table, originals.tables[name])) continue;
      final changes = RecordValues.difference(name, table, originals.tables[name]);
      changes == null ? tables[name] = table : values[name] = changes;
    }
    return {
      for (final e in doc.entries)
        if (e.key != 'tables') e.key: e.value,
      if (tables.isNotEmpty) 'tables': tables,
      if (values.isNotEmpty) 'values': values,
    };
  }

  // -------------------------------------------------------------- tables

  /// A table as the campaign has it: its own, or the original one.
  dynamic table(String name) => mapOf(doc['tables'])[name] ?? originals.tables[name];

  bool hasOwnTable(String name) => mapOf(doc['tables']).containsKey(name);

  /// The campaign's own table, copied from the original one at the first change. Only inside [edit].
  dynamic ownTable(String name) {
    final tables = doc.putIfAbsent('tables', () => <String, dynamic>{}) as Json;
    return tables.putIfAbsent(name, () => deepCopy(originals.tables[name]));
  }

  /// Gives a table back to the original: what the campaign has added to it goes, see [TableRecords.usedAdded].
  void dropTable(String name) {
    edit(() => _drop(name), rebuild: true, name: 'Reset table');
  }

  /// Gives the changed records of a table their original values back; those the campaign has added stay.
  void resetRecords(String table) {
    edit(() {
      final own = recordsOf(table, ownTable(table));
      for (final (i, original) in recordsOf(table, originals.tables[table]).indexed) {
        // An empty place of a hero in the original can have one of the campaign.
        if (table == 'start_armies' && i >= kOriginalHeroes) continue;
        own[i] = deepCopy(original);
      }
      if (sameJson(this.table(table), originals.tables[table])) _drop(table);
    }, rebuild: true, name: 'Reset changed records');
  }

  void _drop(String table) {
    mapOf(doc['tables']).remove(table);
    if (mapOf(doc['tables']).isEmpty) doc.remove('tables');
  }

  /// A record of a table as the original has it, null for a new one.
  Object? originalRecord(String table, int index) => recordsOf(table, originals.tables[table]).elementAtOrNull(index);

  /// The campaign has changed this record, or added it.
  bool isOwnRecord(String table, int index) =>
      hasOwnTable(table) && !sameJson(recordsOf(table, this.table(table)).elementAtOrNull(index), originalRecord(table, index));

  /// Gives a record its original values back.
  void resetRecord(String table, int index) {
    edit(() {
      recordsOf(table, ownTable(table))[index] = deepCopy(originalRecord(table, index));
      if (sameJson(this.table(table), originals.tables[table])) _drop(table);
    }, rebuild: true, name: 'Reset record');
  }

  List<Json> get items => listOf(table('items')).cast<Json>();
  List<Json> get classes => listOf(table('classes')).cast<Json>();
  List<Json> get units => listOf(table('recruit_units')).cast<Json>();
  List<Json> get spells => listOf(mapOf(table('spells'))['spells']).cast<Json>();
  List<Json> get terrain => listOf(table('tile_table')).cast<Json>();
  List<Json> get equipment => listOf(table('enemy_equipment_names')).cast<Json>();

  /// What the pieces in the hands of an enemy leader add to his AP and VP together (DogData.equipment_bonus).
  (int, int) equipmentBonus(Object? slots) {
    final worn = [for (final n in listOf(slots).take(2)) mapOf(equipment.elementAtOrNull(intOf(n)))];
    return (worn.fold(0, (sum, e) => sum + intOf(e['ap'])), worn.fold(0, (sum, e) => sum + intOf(e['vp'])));
  }

  /// The heroes of this campaign: the original's, and those it has added.
  List<String> get heroKeys => [
        for (final (i, key) in kHeroKeys.indexed)
          if (i < kOriginalHeroes || '${hero(key)['name'] ?? ''}'.isNotEmpty) key,
      ];

  /// Record of a hero in START.DAT.
  Json hero(String key) {
    final leaders = listOf(mapOf(table('start_armies'))['leaders']);
    final i = kHeroKeys.indexOf(key);
    return i >= 0 && i < leaders.length ? leaders[i] as Json : <String, dynamic>{};
  }

  /// Number of the terrain of a tile: the mission's own choice, that of the campaign's picture, or that of its set.
  int terrainIndex(Json mission, int tile) {
    final set = intOf(mission['tile_set'], 1);
    final own = mapOf(mission['terrain'])['$tile'] ?? mapOf(mapOf(doc['pictures'])['tile/$set/$tile'])['terrain'];
    if (own != null) return intOf(own);
    final numbers = listOf(mapOf(originals.tables['lfc_tables'])['$set']);
    return tile < numbers.length ? intOf(numbers[tile]) : tile;
  }

  Json terrainOf(Json mission, int tile) {
    final i = terrainIndex(mission, tile);
    return i < terrain.length ? terrain[i] : <String, dynamic>{};
  }

  /// Cost of a tile for a movement type; from kImpassable on nobody can enter it.
  int moveCost(Json mission, int tile, int moveType) =>
      intOf(mapOf(terrainOf(mission, tile)[moveClassOf(moveType)])['cost'], kImpassable);

  // ------------------------------------------------------------- leaders

  /// Record of an army slot of the mission, null when it is empty.
  Json? leader(int slot) {
    final army = listOf(armyMission?['army']);
    return slot >= 0 && slot < army.length ? army[slot] as Json? : null;
  }

  String slotName(int slot) {
    final l = leader(slot);
    return l == null ? 'Slot ${slot + 1} (empty)' : 'Slot ${slot + 1} ${l['name']}';
  }

  /// Name of "hero:KEY", "slot:N", "squad:N" or a group of figures.
  String whoName(String who) {
    final slot = int.tryParse(who.split(':').last) ?? 0;
    // In a sentence the name comes first; several leaders can have the same.
    final name = leader(slot)?['name'];
    final placed = name == null ? slotName(slot) : '$name (slot ${slot + 1})';
    if (who.startsWith('slot:')) return placed;
    if (who.startsWith('squad:')) return '$placed and his units';
    if (who.startsWith('hero:')) {
      final own = '${hero(who.substring(5))['name'] ?? ''}';
      return own.isEmpty ? who.substring(5) : own;
    }
    return switch (who) {
      'own' => 'Any figure of the player',
      'ally' => 'Any ally',
      'enemy' => 'Any enemy',
      'hero' => 'Any hero',
      _ => who,
    };
  }

  // ---------------------------------------------------------- names, texts

  String english(String german) {
    final own = mapOf(doc['translations'])[german];
    return own != null ? '$own' : originals.english(german);
  }

  /// Number a mission has for the player; a second map has that of its mission.
  int numberOf(Json m) => file.listed.indexWhere((x) => intOf(x['level']) == intOf(m['second_map_of'] ?? m['level'])) + 1;

  /// The strengths a spell exists at.
  List<int> strengthsOf(int spell) => [
        if (spell >= 0 && spell < spells.length)
          for (final (i, level) in listOf(spells[spell]['levels']).indexed)
            if (level != null) i + 1,
      ];

  /// Keys of all dialogues: the campaign's own, then the original ones.
  List<String> get dialogueKeys => [...mapOf(doc['dialogues']).keys, ...originals.dialogueKeys];

  String dialogueLabel(String key) {
    final own = mapOf(mapOf(doc['dialogues'])[key]);
    if (own.isEmpty) {
      final pages = originals.dialogue(key, english: false);
      final first = pages.isEmpty ? '' : '${pages.first['text']}'.replaceAll('\n', ' ');
      return '$key${Originals.isUnused(key) ? ' (unused)' : ''}  $first';
    }
    final pages = listOf(own['pages']);
    return '$key  ${pages.isEmpty ? '' : pages.first['text'] ?? ''}'.replaceAll('\n', ' ');
  }
}
