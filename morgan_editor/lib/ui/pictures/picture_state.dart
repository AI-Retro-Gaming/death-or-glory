import 'dart:async';
import 'dart:convert';
import 'dart:math' as math;
import 'package:flutter/material.dart' hide Ink;
import 'package:flutter/services.dart';
import '../../graphics/palette.dart';
import '../../graphics/picture_doc.dart';
import '../../graphics/picture_head.dart';
import '../../graphics/raster.dart';
import '../../graphics/selection.dart';
import '../canvas_view.dart';
import '../pictures.dart';
import '../studio.dart';
import 'live_image.dart';
import 'picture_files.dart';

export '../../graphics/palette.dart';
export '../../graphics/picture_doc.dart';
export '../../graphics/raster.dart';
export '../../graphics/selection.dart';
export '../pictures.dart';
export '../studio.dart';

/// The part of the menu "Picture" with files and copies starts here.
const int kPictureFiles = 2;

enum DrawTool {
  pencil('Pencil', Icons.edit, LogicalKeyboardKey.keyB),
  eraser('Eraser', Icons.auto_fix_normal, LogicalKeyboardKey.keyE),
  fill('Fill', Icons.format_color_fill, LogicalKeyboardKey.keyG),
  line('Line', Icons.show_chart, LogicalKeyboardKey.keyL),
  rectangle('Rectangle', Icons.rectangle_outlined, LogicalKeyboardKey.keyU),
  ellipse('Ellipse', Icons.circle_outlined, LogicalKeyboardKey.keyO),
  lighten('Lighten', Icons.wb_sunny_outlined, LogicalKeyboardKey.keyJ),
  darken('Darken', Icons.dark_mode_outlined, LogicalKeyboardKey.keyK),
  picker('Pick a colour', Icons.colorize, LogicalKeyboardKey.keyI),
  select('Select a rectangle', Icons.highlight_alt, LogicalKeyboardKey.keyM),
  lasso('Select freely', Icons.gesture, LogicalKeyboardKey.keyQ),
  wand('Select alike colours', Icons.auto_fix_high, LogicalKeyboardKey.keyW),
  move('Move', Icons.open_with, LogicalKeyboardKey.keyV);

  final String label;
  final IconData icon;
  final LogicalKeyboardKey key;
  const DrawTool(this.label, this.icon, this.key);

  bool get isBrush => this == pencil || this == eraser || this == lighten || this == darken;
  bool get isShape => this == line || this == rectangle || this == ellipse;
  bool get selects => this == select || this == lasso || this == wand;
}

/// What stands around a tile on its canvas.
enum Around {
  nothing('Nothing'),
  itself('Itself, repeated'),
  map('Its neighbours on a map');

  final String label;
  const Around(this.label);
}

/// Where the colours to choose from come from.
enum PaletteSource {
  picture('This picture'),
  sheet('The original sheet'),
  campaign('Custom pictures of this kind'),
  file('A file');

  final String label;
  const PaletteSource(this.label);
}

/// Tool, colours and settings; they stay the same from one picture to the next.
class PaintKit {
  DrawTool tool = DrawTool.pencil;
  Brush brush = const Brush();
  bool filled = false;
  bool perfect = true;
  bool mirrorX = false;
  bool mirrorY = false;
  bool wrap = false;
  int tolerance = 0;
  bool connected = true;
  bool grid = true;
  bool onion = false;
  Around around = Around.nothing;
  Rgba colour = rgba(0, 0, 0);
  Rgba other = rgba(255, 255, 255);
  List<Rgba> recent = [];
  PaletteSource source = PaletteSource.picture;
  Palette? file;

  /// Only colours of the palette are painted.
  bool lock = false;

  /// What was copied out of a picture.
  Raster? clip;
}

/// A picture as it is open for drawing, in the two looks it can have. What is drawn goes into the campaign with every
/// finished stroke, so maps and forms show it at once.
class PictureState extends DocState {
  static final PaintKit kit = PaintKit();

  /// Larger pictures are written once the hand rests: making a PNG takes time.
  static const int _atOnce = 100000;

  final Workspace workspace;
  final PictureId id;
  final Map<Look, PictureDoc> _docs = {};

  /// What the campaign had for a look when its drawing was read or last written.
  final Map<Look, Object?> _sources = {};
  final Set<Look> _open = {};
  Timer? _timer;
  bool _writing = false;

  final Map<Look, ViewPort> _ports = {
    for (final look in Look.values)
      look: ViewPort(levels: const [0.25, 0.5, 1, 2, 3, 4, 6, 8, 10, 12, 16, 20, 24, 32, 40, 48, 64], start: 0),
  };
  final LiveImage live = LiveImage();
  final ValueNotifier<(int, int)?> hover = ValueNotifier(null);
  Look look = Look.pixel;
  int _frame = 0;

  /// The place on a map whose neighbours are shown around a tile.
  int place = 0;

  PictureState(this.workspace, this.id) {
    p.addListener(_projectChanged);
    // A new picture can be there for the modern look alone.
    if (id.original == null && !p.hasLook(id, Look.pixel) && p.hasLook(id, Look.modern)) look = Look.modern;
    _show();
  }

  bool _gone = false;

  @override
  void dispose() {
    _gone = true;
    p.removeListener(_projectChanged);
    _timer?.cancel();
    for (final d in _docs.values) {
      d.dispose();
    }
    for (final port in _ports.values) {
      port.dispose();
    }
    live.dispose();
    hover.dispose();
    super.dispose();
  }

  StudioProject get p => workspace.project;
  GameAssets get assets => workspace.assets;
  ViewPort get port => _ports[look]!;

  void update(VoidCallback change) {
    change();
    refresh();
  }

  // ------------------------------------------------------------ the drawing

  /// The drawing of the look that is shown; null while there is no modern picture.
  PictureDoc? get doc {
    final made = _docs[look] ?? _read(look);
    return made == null ? null : _docs[look] = made;
  }

  bool has(Look l) => l == Look.pixel || _docs.containsKey(l) || p.hasLook(id, l);

  /// The file of a look as the campaign holds it, while nothing was drawn on it.
  String? fileOf(Look l) => _open.contains(l) ? null : p.picture(id)[l.name] as String?;

  /// The look that is open is a WebP nobody has drawn on.
  bool get isWebp => pictureHeadOf(fileOf(look))?.webp ?? false;

  /// The WebP that was unpacked last. The platform does that, a moment later.
  ({String file, Raster? pixels})? _unpacked;

  /// The picture is there, its pixels are not yet.
  bool get waiting => _unpacked != null && _unpacked!.pixels == null && _unpacked!.file == p.picture(id)[look.name] && _failed != _unpacked!.file;
  String? _failed;

  /// The pixels of a WebP the campaign holds for a look, null for another file and until it is unpacked.
  Raster? _webpOf(Look l) {
    final file = p.picture(id)[l.name];
    if (file is! String || !(pictureHeadOf(file)?.webp ?? false)) return null;
    if (_unpacked?.file == file) return _unpacked!.pixels;
    _unpacked = (file: file, pixels: null);
    unawaited(_unpack(l, file));
    return null;
  }

  Future<void> _unpack(Look l, String file) async {
    Raster? pixels;
    try {
      pixels = await readPicture(base64Decode(file));
    } on FormatException {
      // Damaged: the check names it.
    }
    if (_unpacked?.file != file) return;
    final fits = pixels != null && pixels.width == id.width * l.scale && pixels.height == id.height * l.scale;
    if (!fits) _failed = file;
    _unpacked = (file: file, pixels: fits ? pixels : null);
    if (_gone) return;
    if (look == l) _show();
    refresh();
  }

  PictureDoc? _read(Look l) {
    final webp = _webpOf(l);
    final layers = webp != null ? [Layer('Layer 1', webp.copy())] : p.layersOf(id, l);
    _sources[l] = p.picture(id)[l.name];
    final original = l == Look.pixel ? assets.original(id) ?? Raster(id.width, id.height) : null;
    if (layers == null && original == null) return null;
    return _follow(l, PictureDoc.layered(layers ?? [Layer('Layer 1', original!)], cellWidth: id.frameWidth * l.scale, cellHeight: id.height * l.scale));
  }

  PictureDoc _follow(Look l, PictureDoc d) => d..addListener(() => _drawn(l, d));

  void _show() {
    if (has(look)) {
      if (doc case final d?) live.show(d.flat());
    }
  }

  void showLook(Look l) {
    flush();
    look = l;
    _frameChanged();
    _show();
    refresh();
  }

  /// Starts the modern picture: from the pixel one, or empty.
  void startModern({bool empty = false, bool smooth = true, Raster? from}) {
    final (w, h) = (id.width * kModernScale, id.height * kModernScale);
    final source = from ?? _pixels.flat();
    final raster = empty ? Raster(w, h) : (from != null ? from.scaledSoft(w, h) : (smooth ? source.scaledSoft(w, h) : source.scaledHard(w, h)));
    p.putRaster(id, Look.modern, raster);
    look = Look.modern;
    _show();
    refresh();
  }

  /// Makes the pixel picture out of the modern one.
  void makePixels() {
    flush();
    p.putRaster(id, Look.pixel, doc!.flat().scaledSoft(id.width, id.height));
    showLook(Look.pixel);
  }

  /// Takes a file as it is for the look that is open.
  void takeFile(List<int> bytes) {
    p.putPictureFile(id, look, bytes);
    _show();
    refresh();
  }

  PictureDoc get _pixels => _docs[Look.pixel] ??= _read(Look.pixel)!;

  /// The picture in the pixels of the original, whichever look is open.
  Raster get pixels => _pixels.flat();

  void _drawn(Look l, PictureDoc d) {
    if (_docs[l] != d) return;
    if (l == look) live.show(d.flat());
    if (d.drawing || _writing) return;
    if (d.dirty && d.floating == null) {
      _open.add(l);
      if (d.width * d.height * d.layers.length <= _atOnce) {
        _write();
      } else {
        _timer?.cancel();
        _timer = Timer(const Duration(milliseconds: 500), _write);
      }
    }
    refresh();
  }

  void _write() {
    _timer?.cancel();
    _writing = true;
    for (final l in _open) {
      final d = _docs[l]!;
      final original = l == Look.pixel ? assets.original(id) : null;
      // Undone back to the original: the campaign needs no picture of its own then.
      final plain = original != null && d.layers.length == 1 && p.picture(id).keys.every(const {'pixel', 'layers'}.contains) && d.flat().sameAs(original);
      if (!plain) {
        p.putPicture(id, l, d, merge: 'picture/$id/${identityHashCode(d)}');
      } else if (p.hasPicture(id)) {
        p.dropPicture(id, l);
      }
      _sources[l] = p.picture(id)[l.name];
      d.markSaved();
    }
    _open.clear();
    _writing = false;
  }

  @override
  void flush() {
    final d = _docs[look];
    if (d == null) return;
    d
      ..endStroke()
      ..dropFloating();
    if (_open.isNotEmpty) _write();
  }

  /// Something else has changed the picture: an undo of the campaign, a reset, an import.
  void _projectChanged() {
    if (_writing) return;
    var other = false;
    for (final l in _docs.keys.toList()) {
      if (_open.contains(l) || p.picture(id)[l.name] == _sources[l]) continue;
      final gone = _docs.remove(l)!;
      WidgetsBinding.instance.addPostFrameCallback((_) => gone.dispose());
      other = true;
    }
    if (!other) return;
    if (!has(look)) look = Look.pixel;
    if (p.pictureExists(id)) _show();
    scheduleMicrotask(refresh);
  }

  // ----------------------------------------------------------------- frames

  int get frame => _frame.clamp(0, id.frames - 1);
  void showFrame(int f) => update(() {
        doc?.dropFloating();
        _frame = f % id.frames;
        _frameChanged();
      });

  /// What is selected goes along to the same place of the frame that is shown, and no line starts in another one.
  void _frameChanged() {
    _lastPoint = null;
    final d = has(look) ? doc : null;
    final s = d?.selection;
    if (d == null || s == null || s.isEmpty) return;
    final from = d.cell(d.cellAt(s.bounds.left, s.bounds.top));
    if (from.left != cell.left || from.top != cell.top) d.select(s.shifted(cell.left - from.left, cell.top - from.top));
  }

  /// The part of the drawing the canvas shows.
  PixelRect get cell => doc!.cell(frame);

  /// The runs of frames the game shows, with the time each stands.
  List<({String name, List<int> frames, Duration time})> get clips => switch (id.kind) {
        PictureKind.figure => [
            (name: 'Walk', frames: const [0, 1], time: const Duration(milliseconds: 455)),
            if (id.group == 'el') (name: 'Throw', frames: const [2, 3, 4, 5], time: const Duration(milliseconds: 114)),
          ],
        PictureKind.spell => [(name: 'Cast', frames: [for (var i = 0; i < kSpellFrames; i++) i], time: const Duration(milliseconds: 114))],
        _ => const [],
      };

  void copyFrame(int from) => doc?.place(doc!.layer.raster.crop(doc!.cell(from)), cell.left, cell.top);

  // ---------------------------------------------------------------- colours

  Palette get palette => switch (kit.source) {
        PaletteSource.picture => _ofPicture(),
        PaletteSource.sheet => _ofSheet ??= Palette.of(assets.sheetOf(id) ?? pixels),
        PaletteSource.campaign => p.ownPalette(id.kind),
        PaletteSource.file => kit.file ?? Palette(const []),
      };
  Palette? _ofSheet;
  Palette? _ofThis;
  (PictureDoc, int)? _ofThisStamp;

  Palette _ofPicture() {
    final d = doc ?? _pixels;
    // While a stroke is drawn the palette stays.
    if (_ofThis == null || (_ofThisStamp != (d, d.stamp) && !d.drawing)) {
      _ofThis = Palette.of(d.flat());
      _ofThisStamp = (d, d.stamp);
    }
    return _ofThis!;
  }

  void takeColour(Rgba c, {bool other = false}) => update(() {
        other ? kit.other = c : kit.colour = c;
        if (kit.tool == DrawTool.eraser || kit.tool == DrawTool.picker) kit.tool = DrawTool.pencil;
      });

  void swapColours() => update(() {
        final first = kit.colour;
        kit.colour = kit.other;
        kit.other = first;
      });

  Rgba get _paint => kit.lock && !palette.isEmpty ? palette.nearest(kit.colour) : kit.colour;

  void _remember(Rgba c) => kit.recent = [c, ...kit.recent.where((r) => r != c)].take(16).toList();

  // ------------------------------------------------------------ the pointer

  final List<(int, int)> _path = [];
  (int, int)? _start;
  (int, int)? _lastPoint;
  int _drag = 0;

  /// The tool of the drag that goes on; Alt picks a colour in between.
  DrawTool _now = DrawTool.pencil;

  /// The rectangle or line that is being drawn as a selection.
  PixelRect? box;
  List<(int, int)>? lasso;

  static bool get _shift => HardwareKeyboard.instance.isShiftPressed;
  static bool get _alt => HardwareKeyboard.instance.isAltPressed;

  /// [x] and [y] are pixels of the frame that is shown.
  void press(int x, int y) {
    final d = doc;
    if (d == null) return;
    final at = (x + cell.left, y + cell.top);
    _now = _alt && !kit.tool.selects ? DrawTool.picker : kit.tool;
    if ((_now == DrawTool.fill || _now == DrawTool.picker || _now == DrawTool.wand) && !cell.contains(at.$1, at.$2)) return;
    _start = at;
    _path
      ..clear()
      ..add(at);
    switch (_now) {
      case DrawTool.pencil || DrawTool.eraser || DrawTool.lighten || DrawTool.darken:
        if (_now == DrawTool.pencil) _remember(_paint);
        d.beginStroke(_paint, kit.brush,
            ink: switch (_now) { DrawTool.eraser => Ink.erase, DrawTool.lighten => Ink.lighten, DrawTool.darken => Ink.darken, _ => Ink.paint },
            clip: cell,
            wrap: kit.wrap,
            mirrorX: kit.mirrorX,
            mirrorY: kit.mirrorY,
            palette: palette);
        // Shift goes on from where the last stroke ended.
        d.strokeTo(_shift && _lastPoint != null ? linePoints(_lastPoint!, at) : [at]);
      case DrawTool.line || DrawTool.rectangle || DrawTool.ellipse:
        _remember(_paint);
        d.beginStroke(_paint, kit.brush, clip: cell, wrap: kit.wrap, mirrorX: kit.mirrorX, mirrorY: kit.mirrorY);
        d.strokeTo(_shape(at, at), anew: true);
      case DrawTool.fill:
        _remember(_paint);
        d.fillAt(at.$1, at.$2, _paint, tolerance: kit.tolerance, connected: kit.connected, within: cell);
      case DrawTool.picker:
        _pick(at);
      case DrawTool.select:
        box = PixelRect.between(at.$1, at.$2, at.$1, at.$2);
        hover.value = (x, y);
      case DrawTool.lasso:
        lasso = [at];
      case DrawTool.wand:
        _select(Selection.like(d.flat(), at.$1, at.$2, tolerance: kit.tolerance, connected: kit.connected, within: cell));
      case DrawTool.move:
        if (d.floating != null) return;
        if (d.selection == null) d.select(Selection.rect(d.width, d.height, cell));
        d.lift(within: cell);
    }
    refresh();
  }

  void drag(int x, int y) {
    final d = doc;
    if (d == null || _start == null || _path.isEmpty) return;
    final at = (x + cell.left, y + cell.top);
    final last = _path.last;
    if (at == last) return;
    _path.add(at);
    switch (_now) {
      case DrawTool.pencil when kit.perfect && kit.brush.size == 1:
        d.strokeTo(pixelPerfect([_path.first, for (var i = 1; i < _path.length; i++) ...linePoints(_path[i - 1], _path[i]).skip(1)]), anew: true);
      case DrawTool.pencil || DrawTool.eraser || DrawTool.lighten || DrawTool.darken:
        d.strokeTo(linePoints(last, at));
      case DrawTool.line || DrawTool.rectangle || DrawTool.ellipse:
        d.strokeTo(_shape(_start!, at), anew: true);
      case DrawTool.picker:
        _pick(at);
      case DrawTool.select:
        final (ex, ey) = _shift && d.selection == null ? _square(_start!, at) : at;
        box = PixelRect.between(_start!.$1, _start!.$2, ex, ey).intersect(cell);
        refresh();
      case DrawTool.lasso:
        lasso!.addAll(linePoints(last, at).skip(1));
        refresh();
      case DrawTool.move:
        d.moveFloating(at.$1 - last.$1, at.$2 - last.$2, merge: 'drag$_drag');
      case DrawTool.fill || DrawTool.wand:
        break;
    }
  }

  void release({bool cancelled = false}) {
    final d = doc;
    if (d == null || _start == null) return;
    final (rect, line) = (box, lasso);
    box = null;
    lasso = null;
    _drag++;
    if (d.drawing) {
      _lastPoint = _path.last;
      cancelled ? d.cancelStroke() : d.endStroke();
    } else if (!cancelled && rect != null) {
      // A click without a drag selects nothing.
      _path.length == 1 ? d.select(null) : _select(Selection.rect(d.width, d.height, rect));
    } else if (!cancelled && line != null) {
      line.length < 3 ? d.select(null) : _select(Selection.lasso(d.width, d.height, line));
    }
    _start = null;
    refresh();
  }

  void _select(Selection s) =>
      _choose(Selection.combine(doc!.selection, s, _shift ? SelectMode.add : (_alt ? SelectMode.subtract : SelectMode.replace)));

  /// Selects no more than the frame that is shown: what is out of sight must not change.
  void _choose(Selection? s) {
    final d = doc!;
    d.select(s == null ? null : Selection.combine(s, Selection.rect(d.width, d.height, cell), SelectMode.intersect));
  }

  void _pick((int, int) at) {
    final c = doc!.flat().at(at.$1, at.$2);
    if (alphaOf(c) != 0) update(() => kit.colour = c);
  }

  /// The end of a line of a multiple of 45 degrees, or the corner of a square.
  (int, int) _square((int, int) from, (int, int) to, {bool line = false}) {
    final (dx, dy) = (to.$1 - from.$1, to.$2 - from.$2);
    final most = math.max(dx.abs(), dy.abs());
    if (line && dy.abs() * 2 < dx.abs()) return (to.$1, from.$2);
    if (line && dx.abs() * 2 < dy.abs()) return (from.$1, to.$2);
    return (from.$1 + most * (dx < 0 ? -1 : 1), from.$2 + most * (dy < 0 ? -1 : 1));
  }

  List<(int, int)> _shape((int, int) from, (int, int) to) {
    final end = _shift ? _square(from, to, line: _now == DrawTool.line) : to;
    final r = PixelRect.between(from.$1, from.$2, end.$1, end.$2);
    return switch (_now) {
      DrawTool.rectangle => rectPoints(r, filled: kit.filled),
      DrawTool.ellipse => ellipsePoints(r, filled: kit.filled),
      _ => linePoints(from, end),
    };
  }

  // ------------------------------------------------------------------ steps

  @override
  bool get canUndo => _docs[look]?.canUndo ?? false;
  @override
  bool get canRedo => _docs[look]?.canRedo ?? false;
  @override
  void undo() => _travel((d) => d.undo());
  @override
  void redo() => _travel((d) => d.redo());

  /// A step back or forward can bring a selection of another frame back; that frame is shown then.
  void _travel(void Function(PictureDoc d) step) {
    final d = doc;
    if (d == null) return;
    step(d);
    final s = d.selection?.bounds;
    if (s != null && !s.isEmpty) _frame = d.cellAt(s.left, s.top);
    refresh();
  }

  void copy() => update(() => kit.clip = doc!.selection == null && doc!.floating == null ? doc!.layer.raster.crop(cell) : doc!.copied());

  void cut() {
    copy();
    _clear();
  }

  /// Puts what was copied into the middle of what is shown, ready to be moved.
  void paste([Raster? what]) {
    final r = what ?? kit.clip;
    final d = doc;
    if (r == null || d == null) return;
    d.paste(r, cell.left + (cell.width - r.width) ~/ 2, cell.top + (cell.height - r.height) ~/ 2, within: cell);
    update(() => kit.tool = DrawTool.move);
  }

  void _clear() {
    final d = doc!;
    if (d.selection == null && d.floating == null) {
      d.change((part) => Raster(part.width, part.height), where: cell);
    } else {
      d.clearSelected();
    }
  }

  /// Changes the selection, or the whole frame.
  void change(Raster Function(Raster part) work) => doc?.change(work, where: cell);

  void turn() {
    final d = doc!;
    if (d.floating == null) {
      if (d.selection == null) d.select(Selection.rect(d.width, d.height, cell));
      d.lift(within: cell);
    }
    if (d.floating != null) d.change((part) => part.turnedRight());
  }

  /// Moves what is selected by a pixel; without a selection the frame rolls around.
  void nudge(int dx, int dy) {
    final d = doc!;
    if (d.selection == null && d.floating == null) return change((part) => part.rolled(dx, dy));
    if (d.floating == null) d.lift(within: cell);
    d.moveFloating(dx, dy, merge: 'nudge');
  }

  void use(DrawTool t) => update(() {
        if (t != DrawTool.move) doc?.dropFloating();
        kit.tool = t;
      });

  void escape() {
    final d = doc;
    if (d == null) return;
    if (d.drawing) return d.cancelStroke();
    d.select(null);
  }

  @override
  List<Command> commands(BuildContext context) {
    final d = has(look) ? doc : null;
    SingleActivator plain(LogicalKeyboardKey k) => SingleActivator(k);
    SingleActivator ctrl(LogicalKeyboardKey k) => SingleActivator(k, control: true);
    SingleActivator shift(LogicalKeyboardKey k) => SingleActivator(k, shift: true);
    VoidCallback? ifOpen(VoidCallback run) => d == null ? null : run;
    return [
      Command('Edit', 'Cut', ifOpen(cut), icon: Icons.content_cut, key: ctrl(LogicalKeyboardKey.keyX), group: 2),
      Command('Edit', 'Copy', d == null ? null : copy, icon: Icons.copy, key: ctrl(LogicalKeyboardKey.keyC), group: 2),
      Command('Edit', 'Paste', kit.clip == null ? null : ifOpen(paste), icon: Icons.paste, key: ctrl(LogicalKeyboardKey.keyV), group: 2),
      Command('Edit', 'Clear', ifOpen(_clear), icon: Icons.delete_outline, key: plain(LogicalKeyboardKey.delete), group: 2),
      Command('Edit', 'Select all', d == null ? null : () => d.select(Selection.rect(d.width, d.height, cell)), key: ctrl(LogicalKeyboardKey.keyA), group: 3),
      Command('Edit', 'Select drawn pixels', d == null ? null : () => _choose(Selection.ofContent(d.layer.raster)), group: 3),
      Command('Edit', 'Invert selection', d?.selection == null ? null : () => _choose(d!.selection!.inverted()), key: const SingleActivator(LogicalKeyboardKey.keyI, control: true), group: 3),
      Command('Edit', 'Deselect', d == null ? null : escape, key: plain(LogicalKeyboardKey.escape), group: 3),
      Command('Picture', 'Flip left and right', ifOpen(() => change((r) => r.mirrored())), icon: Icons.swap_horiz, key: shift(LogicalKeyboardKey.keyH)),
      Command('Picture', 'Flip top and bottom', ifOpen(() => change((r) => r.flipped())), icon: Icons.swap_vert, key: shift(LogicalKeyboardKey.keyV)),
      Command('Picture', 'Turn right', ifOpen(turn), icon: Icons.rotate_right, key: shift(LogicalKeyboardKey.keyR)),
      Command('Picture', 'Outline with the colour', ifOpen(() => d!.outline(_paint, where: cell)), icon: Icons.border_style, group: 1),
      Command('Picture', 'Replace the second colour by the first', ifOpen(() => d!.replaceColour(kit.other, _paint, where: cell)), icon: Icons.find_replace, group: 1),
      Command('Picture', 'Hue, light and contrast...', ifOpen(() => adjustPicture(context, this)), icon: Icons.tune, group: 1),
      Command('Picture', 'Reduce colours...', ifOpen(() => reducePicture(context, this)), icon: Icons.gradient, group: 1),
      if (look == Look.modern) Command('Picture', 'Make the pixel picture from it', ifOpen(makePixels), icon: Icons.grid_4x4, group: 1),
      Command('Picture', 'Import a picture...', () => importPicture(context, this), icon: Icons.file_open_outlined, group: kPictureFiles),
      Command('Picture', isWebp ? 'Export as WebP...' : 'Export as PNG...', d == null ? null : () => exportPicture(context, this), icon: Icons.save_alt, group: kPictureFiles),
      if (id.frames > 1)
        Command('Picture', 'Export this frame as PNG...', d == null ? null : () => exportPicture(context, this, frame: true), icon: Icons.crop_original, group: kPictureFiles),
      if (id.kind.hasLanguages) Command('Picture', id.isEnglish ? 'Go to the German version' : 'English version', () => otherLanguage(context, id), icon: Icons.translate, group: kPictureFiles + 1),
      Command('Picture', 'Add as a new picture...', id.kind.isClosed ? null : () => addCopy(context, id), icon: Icons.add_photo_alternate_outlined, group: kPictureFiles + 1),
      Command('Picture', look == Look.modern ? 'Remove the modern picture' : 'Reset to the original', ifOpen(() => resetPicture(context, this)),
          icon: Icons.settings_backup_restore, group: kPictureFiles + 1),
      for (final t in DrawTool.values)
        Command('Tool', t.label, d == null ? null : () => use(t), icon: t.icon, key: plain(t.key), checked: kit.tool == t),
      Command('Tool', 'Swap the colours', swapColours, icon: Icons.swap_horiz, key: plain(LogicalKeyboardKey.keyX), group: 1),
      Command('Tool', 'Larger tip', () => _resize(1), key: plain(LogicalKeyboardKey.bracketRight), group: 1),
      Command('Tool', 'Smaller tip', () => _resize(-1), key: plain(LogicalKeyboardKey.bracketLeft), group: 1),
      for (final (key, dx, dy) in const [
        (LogicalKeyboardKey.arrowLeft, -1, 0),
        (LogicalKeyboardKey.arrowRight, 1, 0),
        (LogicalKeyboardKey.arrowUp, 0, -1),
        (LogicalKeyboardKey.arrowDown, 0, 1),
      ])
        Command('', 'Move by a pixel', ifOpen(() => nudge(dx, dy)), key: plain(key)),
      if (id.frames > 1) ...[
        Command('View', 'Next frame', () => showFrame(frame + 1), key: plain(LogicalKeyboardKey.period), group: 3),
        Command('View', 'Previous frame', () => showFrame(frame - 1), key: plain(LogicalKeyboardKey.comma), group: 3),
        Command('View', 'Onion skin', () => update(() => kit.onion = !kit.onion), checked: kit.onion, key: shift(LogicalKeyboardKey.keyO), group: 3),
      ],
      Command('View', 'Pixel grid', () => update(() => kit.grid = !kit.grid), checked: kit.grid, key: shift(LogicalKeyboardKey.keyG), group: 3),
      Command('View', 'Zoom in', port.zoomIn, icon: Icons.zoom_in, key: plain(LogicalKeyboardKey.equal), group: 4),
      Command('View', 'Zoom out', port.zoomOut, icon: Icons.zoom_out, key: plain(LogicalKeyboardKey.minus), group: 4),
      Command('View', 'Whole picture', port.fit, icon: Icons.fit_screen_outlined, key: plain(LogicalKeyboardKey.digit0), group: 4),
    ];
  }

  void _resize(int by) => update(() => kit.brush = kit.brush.copyWith(size: (kit.brush.size + by).clamp(1, 64)));
}
