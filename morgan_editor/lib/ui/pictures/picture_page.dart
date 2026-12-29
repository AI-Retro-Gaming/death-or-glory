import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../canvas_view.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'live_image.dart';
import 'picture_files.dart';
import 'picture_state.dart';

export 'picture_panels.dart';
export 'picture_state.dart';

/// What stands above a picture: its look, what can be done with it, what is shown around it.
List<Widget> pictureToolbar(BuildContext context, PictureState state) {
  final kit = PictureState.kit;
  // The same as the menu of the window, nearer to the hand.
  List<Widget> entries(bool Function(int group) which) {
    final commands = state.commands(context).where((c) => c.menu == 'Picture' && which(c.group)).toList();
    return [
      for (final (i, c) in commands.indexed) ...[
        if (i > 0 && commands[i - 1].group != c.group) const Divider(height: 7),
        MenuItemButton(leadingIcon: Icon(c.icon, size: 16), onPressed: c.run, child: Text(c.label)),
      ],
    ];
  }

  return [
    if (state.id.kind.isInModern || state.has(Look.modern)) ...[
      const Text('Edit', style: Type.small),
      Tooltip(
        message: '"Original" shows the pixel picture. The modern one, four times as fine, is for the windows of "Modern (3D)".',
        child: Segments(
          options: [for (final l in Look.values) (l, l == Look.modern && !state.has(l) ? 'Modern: none' : l.label)],
          value: state.look,
          onChanged: (v) => state.showLook(v! as Look),
        ),
      ),
    ],
    if (state.doc != null) MenuButton('Change', icon: Icons.tune, entries: () => entries((g) => g < kPictureFiles)),
    MenuButton('Import and export', icon: Icons.image_outlined, entries: () => entries((g) => g >= kPictureFiles)),
    const Spacer(),
    if (state.id.kind == PictureKind.tile)
      MenuButton('Around', icon: Icons.grid_view, active: kit.around != Around.nothing, tip: 'What is shown around the tile, to see its seams', entries: () => [
            for (final a in Around.values)
              MenuItemButton(
                  leadingIcon: Icon(kit.around == a ? Icons.check : null, size: 16, color: Tone.sky), onPressed: () => state.update(() => kit.around = a), child: Text(a.label)),
          ]),
    if (state.id.frames > 1) IconAction(Icons.layers_outlined, 'Onion skin: the frames before and after shine through (Shift+O)', () => state.update(() => kit.onion = !kit.onion), active: kit.onion),
    IconAction(Icons.grid_4x4, 'Pixel grid (Shift+G)', () => state.update(() => kit.grid = !kit.grid), active: kit.grid),
    if (state.doc != null) ZoomBar(state.port),
  ];
}

/// The canvas with the tools beside it, the settings of the tool above and the frames below.
class PicturePage extends StatelessWidget {
  final PictureState state;
  const PicturePage(this.state, {super.key});

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (state.doc != null) _Options(state),
        Expanded(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (state.doc != null) _Tools(state),
            Expanded(child: state.doc != null ? PictureCanvas(state) : (state.waiting ? const Nothing('Opening the picture...') : _NoModern(state))),
          ]),
        ),
        if (state.id.frames > 1 && state.doc != null) _Frames(state),
      ]);
}

class _Tools extends StatelessWidget {
  final PictureState state;
  const _Tools(this.state);

  @override
  Widget build(BuildContext context) => Container(
        width: 36,
        decoration: const BoxDecoration(color: Tone.card, border: Border(right: BorderSide(color: Tone.line))),
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(spacing: 3, children: [
            for (final t in DrawTool.values) ...[
              if (t == DrawTool.lighten || t == DrawTool.select) Container(height: 1, width: 18, color: Tone.line, margin: const EdgeInsets.symmetric(vertical: 3)),
              IconAction(
                t.icon,
                '${t.label} (${t.key.keyLabel})',
                () => state.use(t),
                active: PictureState.kit.tool == t,
                size: 17,
              ),
            ],
          ]),
        ),
      );
}

/// The settings of the tool in the hand.
class _Options extends StatelessWidget {
  final PictureState state;
  const _Options(this.state);

  @override
  Widget build(BuildContext context) {
    final kit = PictureState.kit;
    final t = kit.tool;
    final brush = kit.brush;
    void tip(Brush b) => state.update(() => kit.brush = b);
    Widget number(String label, int value, int min, int max, ValueChanged<int> onChanged) => Row(mainAxisSize: MainAxisSize.min, spacing: 4, children: [
          Text(label, style: Type.small),
          SizedBox(width: 42, child: NumberBox.of(id: 'tool/$label', label: '$label, $min to $max', value: value, min: min, max: max, bare: true, onChanged: (v) => onChanged(v!))),
        ]);
    Widget toggle(IconData icon, String help, bool on, void Function(bool v) set) => IconAction(icon, help, () => state.update(() => set(!on)), active: on, size: 15);
    return Container(
        height: 32,
        decoration: const BoxDecoration(color: Tone.card, border: Border(bottom: BorderSide(color: Tone.line))),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 10),
          child: Row(spacing: 10, children: [
            Text(t.label, style: Type.strong),
            if (t.isBrush || t.isShape) ...[
              number('Size', brush.size, 1, 64, (v) => tip(brush.copyWith(size: v))),
              if (brush.size > 2)
                Segments(options: const [(false, 'Square'), (true, 'Round')], value: brush.round, onChanged: (v) => tip(brush.copyWith(round: v! as bool))),
              if (state.look == Look.modern) ...[
                number('Hardness %', (brush.hardness * 100).round(), 0, 100, (v) => tip(brush.copyWith(hardness: v / 100, round: v < 100 ? true : null))),
                number('Opacity %', (brush.opacity / 2.55).round(), 1, 100, (v) => tip(brush.copyWith(opacity: (v * 2.55).round()))),
              ],
              Builder(
                builder: (context) => MenuButton(brush.weave.label, tip: 'Dither: how many of the pixels are painted', active: brush.weave != Weave.full, entries: () => [
                      for (final w in Weave.values) MenuItemButton(onPressed: () => tip(brush.copyWith(weave: w)), child: Text(w.label)),
                    ]),
              ),
            ],
            if (t == DrawTool.pencil) toggle(Icons.timeline, 'Clean lines: without the corner pixels that make a line look thick', kit.perfect, (v) => kit.perfect = v),
            if (t == DrawTool.rectangle || t == DrawTool.ellipse)
              Segments(options: const [(false, 'Edge'), (true, 'Filled')], value: kit.filled, onChanged: (v) => state.update(() => kit.filled = v! as bool)),
            if (t.isBrush || t.isShape) ...[
              toggle(Icons.align_horizontal_center, 'Mirror left and right', kit.mirrorX, (v) => kit.mirrorX = v),
              toggle(Icons.align_vertical_center, 'Mirror top and bottom', kit.mirrorY, (v) => kit.mirrorY = v),
              toggle(Icons.all_inclusive, 'Wrap: what leaves on one side comes in on the other, for tiles without a seam', kit.wrap, (v) => kit.wrap = v),
            ],
            if (t == DrawTool.fill || t == DrawTool.wand) ...[
              number('Tolerance', kit.tolerance, 0, 255, (v) => state.update(() => kit.tolerance = v)),
              Segments(options: const [(true, 'Connected'), (false, 'Everywhere')], value: kit.connected, onChanged: (v) => state.update(() => kit.connected = v! as bool)),
            ],
            Text(_hint(t), style: Type.small),
          ]),
        ),
      );
  }

  static String _hint(DrawTool t) => switch (t) {
        DrawTool.pencil || DrawTool.eraser || DrawTool.lighten || DrawTool.darken => 'Shift: on from the last stroke   Alt: pick a colour',
        DrawTool.line => 'Shift: straight',
        DrawTool.rectangle || DrawTool.ellipse => 'Shift: square',
        DrawTool.select || DrawTool.lasso || DrawTool.wand => 'Shift: add   Alt: take away',
        DrawTool.move => 'Arrow keys: move by a pixel   Esc: put down',
        _ => '',
      };
}

/// There is no modern picture yet: the ways to begin one.
class _NoModern extends StatelessWidget {
  final PictureState state;
  const _NoModern(this.state);

  @override
  Widget build(BuildContext context) => Nothing(
        'No modern picture yet. The modern look shows the pixel one until there is.\n${state.id.frames > 1 ? 'Each frame' : 'It'} has ${state.id.frameWidth * kModernScale} x ${state.id.height * kModernScale} pixels.',
        action: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                FilledButton(onPressed: state.startModern, child: const Text('Start from the pixels, smooth')),
                OutlinedButton(onPressed: () => state.startModern(smooth: false), child: const Text('Start from the pixels, hard')),
                OutlinedButton(onPressed: () => state.startModern(empty: true), child: const Text('Start empty')),
                OutlinedButton(onPressed: () => importPicture(context, state), child: const Text('Import a picture...')),
              ]),
      );
}

/// The frame that is drawn, large.
class PictureCanvas extends StatelessWidget {
  final PictureState state;
  const PictureCanvas(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final kit = PictureState.kit;
    final cell = state.cell;
    final assets = context.assets;
    final focus = context.workspace.focus;
    (int, int) at(Offset o) => (o.dx.floor(), o.dy.floor());
    return CanvasView(
      port: state.port,
      content: Size(cell.width.toDouble(), cell.height.toDouble()),
      cursor: kit.tool == DrawTool.move ? SystemMouseCursors.move : SystemMouseCursors.precise,
      layers: [
        CanvasLayer((c, _, _) => _below(c, assets), repaint: state.live),
        CanvasLayer((c, shown, zoom) => kit.grid ? _grid(c, shown, zoom) : null),
        CanvasLayer((c, _, zoom) => _above(c, zoom), repaint: Listenable.merge([state.hover, state.live])),
      ],
      onDown: (o, _) {
        focus.requestFocus();
        final (x, y) = at(o);
        state.press(x, y);
      },
      onDrag: (o, _) {
        final (x, y) = at(o);
        state.drag(x, y);
      },
      onUp: (cancelled) => state.release(cancelled: cancelled),
      onHover: (o) {
        final now = o == null ? null : at(o);
        if (state.hover.value == now) return;
        state.hover.value = now;
        context.workspace.pointer.value = now == null ? '' : _describe(now);
      },
    );
  }

  String _describe((int, int) at) {
    final d = state.doc;
    final cell = state.cell;
    if (d == null || at.$1 < 0 || at.$2 < 0 || at.$1 >= cell.width || at.$2 >= cell.height) return '';
    final c = d.flat().at(at.$1 + cell.left, at.$2 + cell.top);
    final s = d.selection?.bounds;
    return [
      '${at.$1}, ${at.$2}',
      alphaOf(c) == 0 ? 'clear' : '#${hexOf(c)}${alphaOf(c) < 255 ? ' ${(alphaOf(c) / 2.55).round()}%' : ''}',
      if (s != null) 'selected ${s.width} x ${s.height}',
    ].join('     ');
  }

  Size get _size => Size(state.cell.width.toDouble(), state.cell.height.toDouble());

  void _live(Canvas canvas, Rect dst, {int? frame, double opacity = 1}) {
    final image = state.live.image;
    if (image == null) return;
    final from = state.doc!.cell(frame ?? state.frame);
    canvas.drawImageRect(
        image,
        Rect.fromLTWH(from.left.toDouble(), from.top.toDouble(), from.width.toDouble(), from.height.toDouble()),
        dst,
        Paint()
          ..filterQuality = FilterQuality.none
          ..isAntiAlias = false
          ..color = Color.fromRGBO(255, 255, 255, opacity));
  }

  void _below(Canvas canvas, GameAssets assets) {
    final kit = PictureState.kit;
    final frame = Offset.zero & _size;
    if (state.id.kind == PictureKind.tile && kit.around != Around.nothing) _around(canvas, assets, frame);
    paintChecker(canvas, frame);
    if (kit.onion && state.id.frames > 1) {
      if (state.frame > 0) _live(canvas, frame, frame: state.frame - 1, opacity: 0.35);
      if (state.frame < state.id.frames - 1) _live(canvas, frame, frame: state.frame + 1, opacity: 0.18);
    }
    _live(canvas, frame);
  }

  /// The eight tiles beside this one.
  void _around(Canvas canvas, GameAssets assets, Rect frame) {
    final near = PictureState.kit.around == Around.map ? tilesAround(state) : null;
    for (var dy = -1; dy <= 1; dy++) {
      for (var dx = -1; dx <= 1; dx++) {
        if (dx == 0 && dy == 0) continue;
        final dst = frame.shift(Offset(dx * frame.width, dy * frame.height));
        final tile = near == null ? state.id.number : near[(dy + 1) * 3 + dx + 1];
        if (tile == state.id.number) {
          _live(canvas, dst, opacity: 0.75);
        } else if (tile != null) {
          paintCut(canvas, assets.tilePicture(int.parse(state.id.group), tile), dst, tint: const Color(0xBFFFFFFF));
        }
      }
    }
  }

  void _grid(Canvas canvas, Rect shown, double zoom) {
    final size = _size;
    final step = state.look.scale;
    final fine = Paint()
      ..color = const Color(0x24FFFFFF)
      ..strokeWidth = 1 / zoom;
    final strong = Paint()
      ..color = const Color(0x55FFFFFF)
      ..strokeWidth = 1 / zoom;
    // Lines around every pixel of the original, stronger ones around eight of them; near enough also weak ones around
    // the pixels of a modern picture.
    if (step > 1 && zoom >= 8) {
      final weak = Paint()
        ..color = const Color(0x12FFFFFF)
        ..strokeWidth = 1 / zoom;
      for (var x = 1; x < size.width; x++) {
        if (x % step != 0) canvas.drawLine(Offset(x.toDouble(), 0), Offset(x.toDouble(), size.height), weak);
      }
      for (var y = 1; y < size.height; y++) {
        if (y % step != 0) canvas.drawLine(Offset(0, y.toDouble()), Offset(size.width, y.toDouble()), weak);
      }
    }
    if (zoom * step >= 6) {
      for (var x = step; x < size.width; x += step) {
        canvas.drawLine(Offset(x.toDouble(), 0), Offset(x.toDouble(), size.height), x % (8 * step) == 0 ? strong : fine);
      }
      for (var y = step; y < size.height; y += step) {
        canvas.drawLine(Offset(0, y.toDouble()), Offset(size.width, y.toDouble()), y % (8 * step) == 0 ? strong : fine);
      }
    }
    canvas.drawRect(
        Offset.zero & size,
        Paint()
          ..style = PaintingStyle.stroke
          ..color = Tone.sky.withAlpha(150)
          ..strokeWidth = 1 / zoom);
  }

  void _above(Canvas canvas, double zoom) {
    final d = state.doc;
    if (d == null) return;
    final kit = PictureState.kit;
    final cell = state.cell;
    canvas.save();
    canvas.translate(-cell.left.toDouble(), -cell.top.toDouble());
    if (d.selection != null) _dashed(canvas, _edge(d.selection!), zoom);
    if (state.box case final b?) {
      _dashed(canvas, Path()..addRect(Rect.fromLTWH(b.left.toDouble(), b.top.toDouble(), b.width.toDouble(), b.height.toDouble())), zoom);
    }
    if (state.lasso case final line?) {
      _dashed(canvas, Path()..addPolygon([for (final (x, y) in line) Offset(x + 0.5, y + 0.5)], false), zoom);
    }
    canvas.restore();
    final axis = Paint()
      ..color = Tone.sky.withAlpha(140)
      ..strokeWidth = 1 / zoom;
    if ((kit.tool.isBrush || kit.tool.isShape) && kit.mirrorX) canvas.drawLine(Offset(cell.width / 2, 0), Offset(cell.width / 2, cell.height.toDouble()), axis);
    if ((kit.tool.isBrush || kit.tool.isShape) && kit.mirrorY) canvas.drawLine(Offset(0, cell.height / 2), Offset(cell.width.toDouble(), cell.height / 2), axis);
    final at = state.hover.value;
    if (at == null || d.drawing || kit.tool.selects || kit.tool == DrawTool.move) return;
    final size = kit.tool.isBrush || kit.tool.isShape ? kit.brush.size : 1;
    final from = (size - 1) ~/ 2;
    final tip = Rect.fromLTWH((at.$1 - from).toDouble(), (at.$2 - from).toDouble(), size.toDouble(), size.toDouble());
    for (final (colour, width) in [(const Color(0xCC000000), 3.0), (const Color(0xFFFFFFFF), 1.0)]) {
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..color = colour
        ..strokeWidth = width / zoom;
      kit.brush.round && size > 2 ? canvas.drawOval(tip, paint) : canvas.drawRect(tip, paint);
    }
  }

  static void _dashed(Canvas canvas, Path path, double zoom) {
    Paint line(Color c) => Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / zoom
      ..color = c;
    canvas.drawPath(path, line(const Color(0xFF000000)));
    final dashes = Path();
    for (final m in path.computeMetrics()) {
      for (var at = 0.0; at < m.length; at += 8 / zoom) {
        dashes.addPath(m.extractPath(at, math.min(at + 4 / zoom, m.length)), Offset.zero);
      }
    }
    canvas.drawPath(dashes, line(const Color(0xFFFFFFFF)));
  }

  static final Expando<Path> _edges = Expando();

  /// The line around what is selected.
  static Path _edge(Selection s) => _edges[s] ??= () {
        final path = Path();
        final b = s.bounds;
        // Edges in a row become one line.
        void run(int from, int to, bool Function(int i) edge, void Function(int a, int b) add) {
          int? start;
          for (var i = from; i <= to; i++) {
            final on = i < to && edge(i);
            if (on) start ??= i;
            if (!on && start != null) {
              add(start, i);
              start = null;
            }
          }
        }

        for (var y = b.top; y <= b.bottom; y++) {
          run(b.left, b.right, (x) => s.contains(x, y) != s.contains(x, y - 1), (x0, x1) => path
            ..moveTo(x0.toDouble(), y.toDouble())
            ..lineTo(x1.toDouble(), y.toDouble()));
        }
        for (var x = b.left; x <= b.right; x++) {
          run(b.top, b.bottom, (y) => s.contains(x, y) != s.contains(x - 1, y), (y0, y1) => path
            ..moveTo(x.toDouble(), y0.toDouble())
            ..lineTo(x.toDouble(), y1.toDouble()));
        }
        return path;
      }();
}

/// The board that stands for clear pixels.
void paintChecker(Canvas canvas, Rect r) {
  canvas.drawRect(r, Paint()..color = const Color(0xFF2C2C2C));
  final step = math.max(1, (r.longestSide / 16).ceil()).toDouble();
  final light = Paint()
    ..color = const Color(0xFF383838)
    ..isAntiAlias = false;
  for (var y = 0; y * step < r.height; y++) {
    for (var x = y % 2; x * step < r.width; x += 2) {
      canvas.drawRect(Rect.fromLTWH(r.left + x * step, r.top + y * step, step, step).intersect(r), light);
    }
  }
}

/// The places on maps that show a tile.
List<Spot> placesOf(PictureState state) {
  final p = state.p;
  final set = int.parse(state.id.group);
  return [
    for (final use in p.usesOf(state.id))
      if (use.spot.cell != null && intOf(p.missionOf(use.spot.level!)?['tile_set'], 1) == set) use.spot,
  ];
}

/// The tile at the chosen place on a map with the eight around it, row by row; null where there is none.
List<int?>? tilesAround(PictureState state) {
  final places = placesOf(state);
  if (places.isEmpty) return null;
  final spot = places[state.place % places.length];
  final grid = state.p.grid(spot.level!);
  final (x, y) = spot.cell!;
  return [
    for (var dy = -1; dy <= 1; dy++)
      for (var dx = -1; dx <= 1; dx++) grid.contains(x + dx, y + dy) ? grid.tile(x + dx, y + dy) : null,
  ];
}

/// The frames of an animation; what the hand does goes to the chosen one.
class _Frames extends StatelessWidget {
  final PictureState state;
  const _Frames(this.state);

  @override
  Widget build(BuildContext context) => Container(
        height: 66,
        decoration: const BoxDecoration(color: Tone.card, border: Border(top: BorderSide(color: Tone.line))),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(spacing: 6, children: [
            for (final clip in state.clips) ...[
              Text(clip.name, style: Type.small),
              for (final f in clip.frames)
                GestureDetector(
                  onSecondaryTapUp: (e) => menuAt(context, e.globalPosition, [
                    for (var other = 0; other < state.id.frames; other++)
                      if (other != f)
                        MenuEntry('Copy frame ${other + 1} here', icon: null, run: () {
                          state.showFrame(f);
                          state.copyFrame(other);
                        }),
                  ]),
                  child: Tooltip(
                    message: 'Frame ${f + 1}. Right click: copy another one here',
                    child: InkWell(
                      canRequestFocus: false,
                      onTap: () => state.showFrame(f),
                      child: Container(
                        padding: const EdgeInsets.all(3),
                        decoration: BoxDecoration(border: Border.all(color: f == state.frame ? Tone.sky : Tone.line, width: f == state.frame ? 2 : 1), borderRadius: BorderRadius.circular(3)),
                        child: LiveView(state, frame: f, size: 48),
                      ),
                    ),
                  ),
                ),
              const SizedBox(width: 10),
            ],
          ]),
        ),
      );
}

/// A frame of the drawing as it is now, in a box or at a fixed size.
class LiveView extends StatelessWidget {
  final PictureState state;
  final int frame;

  /// The longest side on the screen.
  final double size;
  final bool checker;
  const LiveView(this.state, {super.key, required this.frame, required this.size, this.checker = true});

  @override
  Widget build(BuildContext context) {
    final cell = state.doc!.cell(0);
    final scale = size / math.max(cell.width, cell.height);
    return CustomPaint(size: Size(cell.width * scale, cell.height * scale), painter: _FramePainter(state.live, state.doc!.cell(frame), checker));
  }
}

class _FramePainter extends CustomPainter {
  final LiveImage live;
  final PixelRect cell;
  final bool checker;
  _FramePainter(this.live, this.cell, this.checker) : super(repaint: live);

  @override
  void paint(Canvas canvas, Size size) {
    if (checker) paintChecker(canvas, Offset.zero & size);
    paintLive(canvas, live, cell, Offset.zero & size);
  }

  @override
  bool shouldRepaint(_FramePainter old) => old.live != live || old.cell != cell;
}

void paintLive(Canvas canvas, LiveImage live, PixelRect cell, Rect dst) {
  final image = live.image;
  if (image == null || cell.right > image.width || cell.bottom > image.height) return;
  canvas.drawImageRect(
      image,
      Rect.fromLTWH(cell.left.toDouble(), cell.top.toDouble(), cell.width.toDouble(), cell.height.toDouble()),
      dst,
      Paint()
        ..isAntiAlias = false
        ..filterQuality = dst.width < cell.width ? FilterQuality.medium : FilterQuality.none);
}
