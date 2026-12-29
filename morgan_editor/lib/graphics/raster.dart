import 'dart:math' as math;
import 'dart:typed_data';

/// A colour as a [Raster] holds it: red in the lowest byte, alpha in the highest, not premultiplied.
typedef Rgba = int;

Rgba rgba(int r, int g, int b, [int a = 255]) => r | g << 8 | b << 16 | (a << 24).toUnsigned(32);
int redOf(Rgba c) => c & 0xFF;
int greenOf(Rgba c) => c >> 8 & 0xFF;
int blueOf(Rgba c) => c >> 16 & 0xFF;
int alphaOf(Rgba c) => c >> 24 & 0xFF;
Rgba withAlpha(Rgba c, int a) => (c & 0xFFFFFF) | (a << 24).toUnsigned(32);

const Rgba kClear = 0;

/// How the colours of a layer meet those below it.
enum Blend {
  normal('Normal'),
  multiply('Multiply'),
  screen('Screen'),
  overlay('Overlay'),
  add('Add');

  final String label;
  const Blend(this.label);

  int _mix(int below, int above) => switch (this) {
        normal => above,
        multiply => below * above ~/ 255,
        screen => 255 - (255 - below) * (255 - above) ~/ 255,
        overlay => below < 128 ? 2 * below * above ~/ 255 : 255 - 2 * (255 - below) * (255 - above) ~/ 255,
        add => math.min(255, below + above),
      };
}

/// [above] over [below]; [cover] 0..255 weakens it.
Rgba over(Rgba below, Rgba above, {int cover = 255, Blend blend = Blend.normal}) {
  final a = cover == 255 ? alphaOf(above) : alphaOf(above) * cover ~/ 255;
  if (a == 0) return below;
  final b = alphaOf(below);
  if (b == 0) return withAlpha(above, a);
  if (a == 255 && blend == Blend.normal) return withAlpha(above, 255);
  final out = a + b * (255 - a) ~/ 255;
  int channel(int lo, int hi) {
    // The blend counts only as far as there is something below.
    final mixed = blend == Blend.normal ? hi : (hi * (255 - b) + blend._mix(lo, hi) * b) ~/ 255;
    return ((mixed * a * 255 + lo * b * (255 - a)) / (out * 255)).round().clamp(0, 255);
  }

  return rgba(channel(redOf(below), redOf(above)), channel(greenOf(below), greenOf(above)), channel(blueOf(below), blueOf(above)), out);
}

/// Whole pixels: a rectangle without its right and lower edge.
class PixelRect {
  final int left;
  final int top;
  final int width;
  final int height;
  const PixelRect(this.left, this.top, this.width, this.height);

  factory PixelRect.between(int x0, int y0, int x1, int y1) =>
      PixelRect(math.min(x0, x1), math.min(y0, y1), (x1 - x0).abs() + 1, (y1 - y0).abs() + 1);

  int get right => left + width;
  int get bottom => top + height;
  bool get isEmpty => width <= 0 || height <= 0;
  bool contains(int x, int y) => x >= left && y >= top && x < right && y < bottom;

  PixelRect intersect(PixelRect o) {
    final (l, t) = (math.max(left, o.left), math.max(top, o.top));
    return PixelRect(l, t, math.max(0, math.min(right, o.right) - l), math.max(0, math.min(bottom, o.bottom) - t));
  }

  PixelRect join(PixelRect o) {
    if (isEmpty) return o;
    if (o.isEmpty) return this;
    final (l, t) = (math.min(left, o.left), math.min(top, o.top));
    return PixelRect(l, t, math.max(right, o.right) - l, math.max(bottom, o.bottom) - t);
  }

  PixelRect shift(int dx, int dy) => PixelRect(left + dx, top + dy, width, height);

  @override
  bool operator ==(Object other) =>
      other is PixelRect && other.left == left && other.top == top && other.width == width && other.height == height;
  @override
  int get hashCode => Object.hash(left, top, width, height);
  @override
  String toString() => '$left, $top, $width x $height';
}

/// A picture in memory, one [Rgba] per pixel.
class Raster {
  final int width;
  final int height;
  final Uint32List pixels;

  Raster(this.width, this.height, [Uint32List? pixels]) : pixels = pixels ?? Uint32List(width * height) {
    if (this.pixels.length != width * height) throw ArgumentError('$width x $height does not fit ${this.pixels.length} pixels');
  }

  PixelRect get bounds => PixelRect(0, 0, width, height);
  bool contains(int x, int y) => x >= 0 && y >= 0 && x < width && y < height;
  Rgba at(int x, int y) => contains(x, y) ? pixels[y * width + x] : kClear;
  void set(int x, int y, Rgba c) {
    if (contains(x, y)) pixels[y * width + x] = c;
  }

  Raster copy() => Raster(width, height, Uint32List.fromList(pixels));

  /// The pixels as bytes, red green blue alpha.
  Uint8List get bytes => pixels.buffer.asUint8List(pixels.offsetInBytes, pixels.lengthInBytes);

  /// A copy of a part; what lies outside is clear.
  Raster crop(PixelRect r) {
    final out = Raster(r.width, r.height);
    out.put(this, -r.left, -r.top);
    return out;
  }

  /// Copies all pixels of [other], clear ones too, to a place.
  void put(Raster other, int left, int top) {
    final part = other.bounds.shift(left, top).intersect(bounds);
    for (var y = part.top; y < part.bottom; y++) {
      final from = (y - top) * other.width + part.left - left;
      pixels.setRange(y * width + part.left, y * width + part.right, other.pixels, from);
    }
  }

  /// Lays [other] over this one.
  void draw(Raster other, int left, int top, {int opacity = 255, Blend blend = Blend.normal}) {
    final part = other.bounds.shift(left, top).intersect(bounds);
    for (var y = part.top; y < part.bottom; y++) {
      for (var x = part.left; x < part.right; x++) {
        final c = other.pixels[(y - top) * other.width + x - left];
        if (alphaOf(c) == 0) continue;
        final i = y * width + x;
        pixels[i] = over(pixels[i], c, cover: opacity, blend: blend);
      }
    }
  }

  void fill(Rgba c, [PixelRect? where]) {
    final r = (where ?? bounds).intersect(bounds);
    for (var y = r.top; y < r.bottom; y++) {
      pixels.fillRange(y * width + r.left, y * width + r.right, c);
    }
  }

  Raster _map(int w, int h, Rgba Function(int x, int y) from) {
    final out = Raster(w, h);
    for (var y = 0; y < h; y++) {
      for (var x = 0; x < w; x++) {
        out.pixels[y * w + x] = from(x, y);
      }
    }
    return out;
  }

  Raster mirrored() => _map(width, height, (x, y) => pixels[y * width + width - 1 - x]);
  Raster flipped() => _map(width, height, (x, y) => pixels[(height - 1 - y) * width + x]);
  Raster turnedRight() => _map(height, width, (x, y) => pixels[(height - 1 - x) * width + y]);

  /// Moves the content; what leaves on one side comes back on the other.
  Raster rolled(int dx, int dy) => _map(width, height, (x, y) => pixels[(y - dy) % height * width + (x - dx) % width]);

  /// Without smoothing: every pixel stays a clean block.
  Raster scaledHard(int w, int h) => _map(w, h, (x, y) => pixels[y * height ~/ h * width + x * width ~/ w]);

  /// Smooth, for painted pictures: the average of what falls on a pixel when it gets smaller, else between neighbours.
  Raster scaledSoft(int w, int h) {
    if (w == width && h == height) return copy();
    final (sx, sy) = (width / w, height / h);
    return _map(w, h, (x, y) {
      final across = _weights(x, sx, width);
      final down = _weights(y, sy, height);
      var (r, g, b, a) = (0.0, 0.0, 0.0, 0.0);
      for (final (py, wy) in down) {
        for (final (px, wx) in across) {
          final c = pixels[py * width + px];
          final weight = wx * wy * alphaOf(c);
          r += redOf(c) * weight;
          g += greenOf(c) * weight;
          b += blueOf(c) * weight;
          a += weight;
        }
      }
      return a < 0.5 ? kClear : rgba((r / a).round(), (g / a).round(), (b / a).round(), a.round().clamp(0, 255));
    });
  }

  /// The pixels of one direction that make pixel [i], with their shares, which add up to 1.
  static List<(int, double)> _weights(int i, double step, int length) {
    if (step >= 1) {
      final (from, to) = (i * step, (i + 1) * step);
      return [
        for (var p = from.floor(); p < to && p < length; p++)
          if (math.min(to, p + 1) - math.max(from, p) > 1e-9) (p, (math.min(to, p + 1) - math.max(from, p)) / step),
      ];
    }
    final middle = (i + 0.5) * step - 0.5;
    final low = middle.floor();
    final share = middle - low;
    return [(low.clamp(0, length - 1), 1 - share), (math.min(low + 1, length - 1), share)];
  }

  /// The number of pixels of each colour, the clear ones left out.
  Map<Rgba, int> colours() {
    final out = <Rgba, int>{};
    for (final c in pixels) {
      if (alphaOf(c) != 0) out.update(c, (n) => n + 1, ifAbsent: () => 1);
    }
    return out;
  }

  /// The smallest rectangle around everything that is not clear.
  PixelRect content() {
    var (l, t, r, b) = (width, height, -1, -1);
    for (var y = 0; y < height; y++) {
      for (var x = 0; x < width; x++) {
        if (alphaOf(pixels[y * width + x]) == 0) continue;
        l = math.min(l, x);
        t = math.min(t, y);
        r = math.max(r, x);
        b = math.max(b, y);
      }
    }
    return r < 0 ? const PixelRect(0, 0, 0, 0) : PixelRect(l, t, r - l + 1, b - t + 1);
  }

  bool sameAs(Raster o) {
    if (o.width != width || o.height != height) return false;
    for (var i = 0; i < pixels.length; i++) {
      if (pixels[i] != o.pixels[i]) return false;
    }
    return true;
  }
}
