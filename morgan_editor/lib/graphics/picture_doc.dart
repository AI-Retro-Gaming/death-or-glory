import 'dart:math' as math;
import 'package:flutter/foundation.dart';
import 'palette.dart';
import 'raster.dart';
import 'selection.dart';

/// One layer of a picture. It never changes: an edit puts another one in its place, so undo can keep the old one.
@immutable
class Layer {
  final String name;
  final Raster raster;
  final bool visible;

  /// 0 to 255.
  final int opacity;
  final Blend blend;

  const Layer(this.name, this.raster, {this.visible = true, this.opacity = 255, this.blend = Blend.normal});

  Layer copyWith({String? name, Raster? raster, bool? visible, int? opacity, Blend? blend}) => Layer(name ?? this.name, raster ?? this.raster,
      visible: visible ?? this.visible, opacity: opacity ?? this.opacity, blend: blend ?? this.blend);
}

/// What a stroke does to the pixels it touches.
enum Ink { paint, erase, lighten, darken }

/// The pattern of a brush: every pixel, or one of two or four as pixel art mixes colours.
enum Weave {
  full('Solid'),
  half('Every second pixel'),
  quarter('Every fourth pixel');

  final String label;
  const Weave(this.label);

  bool has(int x, int y) => switch (this) {
        full => true,
        half => (x + y).isEven,
        quarter => x.isEven && y.isEven,
      };
}

/// The tip strokes are drawn with.
@immutable
class Brush {
  final int size;
  final bool round;

  /// 1: a hard edge, as pixel art needs it; less: it fades out.
  final double hardness;
  final int opacity;
  final Weave weave;
  const Brush({this.size = 1, this.round = false, this.hardness = 1, this.opacity = 255, this.weave = Weave.full});

  Brush copyWith({int? size, bool? round, double? hardness, int? opacity, Weave? weave}) => Brush(
      size: size ?? this.size,
      round: round ?? this.round,
      hardness: hardness ?? this.hardness,
      opacity: opacity ?? this.opacity,
      weave: weave ?? this.weave);

  /// How much each pixel of the tip covers, 0 to 255, [size] x [size].
  Uint8List cover() {
    final out = Uint8List(size * size);
    final middle = size / 2;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final reach = math.sqrt(math.pow(x + 0.5 - middle, 2) + math.pow(y + 0.5 - middle, 2)) / middle;
        final part = switch (reach) {
          _ when !round && hardness >= 1 => 1.0,
          > 1.0 when size > 2 => 0.0,
          _ when hardness >= 1 || reach <= hardness => 1.0,
          _ => 1 - (reach - hardness) / (1 - hardness),
        };
        out[y * size + x] = (part.clamp(0, 1) * opacity).round();
      }
    }
    return out;
  }
}

/// Pixels lifted out of a layer, on their way to another place.
@immutable
class Floating {
  final Raster raster;
  final int x;
  final int y;

  /// Where they can be laid down: what hangs over its edge is cut off.
  final PixelRect within;
  const Floating(this.raster, this.x, this.y, this.within);

  PixelRect get place => raster.bounds.shift(x, y);

  Floating at(int x, int y, [Raster? other]) => Floating(other ?? raster, x, y, within);

  /// A copy of [below] with them on it.
  Raster on(Raster below) {
    final part = place.intersect(within);
    final out = below.copy();
    return part.isEmpty ? out : (out..draw(raster.crop(part.shift(-x, -y)), part.left, part.top));
  }
}

class _State {
  final List<Layer> layers;
  final int active;
  final Selection? selection;
  final Floating? floating;
  final int width;
  final int height;
  const _State(this.layers, this.active, this.selection, this.floating, this.width, this.height);
}

/// A picture that is being drawn: its layers, what is selected, undo and redo. A sheet has cells of the same size,
/// the frames of an animation or the tiles of a set.
class PictureDoc extends ChangeNotifier {
  static const int _maxSteps = 200;
  static const int _maxBytes = 192 * 1024 * 1024;

  int width;
  int height;

  /// Size of a cell of a sheet; that of the picture when it is no sheet.
  int cellWidth;
  int cellHeight;

  List<Layer> _layers;
  int _active = 0;
  Selection? _selection;
  Floating? _floating;
  final List<_State> _undo = [];
  final List<_State> _redo = [];
  _State? _saved;

  /// Counts the changes of the picture, for views that keep an image of it.
  int stamp = 0;
  Raster? _flat;
  int _flatStamp = -1;

  _Stroke? _stroke;

  PictureDoc(Raster raster, {int? cellWidth, int? cellHeight, String layer = 'Layer 1'})
      : this.layered([Layer(layer, raster)], cellWidth: cellWidth, cellHeight: cellHeight);

  PictureDoc.layered(List<Layer> layers, {int? cellWidth, int? cellHeight})
      : assert(layers.isNotEmpty),
        _layers = List.unmodifiable(layers),
        width = layers.first.raster.width,
        height = layers.first.raster.height,
        cellWidth = cellWidth ?? layers.first.raster.width,
        cellHeight = cellHeight ?? layers.first.raster.height,
        _active = layers.length - 1 {
    _saved = _now;
  }

  List<Layer> get layers => _layers;
  int get active => _active;
  Layer get layer => _layers[_active];
  Selection? get selection => _selection;
  Floating? get floating => _floating;
  PixelRect get bounds => PixelRect(0, 0, width, height);
  int get columns => math.max(1, width ~/ cellWidth);
  int get rows => math.max(1, height ~/ cellHeight);
  int get cells => columns * rows;
  PixelRect cell(int i) => PixelRect(i % columns * cellWidth, i ~/ columns * cellHeight, cellWidth, cellHeight);

  /// The cell a pixel is in, -1 outside.
  int cellAt(int x, int y) => bounds.contains(x, y) && x ~/ cellWidth < columns && y ~/ cellHeight < rows ? y ~/ cellHeight * columns + x ~/ cellWidth : -1;

  bool get canUndo => _undo.isNotEmpty;
  bool get canRedo => _redo.isNotEmpty;

  /// The pixels differ from what was last marked as saved.
  bool get dirty => !identical(_saved!.layers, _layers) || !identical(_saved!.floating, _floating);

  void markSaved() {
    _saved = _now;
    notifyListeners();
  }

  /// All layers together, with what floats above the active one.
  Raster flat() {
    if (_flatStamp == stamp) return _flat!;
    // One plain layer is the picture itself.
    if (_layers.length == 1 && _floating == null && layer.visible && layer.opacity == 255) return layer.raster;
    final out = Raster(width, height);
    for (final (i, l) in _layers.indexed) {
      if (!l.visible) continue;
      var raster = l.raster;
      if (i == _active && _floating != null) {
        raster = _floating!.on(raster);
      }
      out.draw(raster, 0, 0, opacity: l.opacity, blend: l.blend);
    }
    _flat = out;
    _flatStamp = stamp;
    return out;
  }

  // ------------------------------------------------------------------ steps

  _State get _now => _State(_layers, _active, _selection, _floating, width, height);

  void _touch() {
    stamp++;
    notifyListeners();
  }

  /// One step that can be undone. [work] sets the new state.
  void _step(VoidCallback work) {
    endStroke();
    final before = _now;
    work();
    _keep(before);
    _touch();
  }

  void _keep(_State before) {
    _undo.add(before);
    _redo.clear();
    // Pictures that several steps share count once.
    final seen = <Raster>{for (final l in _layers) l.raster};
    var bytes = 0;
    for (var i = _undo.length - 1; i >= 0; i--) {
      for (final l in _undo[i].layers) {
        if (seen.add(l.raster)) bytes += l.raster.pixels.lengthInBytes;
      }
      if (bytes > _maxBytes || _undo.length - i > _maxSteps) {
        _undo.removeRange(0, i + 1);
        return;
      }
    }
  }

  void undo() => _travel(_undo, _redo);
  void redo() => _travel(_redo, _undo);

  void _travel(List<_State> from, List<_State> to) {
    endStroke();
    if (from.isEmpty) return;
    to.add(_now);
    final s = from.removeLast();
    _layers = s.layers;
    _active = s.active;
    _selection = s.selection;
    _floating = s.floating;
    width = s.width;
    height = s.height;
    _touch();
  }

  void _put(int i, Layer l) => _layers = List.unmodifiable([..._layers]..[i] = l);

  // ----------------------------------------------------------------- layers

  void choose(int layer) {
    if (layer == _active || layer < 0 || layer >= _layers.length) return;
    dropFloating();
    _active = layer;
    _touch();
  }

  void addLayer({String? name, Raster? raster}) => _step(() {
        _merge();
        final layer = Layer(name ?? _freeName(), raster ?? Raster(width, height));
        _layers = List.unmodifiable([..._layers]..insert(_active + 1, layer));
        _active++;
      });

  String _freeName() {
    var n = _layers.length + 1;
    while (_layers.any((l) => l.name == 'Layer $n')) {
      n++;
    }
    return 'Layer $n';
  }

  void copyLayer() => addLayer(name: '${layer.name} copy', raster: layer.raster.copy());

  void removeLayer() {
    if (_layers.length < 2) return;
    _step(() {
      _floating = null;
      _layers = List.unmodifiable([..._layers]..removeAt(_active));
      _active = math.max(0, _active - 1);
    });
  }

  /// Moves the active layer to another place, 0 is the lowest.
  void moveLayer(int to) {
    if (to < 0 || to >= _layers.length || to == _active) return;
    _step(() {
      final list = [..._layers];
      list.insert(to, list.removeAt(_active));
      _layers = List.unmodifiable(list);
      _active = to;
    });
  }

  /// Whether the active layer and the one below can become one without a change of the picture: both are shown, and
  /// none of them is blended with a layer below the two.
  bool get canMergeDown {
    if (_active == 0) return false;
    final (below, above) = (_layers[_active - 1], layer);
    return below.visible && above.visible && (_active == 1 || (below.blend == Blend.normal && above.blend == Blend.normal));
  }

  /// Makes one layer of the active one and that below, with their opacity in its pixels.
  void mergeDown() {
    if (!canMergeDown) return;
    _step(() {
      _merge();
      final (below, above) = (_layers[_active - 1], layer);
      final raster = Raster(width, height)
        ..draw(below.raster, 0, 0, opacity: below.opacity, blend: below.blend)
        ..draw(above.raster, 0, 0, opacity: above.opacity, blend: above.blend);
      _layers = List.unmodifiable([..._layers]..replaceRange(_active - 1, _active + 1, [Layer(below.name, raster)]));
      _active--;
    });
  }

  void changeLayer(int i, {String? name, bool? visible, int? opacity, Blend? blend}) =>
      _step(() => _put(i, _layers[i].copyWith(name: name, visible: visible, opacity: opacity, blend: blend)));

  // -------------------------------------------------------------- selection

  void select(Selection? s) {
    if (s == null && _selection == null && _floating == null) return;
    _step(() {
      _merge();
      _selection = s == null || s.isEmpty ? null : s;
    });
  }

  void selectAll() => select(Selection.rect(width, height, bounds));

  /// Lays down what floats; a step of its own.
  void dropFloating() {
    if (_floating != null) _step(_merge);
  }

  void _merge() {
    final f = _floating;
    if (f == null) return;
    _put(_active, layer.copyWith(raster: f.on(layer.raster)));
    _floating = null;
    // What was cut off is no longer selected.
    if (_selection != null) _selection = Selection.combine(_selection, Selection.rect(width, height, f.within), SelectMode.intersect);
  }

  /// The selected pixels of the active layer, cut to their bounds; of the whole layer without a selection.
  Raster copied() {
    if (_floating != null) return _floating!.raster.copy();
    final s = _selection;
    final r = s?.bounds ?? bounds;
    final out = layer.raster.crop(r);
    if (s != null) {
      for (var y = 0; y < r.height; y++) {
        for (var x = 0; x < r.width; x++) {
          if (!s.contains(r.left + x, r.top + y)) out.set(x, y, kClear);
        }
      }
    }
    return out;
  }

  /// Takes the selected pixels out of the layer, so that they can be moved [within] a part of the picture.
  void lift({PixelRect? within}) {
    if (_floating != null || _selection == null) return;
    final part = copied();
    if (part.content().isEmpty) return;
    _step(() {
      final r = _selection!.bounds;
      _put(_active, layer.copyWith(raster: _without(_selection!)));
      _floating = Floating(part, r.left, r.top, within ?? bounds);
    });
  }

  Raster _without(Selection s) {
    final raster = layer.raster.copy();
    for (var y = s.bounds.top; y < s.bounds.bottom; y++) {
      for (var x = s.bounds.left; x < s.bounds.right; x++) {
        if (s.contains(x, y)) raster.set(x, y, kClear);
      }
    }
    return raster;
  }

  /// Lets a picture float at a place, ready to be moved [within] a part of the picture.
  void paste(Raster r, int x, int y, {PixelRect? within}) => _step(() {
        _merge();
        _floating = Floating(r, x, y, within ?? bounds);
        _selection = Selection.rect(width, height, r.bounds.shift(x, y));
      });

  /// Moves what floats. The steps of one drag have the same [merge] and are undone together.
  void moveFloating(int dx, int dy, {Object? merge}) {
    final f = _floating;
    if (f == null || (dx == 0 && dy == 0)) return;
    void work() {
      _floating = f.at(f.x + dx, f.y + dy);
      _selection = _selection?.shifted(dx, dy);
    }

    if (merge != null && merge == _dragged) {
      work();
      return _touch();
    }
    _step(work);
    _dragged = merge;
  }

  Object? _dragged;

  void clearSelected() => _step(() {
        if (_floating != null) {
          _floating = null;
        } else {
          _put(_active, layer.copyWith(raster: _selection == null ? Raster(width, height) : _without(_selection!)));
        }
      });

  // ------------------------------------------------------- the whole picture

  /// Changes what is selected (or floats), without a selection the part [where] of the active layer.
  void change(Raster Function(Raster part) work, {PixelRect? where}) => _step(() {
        final f = _floating;
        if (f != null) {
          final raster = work(f.raster);
          _floating = f.at(f.x, f.y, raster);
          _selection = Selection.rect(width, height, raster.bounds.shift(f.x, f.y));
          return;
        }
        final r = _selection?.bounds ?? (where ?? bounds).intersect(bounds);
        final done = work(layer.raster.crop(r));
        final raster = layer.raster.copy();
        for (var y = 0; y < r.height; y++) {
          for (var x = 0; x < r.width; x++) {
            if (_selection == null || _selection!.contains(r.left + x, r.top + y)) raster.set(r.left + x, r.top + y, done.at(x, y));
          }
        }
        _put(_active, layer.copyWith(raster: raster));
      });

  /// The same for all layers; the size of the picture may change.
  void changeAll(Raster Function(Raster layer) work, {int? cellWidth, int? cellHeight}) => _step(() {
        _merge();
        _layers = List.unmodifiable([for (final l in _layers) l.copyWith(raster: work(l.raster))]);
        width = _layers.first.raster.width;
        height = _layers.first.raster.height;
        this.cellWidth = cellWidth ?? this.cellWidth;
        this.cellHeight = cellHeight ?? this.cellHeight;
        _selection = null;
      });

  /// Puts a picture on the active layer, clear pixels too.
  void place(Raster r, int x, int y) => _step(() {
        _merge();
        _put(_active, layer.copyWith(raster: layer.raster.copy()..put(r, x, y)));
      });

  /// A line of [colour] around the content, inside the same cell.
  void outline(Rgba colour, {PixelRect? where, bool corners = false}) => change((part) {
        final out = part.copy();
        for (var y = 0; y < part.height; y++) {
          for (var x = 0; x < part.width; x++) {
            if (alphaOf(part.at(x, y)) != 0) continue;
            final near = [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1), if (corners) ...[(x - 1, y - 1), (x + 1, y - 1), (x - 1, y + 1), (x + 1, y + 1)]];
            if (near.any((n) => alphaOf(part.at(n.$1, n.$2)) != 0)) out.set(x, y, colour);
          }
        }
        return out;
      }, where: where);

  void replaceColour(Rgba from, Rgba to, {PixelRect? where}) => change((part) {
        final out = part.copy();
        for (var i = 0; i < out.pixels.length; i++) {
          if (out.pixels[i] == from) out.pixels[i] = to;
        }
        return out;
      }, where: where);

  /// Fills the area around a pixel, or everything like it.
  void fillAt(int x, int y, Rgba colour, {int tolerance = 0, bool connected = true, PixelRect? within}) {
    if (!bounds.contains(x, y) || (_selection != null && !_selection!.contains(x, y))) return;
    dropFloating();
    final area = Selection.like(layer.raster, x, y, tolerance: tolerance, connected: connected, within: within);
    _step(() {
      final raster = layer.raster.copy();
      for (var py = area.bounds.top; py < area.bounds.bottom; py++) {
        for (var px = area.bounds.left; px < area.bounds.right; px++) {
          if (area.contains(px, py) && (_selection == null || _selection!.contains(px, py))) raster.set(px, py, colour);
        }
      }
      _put(_active, layer.copyWith(raster: raster));
    });
  }

  // ---------------------------------------------------------------- strokes

  bool get drawing => _stroke != null;

  /// Starts a stroke on the active layer. It stays inside [clip]; with [wrap] what leaves it comes back on the other
  /// side. [mirrorX] and [mirrorY] draw the same in the other halves.
  void beginStroke(Rgba colour, Brush brush,
      {Ink ink = Ink.paint, PixelRect? clip, bool wrap = false, bool mirrorX = false, bool mirrorY = false, Palette? palette}) {
    dropFloating();
    endStroke();
    final base = layer.raster;
    _stroke = _Stroke(_now, base, colour, brush, ink, (clip ?? bounds).intersect(bounds), wrap, mirrorX, mirrorY, palette, _selection);
    _put(_active, layer.copyWith(raster: base.copy()));
  }

  /// Goes on with the stroke. With [anew] these are all its points: what was drawn before goes again (shapes).
  void strokeTo(List<(int, int)> points, {bool anew = false}) {
    final s = _stroke;
    if (s == null) return;
    if (anew) s.restart(layer.raster);
    s.draw(layer.raster, points);
    _touch();
  }

  void endStroke() {
    final s = _stroke;
    if (s == null) return;
    _stroke = null;
    if (s.touched) {
      _keep(s.before);
    } else {
      _layers = s.before.layers;
    }
    _touch();
  }

  void cancelStroke() {
    final s = _stroke;
    if (s == null) return;
    _stroke = null;
    _layers = s.before.layers;
    _touch();
  }
}

/// A stroke while it is drawn. Every pixel is made from the picture before the stroke, so crossing it again does not
/// make it stronger.
class _Stroke {
  final _State before;
  final Raster base;
  final Rgba colour;
  final Brush brush;
  final Ink ink;
  final PixelRect clip;
  final bool wrap;
  final bool mirrorX;
  final bool mirrorY;
  final Palette? palette;
  final Selection? selection;
  final Uint8List _tip;
  Uint8List _cover;
  bool touched = false;

  _Stroke(this.before, this.base, this.colour, this.brush, this.ink, this.clip, this.wrap, this.mirrorX, this.mirrorY, this.palette, this.selection)
      : _tip = brush.cover(),
        _cover = Uint8List(base.width * base.height);

  void restart(Raster now) {
    now.pixels.setAll(0, base.pixels);
    _cover = Uint8List(_cover.length);
    touched = false;
  }

  void draw(Raster now, List<(int, int)> points) {
    for (final (x, y) in points) {
      _stamp(now, x, y);
      if (mirrorX) _stamp(now, _otherSide(x, clip.left, clip.width), y);
      if (mirrorY) _stamp(now, x, _otherSide(y, clip.top, clip.height));
      if (mirrorX && mirrorY) _stamp(now, _otherSide(x, clip.left, clip.width), _otherSide(y, clip.top, clip.height));
    }
  }

  /// A tip of even size lies half a pixel off its point; its mirror image must, too.
  int _otherSide(int v, int from, int size) => 2 * from + size - 1 - v - (brush.size.isEven ? 1 : 0);

  void _stamp(Raster now, int cx, int cy) {
    final from = (brush.size - 1) ~/ 2;
    for (var ty = 0; ty < brush.size; ty++) {
      for (var tx = 0; tx < brush.size; tx++) {
        final cover = _tip[ty * brush.size + tx];
        var (x, y) = (cx - from + tx, cy - from + ty);
        if (wrap) {
          x = clip.left + (x - clip.left) % clip.width;
          y = clip.top + (y - clip.top) % clip.height;
        }
        if (cover == 0 || !clip.contains(x, y) || !brush.weave.has(x, y)) continue;
        if (selection != null && !selection!.contains(x, y)) continue;
        final i = y * now.width + x;
        if (cover <= _cover[i]) continue;
        _cover[i] = cover;
        touched = true;
        now.pixels[i] = _made(base.pixels[i], cover);
      }
    }
  }

  Rgba _made(Rgba was, int cover) => switch (ink) {
        Ink.paint => over(was, colour, cover: cover),
        Ink.erase => cover == 255 ? kClear : withAlpha(was, alphaOf(was) * (255 - cover) ~/ 255),
        Ink.lighten => _shaded(was, 1),
        Ink.darken => _shaded(was, -1),
      };

  Rgba _shaded(Rgba was, int step) {
    if (alphaOf(was) == 0) return was;
    if (palette != null && !palette!.isEmpty) return palette!.shade(was, step);
    int tone(int v) => (v + 14 * step).clamp(0, 255);
    return rgba(tone(redOf(was)), tone(greenOf(was)), tone(blueOf(was)), alphaOf(was));
  }
}
