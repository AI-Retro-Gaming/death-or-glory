import 'dart:math' as math;
import 'dart:typed_data';
import 'raster.dart';

/// How a new selection meets the one there is.
enum SelectMode { replace, add, subtract, intersect }

/// Which pixels of a picture tools work on.
class Selection {
  final int width;
  final int height;
  final Uint8List _in;
  late final PixelRect bounds = _bounds();

  Selection._(this.width, this.height, this._in);

  factory Selection.where(int width, int height, bool Function(int x, int y) inside) {
    final cells = Uint8List(width * height);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (inside(x, y)) cells[y * width + x] = 1;
      }
    }
    return Selection._(width, height, cells);
  }

  factory Selection.rect(int width, int height, PixelRect r) => Selection.where(width, height, r.contains);

  /// Everything inside a closed line, the line included.
  factory Selection.lasso(int width, int height, List<(int, int)> points) {
    final out = Selection.where(width, height, (x, y) {
      var inside = false;
      for (var i = 0, j = points.length - 1; i < points.length; j = i++) {
        final (xi, yi) = points[i];
        final (xj, yj) = points[j];
        if ((yi > y) != (yj > y) && x < (xj - xi) * (y - yi) / (yj - yi) + xi) inside = !inside;
      }
      return inside;
    });
    for (var i = 0; i < points.length; i++) {
      for (final (x, y) in linePoints(points[i], points[(i + 1) % points.length])) {
        if (x >= 0 && y >= 0 && x < width && y < height) out._in[y * width + x] = 1;
      }
    }
    return out;
  }

  /// The pixels like the one at ([x], [y]): those connected with it, or all of the picture.
  factory Selection.like(Raster r, int x, int y, {int tolerance = 0, bool connected = true, PixelRect? within}) {
    final cells = Uint8List(r.width * r.height);
    final area = (within ?? r.bounds).intersect(r.bounds);
    if (!area.contains(x, y)) return Selection._(r.width, r.height, cells);
    final wanted = r.at(x, y);
    bool fits(int px, int py) => differ(r.pixels[py * r.width + px], wanted) <= tolerance;
    if (!connected) {
      for (var py = area.top; py < area.bottom; py++) {
        for (var px = area.left; px < area.right; px++) {
          if (fits(px, py)) cells[py * r.width + px] = 1;
        }
      }
      return Selection._(r.width, r.height, cells);
    }
    final open = <int>[y * r.width + x];
    cells[open.first] = 1;
    while (open.isNotEmpty) {
      final i = open.removeLast();
      final (px, py) = (i % r.width, i ~/ r.width);
      for (final (nx, ny) in [(px - 1, py), (px + 1, py), (px, py - 1), (px, py + 1)]) {
        final n = ny * r.width + nx;
        if (!area.contains(nx, ny) || cells[n] == 1 || !fits(nx, ny)) continue;
        cells[n] = 1;
        open.add(n);
      }
    }
    return Selection._(r.width, r.height, cells);
  }

  /// The pixels of a picture that are not clear.
  factory Selection.ofContent(Raster r) => Selection.where(r.width, r.height, (x, y) => alphaOf(r.at(x, y)) != 0);

  bool contains(int x, int y) => x >= 0 && y >= 0 && x < width && y < height && _in[y * width + x] == 1;
  bool get isEmpty => bounds.isEmpty;

  Selection inverted() => Selection.where(width, height, (x, y) => !contains(x, y));
  Selection shifted(int dx, int dy) => Selection.where(width, height, (x, y) => contains(x - dx, y - dy));

  /// One pixel wider on every side, or narrower.
  Selection grown() => Selection.where(width, height, (x, y) => contains(x, y) || _beside(x, y).any((c) => contains(c.$1, c.$2)));
  Selection shrunk() => Selection.where(width, height, (x, y) => contains(x, y) && _beside(x, y).every((c) => contains(c.$1, c.$2)));

  static List<(int, int)> _beside(int x, int y) => [(x - 1, y), (x + 1, y), (x, y - 1), (x, y + 1)];

  /// This selection changed by [next]; null when nothing is left of it.
  static Selection? combine(Selection? now, Selection next, SelectMode mode) {
    final out = now == null
        ? (mode == SelectMode.replace || mode == SelectMode.add ? next : null)
        : switch (mode) {
            SelectMode.replace => next,
            SelectMode.add => Selection.where(next.width, next.height, (x, y) => now.contains(x, y) || next.contains(x, y)),
            SelectMode.subtract => Selection.where(next.width, next.height, (x, y) => now.contains(x, y) && !next.contains(x, y)),
            SelectMode.intersect => Selection.where(next.width, next.height, (x, y) => now.contains(x, y) && next.contains(x, y)),
          };
    return out == null || out.isEmpty ? null : out;
  }

  PixelRect _bounds() {
    var (l, t, r, b) = (width, height, -1, -1);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (_in[y * width + x] == 0) continue;
        l = math.min(l, x);
        t = math.min(t, y);
        r = math.max(r, x);
        b = math.max(b, y);
      }
    }
    return r < 0 ? const PixelRect(0, 0, 0, 0) : PixelRect(l, t, r - l + 1, b - t + 1);
  }
}

/// The greatest difference of two colours in one channel; two clear pixels are the same.
int differ(Rgba a, Rgba b) {
  if (a == b || (alphaOf(a) == 0 && alphaOf(b) == 0)) return 0;
  var most = (alphaOf(a) - alphaOf(b)).abs();
  for (final channel in [redOf, greenOf, blueOf]) {
    most = math.max(most, (channel(a) - channel(b)).abs());
  }
  return most;
}

/// The pixels of a line, both ends included.
List<(int, int)> linePoints((int, int) from, (int, int) to) {
  var (x, y) = from;
  final (x1, y1) = to;
  final (dx, dy) = ((x1 - x).abs(), -(y1 - y).abs());
  final (sx, sy) = (x < x1 ? 1 : -1, y < y1 ? 1 : -1);
  final out = <(int, int)>[];
  var error = dx + dy;
  while (true) {
    out.add((x, y));
    if (x == x1 && y == y1) return out;
    final twice = 2 * error;
    if (twice >= dy) {
      error += dy;
      x += sx;
    }
    if (twice <= dx) {
      error += dx;
      y += sy;
    }
  }
}

/// The pixels of a rectangle, its edge or all of it.
List<(int, int)> rectPoints(PixelRect r, {bool filled = false}) => [
      for (var y = r.top; y < r.bottom; y++)
        for (var x = r.left; x < r.right; x++)
          if (filled || x == r.left || y == r.top || x == r.right - 1 || y == r.bottom - 1) (x, y),
    ];

/// The pixels of an ellipse that fills a rectangle, its edge or all of it.
List<(int, int)> ellipsePoints(PixelRect r, {bool filled = false}) {
  bool inside(int x, int y) {
    if (!r.contains(x, y)) return false;
    final dx = (x + 0.5 - r.left) / r.width * 2 - 1;
    final dy = (y + 0.5 - r.top) / r.height * 2 - 1;
    return dx * dx + dy * dy <= 1.0;
  }

  return [
    for (var y = r.top; y < r.bottom; y++)
      for (var x = r.left; x < r.right; x++)
        if (inside(x, y) && (filled || !inside(x - 1, y) || !inside(x + 1, y) || !inside(x, y - 1) || !inside(x, y + 1))) (x, y),
  ];
}

/// A freehand line without the corner pixels that make it look thick.
List<(int, int)> pixelPerfect(List<(int, int)> points) {
  final out = <(int, int)>[];
  for (final p in points) {
    if (out.isNotEmpty && out.last == p) continue;
    if (out.length > 1) {
      final (a, b) = (out[out.length - 2], out.last);
      final corner = (a.$1 == b.$1 || a.$2 == b.$2) && (b.$1 == p.$1 || b.$2 == p.$2) && a.$1 != p.$1 && a.$2 != p.$2;
      if (corner && (a.$1 - p.$1).abs() == 1 && (a.$2 - p.$2).abs() == 1) out.removeLast();
    }
    out.add(p);
  }
  return out;
}
