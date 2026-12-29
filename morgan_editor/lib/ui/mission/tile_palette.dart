import 'package:flutter/material.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'cell_fields.dart';

/// The tiles of a set to paint with: ten in a row as in its picture, or sorted by their terrain. Dragging over
/// several of them takes a pattern.
class TilePalette extends StatefulWidget {
  final MissionState state;
  const TilePalette(this.state, {super.key});

  @override
  State<TilePalette> createState() => _TilePaletteState();
}

class _TilePaletteState extends State<TilePalette> {
  static bool _byTerrain = false;
  static const int _columns = 10;
  (int, int)? _from;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final state = widget.state;
    final m = state.mission;
    final set = intOf(m['tile_set'], 1);
    final tiles = p.pictureNumbers(PictureKind.tile, '$set');
    final stamp = state.stamp;
    final tile = stamp.tiles.first;
    final terrain = p.terrainOf(m, tile);
    final cost = p.moveCost(m, tile, 0);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(
        stamp.tiles.length > 1 ? 'Pattern ${stamp.width} x ${stamp.height}' : 'Tile $tile',
        detail: stamp.tiles.length > 1 ? 'Copied tiles are painted as they lie' : '${terrain['name'] ?? 'no terrain'}, ${cost >= kImpassable ? 'nobody walks here' : 'on foot ${(cost / 256).toStringAsFixed(1)} steps'}',
        leading: CustomPaint(size: const Size(44, 44), painter: _StampPainter(context.assets, set, stamp)),
        actions: [
          if (stamp.tiles.length == 1) IconAction(Icons.edit_outlined, 'Edit this picture', () => context.workspace.open(DocRef.picture('tile/$set/$tile'))),
        ],
      ),
      ToolRow([
        Segments(options: const [(false, 'Sheet'), (true, 'By terrain')], value: _byTerrain, onChanged: (v) => setState(() => _byTerrain = v! as bool)),
        const Spacer(),
        Text('Set $set', style: Type.small),
      ]),
      Expanded(
        child: LayoutBuilder(builder: (context, room) {
          final size = (room.maxWidth - 16) / _columns;
          return SingleChildScrollView(
            padding: const EdgeInsets.all(8),
            child: _byTerrain ? _groups(p, m, set, tiles, size) : _sheet(p, set, tiles, size),
          );
        }),
      ),
    ]);
  }

  Widget _picture(int set, int tile, double size) {
    final on = widget.state.stamp.tiles.length == 1 && widget.state.stamp.tiles.first == tile;
    return Container(
      width: size,
      height: size,
      padding: const EdgeInsets.all(0.5),
      foregroundDecoration: on ? BoxDecoration(border: Border.all(color: Tone.sky, width: 2)) : null,
      child: FittedBox(child: CutView(context.assets.tilePicture(set, tile), scale: 1)),
    );
  }

  Widget _groups(StudioProject p, Json m, int set, List<int> tiles, double size) {
    final groups = <int, List<int>>{};
    for (final t in tiles) {
      groups.putIfAbsent(p.terrainIndex(m, t), () => []).add(t);
    }
    final order = groups.keys.toList()..sort((a, b) => groups[b]!.length.compareTo(groups[a]!.length));
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      for (final g in order) ...[
        Padding(
          padding: const EdgeInsets.only(top: 8, bottom: 3),
          child: Text('${p.terrain.elementAtOrNull(g)?['name'] ?? 'No terrain'}', style: Type.small),
        ),
        Wrap(children: [
          for (final t in groups[g]!) InkWell(canRequestFocus: false, onTap: () => widget.state.takeStamp(TileStamp.one(t)), child: _picture(set, t, size)),
        ]),
      ],
    ]);
  }

  Widget _sheet(StudioProject p, int set, List<int> tiles, double size) {
    (int, int) at(Offset o) => ((o.dx / size).floor().clamp(0, _columns - 1), (o.dy / size).floor());
    int? tileAt(int x, int y) => tiles.elementAtOrNull(y * _columns + x);
    void take((int, int) a, (int, int) b) {
      final r = CellRect.between(a, b);
      final picked = [for (final (x, y) in r.cells) tileAt(x, y) ?? 0];
      widget.state.takeStamp(TileStamp(r.width, r.height, picked));
    }

    return Listener(
      onPointerDown: (e) {
        _from = at(e.localPosition);
        if (tileAt(_from!.$1, _from!.$2) != null) take(_from!, _from!);
      },
      onPointerMove: (e) {
        final now = at(e.localPosition);
        if (_from != null && tileAt(now.$1, now.$2) != null) take(_from!, now);
      },
      onPointerUp: (_) => _from = null,
      child: Wrap(children: [for (final t in tiles) _picture(set, t, size)]),
    );
  }
}

class _StampPainter extends CustomPainter {
  final GameAssets assets;
  final int set;
  final TileStamp stamp;
  final int look;
  _StampPainter(this.assets, this.set, this.stamp) : look = assets.stamp;

  @override
  void paint(Canvas canvas, Size size) {
    final cell = size.width / (stamp.width > stamp.height ? stamp.width : stamp.height);
    for (var y = 0; y < stamp.height; y++) {
      for (var x = 0; x < stamp.width; x++) {
        paintCut(canvas, assets.tilePicture(set, stamp.at(x, y)), Rect.fromLTWH(x * cell, y * cell, cell, cell));
      }
    }
  }

  @override
  bool shouldRepaint(_StampPainter old) => old.stamp != stamp || old.set != set || old.look != look;
}
