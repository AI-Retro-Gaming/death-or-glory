import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/event_words.dart';
import '../../models/own_templates.dart';
import '../canvas_view.dart';
import '../map_painter.dart';
import '../studio.dart';
import '../transfer_dialog.dart';

enum MissionView {
  map('Map', Icons.map_outlined),
  events('Events', Icons.account_tree_outlined),
  story('Briefing & story', Icons.menu_book_outlined),
  settings('Settings', Icons.tune),
  view3d('3D', Icons.view_in_ar);

  final String label;
  final IconData icon;
  const MissionView(this.label, this.icon);
}

enum MapTool {
  select('Select and move', Icons.near_me_outlined, LogicalKeyboardKey.keyV),
  brush('Brush', Icons.brush_outlined, LogicalKeyboardKey.keyB),
  rectangle('Rectangle', Icons.rectangle_outlined, LogicalKeyboardKey.keyR),
  fill('Fill', Icons.format_color_fill, LogicalKeyboardKey.keyF),
  pick('Pick a tile', Icons.colorize, LogicalKeyboardKey.keyI),
  place('Place', Icons.person_pin_circle_outlined, LogicalKeyboardKey.keyA),
  closed('Closed cells', Icons.block, LogicalKeyboardKey.keyX),
  flood('Flood waves', Icons.waves, LogicalKeyboardKey.keyW);

  final String label;
  final IconData icon;
  final LogicalKeyboardKey key;
  const MapTool(this.label, this.icon, this.key);

  /// Tools that put tiles on the map.
  bool get paints => this == brush || this == rectangle || this == fill || this == pick || this == flood;
}

/// Cells that are being chosen on the map for a field of a form.
class CellPick {
  final String title;

  /// Only one cell: the first click decides.
  final bool single;
  final bool numbered;
  final int max;
  final List<(int, int)> cells;
  final void Function(List<(int, int)> cells) onDone;

  /// The view to go back to.
  final MissionView from;
  CellPick(this.title, this.cells, this.onDone, {required this.from, this.single = false, this.numbered = false, this.max = 999});
}

/// An own template on its way to a place on the map.
typedef PlacedTemplate = ({String name, CampaignFile from, TemplateShape shape});

/// Something copied, and the campaign it comes from.
typedef Copied = ({String kind, Object value, CampaignFile from});

/// A mission as it is open: view, selection, tools, and what the pointer does on the map.
class MissionState extends DocState {
  static final Set<MapOverlay> _usual = {MapOverlay.grid, MapOverlay.border, MapOverlay.closed};
  static Copied? clip;

  final Workspace workspace;
  final int level;
  final ViewPort port = ViewPort();
  final ValueNotifier<(int, int)?> hover = ValueNotifier(null);

  MissionView view = MissionView.map;

  /// What is chosen on the map, and among the events: each side keeps its own.
  Sel? _onMap;
  Sel? _rule;

  /// What was chosen on the map last.
  Sel? get onMap => _onMap;

  /// The marked cells while [selected] is "cells".
  CellRect? marked;

  MapTool tool = MapTool.select;
  TileStamp stamp = TileStamp.one(0);
  int brush = 1;

  /// What the place tool puts down: "hero:KEY", "slot:N", "chest", "waypoint", "speaker:N".
  String placing = '';
  final Set<MapOverlay> overlays = {..._usual};

  /// The own template the place tool holds, instead of [placing]; [cutTemplate]: what lies outside the map may be lost.
  PlacedTemplate? template;
  bool cutTemplate = false;

  /// The way of moving whose blocked cells are shown.
  int? passable;
  String? _flood;
  int _wave = 0;
  CellPick? picking;

  /// Corners of the rectangle that is being drawn.
  ((int, int), (int, int))? drawing;
  (int, int)? _start;
  (int, int)? _last;
  (int, int)? _clicked;
  bool _moved = false;

  /// Between the way of the pointer and that of what it drags: see [_shift].
  (int, int)? _way;
  bool _again = false;
  bool _adding = true;
  int _stroke = 0;

  MissionState(this.workspace, this.level);

  StudioProject get p => workspace.project;
  Json get mission => p.missionOf(level)!;
  Rec get rec => Rec.mission(p);

  void update(VoidCallback change) {
    change();
    refresh();
  }

  // ------------------------------------------------------------- selection

  /// What is chosen in the view that is shown; the briefing and the settings have nothing of the kind. While cells are
  /// being chosen on the map, it is that of the view they are chosen for.
  Sel? get selected => switch (picking?.from ?? view) { MissionView.map => _onMap, MissionView.events => _rule, _ => null };

  set selected(Sel? s) {
    switch (picking?.from ?? view) {
      case MissionView.map:
        _onMap = s;
      case MissionView.events:
        _rule = s;
      case _:
        break;
    }
  }

  /// The selection, if it still exists.
  Sel? get chosen {
    final s = selected;
    return s == null || !p.isThere(mission, s) ? null : s;
  }

  void select(Sel? s) => update(() {
        selected = s;
        marked = null;
      });

  /// Shows another side of the mission. The events come back as they were left, at first with the first one.
  void turnTo(MissionView v) => update(() {
        view = v;
        if (v != MissionView.events || chosen != null) return;
        final first = kRuleLists.where((list) => listOf(mission[list]).isNotEmpty).firstOrNull;
        selected = first == null ? null : sel(first, 0);
      });

  /// Selects something and brings it into sight, on the map or among the events.
  void show(Sel s, {MissionView? on}) {
    picking = null;
    final rule = kRuleLists.contains(s.kind);
    view = on ?? (rule ? MissionView.events : MissionView.map);
    selected = s;
    if (view == MissionView.map) marked = null;
    if (view == MissionView.map) {
      tool = MapTool.select;
      final cells = cellsOfSel(s);
      if (rule) overlays.addAll([MapOverlay.arrivals, MapOverlay.areas]);
      if (cells.isNotEmpty) port.reveal(cells.map((c) => cellRect(c.$1, c.$2)).reduce((a, b) => a.expandToInclude(b)).inflate(kCell));
    }
    refresh();
  }

  void showCell(int x, int y) {
    view = MissionView.map;
    selected = sel('cells');
    marked = CellRect(x, y, x, y);
    port.reveal(cellRect(x, y).inflate(kCell * 2));
    refresh();
  }

  /// The record behind a selection.
  Rec recOf(Sel s) => switch (s.kind) {
        'waypoint' => rec.child('waypoint', prune: false),
        'speakers' || 'floods' => rec.child(s.kind).child(s.key, prune: false),
        'slot' => Rec(p, 'army$level/slot${s.index}', () => (p.armyMission!['army'] as List)[s.index] as Json),
        'reserve' => Rec.armyMission(p).child('reserve').child(s.key, prune: false),
        _ => s.key.isEmpty ? rec.at(s.kind, s.index) : rec.at(s.kind, s.index).part(s.key),
      };

  /// The cells of a selection on the map.
  List<(int, int)> cellsOfSel(Sel s) {
    if (s.kind == 'cells') return marked?.cells.toList() ?? const [];
    if (!p.isThere(mission, s)) return const [];
    for (final t in [...p.troopsOf(mission), ...p.arrivalsOf(mission)]) {
      if (t.sel == s) return t.cells;
    }
    if (s.kind == 'slot' || s.kind == 'reserve') return const [];
    final record = recOf(s).json;
    if (s.kind == 'floods') return [for (final wave in listOf(record['waves'])) ...cellsOf(wave)];
    if (record['type'] == 'at') {
      final rect = listOf(record['rect']).map(intOf).toList();
      return [...cellsOf(record['cells']), if (rect.length == 4) ...[(rect[0], rect[1]), (rect[2], rect[3])]];
    }
    if (record['type'] == 'tiles') return cellsOf(record['tiles']);
    return record['x'] is num ? [(intOf(record['x']), intOf(record['y']))] : const [];
  }

  // ----------------------------------------------------------------- tools

  void use(MapTool t) => update(() {
        tool = t;
        template = null;
        view = MissionView.map;
        drawing = null;
        if (t == MapTool.place && placing.isEmpty) placing = 'chest';
      });

  void takeStamp(TileStamp s) => update(() {
        stamp = s;
        if (!tool.paints || tool == MapTool.pick) tool = MapTool.brush;
      });

  void place(String what) => update(() {
        placing = what;
        template = null;
        tool = MapTool.place;
        view = MissionView.map;
      });

  void placeTemplate(PlacedTemplate t) => update(() {
        template = t;
        cutTemplate = false;
        tool = MapTool.place;
        view = MissionView.map;
      });

  /// Who or what the next click puts on a cell, named like [placing]: what the place tool holds, or who gets another cell by
  /// his form.
  String? get inHand {
    if (picking == null) return tool == MapTool.place ? placing : null;
    final s = chosen;
    if (s == null || !picking!.single) return null;
    final now = recOf(s);
    return switch (s.kind) { 'own_heroes' => 'hero:${now['hero']}', 'initial_enemies' => 'slot:${intOf(now['slot'])}', 'slot' => 'slot:${s.index}', _ => null };
  }

  String get placingName => nameOfPlaced(placing);

  /// The figure of who is named like [placing], null for a thing.
  PictureId? figureOf(String placing) => switch (placing.split(':').first) {
        'hero' => p.heroFigure(placing.substring(5)),
        'slot' => p.leaderFigure(p.leader(int.parse(placing.substring(5)))),
        'speaker' => p.heroFigure(CampaignEdits.speakerOf(int.parse(placing.substring(8))).substring(5)),
        _ => null,
      };

  String nameOfPlaced(String what) => switch (what.split(':').first) {
        'chest' => 'a chest',
        'waypoint' => 'the waypoint',
        'speaker' => CampaignEdits.speakerOf(int.parse(what.substring(8))).replaceFirst('hero:', ''),
        'slot' => p.slotName(int.parse(what.substring(5))),
        _ => p.whoName(what),
      };

  // ---------------------------------------------------------------- floods

  /// The flood that is drawn, the first one until another is chosen.
  String? get flood {
    final all = mapOf(mission['floods']);
    return all.containsKey(_flood) ? _flood : all.keys.firstOrNull;
  }

  int get wave {
    final waves = flood == null ? const [] : listOf(mapOf(mapOf(mission['floods'])[flood])['waves']);
    return waves.isEmpty ? 0 : _wave.clamp(0, waves.length - 1);
  }

  void editFlood(String id, [int wave = 0]) => update(() {
        _flood = id;
        _wave = wave;
        view = MissionView.map;
        selected = sel('floods', 0, id);
        tool = MapTool.flood;
      });

  void addFlood() {
    final name = p.freeFloodId(mission);
    rec.child('floods').set(name, <String, dynamic>{'waves': <dynamic>[<dynamic>[]], 'per_round': 0}, rebuild: true);
    editFlood(name);
  }

  // ------------------------------------------------------- choosing cells

  /// Lets the user choose cells for a field; the scene shows them until it is done.
  void pick(String title, List<(int, int)> now, void Function(List<(int, int)> cells) onDone, {bool single = false, bool numbered = false, int max = 999}) =>
      update(() {
        picking = CellPick(title, single ? [] : [...now], onDone, from: view, single: single, numbered: numbered, max: max);
        view = MissionView.map;
        if (now.isNotEmpty) port.reveal(now.map((c) => cellRect(c.$1, c.$2)).reduce((a, b) => a.expandToInclude(b)).inflate(kCell));
      });

  void endPick({bool take = true}) {
    final now = picking;
    if (now == null) return;
    picking = null;
    view = now.from;
    if (take) now.onDone(now.cells);
    refresh();
  }

  // ------------------------------------------------------------ the pointer

  void press(int x, int y) {
    _start = _last = (x, y);
    _way = null;
    _moved = false;
    if (picking != null) return _pickCell(x, y, first: true);
    if (tool == MapTool.select) return _choose(x, y);
    _work(x, y, first: true);
  }

  void drag(int x, int y) {
    if (_start == null || _last == (x, y)) return;
    final (lx, ly) = _last!;
    _last = (x, y);
    _moved = true;
    if (picking != null) return _pickCell(x, y, first: false);
    if (tool == MapTool.select) return _dragTo(x, y);
    // A quick stroke skips cells.
    for (final (cx, cy) in line(lx, ly, x, y)) {
      _work(cx, cy, first: false);
    }
  }

  void release({bool cancelled = false}) {
    final at = _last;
    final box = drawing;
    drawing = null;
    if (tool == MapTool.rectangle && box != null && !cancelled) {
      final r = CellRect.between(box.$1, box.$2);
      p.editGrid(level, (g) => g.stamp(r, stamp), name: 'Draw rectangle');
    }
    if (tool == MapTool.select && picking == null && !_moved && !cancelled && at != null) {
      // Another click on the same cell takes what lies below.
      final things = _thingsAt(at.$1, at.$2);
      if (_again && _clicked == at && things.length > 1) {
        selected = things[(things.indexOf(selected ?? things.first) + 1) % things.length];
      }
      _clicked = at;
    }
    _start = _last = null;
    _stroke++;
    p.endMerge();
    refresh();
  }

  List<Sel> _thingsAt(int x, int y) =>
      p.thingsAt(mission, x, y, arrivals: overlays.contains(MapOverlay.arrivals), areas: overlays.contains(MapOverlay.areas));

  void _choose(int x, int y) {
    final things = _thingsAt(x, y);
    _again = selected != null && things.contains(selected);
    if (!_again) {
      selected = things.firstOrNull ?? sel('cells');
      marked = things.isEmpty ? CellRect(x, y, x, y) : null;
    }
    refresh();
  }

  void _dragTo(int x, int y) {
    final s = selected;
    if (s == null) return;
    if (s.kind == 'cells') return update(() => marked = CellRect.between(_start!, (x, y)));
    if (!p.isThere(mission, s)) return;
    final (left, up) = _way ??= _shift(s);
    final (dx, dy) = moveBy(s, x - _start!.$1 + left, y - _start!.$2 + up, merge: 'move$_stroke');
    _way = (left - dx, up - dy);
  }

  /// From the cell of a record to the one its figure is shown on.
  (int, int) _shift(Sel s) {
    final at = p.cellOf(mission, s);
    final record = recOf(s);
    return at == null || record['x'] is! num ? (0, 0) : (at.$1 - intOf(record['x']), at.$2 - intOf(record['y']));
  }

  /// Chooses what is at a cell, whatever tool is in the hand: for the menu of the right button.
  void pointAt(int x, int y) {
    if (chosen?.kind == 'cells' && (marked?.contains(x, y) ?? false)) return;
    _choose(x, y);
  }

  /// Moves something with all its cells, no further than the edge of the map, and says how far.
  (int, int) moveBy(Sel s, int dx, int dy, {String? merge}) {
    final record = recOf(s);
    if (record['x'] is! num && cellsOf(record['cells']).isEmpty) return (0, 0);
    if (record['x'] is num) {
      final (x, y) = (intOf(record['x']), intOf(record['y']));
      dx = (x + dx).clamp(0, intOf(mission['width'])) - x;
      dy = (y + dy).clamp(0, intOf(mission['height'])) - y;
    }
    if (dx == 0 && dy == 0) return (0, 0);
    record.change((r) {
      if (r['x'] is num) {
        r['x'] = intOf(r['x']) + dx;
        r['y'] = intOf(r['y']) + dy;
      }
      for (final key in ['units', 'cells']) {
        if (r[key] != null) r[key] = cellList(cellsOf(r[key]).map((c) => (c.$1 + dx, c.$2 + dy)));
      }
    }, merge: merge, name: 'Move ${p.nameOf(mission, s)}');
    return (dx, dy);
  }

  /// The cells a brush covers.
  CellRect brushAt(int x, int y) {
    final (w, h) = stamp.tiles.length > 1 ? (stamp.width, stamp.height) : (brush, brush);
    final (left, top) = (x - (w - 1) ~/ 2, y - (h - 1) ~/ 2);
    return CellRect(left, top, left + w - 1, top + h - 1);
  }

  /// The cell a pattern starts at: a stroke goes on with the pattern where it began.
  (int, int) stampOrigin(int x, int y) {
    final from = _start == null ? brushAt(x, y) : brushAt(_start!.$1, _start!.$2);
    return (from.left, from.top);
  }

  void _work(int x, int y, {required bool first}) {
    final merge = 'stroke$_stroke';
    switch (tool) {
      case MapTool.brush:
        p.editGrid(level, (g) => g.stamp(brushAt(x, y), stamp, origin: stampOrigin(x, y)), merge: merge);
      case MapTool.rectangle:
        update(() => drawing = (_start!, (x, y)));
      case MapTool.fill:
        if (first) p.editGrid(level, (g) => g.fill(x, y, stamp.tiles.first), name: 'Fill area');
      case MapTool.pick:
        update(() => stamp = TileStamp.one(p.grid(level).tile(x, y)));
        if (first) tool = MapTool.brush;
      case MapTool.place:
        if (first) putDown(placing, x, y);
        tool = MapTool.select;
      case MapTool.closed:
        final cells = cellsOf(mission['closed_cells']);
        if (first) _adding = !cells.contains((x, y));
        final now = _adding ? {...cells, (x, y)}.toList() : cells.where((c) => c != (x, y)).toList();
        rec.change((r) => now.isEmpty ? r.remove('closed_cells') : r['closed_cells'] = cellList(now), merge: merge, name: 'Change closed cells');
      case MapTool.flood:
        _drawWave(x, y, first, merge);
      case MapTool.select:
        break;
    }
  }

  void _drawWave(int x, int y, bool first, String merge) {
    final id = flood;
    if (id == null) return;
    final record = rec.child('floods').child(id, prune: false);
    final waves = record.list('waves');
    if (waves.isEmpty) return;
    final now = wave;
    bool here(Object? c) => c is List && c[0] == x && c[1] == y;
    if (first) _adding = !listOf(waves[now]).any(here);
    record.change((f) {
      final cells = (f['waves'] as List)[now] as List;
      cells.removeWhere(here);
      if (_adding) cells.add(<dynamic>[x, y, stamp.tiles.first]);
    }, merge: merge, name: 'Draw flood');
  }

  void _pickCell(int x, int y, {required bool first}) {
    final now = picking!;
    if (now.single) {
      if (!first) return;
      now.cells.add((x, y));
      // What is left of this drag belongs to nothing.
      _start = _last = null;
      return endPick();
    }
    if (first) _adding = !now.cells.contains((x, y));
    update(() {
      if (!_adding) {
        now.cells.remove((x, y));
      } else if (!now.cells.contains((x, y)) && now.cells.length < now.max) {
        now.cells.add((x, y));
      }
    });
  }

  /// Puts something on the map, named like [placing]; who is there already moves.
  void putDown(String what, int x, int y) {
    void there(String list, String key, Object who) {
      final i = rec.list(list).indexWhere((e) => (e[key] ?? 0) == who);
      final name = 'Place ${nameOfPlaced(what)}';
      if (i < 0) {
        rec.add(list, <String, dynamic>{key: who, 'x': x, 'y': y}, name: name);
      } else {
        final r = rec.at(list, i);
        final (dx, dy) = (x - intOf(r['x']), y - intOf(r['y']));
        r.change((e) {
          if (e['units'] != null) e['units'] = cellList(cellsOf(e['units']).map((c) => (c.$1 + dx, c.$2 + dy)));
          e
            ..remove('cells')
            ..['x'] = x
            ..['y'] = y;
        }, name: name);
      }
      selected = sel(list, i < 0 ? rec.list(list).length - 1 : i);
    }

    if (what == 'chest') {
      rec.add('chests', <String, dynamic>{'x': x, 'y': y, 'gold': 100}, name: 'Place chest');
      selected = sel('chests', rec.list('chests').length - 1);
    } else if (what == 'waypoint') {
      rec.set('waypoint', <String, dynamic>{'x': x, 'y': y});
      selected = sel('waypoint');
    } else if (what.startsWith('hero:')) {
      there('own_heroes', 'hero', what.substring(5));
    } else if (what.startsWith('slot:')) {
      if (p.leader(int.parse(what.substring(5))) == null) return;
      there('initial_enemies', 'slot', int.parse(what.substring(5)));
    } else if (what.startsWith('speaker:')) {
      final id = what.substring(8);
      final hero = CampaignEdits.speakerOf(int.parse(id)).substring(5);
      final figure = p.heroFigure(hero);
      rec.child('speakers').set(id, <String, dynamic>{
        ...mapOf(mapOf(mission['speakers'])[id]),
        'x': x,
        'y': y,
        if (!mapOf(mission['speakers']).containsKey(id)) ...{'sheet': figure.group, 'row': figure.number},
      });
      selected = sel('speakers', 0, id);
    }
    marked = null;
    refresh();
  }

  // ------------------------------------------------- copy, paste and delete

  /// What a copy of something is; null for what there is only once.
  Copied? _clipOf(Sel s) {
    Copied of(String kind, Object value) => (kind: kind, value: deepCopy(value)!, from: p.file);
    if (s.kind == 'cells') return marked == null ? null : (kind: 'tiles', value: p.grid(level).cut(marked!), from: p.file);
    if (kRuleLists.contains(s.kind)) return s.key.startsWith('do/') ? of('action', recOf(s).json) : of('rule', recOf(sel(s.kind, s.index)).json);
    if (s.kind == 'chests') return of('chest', recOf(s).json);
    final leader = _leaderOf(s);
    return leader == null ? null : of('leader', leader);
  }

  bool get canCopy {
    final s = chosen;
    return s != null && (s.kind == 'cells' || kRuleLists.contains(s.kind) || s.kind == 'chests' || _leaderOf(s) != null);
  }

  /// Tiles are painted, not duplicated.
  bool get canDuplicate => canCopy && chosen!.kind != 'cells';

  void copy() {
    if (canCopy) update(() => clip = _clipOf(chosen!));
  }

  Json? _leaderOf(Sel s) => switch (s.kind) {
        'slot' => p.leader(s.index),
        'initial_enemies' => p.leader(intOf(recOf(s)['slot'])),
        'reserve' => recOf(s).json,
        _ => null,
      };

  /// What was copied has a place in the view that is shown: on the map or among the events.
  bool get canPaste => switch (clip?.kind) {
        'tiles' || 'chest' || 'leader' => view == MissionView.map,
        'rule' => view == MissionView.events,
        'action' => view == MissionView.events && chosen?.kind == 'events',
        _ => false,
      };

  /// Puts in what was copied, with what it names in the campaign it comes from; the user decides about what has no
  /// place here.
  Future<void> paste(BuildContext context) async {
    final c = clip;
    if (c == null || !canPaste) return;
    if (c.kind == 'tiles') return takeStamp(c.value as TileStamp);
    final at = hover.value;
    final answers = await reviewTransfer(context, c.from, 'Paste ${c.kind}', (t) => t.take(c.value as Json));
    if (answers != null && canPaste) _insert(c, at: at, answers: answers);
  }

  /// [at] is the cell for something that stands on the map.
  void _insert(Copied c, {(int, int)? at, String verb = 'Paste', Map<String, String> answers = const {}}) {
    final record = c.value as Json;
    p.edit(() {
      switch (c.kind) {
        case 'chest':
          final (x, y) = at ?? (3, 3);
          rec.add('chests', <String, dynamic>{...p.adopted(record, c.from, answers), 'x': x, 'y': y});
          selected = sel('chests', rec.list('chests').length - 1);
        case 'rule':
          // A victory or defeat has no actions: an event with some stays one.
          final list = kRuleLists.contains(selected?.kind) && listOf(record['do']).isEmpty ? selected!.kind : 'events';
          final rule = p.adopted(record, c.from, answers);
          if (list == 'events') {
            rule['id'] = p.freeEventId(mission);
            rule.putIfAbsent('do', () => <dynamic>[]);
            rule.putIfAbsent('at', () => 'round');
          } else {
            rule.removeWhere((key, _) => const ['id', 'do', 'name', 'times'].contains(key));
          }
          rec.add(list, rule);
          selected = sel(list, rec.list(list).length - 1);
        case 'action':
          final event = rec.at('events', selected!.index);
          event.add('do', p.adopted(record, c.from, answers));
          selected = sel('events', selected!.index, 'do/${event.list('do').length - 1}');
        case 'leader':
          final free = [for (var i = 0; i < kEnemySlots; i++) i].where((i) => p.leader(i) == null).firstOrNull;
          if (free == null) {
            selected = sel('reserve', 0, p.addReserve(record, from: c.from, answers: answers));
          } else {
            p.setLeader(free, record, from: c.from, answers: answers);
            selected = sel('slot', free);
          }
      }
    }, rebuild: true, name: '$verb ${c.kind}');
    refresh();
  }

  bool get canDelete => chosen != null && chosen!.kind != 'cells' && !(chosen!.key.startsWith('if'));

  /// Removes what is selected. A leader who stands on the map only leaves the map; his record stays in his slot.
  void delete() {
    final s = chosen;
    if (s == null || !canDelete) return;
    final name = 'Delete ${p.nameOf(mission, s)}';
    switch (s.kind) {
      case 'waypoint':
        rec.set('waypoint', null);
      case 'speakers' || 'floods':
        rec.child(s.kind).change((r) => r.remove(s.key), rebuild: true, name: name);
      case 'reserve':
        Rec.armyMission(p).child('reserve').change((r) => r.remove(s.key), rebuild: true, name: name);
      case 'slot':
        if (p.leader(s.index) != null) p.setLeader(s.index, null);
      case 'initial_enemies':
        final slot = intOf(recOf(s)['slot']);
        rec.removeAt(s.kind, s.index, name: name);
        return select(sel('slot', slot));
      case _ when s.key.startsWith('do/'):
        final i = int.parse(s.key.substring(3));
        rec.at(s.kind, s.index).removeAt('do', i, name: 'Delete action');
        return select(sel(s.kind, s.index));
      default:
        rec.removeAt(s.kind, s.index, name: name);
        if (kRuleLists.contains(s.kind) && rec.list(s.kind).isNotEmpty) return select(sel(s.kind, (s.index - 1).clamp(0, 999)));
    }
    select(null);
  }

  /// A copy of the chosen rule or action behind it, of a chest beside it, of a leader in the next free slot. What was
  /// copied before stays copied.
  void duplicate() {
    final s = chosen;
    if (s == null || !canDuplicate) return;
    if (s.key.startsWith('do/')) {
      final event = rec.at(s.kind, s.index);
      final i = int.parse(s.key.substring(3));
      event.change((e) => (e['do'] as List).insert(i + 1, deepCopy((e['do'] as List)[i])), rebuild: true, name: 'Duplicate action');
      return select(sel(s.kind, s.index, 'do/${i + 1}'));
    }
    if (kRuleLists.contains(s.kind)) {
      final copy = deepCopy(rec.at(s.kind, s.index).json) as Json;
      if (s.kind == 'events') copy['id'] = p.freeEventId(mission);
      rec.change((m) => (m[s.kind] as List).insert(s.index + 1, copy), rebuild: true, name: 'Duplicate rule');
      return select(sel(s.kind, s.index + 1));
    }
    final record = recOf(s);
    _insert(_clipOf(s)!, at: s.kind == 'chests' ? ((intOf(record['x']) + 1).clamp(0, intOf(mission['width'])), intOf(record['y'])) : null, verb: 'Duplicate');
  }

  void addRule(String list) {
    rec.add(
        list,
        list == 'events'
            ? <String, dynamic>{'id': p.freeEventId(mission), 'at': 'round', 'if': newCondition('round'), 'do': <dynamic>[]}
            : <String, dynamic>{'if': newCondition(list == 'victory' ? 'enemies_gone' : 'round')},
        name: 'Add ${list == 'events' ? 'event' : list}');
    view = MissionView.events;
    selected = sel(list, rec.list(list).length - 1);
    refresh();
  }

  void escape() {
    if (picking != null) return endPick(take: false);
    if (drawing != null) return update(() => drawing = null);
    if (tool != MapTool.select && view == MissionView.map) return use(MapTool.select);
    if (selected?.key.isNotEmpty ?? false) return select(sel(selected!.kind, selected!.index));
    select(null);
  }

  // -------------------------------------------------------------- commands

  @override
  List<Command> commands(BuildContext context) {
    final onMap = view == MissionView.map;
    SingleActivator plain(LogicalKeyboardKey k) => SingleActivator(k);
    return [
      for (final (i, v) in MissionView.values.indexed)
        Command('Mission', v.label, () => turnTo(v),
            icon: v.icon, checked: view == v, key: SingleActivator([LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3, LogicalKeyboardKey.digit4, LogicalKeyboardKey.digit5][i], alt: true)),
      Command('Edit', 'Copy', canCopy ? copy : null, icon: Icons.copy, key: const SingleActivator(LogicalKeyboardKey.keyC, control: true), group: 2),
      Command('Edit', 'Paste', canPaste ? () => paste(context) : null, icon: Icons.paste, key: const SingleActivator(LogicalKeyboardKey.keyV, control: true), group: 2),
      Command('Edit', 'Duplicate', canDuplicate ? duplicate : null,
          icon: Icons.control_point_duplicate, key: const SingleActivator(LogicalKeyboardKey.keyD, control: true), group: 2),
      Command('Edit', 'Delete', canDelete ? delete : null, icon: Icons.delete_outline, key: plain(LogicalKeyboardKey.delete), group: 2),
      Command('Edit', 'Cancel or deselect', escape, key: plain(LogicalKeyboardKey.escape), group: 2),
      if (picking != null) Command('Edit', 'Use the chosen cells', endPick, key: plain(LogicalKeyboardKey.enter), group: 2),
      for (final t in MapTool.values)
        Command('Mission', t.label, onMap ? () => use(t) : null, icon: t.icon, key: plain(t.key), checked: tool == t && onMap, group: 1),
      for (final (key, dx, dy) in const [
        (LogicalKeyboardKey.arrowLeft, -1, 0),
        (LogicalKeyboardKey.arrowRight, 1, 0),
        (LogicalKeyboardKey.arrowUp, 0, -1),
        (LogicalKeyboardKey.arrowDown, 0, 1),
      ])
        if (onMap && chosen != null && chosen!.kind != 'cells')
          Command('', 'Move ${key.keyLabel}', () => moveBy(chosen!, dx, dy, merge: 'nudge'), key: plain(key)),
      if (onMap) ...[
        for (final o in MapOverlay.values)
          Command('View', o.label, () => update(() => overlays.contains(o) ? overlays.remove(o) : overlays.add(o)),
              checked: overlays.contains(o), key: o == MapOverlay.grid ? plain(LogicalKeyboardKey.keyG) : null, group: 3),
        Command('View', 'Zoom in', port.zoomIn, icon: Icons.zoom_in, key: plain(LogicalKeyboardKey.equal), group: 4),
        Command('View', 'Zoom out', port.zoomOut, icon: Icons.zoom_out, key: plain(LogicalKeyboardKey.minus), group: 4),
        Command('View', 'Actual size', () => port.zoomTo(1), key: plain(LogicalKeyboardKey.digit1), group: 4),
        Command('View', 'Whole map', port.fit, icon: Icons.fit_screen_outlined, key: plain(LogicalKeyboardKey.digit0), group: 4),
      ],
    ];
  }

  @override
  void dispose() {
    port.dispose();
    hover.dispose();
    super.dispose();
  }
}

List<dynamic> cellList(Iterable<(int, int)> cells) => <dynamic>[for (final (x, y) in cells) <dynamic>[x, y]];

/// The cells of a straight line, without its first one unless it is the only one.
List<(int, int)> line(int x0, int y0, int x1, int y1) {
  final steps = [(x1 - x0).abs(), (y1 - y0).abs()].reduce((a, b) => a > b ? a : b);
  return [
    for (var i = 1; i <= steps; i++) (x0 + ((x1 - x0) * i / steps).round(), y0 + ((y1 - y0) * i / steps).round()),
    if (steps == 0) (x1, y1),
  ];
}
