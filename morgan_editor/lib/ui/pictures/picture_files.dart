import 'dart:convert';
import 'dart:math' as math;
import 'dart:ui' as ui;
import 'package:flutter/material.dart';
import '../../graphics/picture_head.dart';
import '../../graphics/png.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import '../theme.dart';
import 'live_image.dart';
import 'picture_state.dart';

String _fileName(PictureId id, Look look) => '${'$id'.replaceAll('/', '-')}${look == Look.modern ? '-modern' : ''}';

Future<void> _try(BuildContext context, Future<String?> Function() work) async {
  String? said;
  try {
    said = await work();
  } on Object catch (e) {
    said = 'This failed: $e';
  }
  if (said != null && context.mounted) say(context, said);
}

Future<void> exportPicture(BuildContext context, PictureState state, {bool frame = false}) => _try(context, () async {
      if (state.isWebp && !frame) {
        // As it is, so that nothing gets lost.
        final name = await StudioStorage.put('${_fileName(state.id, state.look)}.webp', base64Decode(state.fileOf(state.look)!), what: 'Picture');
        return name == null ? null : 'Written: $name';
      }
      final d = state.doc!;
      final r = frame ? d.flat().crop(state.cell) : d.flat();
      final name = await StudioStorage.put('${_fileName(state.id, state.look)}${frame ? '-${state.frame + 1}' : ''}.png', writePng(r), what: 'Picture');
      return name == null ? null : 'Written: $name';
    });

/// The endings of the pictures that can be brought in.
const List<String> kPictureEndings = ['png', 'webp', 'jpg', 'jpeg'];

/// Brings a picture in: with the size of the picture or a frame as it is, else as the user wants it to fit. A WebP that is
/// taken as it is stays that file: a painting takes a tenth of the room of a PNG.
Future<void> importPicture(BuildContext context, PictureState state) => _try(context, () async {
      final file = (await StudioStorage.choose(what: 'Picture', endings: kPictureEndings)).firstOrNull;
      if (file == null) return null;
      final raster = await readPicture(file.bytes);
      if (raster == null) return '${file.name} is no picture the editor can read';
      if (!context.mounted) return null;
      final studio = Studio.of(context);
      final made = await showDialog<({Raster raster, bool frame, bool layer, bool asItIs})>(
          context: context, builder: (_) => studio.around(_Import(state, file.name, raster)));
      if (made == null) return null;
      if (made.asItIs && state.look == Look.modern && (pictureHead(file.bytes)?.webp ?? false)) {
        state
          ..flush()
          ..takeFile(file.bytes);
        return null;
      }
      final empty = state.doc == null;
      if (empty) state.startModern(empty: true);
      final d = state.doc!;
      final (x, y) = made.frame ? (state.cell.left, state.cell.top) : (0, 0);
      if (made.layer && !empty) {
        final layer = Raster(d.width, d.height)..put(made.raster, x, y);
        d.addLayer(name: file.name.replaceFirst(RegExp(r'\.\w+$'), ''), raster: layer);
      } else {
        d.place(made.raster, x, y);
      }
      return null;
    });

enum _Fit {
  hard('Scale, hard pixels'),
  soft('Scale, smooth'),
  middle('Keep the size, cut at the edges');

  final String label;
  const _Fit(this.label);
}

class _Import extends StatefulWidget {
  final PictureState state;
  final String name;
  final Raster raster;
  const _Import(this.state, this.name, this.raster);

  @override
  State<_Import> createState() => _ImportState();
}

class _ImportState extends State<_Import> {
  late final (int, int) _whole = (widget.state.id.width * widget.state.look.scale, widget.state.id.height * widget.state.look.scale);
  late final (int, int) _one = (widget.state.id.frameWidth * widget.state.look.scale, widget.state.id.height * widget.state.look.scale);
  bool get _frames => widget.state.id.frames > 1;

  /// A picture as wide as one frame, or closer to its shape, is meant for that frame.
  late bool _frame = _frames && (widget.raster.width / widget.raster.height - _one.$1 / _one.$2).abs() < (widget.raster.width / widget.raster.height - _whole.$1 / _whole.$2).abs();
  late _Fit _fit = widget.state.look == Look.pixel ? _Fit.hard : _Fit.soft;
  bool _layer = false;

  /// Colours: null as they are, 0 those of the palette, else this many.
  int? _colours;
  bool _dither = false;

  (int, int) get _size => _frame ? _one : _whole;
  bool get _exact => (widget.raster.width, widget.raster.height) == _size;

  Raster get _made {
    final (w, h) = _size;
    final r = widget.raster;
    var out = _exact
        ? r.copy()
        : switch (_fit) {
            _Fit.hard => r.scaledHard(w, h),
            _Fit.soft => r.scaledSoft(w, h),
            _Fit.middle => r.crop(PixelRect((r.width - w) ~/ 2, (r.height - h) ~/ 2, w, h)),
          };
    if (_colours != null) out = (_colours == 0 ? widget.state.palette : Palette.reducedOf(out, _colours!)).reduce(out, dither: _dither);
    return out;
  }

  @override
  Widget build(BuildContext context) {
    final r = widget.raster;
    final made = _made;
    final (w, h) = _size;
    final palette = widget.state.palette;
    return AlertDialog(
      title: Text('Import ${widget.name}'),
      content: SizedBox(
        width: 620,
        child: FormScope(
          labelWidth: 110,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Dense.gap, children: [
            BeforeAfter(before: r, after: made, beforeLabel: 'The file, ${r.width} x ${r.height}', afterLabel: 'The picture, $w x $h'),
            const SizedBox(height: 8),
            if (_frames)
              ChoiceBox.of(
                  label: 'Takes',
                  value: _frame,
                  options: [(false, 'All ${widget.state.id.frames} frames'), (true, 'Only frame ${widget.state.frame + 1}')],
                  onChanged: (v) => setState(() => _frame = v! as bool)),
            if (!_exact) ChoiceBox.of(label: 'Size', value: _fit, options: [for (final f in _Fit.values) (f, f.label)], onChanged: (v) => setState(() => _fit = v! as _Fit)),
            ChoiceBox.of(
              label: 'Colours',
              value: _colours,
              options: [
                (null, 'As they are'),
                (0, 'Those of the palette (${palette.colours.length})'),
                for (final n in const [8, 16, 32, 64]) (n, 'At most $n'),
              ],
              onChanged: (v) => setState(() => _colours = v as int?),
            ),
            if (_colours != null) SwitchBox.of(label: 'Mix colours where none fits (dither)', value: _dither, onChanged: (v) => setState(() => _dither = v)),
            if (widget.state.doc != null) SwitchBox.of(label: 'As a layer above the others', value: _layer, onChanged: (v) => setState(() => _layer = v)),
            Note('${made.colours().length} colours'),
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, (raster: made, frame: _frame, layer: _layer, asItIs: _exact && !_frame && !_layer && _colours == null)), child: const Text('Import')),
      ],
    );
  }
}

/// Changes hue, saturation, light and contrast of what is selected, or of the frame, with a look at the result.
Future<void> adjustPicture(BuildContext context, PictureState state) async {
  final done = await showDialog<Raster Function(Raster)>(context: context, builder: (_) => _Adjust(state));
  if (done != null) state.change(done);
}

class _Adjust extends StatefulWidget {
  final PictureState state;
  const _Adjust(this.state);

  @override
  State<_Adjust> createState() => _AdjustState();
}

class _AdjustState extends State<_Adjust> {
  double _hue = 0;
  double _saturation = 0;
  double _light = 0;
  double _contrast = 0;

  Raster _change(Raster r) => adjusted(r, hue: _hue, saturation: _saturation, light: _light, contrast: _contrast);

  Widget _slider(String label, double value, double reach, ValueChanged<double> set) => Row(children: [
        SizedBox(width: 80, child: Text(label, style: Type.label)),
        Expanded(child: Slider(value: value, min: -reach, max: reach, onChanged: (v) => setState(() => set(v)))),
        SizedBox(width: 44, child: Text(reach > 1 ? '${value.round()}°' : '${(value * 100).round()}%', style: Type.small, textAlign: TextAlign.right)),
      ]);

  @override
  Widget build(BuildContext context) {
    final before = widget.state.doc!.copiedOr(widget.state.cell);
    return AlertDialog(
      title: const Text('Hue, light and contrast'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          BeforeAfter(before: before, after: _change(before)),
          const SizedBox(height: 12),
          _slider('Hue', _hue, 180, (v) => _hue = v),
          _slider('Saturation', _saturation, 1, (v) => _saturation = v),
          _slider('Light', _light, 1, (v) => _light = v),
          _slider('Contrast', _contrast, 1, (v) => _contrast = v),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, _change), child: const Text('Apply')),
      ],
    );
  }
}

/// Brings the frame, or what is selected, to fewer colours.
Future<void> reducePicture(BuildContext context, PictureState state) async {
  final studio = Studio.of(context);
  final done = await showDialog<Raster Function(Raster)>(context: context, builder: (_) => studio.around(_Reduce(state)));
  if (done != null) state.change(done);
}

class _Reduce extends StatefulWidget {
  final PictureState state;
  const _Reduce(this.state);

  @override
  State<_Reduce> createState() => _ReduceState();
}

class _ReduceState extends State<_Reduce> {
  /// 0: to the palette, -1: to those a VGA card can show, else this many.
  int _to = 16;
  bool _dither = false;

  Raster _change(Raster r) {
    if (_to == -1) {
      final out = r.copy();
      for (var i = 0; i < out.pixels.length; i++) {
        out.pixels[i] = toVga(out.pixels[i]);
      }
      return out;
    }
    return (_to == 0 ? widget.state.palette : Palette.reducedOf(r, _to)).reduce(r, dither: _dither);
  }

  @override
  Widget build(BuildContext context) {
    final before = widget.state.doc!.copiedOr(widget.state.cell);
    final after = _change(before);
    return AlertDialog(
      title: const Text('Reduce colours'),
      content: SizedBox(
        width: 520,
        child: Column(mainAxisSize: MainAxisSize.min, spacing: Dense.gap, children: [
          BeforeAfter(before: before, after: after, beforeLabel: '${before.colours().length} colours', afterLabel: '${after.colours().length} colours'),
          const SizedBox(height: 8),
          ChoiceBox.of(
            label: 'Colours',
            value: _to,
            options: [
              (0, 'Those of the palette (${widget.state.palette.colours.length})'),
              (-1, 'Those a VGA card can show'),
              for (final n in const [2, 4, 8, 12, 16, 24, 32, 64]) (n, 'At most $n'),
            ],
            onChanged: (v) => setState(() => _to = v! as int),
          ),
          if (_to != -1) SwitchBox.of(label: 'Mix colours where none fits (dither)', value: _dither, onChanged: (v) => setState(() => _dither = v)),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, _change), child: const Text('Apply')),
      ],
    );
  }
}

extension on PictureDoc {
  /// What a change works on: the selection, else a part.
  Raster copiedOr(PixelRect part) => selection != null || floating != null ? copied() : layer.raster.crop(part);
}

/// Two pictures beside each other in boxes of the same size.
class BeforeAfter extends StatelessWidget {
  final Raster before;
  final Raster after;
  final String beforeLabel;
  final String afterLabel;
  const BeforeAfter({super.key, required this.before, required this.after, this.beforeLabel = 'Before', this.afterLabel = 'After'});

  @override
  Widget build(BuildContext context) => Row(spacing: 10, children: [
        for (final (raster, label) in [(before, beforeLabel), (after, afterLabel)])
          Expanded(
            child: Column(spacing: 4, children: [
              Container(height: 190, color: const Color(0xFF0E0E0E), alignment: Alignment.center, padding: const EdgeInsets.all(8), child: RasterView(raster)),
              Text(label, style: Type.small),
            ]),
          ),
      ]);
}

/// Pixels in as much room as whole steps allow.
class RasterView extends StatefulWidget {
  final Raster raster;
  const RasterView(this.raster, {super.key});

  @override
  State<RasterView> createState() => _RasterViewState();
}

class _RasterViewState extends State<RasterView> {
  final LiveImage _image = LiveImage();

  @override
  void initState() {
    super.initState();
    _image.show(widget.raster);
  }

  @override
  void didUpdateWidget(RasterView old) {
    super.didUpdateWidget(old);
    if (!identical(old.raster, widget.raster)) _image.show(widget.raster);
  }

  @override
  void dispose() {
    _image.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, room) {
        final r = widget.raster;
        final fit = math.min(room.maxWidth / r.width, room.maxHeight / r.height);
        final scale = fit >= 1 ? fit.floorToDouble() : fit;
        return CustomPaint(size: Size(r.width * scale, r.height * scale), painter: _RasterPainter(_image));
      });
}

class _RasterPainter extends CustomPainter {
  final LiveImage live;
  _RasterPainter(this.live) : super(repaint: live);

  @override
  void paint(Canvas canvas, Size size) {
    final image = live.image;
    if (image == null) return;
    canvas.drawImageRect(image, Rect.fromLTWH(0, 0, image.width.toDouble(), image.height.toDouble()), Offset.zero & size,
        Paint()..filterQuality = size.width < image.width ? ui.FilterQuality.medium : ui.FilterQuality.none);
  }

  @override
  bool shouldRepaint(_RasterPainter old) => old.live != live;
}

/// Adds a copy of a picture as a new one of its kind and opens it.
Future<void> addCopy(BuildContext context, PictureId from) async {
  final workspace = context.workspace;
  final p = context.project;
  final named = from.kind.isNamed;
  var name = '';
  if (named) {
    final asked = await askText(context, 'New ${from.kind == PictureKind.portrait ? 'portrait' : 'screen'}, a copy of ${from.german.name}',
        initial: '${from.german.name}2', help: 'Small letters, digits, - and _', action: 'Add');
    if (asked == null || !context.mounted) return;
    name = asked.toLowerCase();
  }
  workspace.flush();
  final id = p.addPicture(from, workspace.assets.original(from), name: name);
  if (id == null) return say(context, named ? 'This name is taken, or has other characters than small letters, digits, - and _' : 'All numbers of this kind are taken');
  workspace.open(DocRef.picture('$id'));
}

/// Opens the picture for the other language. The English one starts as a copy of the one for both.
void otherLanguage(BuildContext context, PictureId id) {
  final (p, w) = (context.project, context.workspace);
  w.flush();
  if (!id.isEnglish && !p.hasPicture(id.english)) p.addEnglish(id, w.assets.original(id));
  w.open(DocRef.picture('${id.isEnglish ? id.german : id.english}'));
}

Future<void> resetPicture(BuildContext context, PictureState state) async {
  final uses = state.p.usesOf(state.id).length;
  final question = state.look == Look.modern
      ? 'Remove the modern picture? The modern look shows the pixel one then.'
      : state.id.isEnglish
          ? 'Remove the English version? The game shows the German one then.'
      : state.id.original == null
          ? 'Remove this picture? ${uses == 0 ? 'Nothing shows it.' : '$uses places show it and need another one.'}'
          : 'Give the original picture back?';
  if (!await confirm(context, question, action: 'Remove')) return;
  state.flush();
  // A picture the campaign has added goes with both looks.
  state.p.dropPicture(state.id, state.look == Look.modern || state.id.original != null ? state.look : null);
}

/// The palette as a file for other programs.
Future<void> savePalette(BuildContext context, PictureState state) => _try(context, () async {
      final name = _fileName(state.id, state.look);
      final written = await StudioStorage.put('$name.gpl', utf8.encode(state.palette.toGpl(name)), what: 'Palette');
      return written == null ? null : 'Written: $written';
    });

Future<void> loadPalette(BuildContext context, PictureState state) => _try(context, () async {
      final file = (await StudioStorage.choose(what: 'Palette', endings: const ['gpl', 'pal', 'hex', 'txt', ...kPictureEndings])).firstOrNull;
      if (file == null) return null;
      final picture = await readPicture(file.bytes);
      final palette = picture != null ? Palette.of(picture) : Palette.parse(utf8.decode(file.bytes, allowMalformed: true));
      if (palette == null || palette.isEmpty) return '${file.name} holds no colours the editor can read (.gpl, .pal, .hex or a picture)';
      state.update(() => PictureState.kit
        ..file = palette
        ..source = PaletteSource.file);
      return '${palette.colours.length} colours from ${file.name}';
    });
