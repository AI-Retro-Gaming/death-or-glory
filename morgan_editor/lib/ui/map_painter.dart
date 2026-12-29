import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../models/own_templates.dart';
import 'pictures.dart';
import 'studio.dart';
import 'theme.dart';

const double kCell = 24;

/// What can be shown over the tiles of a map.
enum MapOverlay {
  grid('Grid'),
  border('Hidden border'),
  closed('Closed cells'),
  arrivals('Reinforcements'),
  areas('Event areas'),
  targets('Targets'),
  sight('Sight of the selected leader');

  final String label;
  const MapOverlay(this.label);
}

/// What is drawn over the tiles of a map.
class MapLayers {
  final Set<MapOverlay> shown;

  /// What is chosen, with a frame around its cells.
  final Sel? selected;

  /// The flood to show, with the number of the wave on each of its cells.
  final String? flood;
  final CellRect? box;
  final List<(int, int)> marked;

  /// Shows the order of the marked cells.
  final bool numbered;

  /// Numbers of every fifth column and row in the border row and column.
  final bool coordinates;

  /// Movement type whose way is shown: cells nobody can enter that way are red.
  final int? passable;

  /// Cells that differ from an earlier version, and with [before] the tiles they had then.
  final List<(int, int)> changed;
  final TileGrid? before;

  const MapLayers({
    this.shown = const {},
    this.selected,
    this.flood,
    this.box,
    this.marked = const [],
    this.numbered = false,
    this.coordinates = false,
    this.passable,
    this.changed = const [],
    this.before,
  });

  /// Only what the game shows.
  static const plain = MapLayers();

  /// What the game shows, with the lines and numbers of the cells.
  static const numberedCells = MapLayers(shown: {MapOverlay.grid}, coordinates: true);
}

Size mapSize(Json mission) => Size((intOf(mission['width']) + 1) * kCell, (intOf(mission['height']) + 1) * kCell);

Rect cellRect(int x, int y) => Rect.fromLTWH(x * kCell, y * kCell, kCell, kCell);

Color sideColor(int side) => switch (side) { 0 => const Color(0xFFFFD84A), 1 => const Color(0xFF58A8FF), 3 => const Color(0xFFD884FF), _ => const Color(0xFFFF4A3A) };

/// Draws a map with its placements, [kCell] per cell.
class MapPainting {
  final StudioProject p;
  final GameAssets assets;
  final Json m;
  final MapLayers layers;
  final Canvas canvas;

  /// How much larger the canvas is shown: words keep their size, and stay in the part of it that can be [seen].
  final double zoom;
  final Rect? seen;
  late final TileGrid _grid = p.grid(intOf(m['level']));

  MapPainting(this.p, this.assets, this.m, this.layers, this.canvas, {this.zoom = 1, this.seen});

  /// Everything, from the ground to the marks.
  void paint() {
    ground();
    over();
  }

  /// The tiles, only those in [shown] if it is given.
  void ground({Rect? shown}) {
    final set = intOf(m['tile_set'], 1);
    final part = shown == null ? null : Rect.fromLTRB(shown.left / kCell, shown.top / kCell, shown.right / kCell, shown.bottom / kCell);
    final (x0, y0) = (part == null ? 0 : math.max(0, part.left.floor()), part == null ? 0 : math.max(0, part.top.floor()));
    final (x1, y1) = (part == null ? _grid.width : math.min(_grid.width, part.right.floor()), part == null ? _grid.height : math.min(_grid.height, part.bottom.floor()));
    final cuts = <int, Cut>{};
    for (var y = y0; y <= y1; y++) {
      for (var x = x0; x <= x1; x++) {
        final tile = _grid.tile(x, y);
        paintCut(canvas, cuts[tile] ??= assets.tilePicture(set, tile), cellRect(x, y));
      }
    }
  }

  /// What the layers show above the ground.
  void over() {
    bool on(MapOverlay o) => layers.shown.contains(o);
    final chosen = layers.selected;
    if (layers.changed.isNotEmpty) _changes();
    if (layers.passable != null) _impassable(layers.passable!);
    if (on(MapOverlay.grid)) _lines();
    if (on(MapOverlay.border)) _border();
    if (on(MapOverlay.areas)) _areas();
    if (on(MapOverlay.closed)) _closed();
    if (layers.flood != null) _flood(layers.flood!);
    for (final c in listOf(m['chests'])) {
      paintCut(canvas, assets.chest, cellRect(intOf(c['x']), intOf(c['y'])).deflate(2));
      if (layers.shown.isNotEmpty) _frame(cellRect(intOf(c['x']), intOf(c['y'])), Tone.warn);
    }
    if (m['waypoint'] != null) _flag(cellRect(intOf(m['waypoint']['x']), intOf(m['waypoint']['y'])));
    if (on(MapOverlay.sight) && chosen != null) _sight(chosen);
    if (layers.shown.length > 1) _speakers();
    if (on(MapOverlay.arrivals)) p.arrivalsOf(m).forEach(_troop);
    p.troopsOf(m).forEach(_troop);
    if (on(MapOverlay.targets)) _targets();
    if (chosen != null) _selection(chosen);
    if (layers.box case final box?) {
      final r = cellRect(box.left, box.top).expandToInclude(cellRect(box.right, box.bottom));
      canvas.drawRect(r, Paint()..color = Tone.sky.withAlpha(50));
      _frame(r, Tone.sky, width: 2);
    }
    for (final (i, (x, y)) in layers.marked.indexed) {
      canvas.drawRect(cellRect(x, y), Paint()..color = Tone.leaf.withAlpha(90));
      _frame(cellRect(x, y), Tone.leafText);
      if (layers.numbered) _text('${i + 1}', cellRect(x, y).center, Colors.white);
    }
    if (layers.coordinates) _coordinates();
  }

  void _changes() {
    final set = intOf(m['tile_set'], 1);
    for (final (x, y) in layers.changed) {
      if (layers.before case final before?) paintCut(canvas, assets.tilePicture(set, before.tile(x, y)), cellRect(x, y));
      _frame(cellRect(x, y), Tone.warn, width: 1.5);
    }
  }

  /// The frame around what is chosen, set off from every ground by a dark line; the cells of its units are tinted.
  void _selection(Sel s) {
    if (p.roomOf(m, s) case final room?) return formation(room);
    for (final t in [...p.troopsOf(m), ...p.arrivalsOf(m)].where((t) => t.sel == s)) {
      final area = s.kind == 'events' ? cellsOf(mapOf(partOf(listOf(m[s.kind])[s.index] as Json, s.key))['cells']) : const <(int, int)>[];
      return formation((cells: t.cells, blocked: const {}, spare: {...area}..removeAll(t.cells), units: t.cells.length - 1, left: 0, bad: 0, whenFull: false));
    }
    if (kRuleLists.contains(s.kind)) {
      final part = s.key.isEmpty ? null : mapOf(partOf(listOf(m[s.kind])[s.index] as Json, s.key));
      if (part == null) return;
      if (part['type'] == 'at') return _area(part, Tone.sky, 90);
      if (part['type'] == 'tiles') return cellsOf(part['tiles']).forEach((c) => _frame(cellRect(c.$1, c.$2), Tone.sky, width: 2));
      if (part['x'] is num) _frame(cellRect(intOf(part['x']), intOf(part['y'])), Tone.sky, width: 2.5);
      return;
    }
    final spec = switch (s.kind) {
      'chests' => mapOf(listOf(m['chests']).elementAtOrNull(s.index)),
      'waypoint' => mapOf(m['waypoint']),
      'speakers' => mapOf(mapOf(m['speakers'])[s.key]),
      _ => const <String, dynamic>{},
    };
    if (spec['x'] is num) _frame(cellRect(intOf(spec['x']), intOf(spec['y'])), Tone.sky, width: 2.5);
  }

  /// The cells of a leader and his units, set off from every ground; crossed out where one of them finds no place. The spare
  /// cells of an area are only dotted.
  void formation(Room room) {
    for (final (x, y) in room.spare) {
      canvas.drawCircle(cellRect(x, y).center, 3.5, Paint()..color = const Color(0x99000000));
      canvas.drawCircle(cellRect(x, y).center, 2.5, Paint()..color = Tone.sky);
    }
    for (final (x, y) in room.cells.skip(1)) {
      canvas.drawRect(cellRect(x, y), Paint()..color = Tone.sky.withAlpha(60));
      _frame(cellRect(x, y), Tone.sky.withAlpha(200), width: 1);
    }
    room.blocked.forEach(_cross);
    if (room.cells.isEmpty) return;
    final (x, y) = room.cells.first;
    _frame(cellRect(x, y).inflate(3), const Color(0xE6000000), width: 1.5);
    _frame(cellRect(x, y).inflate(2), Tone.sky, width: 2.5);
    final words = [
      if (room.whenFull) 'here once the squads are full',
      if (room.left > 0) '${room.units - room.left} of ${room.units} units fit',
      if (room.bad > 0) '${room.bad} of ${room.units} units on ground they cannot use',
    ];
    if (words.isNotEmpty) _label(words.join(', '), cellRect(x, y));
  }

  /// The places a template speaks of when it is put on a cell: its areas in outline, its figures as they will stand.
  /// Red is what is not on the map, crossed out where nobody can stand.
  void places(TemplateShape shape, (int, int) at) {
    final cells = shape.cellsAt(at).toSet();
    for (final (x, y) in cells) {
      final color = _grid.contains(x, y) ? Tone.sky : Tone.bad;
      final r = cellRect(x, y);
      canvas.drawRect(r, Paint()..color = color.withAlpha(50));
      final pen = Paint()
        ..color = color
        ..strokeWidth = 2;
      for (final (beside, from, to) in [((x, y - 1), r.topLeft, r.topRight), ((x, y + 1), r.bottomLeft, r.bottomRight), ((x - 1, y), r.topLeft, r.bottomLeft), ((x + 1, y), r.topRight, r.bottomRight)]) {
        if (!cells.contains(beside)) canvas.drawLine(from, to, pen);
      }
    }
    final blocked = shape.blockedAt(at, p, m);
    for (final t in shape.troops) {
      for (final (i, cell) in t.cells.indexed) {
        final (x, y) = shape.moved(cell, at);
        final picture = i == 0 ? t.lead : t.unit;
        final cut = picture == null ? null : assets.cut(picture);
        if (cut != null && cut.exists) {
          paintCut(canvas, cut, cellRect(x, y), tint: const Color(0xA6FFFFFF));
        } else {
          canvas.drawCircle(cellRect(x, y).center, i == 0 ? 8 : 5, Paint()..color = Tone.sky.withAlpha(166));
        }
        blocked.contains((x, y)) ? _cross((x, y)) : _frame(cellRect(x, y), Tone.sky, width: i == 0 ? 2 : 1);
      }
    }
    for (final y in shape.rowsAt(at)) {
      canvas.drawRect(Rect.fromLTWH(0, y * kCell, mapSize(m).width, 2), Paint()..color = y >= 0 && y <= _grid.height ? Tone.sky : Tone.bad);
    }
    _frame(cellRect(at.$1, at.$2), Colors.white, width: 2);
  }

  /// Hatched both ways in red.
  void _cross((int, int) cell) {
    final r = cellRect(cell.$1, cell.$2);
    final pen = Paint()
      ..color = Tone.bad.withAlpha(190)
      ..strokeWidth = 1;
    canvas.save();
    canvas.clipRect(r);
    for (var d = 6.0; d < kCell * 2; d += 6) {
      canvas.drawLine(r.topLeft + Offset(d, 0), r.topLeft + Offset(0, d), pen);
      canvas.drawLine(r.topRight + Offset(-d, 0), r.topRight + Offset(0, d), pen);
    }
    canvas.restore();
    _frame(r, Tone.bad, width: 1);
  }

  /// Words beside [what], on the side that has room for them.
  void _label(String text, Rect what) {
    final t = TextPainter(text: TextSpan(text: text, style: TextStyle(color: Colors.white, fontSize: 12 / zoom, fontWeight: FontWeight.w500)), textDirection: TextDirection.ltr)..layout();
    var at = what.topRight + Offset(8 / zoom, -10 / zoom);
    if (seen case final seen?) {
      if (at.dx + t.width + 8 / zoom > seen.right) at = Offset(what.left - t.width - 8 / zoom, at.dy);
      at = Offset(math.max(at.dx, seen.left + 8 / zoom), at.dy.clamp(seen.top + 6 / zoom, math.max(seen.top + 6 / zoom, seen.bottom - t.height - 6 / zoom)));
    }
    final box = Rect.fromLTRB(at.dx - 5 / zoom, at.dy - 3 / zoom, at.dx + t.width + 5 / zoom, at.dy + t.height + 3 / zoom);
    canvas.drawRRect(RRect.fromRectAndRadius(box, Radius.circular(3 / zoom)), Paint()..color = const Color(0xE0201F1D));
    t.paint(canvas, at);
  }

  /// Where conditions look for somebody, each with the number of its event.
  void _areas() {
    for (final (s, c) in p.areasOf(m)) {
      _area(c, s.kind == 'events' ? const Color(0xFFD9A8FF) : (s.kind == 'victory' ? Tone.leafText : Tone.bad), 45);
      final first = cellsOf(c['cells']).firstOrNull ?? (c['rect'] == null ? null : (intOf(c['rect'][0]), intOf(c['rect'][1])));
      if (first != null) _text('${s.kind == 'events' ? 'E' : (s.kind == 'victory' ? 'V' : 'D')}${s.index + 1}', cellRect(first.$1, first.$2).center, Colors.white);
    }
  }

  void _area(Json c, Color colour, int alpha) {
    final fill = Paint()..color = colour.withAlpha(alpha);
    for (final (x, y) in cellsOf(c['cells'])) {
      canvas.drawRect(cellRect(x, y), fill);
      _frame(cellRect(x, y), colour.withAlpha(180), width: 1);
    }
    void box(num x0, num y0, num x1, num y1) {
      final (right, bottom) = (math.min<num>(x1, _grid.width - 1), math.min<num>(y1, _grid.height - 1));
      if (right < x0 || bottom < y0) return;
      final r = Rect.fromLTRB(x0 * kCell, y0 * kCell, (right + 1) * kCell, (bottom + 1) * kCell);
      canvas.drawRect(r, fill);
      _frame(r, colour.withAlpha(180));
    }

    final rect = listOf(c['rect']).map(intOf).toList();
    if (rect.length == 4) box(rect[0], rect[1], rect[2], rect[3]);
    if (c['north_of'] != null) box(0, 0, _grid.width, intOf(c['north_of']) - 1);
    if (c['south_of'] != null) box(0, intOf(c['south_of']) + 1, _grid.width, _grid.height);
  }

  void _speakers() {
    for (final s in mapOf(m['speakers']).values.map(mapOf)) {
      final r = cellRect(intOf(s['x']), intOf(s['y']));
      paintCut(canvas, assets.figure('${s['sheet']}', intOf(s['row'])), Rect.fromLTWH(r.left + 4, r.top + 2, 16, 16), tint: const Color(0x90FFFFFF));
      _text('…', r.topRight + const Offset(-6, 2), Colors.white);
    }
  }

  void _impassable(int moveType) {
    final red = Paint()..color = const Color(0x70E03020);
    final green = Paint()..color = const Color(0x3077BD0E);
    final costs = <int, int>{};
    for (var y = 0; y < _grid.height; y++) {
      for (var x = 0; x < _grid.width; x++) {
        final tile = _grid.tile(x, y);
        final cost = costs[tile] ??= p.moveCost(m, tile, moveType);
        if (cost >= kImpassable) {
          canvas.drawRect(cellRect(x, y), red);
        } else if (cost <= 256) {
          canvas.drawRect(cellRect(x, y), green);
        }
      }
    }
  }

  void _coordinates() {
    final shade = Paint()..color = const Color(0xB0000000);
    for (var x = 5; x <= _grid.width; x += 5) {
      canvas.drawRect(cellRect(x, 0), shade);
      _text('$x', cellRect(x, 0).center, Colors.white);
    }
    for (var y = 5; y <= _grid.height; y += 5) {
      canvas.drawRect(cellRect(0, y), shade);
      _text('$y', cellRect(0, y).center, Colors.white);
    }
    canvas.drawRect(cellRect(0, 0), shade);
    _text('0', cellRect(0, 0).center, Colors.white);
  }

  void _frame(Rect r, Color c, {double width = 1.5}) => canvas.drawRect(
      r.deflate(width / 2),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = width
        ..color = c);

  void _text(String text, Offset center, Color color) {
    final t = TextPainter(
      text: TextSpan(text: text, style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.bold, shadows: const [Shadow(blurRadius: 2)])),
      textDirection: TextDirection.ltr,
    )..layout();
    t.paint(canvas, center - Offset(t.width / 2, t.height / 2));
  }

  void _lines() {
    final pen = Paint()..color = const Color(0x28FFFFFF);
    final size = mapSize(m);
    for (var x = 0.0; x <= size.width; x += kCell) {
      canvas.drawLine(Offset(x, 0), Offset(x, size.height), pen);
    }
    for (var y = 0.0; y <= size.height; y += kCell) {
      canvas.drawLine(Offset(0, y), Offset(size.width, y), pen);
    }
  }

  /// Dark: not shown by the game. Hatched: shown, but nobody can stand there.
  void _border() {
    final size = mapSize(m);
    final hidden = Paint()..color = const Color(0xA0000000);
    canvas.drawRect(Rect.fromLTWH(0, 0, size.width, kCell), hidden);
    canvas.drawRect(Rect.fromLTWH(0, kCell, kCell, size.height - kCell), hidden);
    final pen = Paint()..color = const Color(0x60FFFFFF);
    final edge = Path()
      ..addRect(Rect.fromLTWH(size.width - kCell, kCell, kCell, size.height - kCell))
      ..addRect(Rect.fromLTWH(kCell, size.height - kCell, size.width - 2 * kCell, kCell));
    canvas.save();
    canvas.clipPath(edge);
    for (var d = 0.0; d < size.width + size.height; d += 8) {
      canvas.drawLine(Offset(d, 0), Offset(d - size.height, size.height), pen);
    }
    canvas.restore();
  }

  void _closed() {
    final pen = Paint()
      ..color = Tone.bad
      ..strokeWidth = 2;
    for (final (x, y) in cellsOf(m['closed_cells'])) {
      final r = cellRect(x, y).deflate(5);
      canvas.drawLine(r.topLeft, r.bottomRight, pen);
      canvas.drawLine(r.topRight, r.bottomLeft, pen);
    }
  }

  void _flood(String id) {
    for (final (i, wave) in listOf(mapOf(mapOf(m['floods'])[id])['waves']).indexed) {
      for (final cell in listOf(wave)) {
        final r = cellRect(intOf(cell[0]), intOf(cell[1]));
        paintCut(canvas, assets.tilePicture(intOf(m['tile_set'], 1), intOf(cell[2])), r);
        canvas.drawRect(r, Paint()..color = const Color(0x3858A8FF));
        _text('${i + 1}', r.center, Colors.white);
      }
    }
  }

  void _flag(Rect r) {
    canvas.drawLine(r.topLeft + const Offset(7, 3), r.bottomLeft + const Offset(7, -3), Paint()..color = Colors.white..strokeWidth = 2);
    canvas.drawPath(
        Path()..addPolygon([r.topLeft + const Offset(8, 3), r.topLeft + const Offset(19, 7), r.topLeft + const Offset(8, 12)], true), Paint()..color = Tone.leaf);
  }

  void _figure(Cut cut, int x, int y, int side, {bool leader = false, int alpha = 255}) {
    // The figures are small and full of colours like the ground: the cell says where one stands and whose it is.
    final r = cellRect(x, y);
    final tone = sideColor(side);
    canvas.drawRect(r.deflate(1), Paint()..color = tone.withAlpha((leader ? 90 : 45) * alpha ~/ 255));
    paintCut(canvas, cut, Rect.fromLTWH(r.left + 4, r.top + 4, 16, 16), tint: alpha == 255 ? null : Color.fromARGB(alpha, 255, 255, 255));
    _frame(r.deflate(1), tone.withAlpha((leader ? 255 : 110) * alpha ~/ 255), width: leader ? 1.5 : 1);
  }

  void _troop(Troop t) {
    final (lead, unit) = (assets.cut(t.lead), assets.cut(t.unit));
    for (final (i, (x, y)) in t.cells.indexed) {
      if (_grid.contains(x, y)) _figure(i == 0 ? lead : unit, x, y, t.side, leader: i == 0, alpha: t.later ? 120 : 255);
    }
  }

  /// Where a leader stands at the start, null when he comes later.
  (int, int)? _place(String who) {
    final spec = who.startsWith('hero:')
        ? listOf(m['own_heroes']).where((h) => h['hero'] == who.substring(5)).firstOrNull
        : listOf(m['initial_enemies']).where((e) => 'slot:${e['slot']}' == who).firstOrNull;
    return spec == null ? null : placementCells(spec as Json, 0).first;
  }

  void _targets() {
    final targets = listOf(m['enemy_targets']);
    for (final e in listOf(m['initial_enemies'])) {
      final slot = intOf(e['slot']);
      final from = _place('slot:$slot');
      final target = slot < targets.length ? '${targets[slot]}' : 'raven';
      final to = switch (target) {
        'raven' => _place('hero:Raven'),
        'waypoint' => m['waypoint'] == null ? null : (intOf(m['waypoint']['x']), intOf(m['waypoint']['y'])),
        'self' || 'hold' || '' => null,
        _ => _place(target),
      };
      if (from != null && to != null && from != to) _arrow(cellRect(from.$1, from.$2).center, cellRect(to.$1, to.$2).center);
    }
  }

  void _arrow(Offset a, Offset b) {
    final pen = Paint()
      ..color = Tone.sky
      ..strokeWidth = 2;
    final d = (b - a) / (b - a).distance;
    final side = Offset(-d.dy, d.dx);
    canvas.drawLine(a, b, pen);
    canvas.drawPath(Path()..addPolygon([b, b - d * 12 + side * 5, b - d * 12 - side * 5], true), Paint()..color = Tone.sky);
  }

  /// The cells on which a leader of the computer notices his opponents.
  void _sight(Sel s) {
    if (s.kind != 'initial_enemies' && s.kind != 'own_heroes') return;
    final spec = listOf(m[s.kind]).elementAtOrNull(s.index) as Json?;
    if (spec == null || (s.kind == 'own_heroes' && intOf(spec['faction']) == 0)) return;
    final l = s.kind == 'own_heroes' ? p.hero('${spec['hero']}') : p.leaderOf(m, intOf(spec['slot']));
    final at = placementCells(spec, 0).first;
    if (l == null) return;
    final radius = sightOf(l);
    for (var dy = -radius; dy <= radius; dy++) {
      for (var dx = -(radius - dy.abs()); dx <= radius - dy.abs(); dx++) {
        if (_grid.isField(at.$1 + dx, at.$2 + dy)) {
          canvas.drawRect(cellRect(at.$1 + dx, at.$2 + dy), Paint()..color = const Color(0x289CCBEA));
        }
      }
    }
  }
}

/// How far a leader the computer moves sees: 2 x rank + BW - 1, a guard (mode 3) 8.
int sightOf(Json leader) => intOf(leader['bb_or_ai']) == 3 ? 8 : 2 * intOf(leader['rank'], 1) + intOf(leader['bw']) - 1;

/// A picture of a map as the editor holds it.
Future<Uint8List> renderMap(StudioProject p, GameAssets assets, Json mission, {MapLayers layers = MapLayers.plain}) {
  final size = mapSize(mission);
  return _png(size, (canvas) => MapPainting(p, assets, mission, layers, canvas).paint());
}

const double _sheetCellWidth = 36;
const double _sheetCellHeight = 40;

/// All 256 tiles of a set, 16 to a row, each with its number; a tile without a picture is crossed out.
Future<Uint8List> renderTileSheet(StudioProject p, GameAssets assets, int set) {
  return _png(const Size(16 * _sheetCellWidth, 16 * _sheetCellHeight), (canvas) {
    canvas.drawRect(const Rect.fromLTWH(0, 0, 16 * _sheetCellWidth, 16 * _sheetCellHeight), Paint()..color = const Color(0xFF202020));
    for (var tile = 0; tile < kTileNumbers; tile++) {
      final at = Offset(tile % 16 * _sheetCellWidth, tile ~/ 16 * _sheetCellHeight);
      final box = Rect.fromLTWH(at.dx + (_sheetCellWidth - kCell) / 2, at.dy + 2, kCell, kCell);
      final cut = assets.tilePicture(set, tile);
      if (cut.exists && (tile < kTilesPerSet || p.hasPicture(PictureId.tile(set, tile)))) {
        paintCut(canvas, cut, box);
      } else {
        final pen = Paint()
          ..color = const Color(0xFFB03030)
          ..strokeWidth = 2;
        canvas
          ..drawLine(box.topLeft, box.bottomRight, pen)
          ..drawLine(box.topRight, box.bottomLeft, pen);
      }
      final t = TextPainter(
        text: TextSpan(text: '$tile', style: const TextStyle(color: Colors.white, fontSize: 10)),
        textDirection: TextDirection.ltr,
      )..layout();
      t.paint(canvas, Offset(at.dx + (_sheetCellWidth - t.width) / 2, at.dy + kCell + 3));
    }
  });
}

Future<Uint8List> _png(Size size, void Function(Canvas canvas) draw) async {
  final recorder = ui.PictureRecorder();
  draw(Canvas(recorder));
  final image = await recorder.endRecording().toImage(size.width.round(), size.height.round());
  final data = await image.toByteData(format: ui.ImageByteFormat.png);
  image.dispose();
  return data!.buffer.asUint8List();
}
