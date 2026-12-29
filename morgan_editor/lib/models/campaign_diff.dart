import 'dart:convert';
import 'dart:math' as math;
import 'audio.dart';
import 'event_words.dart';
import 'picture_id.dart';
import 'spot.dart';
import 'studio_project.dart';
import 'table_records.dart';

enum DiffKind { added, removed, changed, moved }

/// One thing that is not as it was in an earlier version of a campaign, and where it stands now.
class Difference {
  /// The document it belongs to, and the place and field in it: "Ghorl", "ap".
  final String group;
  final String label;
  final DiffKind kind;
  final String before;
  final String now;
  final Spot spot;

  /// Makes this one thing as it was, inside [StudioProject.edit]; null where other things may already count on the change.
  final void Function()? restore;

  /// The cells of a map with another tile, and the map as it was.
  final List<(int, int)> cells;
  final TileGrid? map;

  /// Its place in the campaign, a step in every line: records with a key of their own by it, others that have come or gone
  /// by what is in them; [at] is the place of these in their list.
  final String id;
  final int? at;
  const Difference(this.group, this.label, this.kind, this.spot, {required this.id, this.at, this.before = '', this.now = '', this.restore, this.cells = const [], this.map});

  /// The same one in another comparison.
  bool isSame(Difference other) => id == other.id && kind == other.kind;

  /// The document it belongs to, whatever that is called now.
  String get document {
    if (group == 'Campaign') return '';
    final steps = id.split('\n');
    return const {'missions', 'dialogues', 'books', 'tables'}.contains(steps.first) ? steps.take(2).join('\n') : steps.first;
  }
}

/// Compares the open campaign with an earlier version of it.
class CampaignDiff {
  final StudioProject p;
  final Json old;
  final List<Difference> found = [];

  CampaignDiff._(this.p, this.old);

  static List<Difference> of(StudioProject p, Json old) => (CampaignDiff._(p, old).._campaign()).found;

  /// Fields that are compared as a whole elsewhere.
  static const Set<String> _apart = {'missions', 'dialogues', 'texts', 'books', 'pictures', 'audio', 'tables', 'values', 'id', 'format', 'version', 'opening', 'translations'};

  /// A value that is another one; a missing one is what the game takes for it.
  void _add(String group, String label, Object? before, Object? now, Spot spot, List<Object> path, {String Function(Object? v)? words}) {
    String say(Object? v, Object? other) => v != null ? (words ?? _words)(v) : (other is bool ? 'off' : 'not set');
    found.add(Difference(group, label, DiffKind.changed, spot, id: _id(path), before: say(before, now), now: say(now, before), restore: _set(path, before)));
  }

  static String _words(Object? v) => switch (v) {
        true => 'on',
        false => 'off',
        final num n => '$n',
        final String s => s.trim(),
        final List<dynamic> l when l.isEmpty => 'none',
        final List<dynamic> l when l.every((x) => x is num || x is String) => l.join(', '),
        final List<dynamic> l => '${l.length} ${l.length == 1 ? 'entry' : 'entries'}',
        final Map<dynamic, dynamic> m when m['x'] is num && m['y'] is num => '${m['x']}, ${m['y']}',
        _ => '',
      };

  /// The lists of records that have a key of their own.
  static const Map<String, String> _keys = {'missions': 'level', 'events': 'id', 'own_heroes': 'hero', 'initial_enemies': 'slot'};

  static String? _keyOf(Object? list, Object? record) => record is Json && _keys.containsKey(list) ? '${_keys[list]} ${record[_keys[list]] ?? 0}' : null;

  String _id(List<Object> path) {
    final steps = <String>[];
    Object? at = p.doc;
    for (final (n, step) in path.indexed) {
      at = at is List && step is int ? at.elementAtOrNull(step) : (at is Json ? at[step] : null);
      steps.add((step is int && n > 0 ? _keyOf(path[n - 1], at) : null) ?? '$step');
    }
    return steps.join('\n');
  }

  /// A record that has come into a list at the place [i], or was there and is gone.
  void _entry(String group, String label, DiffKind kind, List<Object> list, int i, Json record, Spot spot) => found.add(Difference(group, label, kind, spot,
      id: '${_id(list)}\n${_keyOf(list.last, record) ?? jsonEncode(record)}', at: i, restore: kind == DiffKind.added ? _remove(list, i) : _insert(list, i, record)));

  // ------------------------------------------------------- the way back

  /// What stands at [path] in the open campaign; records on the way are made where there are none, and a table of the
  /// original becomes one of the campaign.
  Object? _at(List<Object> path) {
    if (path.length > 1 && path.first == 'tables') p.ownTable('${path[1]}');
    Object? at = p.doc;
    for (final step in path) {
      at = step is int ? (at as List)[step] : (at as Json).putIfAbsent('$step', () => <String, dynamic>{});
    }
    return at;
  }

  List<dynamic> _listAt(List<Object> path) {
    final record = _at(path.sublist(0, path.length - 1));
    return record is List ? record[path.last as int] as List : (record as Json).putIfAbsent('${path.last}', () => <dynamic>[]) as List;
  }

  void Function() _set(List<Object> path, Object? value) => () {
        final record = _at(path.sublist(0, path.length - 1));
        switch (path.last) {
          case final int i:
            final list = record as List;
            while (list.length <= i) {
              list.add(null);
            }
            list[i] = deepCopy(value);
          case final key:
            value == null ? (record as Json).remove(key) : (record as Json)['$key'] = deepCopy(value);
        }
        _tidy(path);
      };

  /// Records and lists on the way to [path] that are empty now and were not there before go.
  void _tidy(List<Object> path) {
    for (var n = path.length - 1; n > 0; n--) {
      final parent = _at(path.sublist(0, n - 1));
      final at = parent is Json ? parent[path[n - 1]] : null;
      if ((at is Json && at.isEmpty || at is List && at.isEmpty) && _was(path.sublist(0, n)) == null) (parent as Json).remove(path[n - 1]);
    }
  }

  Object? _was(List<Object> path) {
    Object? at = old;
    for (final step in path) {
      at = at is List && step is int ? at.elementAtOrNull(step) : (at is Json ? at[step] : null);
    }
    return at;
  }

  void Function() _insert(List<Object> list, int i, Object? value) => () {
        final all = _listAt(list);
        all.insert(math.min(i, all.length), deepCopy(value));
      };

  void Function() _remove(List<Object> list, int i) => () {
        _listAt(list).removeAt(i);
        _tidy([...list, i]);
      };

  /// Of what is in both lists, the entries that have another place among the others: as few as explain the new order.
  static (List<String>, Set<String>) _moved(Iterable<String> before, Iterable<String> now) {
    final place = {for (final (i, key) in before.indexed) key: i};
    final kept = [for (final key in now) if (place.containsKey(key)) key];
    // The longest row of entries that still follow each other as before stays; the others were moved.
    final length = List.filled(kept.length, 1);
    final last = List.filled(kept.length, -1);
    var best = -1;
    for (var i = 0; i < kept.length; i++) {
      for (var k = 0; k < i; k++) {
        if (place[kept[k]]! < place[kept[i]]! && length[k] + 1 > length[i]) {
          length[i] = length[k] + 1;
          last[i] = k;
        }
      }
      if (best < 0 || length[i] > length[best]) best = i;
    }
    final stay = <String>{};
    for (var i = best; i >= 0; i = last[i]) {
      stay.add(kept[i]);
    }
    return ([for (final key in kept) if (!stay.contains(key)) key], stay);
  }

  /// The order of a list of records that the game goes through one after the other.
  void _order(String group, List<Object> path, List<Json> before, List<Json> now, String Function(Json r) keyOf, String Function(Json r) nameOf, String kind, Spot Function(int i) spot) {
    final (was, are) = ([for (final r in before) keyOf(r)], [for (final r in now) keyOf(r)]);
    final (moved, stay) = _moved(was, are);
    for (final key in moved) {
      final (from, to) = (was.indexOf(key), are.indexOf(key));
      String place(List<Json> all, int i) => from != to ? '$kind ${i + 1}' : (i == 0 ? 'first' : 'after ${nameOf(all[i - 1])}');
      found.add(Difference(group, nameOf(now[to]), DiffKind.moved, spot(to), id: '${_id(path)}\norder\n$key', before: place(before, from), now: place(now, to), restore: () {
        final all = _listAt(path);
        int at(String key) => all.indexWhere((r) => keyOf(r as Json) == key);
        final record = all.removeAt(at(key));
        // Behind the last one that stood before it and has not been moved, else before the first one behind it.
        final before = was.take(from).where(stay.contains).lastOrNull;
        final behind = was.skip(from + 1).where(stay.contains).firstOrNull;
        all.insert(before != null ? at(before) + 1 : (behind != null ? at(behind) : all.length), record);
      }));
    }
  }

  /// A field as the forms call it, "goal_en" as "Goal (English)".
  static String nameOfField(String field) {
    if (field.endsWith('_en')) return '${nameOfField(field.substring(0, field.length - 3))} (English)';
    return _names[field] ?? '${field[0].toUpperCase()}${field.substring(1).replaceAll('_', ' ')}';
  }

  static const Map<String, String> _names = {
    'a_plus': 'A+', 'active': 'Moves from the start', 'ai_mode': 'Behaviour', 'ai_order': 'Order of the computer', 'ap': 'AP', 'ap_bonus': 'AP', 'at': 'Trigger timing', //
    'bb': 'Command', 'bb_or_ai': 'Command', 'bw': 'BW', 'closed_cells_stop': 'Computer leaders stop at closed cells', 'compact_heroes': 'Squads start close around their heroes', 'make_room': 'Everybody gets a place',
    'drop_item': 'Drops item', 'enemy_targets': 'Targets of the enemies', 'equip_ap_bonus': 'Equipment AP', 'equip_slots': 'Equipment', 'equip_vp_bonus': 'Equipment VP', 'faction': 'Side',
    'gold_cost': 'Price', 'info_text': 'Information', 'item_id': 'Item', 'le': 'LE', 'leader_gold': 'Gold, leader', 'leader_xp': 'Points, leader', 'max_mp': 'Max. MP',
    'move_combat_type': 'Moves', 'mp_cost': 'MP cost', 'move_type': 'Moves', 'mp': 'MP', 'mv': 'MV', 'next_classes': 'Next classes', 'pages': 'Page', 'recruit_types': 'Units to buy', 'reward_item': 'Reward',
    'speaker': 'Speaker', 'spell_mask': 'Spells', 'spell_st': 'Strength of the spells', 'squad': 'Unit', 'squad_count': 'Units', 'st': 'ST', 'tactic': 'Squad', 'times': 'Max. runs',
    'unit_gold': 'Gold per unit', 'unit_type': 'Kind of unit', 'unit_xp': 'Points per unit', 'v_plus': 'V+', 'vp': 'VP', 'vp_bonus': 'VP', 'x': 'Column', 'xp': 'Points', 'xp_threshold': 'Promotion', 'y': 'Row',
  };

  /// Compares two records field by field. [spot] leads to one of them.
  void _record(String group, String label, List<Object> path, Json before, Json now, Spot Function(String field) spot, {Set<String> skip = const {}, String under = ''}) {
    for (final key in {...now.keys, ...before.keys}) {
      if (skip.contains(key)) continue;
      final (a, b) = (before[key], now[key]);
      if (sameJson(a, b)) continue;
      final name = label.isEmpty ? nameOfField(key) : '$label, ${nameOfField(key)}';
      if ((a is Json || b is Json) && (a ?? <String, dynamic>{}) is Json && (b ?? <String, dynamic>{}) is Json && !_isWhole(a) && !_isWhole(b)) {
        _record(group, name, [...path, key], mapOf(a), mapOf(b), spot, under: '$under$key/');
      } else if (_isRecords(a) || _isRecords(b)) {
        _list(group, [...path, key], listOf(a), listOf(b), (x, i) => '$name ${i + 1}', (i, field) => spot('$under$key/$i${field.isEmpty ? '' : '/$field'}'));
      } else {
        _add(group, name, a, b, spot('$under$key'), [...path, key], words: _wordsFor(key));
      }
    }
  }

  static bool _isWhole(Object? v) => v is Json && v['x'] is num && v.length == 2;
  static bool _isRecords(Object? v) => v is List && v.isNotEmpty && v.every((x) => x is Json);

  String Function(Object? v)? _wordsFor(String field) => switch (field) {
        'item_id' || 'drop_item' || 'reward_item' => (v) => '${p.items.elementAtOrNull(intOf(v))?['name'] ?? v}',
        _ => null,
      };

  /// Compares two lists of records. What stands before and behind the change is the same; in between, records of the
  /// same kind are compared with each other.
  void _list(String group, List<Object> path, List<dynamic> before, List<dynamic> now, String Function(Json record, int i) nameOf, Spot Function(int i, String field) spot) {
    var start = 0;
    while (start < before.length && start < now.length && sameJson(before[start], now[start])) {
      start++;
    }
    var end = 0;
    while (end < before.length - start && end < now.length - start && sameJson(before[before.length - 1 - end], now[now.length - 1 - end])) {
      end++;
    }
    final (was, are) = (before.length - end, now.length - end);
    for (var i = start; i < was || i < are; i++) {
      final a = i < was ? mapOf(before[i]) : null;
      final b = i < are ? mapOf(now[i]) : null;
      final at = i < now.length ? i : (now.isEmpty ? 0 : now.length - 1);
      if (a != null && b != null && a['type'] == b['type']) {
        _record(group, nameOf(b, i), [...path, i], a, b, (field) => spot(i, field));
        continue;
      }
      if (a != null) _entry(group, nameOf(a, i), DiffKind.removed, path, i, a, spot(at, ''));
      if (b != null) _entry(group, nameOf(b, i), DiffKind.added, path, i, b, spot(i, ''));
    }
  }

  /// Compares records by their key; they are at [path] of the campaign.
  void _keyed(List<Object> path, Map<String, dynamic> before, Map<String, dynamic> now, String Function(String key, Json record) groupOf, String Function(String key, Json record) nameOf,
      Spot Function(String key, String field) spot,
      {void Function(String key, Json a, Json b)? compare}) {
    for (final key in {...now.keys, ...before.keys}) {
      final (a, b) = (before[key], now[key]);
      if (sameJson(a, b)) continue;
      if (a is Json && b is Json) {
        compare == null ? _record(groupOf(key, b), nameOf(key, b), [...path, key], a, b, (field) => spot(key, field)) : compare(key, a, b);
      } else {
        final r = mapOf(b ?? a);
        found.add(Difference(groupOf(key, r), nameOf(key, r), b == null ? DiffKind.removed : DiffKind.added, spot(key, ''), id: _id([...path, key]), restore: _set([...path, key], a)));
      }
    }
  }

  void _campaign() {
    final doc = p.doc;
    _record('Campaign', '', const [], old, doc, (field) {
      final part = field.split('/').first;
      return Spot(Area.campaign, list: const {'intro', 'ending', 'music', 'sounds'}.contains(part) ? part : 'name', field: field.contains('/') ? field : 'campaign/$field');
    }, skip: _apart);
    _list('Opening', const ['opening'], listOf(old['opening']), listOf(doc['opening']), (r, i) => 'Page ${i + 1}', (i, field) => Spot(Area.campaign, list: 'opening', index: i, field: 'opening/$i/$field'));
    _missions();
    _keyed(const ['dialogues'], mapOf(old['dialogues']), mapOf(doc['dialogues']), (key, _) => 'Dialogue $key', (_, _) => 'The dialogue', (key, field) => Spot(Area.dialogues, list: 'dialogues', key: key, field: field),
        compare: (key, a, b) => _list('Dialogue $key', ['dialogues', key, 'pages'], listOf(a['pages']), listOf(b['pages']), (r, i) => 'Page ${i + 1}',
            (i, field) => Spot(Area.dialogues, list: 'dialogues', key: key, index: i, field: 'pages/$i/$field')));
    _keyed(const ['texts'], mapOf(old['texts']), mapOf(doc['texts']), (_, _) => 'Texts about leaders', (key, _) => 'Text $key', (key, field) => Spot(Area.dialogues, list: 'texts', key: key, field: field));
    _record('English names', '', const ['translations'], mapOf(old['translations']), mapOf(doc['translations']), (field) => const Spot(Area.dialogues, list: 'translations'));
    _books();
    _tables();
    for (final (field, group, area) in const [('pictures', 'Pictures', Area.pictures), ('audio', 'Sounds & music', Area.audio)]) {
      final (before, now) = (mapOf(old[field]), mapOf(doc[field]));
      for (final key in {...now.keys, ...before.keys}) {
        if (sameJson(before[key], now[key])) continue;
        final name = area == Area.audio ? p.audioName(key) : (PictureId.parse(key)?.label ?? key);
        found.add(Difference(group, name, before[key] == null ? DiffKind.added : (now[key] == null ? DiffKind.removed : DiffKind.changed), Spot(area, key: key), id: _id([field, key]), restore: _set([field, key], before[key])));
      }
    }
    Json rest(Json doc) => {...p.slim(doc)}..removeWhere((key, _) => const {'id', 'format', 'version'}.contains(key));
    if (found.isEmpty && !sameJson(rest(old), rest(doc))) found.add(const Difference('Campaign', 'Something without a name in this comparison', DiffKind.changed, Spot(Area.campaign), id: ''));
  }

  void _missions() {
    Map<int, Json> byLevel(Object? list) => {for (final m in listOf(list).cast<Json>()) intOf(m['level']): m};
    final (before, now) = (byLevel(old['missions']), byLevel(p.doc['missions']));
    final indexOf = {for (final (i, level) in now.keys.indexed) level: i};
    _order('Campaign', const ['missions'], [...before.values], [...now.values], (m) => '${m['level']}', (m) => 'Mission ${m['title'] ?? ''}', 'place', (_) => const Spot(Area.campaign));
    for (final (i, MapEntry(key: level, value: m)) in before.entries.indexed) {
      if (!now.containsKey(level)) {
        _entry('Campaign', 'Mission ${m['title'] ?? ''}', DiffKind.removed, const ['missions'], i, m, const Spot(Area.campaign));
      }
    }
    for (final MapEntry(key: level, value: m) in now.entries) {
      final was = before[level];
      if (was == null) {
        _entry('Campaign', 'Mission ${m['title'] ?? ''}', DiffKind.added, const ['missions'], indexOf[level]!, m, Spot(Area.map, level: level));
      } else if (!sameJson(was, m)) {
        _mission(was, m, level, ['missions', indexOf[level]!]);
      }
    }
  }

  void _mission(Json was, Json m, int level, List<Object> path) {
    final group = p.missionLabel(m);
    Spot at(Area area, {String list = '', int? index, int? action, String condition = '', String? key, (int, int)? cell, String field = ''}) =>
        Spot(area, level: level, list: list, index: index, action: action, condition: condition, key: key, cell: cell, field: field);

    _record(group, '', path, was, m, (field) {
      final part = field.split('/').first;
      final story = const {'title', 'title_en', 'briefing', 'story', 'start_dialogues'}.contains(part);
      return at(const {'closed_cells', 'waypoint', 'width', 'height', 'compact_heroes', 'make_room', 'closed_cells_stop'}.contains(part) ? Area.map : Area.mission,
          list: part == 'waypoint' ? part : (story ? (part == 'title_en' ? 'title' : part) : ''), field: field);
    }, skip: const {'map', 'army', 'reserve', 'own_heroes', 'initial_enemies', 'chests', 'events', 'victory', 'defeat', 'floods', 'speakers', 'card'});

    if (was['map'] != m['map']) {
      final (a, b) = (TileGrid.ofMission(was), TileGrid.ofMission(m));
      final cells = [
        for (var y = 0; y <= b.height; y++)
          for (var x = 0; x <= b.width; x++)
            if (b.isShown(x, y) && a.isShown(x, y) && a.tile(x, y) != b.tile(x, y)) (x, y),
      ];
      if (cells.isNotEmpty) {
        found.add(Difference(group, 'Map', DiffKind.changed, at(Area.map, cell: cells.first),
            id: _id([...path, 'map']), now: '${cells.length} ${cells.length == 1 ? 'cell' : 'cells'} with another tile', restore: _set([...path, 'map'], was['map']), cells: cells, map: a));
      }
    }
    final (armyWas, army) = (listOf(was['army']), listOf(m['army']));
    for (var i = 0; i < kEnemySlots; i++) {
      final (a, b) = (armyWas.elementAtOrNull(i), army.elementAtOrNull(i));
      if (sameJson(a, b)) continue;
      final name = 'Slot ${i + 1}, ${mapOf(b ?? a)['name'] ?? ''}';
      if (a is Json && b is Json) {
        _record(group, name, [...path, 'army', i], a, b, (field) => at(Area.army, list: 'army', index: i, field: field));
      } else {
        found.add(Difference(group, name, b == null ? DiffKind.removed : DiffKind.added, at(Area.army, list: 'army', index: i), id: _id([...path, 'army', i]), restore: _set([...path, 'army', i], a)));
      }
    }
    _keyed([...path, 'reserve'], mapOf(was['reserve']), mapOf(m['reserve']), (_, _) => group, (key, r) => 'Reserve $key', (key, field) => at(Area.army, list: 'reserve', key: key, field: field));
    for (final list in const ['floods', 'speakers']) {
      _keyed([...path, list], mapOf(was[list]), mapOf(m[list]), (_, _) => group, (key, _) => '${list == 'floods' ? 'Flood' : 'Speaker'} $key', (key, field) => at(Area.map, list: list, key: key, field: field));
    }

    /// Records of a list that have a name of their own.
    void named(String list, String Function(Json r) keyOf, String Function(Json r) nameOf, String kind) {
      final (a, b) = (listOf(was[list]).cast<Json>(), listOf(m[list]).cast<Json>());
      final (old, index) = ({for (final (i, r) in a.indexed) keyOf(r): i}, {for (final (i, r) in b.indexed) keyOf(r): i});
      for (final key in {...index.keys, ...old.keys}) {
        final (from, to) = (old[key], index[key]);
        if (from == null) {
          _entry(group, nameOf(b[to!]), DiffKind.added, [...path, list], to, b[to], at(Area.map, list: list, index: to));
        } else if (to == null) {
          _entry(group, nameOf(a[from]), DiffKind.removed, [...path, list], from, a[from], at(Area.map));
        } else {
          _record(group, nameOf(b[to]), [...path, list, to], a[from], b[to], (field) => at(Area.map, list: list, index: to, field: field));
        }
      }
      _order(group, [...path, list], a, b, keyOf, nameOf, kind, (i) => at(Area.map, list: list, index: i));
    }

    named('own_heroes', (r) => '${r['hero']}', (r) => p.whoName('hero:${r['hero']}'), 'hero');
    String slot(Json r) => 'Slot ${intOf(r['slot']) + 1}, ${mapOf(army.elementAtOrNull(intOf(r['slot'])))['name'] ?? ''}, start';
    named('initial_enemies', (r) => '${r['slot']}', slot, 'place');
    _list(group, [...path, 'chests'], listOf(was['chests']), listOf(m['chests']), (r, i) => 'Chest at ${r['x']}, ${r['y']}', (i, field) => at(Area.map, list: 'chests', index: i, field: field));
    _rules(group, path, was, m, at);
  }

  void _rules(String group, List<Object> path, Json was, Json m,
      Spot Function(Area area, {String list, int? index, int? action, String condition, String? key, (int, int)? cell, String field}) at) {
    void rule(String name, String list, int i, Json a, Json b) {
      Spot place(String field) {
        final part = RegExp(r'^if((?:/(?:all|any)/\d+|/not)*)(?:/(.*))?$').firstMatch(field);
        return part == null ? at(Area.events, list: list, index: i, field: field) : at(Area.events, list: list, index: i, condition: 'if${part[1]}', field: part[2] ?? '');
      }

      final here = [...path, list, i];
      _record(group, name, here, a, b, place, skip: const {'do', 'if'});
      if (!sameJson(a['if'], b['if'])) _condition(group, '$name, when', here, mapOf(a['if']), mapOf(b['if']), 'if', place);
      _list(group, [...here, 'do'], listOf(a['do']), listOf(b['do']), (r, k) => '$name, action ${k + 1} (${actionLabel(r['type'])})',
          (k, field) => at(Area.events, list: list, index: i, action: k, field: field));
    }

    final (before, now) = (listOf(was['events']).cast<Json>(), listOf(m['events']).cast<Json>());
    final old = {for (final e in before) '${e['id']}': e};
    String nameOf(Json e) => 'Event ${e['name'] ?? e['id']}';
    for (final (i, e) in now.indexed) {
      final a = old.remove('${e['id']}');
      if (a == null) {
        _entry(group, nameOf(e), DiffKind.added, [...path, 'events'], i, e, at(Area.events, list: 'events', index: i));
      } else if (!sameJson(a, e)) {
        rule(nameOf(e), 'events', i, a, e);
      }
    }
    for (final e in old.values) {
      _entry(group, nameOf(e), DiffKind.removed, [...path, 'events'], before.indexOf(e), e, at(Area.events));
    }
    // The game goes through them in this order.
    _order(group, [...path, 'events'], before, now, (e) => '${e['id']}', nameOf, 'event', (i) => at(Area.events, list: 'events', index: i));
    for (final (list, name) in const [('victory', 'Victory'), ('defeat', 'Defeat')]) {
      final (a, b) = (listOf(was[list]).cast<Json>(), listOf(m[list]).cast<Json>());
      for (var i = 0; i < a.length || i < b.length; i++) {
        if (i < a.length && i < b.length) {
          if (!sameJson(a[i], b[i])) rule('$name ${i + 1}', list, i, a[i], b[i]);
        } else if (i < b.length) {
          _entry(group, '$name ${i + 1}', DiffKind.added, [...path, list], i, b[i], at(Area.events, list: list, index: i));
        } else {
          _entry(group, '$name ${i + 1}', DiffKind.removed, [...path, list], i, a[i], at(Area.events));
        }
      }
    }
  }

  /// Another kind of condition is one difference; the same kind is compared field by field, a group part by part.
  void _condition(String group, String name, List<Object> rule, Json a, Json b, String path, Spot Function(String field) spot) {
    final here = [...rule, for (final step in path.split('/')) int.tryParse(step) ?? step];
    String kindOf(Json c) => ['all', 'any', 'not'].where(c.containsKey).firstOrNull ?? '${c['type'] ?? ''}';
    final kind = kindOf(b);
    if (kindOf(a) != kind) {
      found.add(Difference(group, name, DiffKind.changed, spot(path), id: _id(here), before: conditionLabel(a), now: conditionLabel(b), restore: _set(here, a)));
      return;
    }
    if (kind == 'not') return _condition(group, name, rule, mapOf(a['not']), mapOf(b['not']), '$path/not', spot);
    if (kind != 'all' && kind != 'any') return _record(group, name, here, a, b, (field) => spot('$path/$field'));
    final (was, now) = (listOf(a[kind]), listOf(b[kind]));
    for (var i = 0; i < was.length || i < now.length; i++) {
      if (i < was.length && i < now.length) {
        if (!sameJson(was[i], now[i])) _condition(group, '$name, part ${i + 1}', rule, mapOf(was[i]), mapOf(now[i]), '$path/$kind/$i', spot);
      } else {
        final c = mapOf(i < now.length ? now[i] : was[i]);
        _entry(group, '$name, part ${i + 1} (${conditionLabel(c)})', i < now.length ? DiffKind.added : DiffKind.removed, [...here, kind], i, c, spot(i < now.length ? '$path/$kind/$i' : path));
      }
    }
  }

  void _books() {
    String title(String key, Json b) => 'Book ${b['title'] ?? key}';
    _keyed(const ['books'], mapOf(old['books']), mapOf(p.doc['books']), title, (_, _) => 'The book', (key, field) => Spot(Area.books, key: key, field: field), compare: (key, a, b) {
      final group = title(key, b);
      _record(group, '', ['books', key], a, b, (field) => Spot(Area.books, key: key, field: '$key/$field'), skip: const {'chapters'});
      _list(group, ['books', key, 'chapters'], listOf(a['chapters']), listOf(b['chapters']), (r, i) => 'Chapter ${i + 1}', (i, field) => Spot(Area.books, key: key, index: i, field: field.isEmpty || field.startsWith('parts/') ? field : 'chapters/$i/$field'));
    });
  }

  void _tables() {
    for (final table in kCampaignTables) {
      final (a, b) = (mapOf(old['tables'])[table] ?? p.originals.tables[table], p.table(table));
      if (sameJson(a, b)) continue;
      final (was, now) = (recordsOf(table, a), recordsOf(table, b));
      final kind = TableRecords.nameOfKind(table);
      final group = 'Database: ${kind[0].toUpperCase()}${kind.substring(1)}';
      for (var i = 0; i < was.length || i < now.length; i++) {
        final (x, y) = (was.elementAtOrNull(i), now.elementAtOrNull(i));
        if (sameJson(x, y)) continue;
        final name = '${mapOf(y ?? x)[TableRecords.nameFieldOf(table)] ?? i}';
        if (x is Json && y is Json) {
          _record(group, name, ['tables', table, ?kInnerLists[table], i], x, y, (field) => Spot(Area.tables, list: table, index: i, field: field));
        } else {
          found.add(Difference(group, name, y == null ? DiffKind.removed : DiffKind.added, Spot(Area.tables, list: table, index: y == null ? 0 : i), id: _id(['tables', table, i])));
        }
      }
    }
  }
}
