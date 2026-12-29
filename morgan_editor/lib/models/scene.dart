import 'campaign_edits.dart';
import 'muster.dart';
import 'picture_id.dart';
import 'studio_project.dart';

export 'campaign_edits.dart';
export 'picture_id.dart';

/// Something of a mission that can be chosen, by the list it is in. Its [kind]:
/// "own_heroes", "initial_enemies", "chests": entry [index];
/// "slot": army slot [index], also of a leader who is not on the map; "reserve": the army [key];
/// "events", "victory", "defeat": entry [index], and with [key] a part of it ("do/2" an action, "if/all/0" a condition);
/// "speakers", "floods": the entry [key]; "waypoint"; "cells": the cells the scene has marked.
typedef Sel = ({String kind, int index, String key});

Sel sel(String kind, [int index = 0, String key = '']) => (kind: kind, index: index, key: key);

/// The words of [sel] for lists of rules.
const List<String> kRuleLists = ['events', 'victory', 'defeat'];

/// A leader or hero with his units on a map.
class Troop {
  final Sel sel;
  final String name;

  /// Where they stand, the leader first.
  final List<(int, int)> cells;
  final int side;
  final PictureId lead;
  final PictureId unit;

  /// An event brings him.
  final bool later;
  const Troop(this.sel, this.name, this.cells, this.side, this.lead, this.unit, {this.later = false});
}

/// The cells of somebody with all his units, the leader first, and those of them that are no good: outside, taken by
/// others, closed, or ground they cannot walk on. Of an area [spare] are the cells nobody needs. Of all [units] so many as [left] find no place,
/// and as [bad] stand where they should not. [whenFull]: he is there only once the squads are full, before that elsewhere.
typedef Room = ({List<(int, int)> cells, Set<(int, int)> blocked, Set<(int, int)> spare, int units, int left, int bad, bool whenFull});

/// What a map holds, for drawing it, for the list of its things and for finding what is on a cell.
extension Scene on StudioProject {
  PictureId heroFigure(String key) => PictureId.figure(hasHeroFigure(key) ? 'ol' : 'el', _row(hero(key)));
  PictureId leaderFigure(Json? record) => PictureId.figure('el', _row(record ?? const {}));

  static int _row(Json record) => (intOf(record['portrait_id'], 100) - 100).clamp(0, 255);

  Troop _hero(Sel at, Json spec, List<(int, int)> cells, {int? side, bool later = false}) {
    final key = '${spec['hero']}';
    return Troop(
      at,
      whoName('hero:$key'),
      cells,
      side ?? intOf(spec['faction']),
      heroFigure(key),
      PictureId.figure(hasHeroFigure(key) ? 'oa' : 'ea', intOf(spec['combat_archetype'], intOf(hero(key)['combat_archetype']))),
      later: later,
    );
  }

  /// The side a leader of the mission's army has where he starts or where an event brings him.
  static int sideOf(Json spec, Json? record) => intOf(spec['side'], intOf(record?['faction'], 2));

  Troop _leader(Sel at, Json spec, Json? record, List<(int, int)> cells, {bool later = false}) => Troop(
        at,
        '${record?['name'] ?? 'Slot ${intOf(spec['slot']) + 1} (empty)'}',
        cells,
        sideOf(spec, record),
        leaderFigure(record),
        PictureId.figure('ea', intOf(record?['combat_archetype'])),
        later: later,
      );

  /// Who is left out has no cell; a leader stays where he should be, for the user to find him.
  static List<(int, int)> _shown(Json spec, List<(int, int)?> placed) => [placed.first ?? placementCells(spec, 0).first, ...placed.skip(1).nonNulls];

  /// Heroes and leaders on the map at the start: where they are once the squads are full, with the units they bring.
  List<Troop> troopsOf(Json m) => [
        for (final MapEntry(key: s, value: placed) in musterOf(m).starts.entries)
          if (listOf(m[s.kind])[s.index] case final Json spec)
            s.kind == 'own_heroes' ? _hero(s, spec, _shown(spec, placed.take(1 + _brought(m, s.kind, spec)).toList())) : _leader(s, spec, leaderOf(m, intOf(spec['slot'])), _shown(spec, placed)),
      ];

  /// The cell somebody is shown on, which can be another one than he was put on.
  (int, int)? cellOf(Json m, Sel s) => [...troopsOf(m), ...arrivalsOf(m)].where((t) => t.sel == s).firstOrNull?.cells.first;

  /// Those events bring to a place, as if nobody stood on the map then. An army that is replaced where it stands has none
  /// of its own.
  List<Troop> arrivalsOf(Json m) {
    List<(int, int)> cells(Json a, int units) => _shown(a, Muster(this, m).place(a, units, waysOf(m, a), compact: a['hero'] != null && m['compact_heroes'] == true));
    return [
      for (final (i, e) in listOf(m['events']).indexed)
        for (final (k, a) in listOf(e['do']).cast<Json>().indexed)
          if (a['type'] == 'appear' && a['here'] != true)
            a['hero'] != null
                ? _hero(sel('events', i, 'do/$k'), a, cells(a, intOf(a['squad_count'])), side: intOf(a['side']), later: true)
                : _leader(sel('events', i, 'do/$k'), a, _recordOf(m, a), cells(a, _unitsOf(m, a)), later: true),
    ];
  }

  /// The leader of an army that starts on a map or that an event brings.
  Json? _recordOf(Json m, Json spec) => spec['army'] != null ? mapOf(mainOf(m)?['reserve'])['${spec['army']}'] as Json? : leaderOf(m, intOf(spec['slot']));
  int _unitsOf(Json m, Json spec) {
    final record = _recordOf(m, spec);
    return record == null ? 0 : intOf(spec['squad_count'], intOf(record['squad_count'], kMaxSquad));
  }

  /// The units somebody has before any are bought.
  int _brought(Json m, String list, Json spec) => list == 'own_heroes' ? intOf(spec['squad_count']) : _unitsOf(m, spec);

  /// The map as it is when the player buys nothing.
  Muster musterBefore(Json m) => musterOf(m, (list, spec) => _brought(m, list, spec));

  /// The units a hero has with him when a map starts, and whether he has bought them: then they can be fewer. On a
  /// second map he has those that are left to him.
  (int, bool) heroUnits(Json m, Json spec) {
    final buys = m.containsKey('second_map_of') ? spec['squad_count'] == null : spec['recruits'] != false && spec['guest'] != true;
    return (buys ? kMaxSquad : intOf(spec['squad_count']), buys);
  }

  /// The map with everybody who starts there, in the order of the game: each with [units] units, without that all he can
  /// have.
  Muster musterOf(Json m, [int Function(String list, Json spec)? units]) {
    final all = [
      for (final list in const ['own_heroes', 'initial_enemies'])
        for (final (i, spec) in listOf(m[list]).cast<Json>().indexed) (sel(list, i), spec),
    ];
    final muster = Muster(this, m, starting: all.map((x) => x.$2));
    final count = units ?? (list, spec) => list == 'own_heroes' ? heroUnits(m, spec).$1 : _unitsOf(m, spec);
    return muster
      ..starts = {
        for (final (s, spec) in all) s: muster.place(spec, count(s.kind, spec), waysOf(m, spec), compact: s.kind == 'own_heroes' && m['compact_heroes'] == true),
      };
  }

  List<(int, int)> _wishes(Json m, String list, Json spec) => list == 'own_heroes'
      ? placementCells(spec, heroUnits(m, spec).$1, compact: m['compact_heroes'] == true)
      : placementCells(spec, _unitsOf(m, spec));

  /// The ways of moving of a leader or hero on the map or in an event, and of his units.
  (int, int)? movesOf(Json m, Sel s) {
    Json? spec = listOf(m[s.kind]).elementAtOrNull(s.index) as Json?;
    if (spec != null && s.key.isNotEmpty) spec = mapOf(partOf(spec, s.key));
    return spec == null ? null : waysOf(m, spec);
  }

  /// Those of whom a placement or an appearance speaks.
  (int, int) waysOf(Json m, Json spec) {
    final record = spec['hero'] != null
        ? hero('${spec['hero']}')
        : mapOf(_recordOf(m, spec));
    return (intOf(record['leader_move_type']), intOf(mapOf(record['squad'])['move_type']));
  }

  /// A figure that moves like that can stand on a cell of a map, as far as the ground goes.
  bool canStand(Json m, (int, int) cell, int moveType) {
    final grid = this.grid(intOf(m['level']));
    return grid.isField(cell.$1, cell.$2) && moveCost(m, grid.tile(cell.$1, cell.$2), moveType) < kImpassable;
  }

  /// The room somebody has who starts on the map; null for anything else.
  Room? roomOf(Json m, Sel s) {
    if (s.kind != 'own_heroes' && s.kind != 'initial_enemies') return null;
    final spec = listOf(m[s.kind]).elementAtOrNull(s.index);
    return spec is Json ? _room(m, s.kind, spec, s.index) : null;
  }

  /// The room for "hero:KEY" or "slot:N" when he is put on a cell, with the units he brings along; null for anything else.
  Room? roomAt(Json m, String what, int x, int y) {
    final (list, key, Object who) = switch (what.split(':')) {
      ['hero', final name] => ('own_heroes', 'hero', name),
      ['slot', final n] => ('initial_enemies', 'slot', int.parse(n)),
      _ => ('', '', ''),
    };
    if (list.isEmpty) return null;
    final i = listOf(m[list]).indexWhere((e) => (e[key] ?? 0) == who);
    final now = i < 0 ? <String, dynamic>{key: who} : {...listOf(m[list])[i] as Json}..remove('cells');
    final (dx, dy) = (x - intOf(now['x']), y - intOf(now['y']));
    return _room(m, list, {...now, 'x': x, 'y': y, if (now['units'] != null) 'units': <dynamic>[for (final c in cellsOf(now['units'])) <dynamic>[c.$1 + dx, c.$2 + dy]]}, i);
  }

  Room _room(Json m, String list, Json spec, int index) {
    final all = [...listOf(m[list])];
    index < 0 ? all.add(spec) : all[index] = spec;
    final me = sel(list, index < 0 ? all.length - 1 : index);
    final map = {...m, list: all};
    final starts = musterOf(map).starts;
    final placed = starts[me]!;
    final area = cellsOf(spec['cells']);
    final wishes = _wishes(m, list, spec);
    final at = placed.first ?? wishes.first;
    // A formation goes along with its leader.
    final (dx, dy) = spec['units'] is List ? (0, 0) : (at.$1 - wishes.first.$1, at.$2 - wishes.first.$2);
    final cells = [
      at,
      for (final (i, c) in placed.indexed.skip(1)) c ?? (area.isEmpty ? (wishes[i].$1 + dx, wishes[i].$2 + dy) : null),
    ].nonNulls.toList();
    // Who comes after him has to make way.
    final behind = starts.keys.toList().skip(starts.keys.toList().indexOf(me) + 1);
    final leaders = {for (final s in behind) if (listOf(m[s.kind])[s.index] case final Json e when cellsOf(e['cells']).isEmpty) _wishes(m, s.kind, e).first};
    final closed = cellsOf(m['closed_cells']).toSet();
    final (leaderMove, unitMove) = waysOf(m, spec);
    // In a mission that makes room the game has looked at all of that, but for the ground under the units in an area.
    bool isBad(int i, (int, int) c) => m['make_room'] == true
        ? area.isNotEmpty && i > 0 && !canStand(m, c, unitMove)
        : closed.contains(c) || i == 0 && leaders.contains(c) || !canStand(m, c, i == 0 ? leaderMove : unitMove);
    return (
      cells: cells,
      blocked: {
        if (placed.first == null) at,
        if (m['make_room'] != true && area.isEmpty && at != wishes.first) wishes.first,
        for (final (i, c) in cells.indexed) if (isBad(i, c) || !placed.contains(c)) c,
      },
      spare: {...area}..removeAll(placed.nonNulls),
      units: placed.length - 1,
      left: placed.skip(1).where((c) => c == null).length,
      bad: [for (final (i, c) in placed.indexed.skip(1)) if (c != null && isBad(i, c)) c].length,
      whenFull: placed.first != null && musterBefore(map).starts[me]!.first != placed.first,
    );
  }

  /// The mission whose army fights on a map.
  Json? mainOf(Json m) => missionOf(intOf(m['second_map_of'], intOf(m['level'])));

  Json? leaderOf(Json m, int slot) => listOf(mainOf(m)?['army']).elementAtOrNull(slot) as Json?;

  /// The areas the conditions of a map look at: the event, and the part of its condition with the area.
  List<(Sel, Json)> areasOf(Json m) {
    final out = <(Sel, Json)>[];
    void look(String list, int i, Json c, String path) {
      if (c['type'] == 'at') out.add((sel(list, i, path), c));
      for (final group in ['all', 'any']) {
        for (final (k, part) in listOf(c[group]).indexed) {
          look(list, i, mapOf(part), '$path/$group/$k');
        }
      }
      if (c['not'] != null) look(list, i, mapOf(c['not']), '$path/not');
    }

    for (final list in kRuleLists) {
      for (final (i, e) in listOf(m[list]).indexed) {
        look(list, i, mapOf(e['if']), 'if');
      }
    }
    return out;
  }

  /// What is on a cell, what lies on top first.
  List<Sel> thingsAt(Json m, int x, int y, {bool arrivals = false, bool areas = false}) {
    final troops = [...troopsOf(m), if (arrivals) ...arrivalsOf(m)].reversed.toList();
    return [
      for (final t in troops)
        if (t.cells.first == (x, y)) t.sel,
      for (final t in troops)
        if (t.cells.skip(1).contains((x, y))) t.sel,
      for (final (i, c) in listOf(m['chests']).indexed)
        if (intOf(c['x']) == x && intOf(c['y']) == y) sel('chests', i),
      if (m['waypoint'] != null && intOf(m['waypoint']['x']) == x && intOf(m['waypoint']['y']) == y) sel('waypoint'),
      for (final e in mapOf(m['speakers']).entries)
        if (intOf(e.value['x']) == x && intOf(e.value['y']) == y) sel('speakers', 0, e.key),
      if (areas)
        for (final (at, c) in areasOf(m))
          if (inArea(c, x, y)) at,
    ];
  }

  /// The game's name for something chosen.
  String nameOf(Json m, Sel s) {
    Json entry() => mapOf(listOf(m[s.kind]).elementAtOrNull(s.index));
    switch (s.kind) {
      case 'own_heroes':
        return whoName('hero:${entry()['hero']}');
      case 'initial_enemies':
        return '${leaderOf(m, intOf(entry()['slot']))?['name'] ?? 'Slot ${intOf(entry()['slot']) + 1} (empty)'}';
      case 'slot':
        return '${leaderOf(m, s.index)?['name'] ?? 'Slot ${s.index + 1} (empty)'}';
      case 'reserve':
        return '${mapOf(mapOf(mainOf(m)?['reserve'])[s.key])['name'] ?? s.key}';
      case 'chests':
        return 'Chest ${s.index + 1}';
      case 'waypoint':
        return 'Waypoint';
      case 'speakers':
        return whoName(CampaignEdits.speakerOf(int.tryParse(s.key) ?? -1));
      case 'floods':
        return 'Flood ${s.key}';
      case 'events':
        return '${entry()['name'] ?? entry()['id'] ?? ''}';
      case 'victory' || 'defeat':
        return '${s.kind == 'victory' ? 'Victory' : 'Defeat'} ${s.index + 1}';
      case 'cells':
        return 'Cells';
    }
    return s.kind;
  }

  /// Something chosen is still there.
  bool isThere(Json m, Sel s) => switch (s.kind) {
        'own_heroes' || 'initial_enemies' || 'chests' => s.index < listOf(m[s.kind]).length,
        'slot' => s.index < kEnemySlots,
        'reserve' => mapOf(mainOf(m)?['reserve']).containsKey(s.key),
        'speakers' || 'floods' => mapOf(m[s.kind]).containsKey(s.key),
        'waypoint' => m['waypoint'] != null,
        'cells' => true,
        _ => s.index < listOf(m[s.kind]).length && (s.key.isEmpty || partOf(listOf(m[s.kind])[s.index] as Json, s.key) != null),
      };
}

/// The part of a record a path like "do/2" or "if/all/0/not" leads to, null if there is none.
Object? partOf(Json record, String path) {
  Object? at = record;
  for (final step in path.split('/')) {
    at = at is List ? at.elementAtOrNull(int.tryParse(step) ?? -1) : mapOf(at)[step];
    if (at == null) return null;
  }
  return at;
}

/// A cell belongs to the places of an "at" condition.
bool inArea(Json c, int x, int y) {
  final rect = listOf(c['rect']).map(intOf).toList();
  return cellsOf(c['cells']).contains((x, y)) ||
      (rect.length == 4 && x >= rect[0] && y >= rect[1] && x <= rect[2] && y <= rect[3]) ||
      (c['north_of'] != null && y < intOf(c['north_of'])) ||
      (c['south_of'] != null && y > intOf(c['south_of']));
}
