import 'dart:convert';
import 'muster.dart';
import 'scene.dart';
import 'studio_project.dart';

/// Events of a mission kept to use them again, in any campaign. A template is a small campaign with one mission: the
/// events, the leaders, armies, floods and starting places they name, and through [Transfer] the dialogues, pictures and
/// so on. The editor keeps it apart from the campaigns, as the bytes of a campaign file.
abstract class OwnTemplates {
  /// The keys of what the editor remembers.
  static const String memoryKey = 'templates';

  /// A leader by his slot, as rules name him; "EN[3]" stands among those who must survive.
  static final RegExp _slot = RegExp(r'^(slot:|squad:|EN\[)(\d+)(\]?)$');

  /// The events that belong together with those at [chosen]: they wait for each other.
  static Set<int> linked(List<Json> events, Set<int> chosen) {
    final all = {...chosen};
    for (var before = 0; before != all.length;) {
      before = all.length;
      for (final (i, e) in events.indexed) {
        final linked = all.any((k) => k != i && (CampaignEdits.mentions(events[k]['if'], '${e['id']}') || CampaignEdits.mentions(e['if'], '${events[k]['id']}')));
        if (linked) all.add(i);
      }
    }
    return all;
  }

  /// The slots of the army that events name.
  static Set<int> slotsIn(Object? node) => switch (node) {
        final Json map => {if (map['type'] == 'appear' && map['slot'] is num && map['army'] == null) intOf(map['slot']), for (final v in map.values) ...slotsIn(v)},
        final List<dynamic> list => {for (final v in list) ...slotsIn(v)},
        final String s when _slot.hasMatch(s) => {int.parse(_slot.firstMatch(s)![2]!)},
        _ => const {},
      };

  /// The campaign that holds the events at the places [chosen] of the open mission.
  static Json make(StudioProject p, Set<int> chosen, String name) {
    final (m, home) = (p.mission!, p.armyMission!);
    final events = [for (final (i, e) in listOf(m['events']).indexed) if (chosen.contains(i)) e];
    final slots = slotsIn(events);
    Json named(Object? records) => {for (final e in mapOf(records).entries) if (CampaignEdits.mentions(events, e.key)) e.key: e.value};
    final source = <String, dynamic>{
      'level': 1,
      'title': name,
      for (final key in const ['width', 'height', 'tile_set', 'terrain']) key: ?m[key],
      'map': TileGrid.filled(0),
      'own_heroes': <dynamic>[],
      'army': <dynamic>[for (final (i, leader) in listOf(home['army']).indexed) slots.contains(i) ? leader : null],
      'initial_enemies': <dynamic>[for (final e in listOf(m['initial_enemies'])) if (slots.contains(intOf(e['slot']))) e],
      'reserve': named(home['reserve']),
      'floods': named(m['floods']),
      'events': events,
      'victory': <dynamic>[],
      'defeat': <dynamic>[],
    };
    final scratch = StudioProject()..open(p.originals, []);
    scratch.addCampaign(name);
    scratch.copyMission(CampaignFile({...p.doc, 'missions': <dynamic>[deepCopy(source)]}), source);
    return scratch.slim(scratch.doc);
  }

  /// What the editor remembers of a template, and the campaign in it; throws a FormatException when it cannot be read.
  static Json kept(StudioProject p, String name, Json doc) => {'name': name, 'campaign': base64Encode(p.originals.codec.encode(doc))};
  static CampaignFile read(StudioProject p, Json kept) {
    final doc = p.originals.codec.read(base64Decode('${kept['campaign']}'));
    final problem = campaignProblem(doc, p.originals);
    if (problem.isNotEmpty) throw FormatException(problem);
    return CampaignFile(doc as Json);
  }
}

/// Somebody a template brings: his cells with the leader first, and the pictures and ways of moving of him and his units.
/// [later]: an event brings him.
typedef TemplateTroop = ({List<(int, int)> cells, PictureId? lead, PictureId? unit, int leaderMove, int unitMove, bool later});

/// The places a template speaks of: areas, cells, where somebody appears.
class TemplateShape {
  /// The first of them, which comes to lie where the template is put.
  final (int, int) first;

  /// The cells of areas, floods and changed tiles, and those where a figure is put.
  final Set<(int, int)> cells;
  final Set<(int, int)> stands;

  /// Rows that divide the map into north and south.
  final Set<int> rows;
  final List<TemplateTroop> troops;
  const TemplateShape._(this.first, this.cells, this.stands, this.rows, this.troops);

  /// That of the mission [m] of a template; null when it speaks of no place.
  static TemplateShape? of(Json m, {List<TemplateTroop> troops = const []}) {
    (int, int)? first;
    final (cells, stands, rows) = (<(int, int)>{}, <(int, int)>{}, <int>{});
    void walk(Object? node, {bool figure = false}) {
      if (node is Json) {
        final into = figure || _isFigure(node) ? stands : cells;
        void add(int x, int y) {
          first ??= (x, y);
          into.add((x, y));
        }

        if (node['rect'] case [final num a, final num b, final num c, final num d]) {
          for (var y = b.toInt(); y <= d.toInt(); y++) {
            for (var x = a.toInt(); x <= c.toInt(); x++) {
              add(x, y);
            }
          }
        }
        for (final key in const ['cells', 'tiles', 'units']) {
          if (node[key] case final List<dynamic> list) list.whereType<List<dynamic>>().forEach((c) => add(intOf(c[0]), intOf(c[1])));
        }
        for (final wave in listOf(node['waves'])) {
          listOf(wave).cast<List<dynamic>>().forEach((c) => add(intOf(c[0]), intOf(c[1])));
        }
        if ((node['x'], node['y']) case (final num x, final num y)) add(x.toInt(), y.toInt());
        for (final key in const ['north_of', 'south_of']) {
          if (node[key] case final num row) rows.add(row.toInt());
        }
        node.values.forEach(walk);
      } else if (node is List) {
        for (final v in node) {
          walk(v, figure: figure);
        }
      }
    }

    walk(m['events']);
    walk(m['initial_enemies'], figure: true);
    walk(m['reserve']);
    walk(m['floods']);
    return first == null ? null : TemplateShape._(first!, cells, stands, rows, troops);
  }

  static bool _isFigure(Json node) => node['type'] == 'appear';

  /// That of a template that is put into the open campaign of [p], with the figures it brings. A figure that would
  /// look otherwise there before its picture has come along has none.
  static TemplateShape? withTroops(CampaignFile from, StudioProject p) {
    final m = from.missions.first;
    final scratch = StudioProject()..open(p.originals, [from]);
    PictureId? shown(PictureId id) => sameJson(mapOf(from.doc['pictures'])['$id'], mapOf(p.doc['pictures'])['$id']) ? id : null;
    return of(m, troops: [
      for (final t in [...scratch.troopsOf(m), ...scratch.arrivalsOf(m)])
        if (scratch.movesOf(m, t.sel) case (final leader, final units)) (cells: t.cells, lead: shown(t.lead), unit: shown(t.unit), leaderMove: leader, unitMove: units, later: t.later),
    ]);
  }

  (int, int) moved((int, int) cell, (int, int) at) => (cell.$1 + at.$1 - first.$1, cell.$2 + at.$2 - first.$2);
  Iterable<(int, int)> cellsAt((int, int) at) => cells.map((c) => moved(c, at));
  Iterable<int> rowsAt((int, int) at) => rows.map((y) => y + at.$2 - first.$2);

  /// The cells of its figures where they cannot be put on the map [m]: the ground is not for them, or closed; for those
  /// who are there from the start, somebody else can be there already.
  Set<(int, int)> blockedAt((int, int) at, StudioProject p, Json m) {
    final closed = cellsOf(m['closed_cells']).toSet();
    final muster = p.musterOf(m);
    final taken = {for (final cells in muster.starts.values) ...cells.nonNulls};
    final blocked = <(int, int)>{};
    for (final t in troops) {
      final cells = [for (final c in t.cells) moved(c, at)];
      if (m['make_room'] == true) {
        // The game looks for a free cell nearby.
        final spec = {'x': cells.first.$1, 'y': cells.first.$2, 'units': <dynamic>[for (final (x, y) in cells.skip(1)) <dynamic>[x, y]]};
        final placed = (t.later ? Muster(p, m) : muster).place(spec, 0, (t.leaderMove, t.unitMove));
        blocked.addAll([for (final (i, c) in cells.indexed) if (placed[i] == null) c]);
        continue;
      }
      for (final (i, c) in cells.indexed) {
        if (closed.contains(c) || !t.later && taken.contains(c) || !p.canStand(m, c, i == 0 ? t.leaderMove : t.unitMove)) blocked.add(c);
      }
      if (!t.later) taken.addAll(cells);
    }
    return blocked;
  }

  /// How many of its cells and rows are not on a map when it is put there. Nobody can stand in the last column and row.
  int outside((int, int) at, Json mission) {
    final (right, bottom) = (intOf(mission['width']), intOf(mission['height']));
    int beyond(Iterable<(int, int)> cells, int edge) => cells.where((c) => c.$1 < 0 || c.$2 < 0 || c.$1 > right - edge || c.$2 > bottom - edge).length;
    return beyond(cellsAt(at), 0) + beyond(stands.map((c) => moved(c, at)), 1) + rowsAt(at).where((y) => y < 0 || y > bottom).length;
  }
}

extension TemplateTransfer on Transfer {
  /// Adds the events of the other campaign's mission to the mission [level] with what they name. Its leaders take free
  /// slots, or their parts are given to leaders who are there. With [at], a cell, the first place the events name comes
  /// to lie there, and the others move with it. Only inside [StudioProject.edit].
  void events(int level, {(int, int)? at}) {
    final target = p.missionOf(level)!;
    final home = p.missionOf(intOf(target['second_map_of'], level))!;
    final theirs = from.missions.first;
    final m = mission(theirs).first;
    final events = listOf(m['events']).cast<Json>();
    final shape = TemplateShape.of(m);
    final lost = shape?.outside(at ?? shape.first, target) ?? 0;
    if (lost > 0) notes.add('$lost of its places ${lost == 1 ? 'lies' : 'lie'} outside this map: cells there are left out, and who stands there comes to the edge');
    final by = shape == null || at == null ? (0, 0) : (at.$1 - shape.first.$1, at.$2 - shape.first.$2);
    if (intOf(m['tile_set'], 1) != intOf(target['tile_set'], 1) && (mapOf(m['floods']).isNotEmpty || p.actionsOf(m).any((a) => a['type'] == 'tiles' || a['type'] == 'deadly'))) {
      notes.add('The tiles it changes are those of set ${intOf(m['tile_set'], 1)}; this map has set ${intOf(target['tile_set'], 1)}');
    }
    if (p.actionsOf(m).any((a) => a['type'] == 'map')) notes.add('It leads to a second map, which has to be chosen anew');

    final army = home.putIfAbsent('army', () => <dynamic>[]) as List;
    final standing = {for (final (i, l) in army.indexed) if (l != null) i: '${mapOf(l)['name']}'};
    final slots = <int, int>{};
    for (final (i, leader) in listOf(m['army']).indexed) {
      if (leader is! Json) continue;
      final free = [for (var k = 0; k < kEnemySlots; k++) k].where((k) => army.elementAtOrNull(k) == null).firstOrNull;
      final answer = ask(
        'leader/$i',
        'Leader ${leader['name']}',
        free == null ? 'All $kEnemySlots slots for leaders are taken' : 'He takes part in the events',
        [
          if (free != null) ('new', 'Add him in slot ${free + 1}'),
          for (final MapEntry(key: k, value: name) in standing.entries) ('$k', 'His part goes to $name (slot ${k + 1})'),
        ],
        usual: free == null ? null : 'new',
      );
      if (answer != 'new') {
        slots[i] = int.tryParse(answer ?? '') ?? 0;
        continue;
      }
      while (army.length <= free!) {
        army.add(null);
      }
      army[free] = leader;
      slots[i] = free;
      bring('leader', '${leader['name']} $free');
      for (final e in listOf(m['initial_enemies']).where((e) => intOf(e['slot']) == i)) {
        (target.putIfAbsent('initial_enemies', () => <dynamic>[]) as List).add(_moved(e, by, target, figure: true) as Json..['slot'] = free);
      }
    }

    final names = <String, String>{};
    for (final (list, owner, word) in [('reserve', home, 'army'), ('floods', target, 'flood')]) {
      final records = mapOf(m[list]);
      if (records.isEmpty) continue;
      final ours = owner.putIfAbsent(list, () => <String, dynamic>{}) as Json;
      for (final MapEntry(:key, :value) in records.entries) {
        final free = names['$word/$key'] = CampaignEdits.free(key, ours.containsKey);
        ours[free] = _moved(value, by, target);
      }
    }
    final all = target.putIfAbsent('events', () => <dynamic>[]) as List;
    final before = all.length;
    for (final e in events) {
      names['event/${e['id']}'] = p.freeEventId(target);
      all.add(_moved(e, by, target) as Json..['id'] = names['event/${e['id']}']);
    }
    for (final e in all.skip(before)) {
      _rename(e, slots, names);
    }
  }

  static void _rename(Object? node, Map<int, int> slots, Map<String, String> names) {
    Object? now(Object? v) {
      final m = v is String ? OwnTemplates._slot.firstMatch(v) : null;
      return m == null ? v : '${m[1]}${slots[int.parse(m[2]!)] ?? m[2]}${m[3]}';
    }

    if (node is Json) {
      if (node['type'] == 'appear' && node['slot'] is num) node['slot'] = slots[intOf(node['slot'])] ?? node['slot'];
      for (final key in const ['army', 'flood', 'event']) {
        if (names['$key/${node[key]}'] case final to?) node[key] = to;
      }
      for (final key in node.keys.toList()) {
        node[key] = now(node[key]);
        _rename(node[key], slots, names);
      }
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        node[i] = now(node[i]);
        _rename(node[i], slots, names);
      }
    }
  }

  /// A copy of a record with its places moved, on the map in any case.
  static Object? _moved(Object? record, (int, int) by, Json target, {bool figure = false}) {
    final (dx, dy) = by;
    Object? move(Object? node, {bool figure = false}) {
      if (node is List) return <dynamic>[for (final v in node) move(v)];
      if (node is! Json) return node;
      // Nobody can stand in the last column and row.
      final edge = figure || TemplateShape._isFigure(node) ? 1 : 0;
      final (right, bottom) = (intOf(target['width']) - edge, intOf(target['height']) - edge);
      int x(Object? v) => (intOf(v) + dx).clamp(0, right);
      int y(Object? v) => (intOf(v) + dy).clamp(0, bottom);
      List<dynamic> cells(List<dynamic> list) => <dynamic>[
            for (final c in list)
              if (c is List && c.length >= 2 && intOf(c[0]) + dx == x(c[0]) && intOf(c[1]) + dy == y(c[1])) <dynamic>[x(c[0]), y(c[1]), ...c.skip(2)],
          ];
      return <String, dynamic>{
        for (final MapEntry(:key, :value) in node.entries)
          key: switch ((key, value)) {
            ('x', final num n) => x(n),
            ('y' || 'north_of' || 'south_of', final num n) => y(n),
            ('rect', [final a, final b, final c, final d]) => <dynamic>[x(a), y(b), x(c), y(d)],
            ('waves', final List<dynamic> waves) => <dynamic>[for (final w in waves) cells(listOf(w))],
            ('cells' || 'units' || 'tiles', [List<dynamic>(), ...]) => cells(value as List),
            _ => move(value),
          },
      };
    }

    return move(record, figure: figure);
  }
}
