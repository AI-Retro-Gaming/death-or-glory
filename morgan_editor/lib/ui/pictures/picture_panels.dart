import 'dart:async';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import '../dialogue/dialogues_page.dart' show UseList;
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'live_image.dart';
import 'picture_browser.dart';
import 'picture_files.dart';
import 'picture_page.dart';

/// The pictures of the same kind, to go from one to the next.
class PictureOutline extends StatelessWidget {
  final PictureState state;
  const PictureOutline(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final ids = idsOf(p, state.id.kind, state.id.group);
    final wide = state.id.kind.width > 64 || state.id.kind == PictureKind.window;
    return GridView.builder(
      key: PageStorageKey('beside/${state.id.kind}/${state.id.group}'),
      padding: const EdgeInsets.all(6),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: wide ? 110 : (state.id.kind.width > 30 ? 56 : 40), mainAxisSpacing: 3, crossAxisSpacing: 3, childAspectRatio: wide ? 1.4 : 1),
      itemCount: ids.length,
      itemBuilder: (context, i) => PictureCell(ids[i], chosen: ids[i] == state.id, named: false, onTap: () => context.workspace.open(DocRef.picture('${ids[i]}'), instead: true)),
    );
  }
}

/// How the picture looks in the game, colours, layers, and what belongs to it.
class PictureInspector extends StatelessWidget {
  final PictureState state;
  const PictureInspector(this.state, {super.key});

  /// The pixels of the look that is drawn; for the modern one with those of the original.
  static String _size(PictureState s) {
    final (w, h, scale) = (s.id.frameWidth, s.id.height, s.look.scale);
    return [
      '${w * scale} x ${h * scale}${scale == 1 ? '' : ' (original $w x $h, times $scale)'}',
      if (s.id.frames > 1) '${s.id.frames} frames',
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final id = state.id;
    final own = p.hasPicture(id);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(
        id.label,
        detail: '${_size(state)}\n${!own ? 'As in the original' : (id.original == null ? 'Added by this campaign' : 'Changed by this campaign')}',
        actions: [
          if (!id.kind.isClosed) IconAction(Icons.add_photo_alternate_outlined, 'Add a copy as a new picture', () => addCopy(context, id), size: 15),
          if (own) IconAction(Icons.settings_backup_restore, id.original == null ? 'Remove' : 'Reset to the original', () => resetPicture(context, state), size: 15),
        ],
      ),
      Expanded(
        child: InspectorBody(children: [
          if (state.doc != null) ...[
            Section('In the game', children: [_Preview(state)]),
            Section('Colours', children: [ColourPanel(state)]),
            Section('Palette', summary: '${state.palette.colours.length}', children: [_Palette(state)]),
            Section('Layers', summary: '${state.doc!.layers.length}', children: [_Layers(state)]),
          ],
          Section('Properties', children: [_Properties(state)]),
          if (id.kind.hasLanguages) Section('Languages', children: [_Languages(state)]),
          UseList(p.usesOf(id), byGame: id.shownByGame),
        ]),
      ),
    ]);
  }
}

// ------------------------------------------------------------------ preview

/// The picture at the sizes the game shows it, moving if it has frames, a tile among its neighbours.
class _Preview extends StatefulWidget {
  final PictureState state;
  const _Preview(this.state);

  @override
  State<_Preview> createState() => _PreviewState();
}

class _PreviewState extends State<_Preview> {
  Timer? _timer;
  int _clip = 0;
  int _step = 0;
  bool _plays = true;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(_Preview old) {
    super.didUpdateWidget(old);
    if (old.state != widget.state) _start();
  }

  void _start() {
    _timer?.cancel();
    final clips = widget.state.clips;
    if (clips.isEmpty || !_plays) return;
    _timer = Timer.periodic(clips[_clip % clips.length].time, (_) => setState(() => _step++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = widget.state;
    final id = state.id;
    if (id.kind == PictureKind.tile) return _tile(context);
    final clips = state.clips;
    final frame = clips.isEmpty ? 0 : (_plays ? clips[_clip % clips.length].frames[_step % clips[_clip % clips.length].frames.length] : state.frame);
    final long = id.frameWidth.toDouble();
    final sizes = long > 100 ? [long.clamp(0, 280).toDouble()] : [long, long * 2, if (long * 3 < 150) long * 3, if (long < 20) long * 5];
    final figure = id.kind == PictureKind.figure || id.kind == PictureKind.fallen;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
      Wrap(spacing: 10, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.end, children: [
        for (final size in sizes)
          figure
              ? CustomPaint(
                  size: Size(size * 1.5, size * 1.5),
                  painter: _OnGround(state.live, state.doc!.cell(frame), context.assets.tilePicture(1, context.project.usualGround(1)), id.kind.width, id.height))
              : LiveView(state, frame: frame, size: size),
      ]),
      if (clips.isNotEmpty)
        Row(children: [
          IconAction(_plays ? Icons.pause : Icons.play_arrow, _plays ? 'Stop' : 'Play', () {
            _plays = !_plays;
            _start();
            setState(() {});
          }, size: 15),
          if (clips.length > 1)
            Segments(options: [for (final (i, c) in clips.indexed) (i, c.name)], value: _clip % clips.length, onChanged: (v) {
              _clip = v! as int;
              _start();
              setState(() {});
            }),
          const SizedBox(width: 8),
          Text('${clips[_clip % clips.length].time.inMilliseconds} ms a frame', style: Type.small),
        ]),
    ]);
  }

  /// The tile beside itself, and at a place of a map.
  Widget _tile(BuildContext context) {
    final state = widget.state;
    final places = placesOf(state);
    final near = tilesAround(state);
    Widget board(List<int?> tiles, String label) => Column(spacing: 4, children: [
          CustomPaint(size: const Size(120, 120), painter: _Board(state, tiles, context.assets, context.assets.stamp)),
          Text(label, style: Type.small),
        ]);
    return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [
        board(List.filled(9, state.id.number), 'Repeated'),
        if (near != null) board(near, 'On a map'),
      ]),
      if (places.isNotEmpty)
        Row(children: [
          IconAction(Icons.chevron_left, 'The map before', places.length < 2 ? null : () => state.update(() => state.place = (state.place - 1) % places.length), size: 14),
          IconAction(Icons.chevron_right, 'The next map that has this tile', places.length < 2 ? null : () => state.update(() => state.place = (state.place + 1) % places.length), size: 14),
          Expanded(
            child: Text(context.project.missionLabel(context.project.missionOf(places[state.place % places.length].level!)!), style: Type.small, overflow: TextOverflow.ellipsis),
          ),
          IconAction(Icons.my_location, 'Show it on the map', () => context.workspace.goTo(places[state.place % places.length]), size: 14),
        ]),
    ]);
  }
}

class _OnGround extends CustomPainter {
  final LiveImage live;
  final PixelRect cell;
  final Cut ground;
  final int width;
  final int height;
  _OnGround(this.live, this.cell, this.ground, this.width, this.height) : super(repaint: live);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 24;
    paintCut(canvas, ground, Offset.zero & size);
    paintLive(canvas, live, cell, Rect.fromLTWH(4 * s, (height < 16 ? 11 : 2) * s, width * s, height * s));
  }

  @override
  bool shouldRepaint(_OnGround old) => old.cell != cell || old.live != live || old.ground.image != ground.image;
}

/// Three by three tiles; the one that is drawn is shown as it is now.
class _Board extends CustomPainter {
  final PictureState state;
  final List<int?> tiles;
  final GameAssets assets;
  final int look;
  _Board(this.state, this.tiles, this.assets, this.look) : super(repaint: state.live);

  @override
  void paint(Canvas canvas, Size size) {
    final side = size.width / 3;
    for (final (i, tile) in tiles.indexed) {
      if (tile == null) continue;
      final dst = Rect.fromLTWH(i % 3 * side, i ~/ 3 * side, side, side);
      tile == state.id.number ? paintLive(canvas, state.live, state.cell, dst) : paintCut(canvas, assets.tilePicture(int.parse(state.id.group), tile), dst);
    }
  }

  @override
  bool shouldRepaint(_Board old) => old.look != look || old.state != state || '${old.tiles}' != '$tiles';
}

// ------------------------------------------------------------------ colours

Color colourOf(Rgba c) => Color.fromARGB(alphaOf(c), redOf(c), greenOf(c), blueOf(c));

/// The two colours in the hand, and where to choose others: saturation and brightness, hue, the code.
class ColourPanel extends StatelessWidget {
  final PictureState state;
  const ColourPanel(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final kit = PictureState.kit;
    final (h, s, v) = toHsv(kit.colour);
    // Greys have no hue of their own: the bar stays where it was.
    final hue = s == 0 || v == 0 ? _hue : _hue = h;
    void take(Rgba c) => state.takeColour(c);
    final alpha = alphaOf(kit.colour);
    final vga = toVga(kit.colour);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
          SizedBox(
            width: 52,
            height: 52,
            child: Stack(children: [
              Positioned(right: 0, bottom: 0, child: _Swatch(kit.other, size: 32, tip: 'Second colour. X swaps them', onTap: state.swapColours)),
              Positioned(left: 0, top: 0, child: _Swatch(kit.colour, size: 32, tip: 'The colour that is painted')),
            ]),
          ),
          Expanded(
            child: Column(spacing: 4, children: [
              SizedBox(
                height: 92,
                child: _Field(
                  marker: Offset(s, 1 - v),
                  onPick: (o) => take(fromHsv(hue, o.dx, 1 - o.dy, alpha)),
                  painter: _Shades(hue),
                ),
              ),
              SizedBox(height: 14, child: _Field(marker: Offset(hue / 360, 0.5), onPick: (o) => take(fromHsv(_hue = o.dx * 359.9, s == 0 ? 1 : s, v == 0 ? 1 : v, alpha)), painter: const _Hues())),
              if (state.look == Look.modern)
                SizedBox(height: 14, child: _Field(marker: Offset(alpha / 255, 0.5), onPick: (o) => take(withAlpha(kit.colour, (o.dx * 255).round())), painter: _Alphas(kit.colour))),
            ]),
          ),
        ]),
        Row(spacing: 6, children: [
          SizedBox(width: 86, child: _Hex(kit.colour, onChanged: take)),
          if (state.look == Look.pixel && vga != kit.colour)
            _Swatch(vga, size: 20, tip: 'The nearest colour a VGA card shows, as in the pictures of the original', onTap: () => take(vga)),
          const Spacer(),
        ]),
        if (kit.recent.isNotEmpty) Wrap(spacing: 2, runSpacing: 2, children: [for (final c in kit.recent) _Swatch(c, size: 14, tip: '#${hexOf(c)}', onTap: () => take(c))]),
      ]);
  }

  static double _hue = 0;
}

class _Hex extends StatefulWidget {
  final Rgba colour;
  final ValueChanged<Rgba> onChanged;
  const _Hex(this.colour, {required this.onChanged});

  @override
  State<_Hex> createState() => _HexState();
}

class _HexState extends State<_Hex> {
  late final _text = TextEditingController(text: hexOf(widget.colour));

  @override
  void didUpdateWidget(_Hex old) {
    super.didUpdateWidget(old);
    if (fromHex(_text.text) != withAlpha(widget.colour, 255)) _text.text = hexOf(widget.colour);
  }

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => TextField(
        controller: _text,
        style: Type.body,
        decoration: const InputDecoration(prefixIcon: Padding(padding: EdgeInsets.only(left: 8), child: Text('#', style: Type.label)), prefixIconConstraints: BoxConstraints(minWidth: 16)),
        onChanged: (v) {
          final c = fromHex(v.trim());
          if (c != null) widget.onChanged(withAlpha(c, alphaOf(widget.colour)));
        },
      );
}

/// A surface on which a place is chosen by a click or a drag; places go from 0 to 1.
class _Field extends StatelessWidget {
  final Offset marker;
  final ValueChanged<Offset> onPick;
  final CustomPainter painter;
  const _Field({required this.marker, required this.onPick, required this.painter});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, room) {
        final size = room.biggest;
        void pick(Offset o) => onPick(Offset((o.dx / size.width).clamp(0, 1), (o.dy / size.height).clamp(0, 1)));
        return GestureDetector(
          onPanDown: (e) => pick(e.localPosition),
          onPanUpdate: (e) => pick(e.localPosition),
          child: CustomPaint(size: size, painter: painter, foregroundPainter: _Marker(marker)),
        );
      });
}

class _Marker extends CustomPainter {
  final Offset at;
  const _Marker(this.at);

  @override
  void paint(Canvas canvas, Size size) {
    final o = Offset(at.dx * size.width, at.dy * size.height);
    for (final (c, w) in [(Colors.black, 3.0), (Colors.white, 1.5)]) {
      canvas.drawCircle(
          o,
          5,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = w
            ..color = c);
    }
  }

  @override
  bool shouldRepaint(_Marker old) => old.at != at;
}

class _Shades extends CustomPainter {
  final double hue;
  const _Shades(this.hue);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas
      ..drawRect(r, Paint()..shader = LinearGradient(colors: [Colors.white, colourOf(fromHsv(hue, 1, 1))]).createShader(r))
      ..drawRect(r, Paint()..shader = const LinearGradient(begin: Alignment.topCenter, end: Alignment.bottomCenter, colors: [Color(0x00000000), Colors.black]).createShader(r));
  }

  @override
  bool shouldRepaint(_Shades old) => old.hue != hue;
}

class _Hues extends CustomPainter {
  const _Hues();

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    canvas.drawRect(r, Paint()..shader = LinearGradient(colors: [for (var h = 0; h <= 360; h += 60) colourOf(fromHsv(h % 360, 1, 1))]).createShader(r));
  }

  @override
  bool shouldRepaint(_Hues old) => false;
}

class _Alphas extends CustomPainter {
  final Rgba colour;
  const _Alphas(this.colour);

  @override
  void paint(Canvas canvas, Size size) {
    final r = Offset.zero & size;
    paintChecker(canvas, r);
    canvas.drawRect(r, Paint()..shader = LinearGradient(colors: [colourOf(withAlpha(colour, 0)), colourOf(withAlpha(colour, 255))]).createShader(r));
  }

  @override
  bool shouldRepaint(_Alphas old) => old.colour != colour;
}

class _Swatch extends StatelessWidget {
  final Rgba colour;
  final double size;
  final String tip;
  final bool chosen;
  final bool second;
  final VoidCallback? onTap;
  final VoidCallback? onSecond;
  const _Swatch(this.colour, {required this.size, required this.tip, this.onTap, this.onSecond, this.chosen = false, this.second = false});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: Listener(
          onPointerDown: (e) => e.buttons == kSecondaryButton ? onSecond?.call() : onTap?.call(),
          child: Container(
            width: size,
            height: size,
            decoration: BoxDecoration(
              color: colourOf(colour),
              border: Border.all(color: chosen ? Colors.white : (second ? Tone.sky : const Color(0x40FFFFFF)), width: chosen || second ? 2 : 1),
            ),
          ),
        ),
      );
}

/// The colours to choose from: the left button takes the first colour, the right one the second.
class _Palette extends StatelessWidget {
  final PictureState state;
  const _Palette(this.state);

  @override
  Widget build(BuildContext context) {
    final kit = PictureState.kit;
    final palette = state.palette;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
        Row(children: [
          Expanded(
            child: ChoiceFace(kit.source.label, onPressed: (face) async {
              final options = [for (final s in PaletteSource.values) if (s != PaletteSource.file || kit.file != null) s];
              final i = await pickFrom(face, [for (final s in options) (s, s.label)], now: options.indexOf(kit.source));
              if (i != null) state.update(() => kit.source = options[i]);
            }),
          ),
          IconAction(kit.lock ? Icons.lock : Icons.lock_open, kit.lock ? 'Only these colours are painted' : 'Paint only these colours', () => state.update(() => kit.lock = !kit.lock),
              active: kit.lock, size: 14),
          IconAction(Icons.file_open_outlined, 'Colours of a file: .gpl, .pal, .hex or a picture', () => loadPalette(context, state), size: 14),
          IconAction(Icons.save_alt, 'Save them for other programs (.gpl)', palette.isEmpty ? null : () => savePalette(context, state), size: 14),
        ]),
        Wrap(spacing: 1, runSpacing: 1, children: [
          for (final c in palette.colours)
            _Swatch(c,
                size: palette.colours.length > 96 ? 13 : 17,
                tip: '#${hexOf(c)}',
                chosen: c == withAlpha(kit.colour, 255),
                second: c == withAlpha(kit.other, 255),
                onTap: () => state.takeColour(c),
                onSecond: () => state.takeColour(c, other: true)),
        ]),
      ]);
  }
}

// ------------------------------------------------------------------- layers

class _Layers extends StatelessWidget {
  final PictureState state;
  const _Layers(this.state);

  @override
  Widget build(BuildContext context) {
    final d = state.doc!;
    final layer = d.layer;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [
        for (var i = d.layers.length - 1; i >= 0; i--)
          ListRow(
            d.layers[i].name,
            detail: [if (d.layers[i].blend != Blend.normal) d.layers[i].blend.label, if (d.layers[i].opacity < 255) '${(d.layers[i].opacity / 2.55).round()}%'].join(' '),
            selected: i == d.active,
            faint: !d.layers[i].visible,
            onTap: () => d.choose(i),
            onDoubleTap: () => _rename(context, i),
            trailing: IconAction(d.layers[i].visible ? Icons.visibility_outlined : Icons.visibility_off_outlined, d.layers[i].visible ? 'Hide' : 'Show',
                () => d.changeLayer(i, visible: !d.layers[i].visible),
                size: 13),
          ),
        Row(children: [
            IconAction(Icons.add, 'New layer', d.addLayer, size: 14),
            IconAction(Icons.control_point_duplicate, 'Duplicate', d.copyLayer, size: 14),
            IconAction(Icons.arrow_upward, 'Up', d.active < d.layers.length - 1 ? () => d.moveLayer(d.active + 1) : null, size: 14),
            IconAction(Icons.arrow_downward, 'Down', d.active > 0 ? () => d.moveLayer(d.active - 1) : null, size: 14),
            IconAction(
                Icons.vertical_align_bottom,
                d.active == 0 || d.canMergeDown ? 'Merge with the one below' : 'Cannot be merged: both layers must be shown, and only the lowest two may have a blend mode',
                d.canMergeDown ? d.mergeDown : null,
                size: 14),
            IconAction(Icons.delete_outline, 'Delete', d.layers.length > 1 ? d.removeLayer : null, size: 14),
          ]),
        if (d.layers.length > 1) ...[
          ChoiceBox.of(
              label: 'Blend mode',
              value: layer.blend,
              options: [for (final b in Blend.values) (b, b.label)],
              onChanged: (v) => d.changeLayer(d.active, blend: v! as Blend)),
          NumberBox.of(
              id: 'layer/${d.active}/opacity',
              label: 'Opacity %',
              value: (layer.opacity / 2.55).round(),
              min: 0,
              max: 100,
              onChanged: (v) => d.changeLayer(d.active, opacity: (v! * 2.55).round())),
        ],
    ]);
  }

  Future<void> _rename(BuildContext context, int i) async {
    final name = await askText(context, 'Name of the layer', initial: state.doc!.layers[i].name);
    if (name != null && name.isNotEmpty) state.doc!.changeLayer(i, name: name);
  }
}

// --------------------------------------------------------------- properties

/// The picture for the English mode of the game, beside the one for both languages.
class _Languages extends StatelessWidget {
  final PictureState state;
  const _Languages(this.state);

  @override
  Widget build(BuildContext context) {
    final id = state.id;
    if (id.isEnglish) {
      return Rows([
        const Note('The game shows it when it is set to English.'),
        QuietButton('Go to the German version', Icons.arrow_forward, (_) => otherLanguage(context, id)),
      ]);
    }
    final has = context.project.hasPicture(id.english);
    return Rows([
      Note(has ? 'The English mode of the game has its own version.' : 'The game shows it in both languages. With writing on it, it can have a second one for the English mode.'),
      QuietButton(has ? 'Go to the English version' : 'Add an English version', has ? Icons.arrow_forward : Icons.add, (_) => otherLanguage(context, id)),
    ]);
  }
}

class _Properties extends StatelessWidget {
  final PictureState state;
  const _Properties(this.state);

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final id = state.id;
    final own = p.hasPicture(id);
    if (!own) return const Note('Name and use belong to pictures of the campaign. This one is still that of the original; draw on it, or add a copy.');
    final record = p.picture(id);
    void set(String key, Object? value, {bool typing = false}) =>
        p.editPicture(id, (r) => value == null ? r.remove(key) : r[key] = value, merge: typing ? 'picture/$id/$key' : null, name: 'Change ${id.label}');
    return Rows([
      if (state.fileOf(state.look) case final file?)
        PropRow('File', help: state.isWebp ? 'It stays as it is until you draw on it; then it becomes a PNG, which is larger' : null, child: Container(height: Dense.row, alignment: Alignment.centerLeft, child: Text('${state.isWebp ? 'WebP' : 'PNG'}, ${sizeOf(file.length * 3 ~/ 4)}', style: Type.body))),
      BoundText(
          id: 'picture/$id/name',
          label: 'Name',
          value: '${record['name'] ?? ''}',
          hint: id.known ?? id.name,
          help: 'Only for the editor',
          onChanged: (v) => set('name', v.isEmpty ? null : v, typing: true)),
      if (id.kind == PictureKind.tile)
        ChoiceBox.of(
          label: 'Terrain',
          help: 'How the tile is walked on, in the whole campaign. A mission can have another one for it.',
          value: record['terrain'],
          options: [
            if (id.original != null) (null, 'That of the original tile'),
            for (final (i, t) in p.terrain.indexed) (i, '$i ${t['name']}'),
          ],
          onChanged: (v) => set('terrain', v),
        ),
      if (id.kind == PictureKind.figure && id.original == null)
        ChoiceBox.of(
          label: 'Fights like',
          help: 'The original figure whose way of fighting and picture on the ground this one has',
          value: record['like'],
          options: [
            (null, 'Hand to hand'),
            for (var i = 0; i < (kFigureCounts[id.group] ?? 0); i++) (i, '${kSheetNames[id.group]} $i'),
          ],
          onChanged: (v) => set('like', v),
        ),
      if (id.kind == PictureKind.figure)
        QuietButton('Draw its picture on the ground', Icons.airline_seat_flat, (_) {
          final fallen = PictureId.fallen(id.group, id.number);
          if (!p.pictureExists(fallen)) p.putRaster(fallen, Look.pixel, Raster(fallen.width, fallen.height));
          context.workspace.open(DocRef.picture('$fallen'));
        }),
    ]);
  }
}
