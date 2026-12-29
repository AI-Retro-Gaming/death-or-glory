import 'dart:math' as math;
import 'raster.dart';
import 'selection.dart' show differ;

/// Colours to paint with, in an order that keeps shades side by side.
class Palette {
  static const int most = 256;

  final List<Rgba> colours;
  Palette(Iterable<Rgba> colours) : colours = List.unmodifiable(colours.toSet().take(most));

  /// The colours of a picture as ramps: greys first, then by hue, dark to light.
  factory Palette.of(Raster r) => Palette(r.colours().keys.map((c) => withAlpha(c, 255))).sorted();

  /// Reads the text forms of other programs: GIMP (.gpl), JASC (.pal) and one hexadecimal colour per line (.hex).
  static Palette? parse(String text) {
    final lines = text.split(RegExp(r'\r?\n')).map((l) => l.trim()).where((l) => l.isNotEmpty && !l.startsWith(';')).toList();
    if (lines.isEmpty) return null;
    final triple = RegExp(r'^(\d{1,3})\s+(\d{1,3})\s+(\d{1,3})\b');
    final hex = RegExp(r'^#?([0-9a-fA-F]{6})$');
    final out = <Rgba>[];
    if (lines.first == 'GIMP Palette' || lines.first == 'JASC-PAL') {
      for (final l in lines) {
        final m = triple.firstMatch(l);
        if (m != null) out.add(rgba(int.parse(m[1]!) & 255, int.parse(m[2]!) & 255, int.parse(m[3]!) & 255));
      }
    } else {
      for (final l in lines) {
        final m = hex.firstMatch(l);
        if (m == null) return null;
        out.add(fromHex(m[1]!)!);
      }
    }
    return out.isEmpty ? null : Palette(out);
  }

  String toGpl(String name) => [
        'GIMP Palette',
        'Name: $name',
        '#',
        for (final c in colours) '${redOf(c)} ${greenOf(c)} ${blueOf(c)}\t${hexOf(c)}',
        '',
      ].join('\n');

  bool get isEmpty => colours.isEmpty;
  bool contains(Rgba c) => colours.contains(withAlpha(c, 255));

  Palette sorted() {
    int rank(Rgba c) {
      final (h, s, v) = toHsv(c);
      return (s < 0.12 || v < 0.08) ? -1 : (h / 30).round() % 12;
    }

    return Palette([...colours]..sort((a, b) {
        final byHue = rank(a) - rank(b);
        return byHue != 0 ? byHue : lightness(a).compareTo(lightness(b));
      }));
  }

  /// The colour of the palette the eye takes for [c]; it keeps the alpha.
  Rgba nearest(Rgba c) {
    if (isEmpty) return c;
    var best = colours.first;
    var least = double.infinity;
    for (final p in colours) {
      final d = distance(p, c);
      if (d < least) (best, least) = (p, d);
    }
    return withAlpha(best, alphaOf(c));
  }

  /// The next lighter ([step] 1) or darker (-1) colour of the same kind; the colour itself at the end of the ramp.
  Rgba shade(Rgba c, int step) {
    final (h, s, _) = toHsv(c);
    final from = lightness(c);
    Rgba? best;
    var least = double.infinity;
    for (final p in colours) {
      final difference = (lightness(p) - from) * step;
      if (difference < 1) continue;
      final (ph, ps, _) = toHsv(p);
      final turn = math.min((ph - h).abs(), 360 - (ph - h).abs());
      // A grey has no hue that could differ.
      final d = difference + turn * math.min(s, ps) * 1.2 + (ps - s).abs() * 60;
      if (d < least) (best, least) = (p, d);
    }
    return best == null || least > 160 ? c : withAlpha(best, alphaOf(c));
  }

  /// Every pixel of a picture in a colour of the palette. [dither] mixes two colours where none fits.
  Raster reduce(Raster r, {bool dither = false}) {
    if (isEmpty) return r.copy();
    const bayer = [0, 8, 2, 10, 12, 4, 14, 6, 3, 11, 1, 9, 15, 7, 13, 5];
    final out = Raster(r.width, r.height);
    final known = <Rgba, Rgba>{};
    for (var y = 0; y < r.height; y++) {
      for (var x = 0; x < r.width; x++) {
        final c = r.at(x, y);
        // Pixel art knows no half clear pixels.
        if (alphaOf(c) < 128) continue;
        var wanted = withAlpha(c, 255);
        if (dither) {
          final shift = ((bayer[y % 4 * 4 + x % 4] - 7.5) * 3).round();
          int moved(int v) => (v + shift).clamp(0, 255);
          wanted = rgba(moved(redOf(c)), moved(greenOf(c)), moved(blueOf(c)));
        }
        out.set(x, y, known.putIfAbsent(wanted, () => nearest(wanted)));
      }
    }
    return out;
  }

  /// At most [count] colours that stand for those of a picture (median cut).
  static Palette reducedOf(Raster r, int count) {
    final uses = <Rgba, int>{};
    r.colours().forEach((c, n) => uses.update(withAlpha(c, 255), (m) => m + n, ifAbsent: () => n));
    var boxes = [uses.keys.toList()];
    if (boxes.first.isEmpty) return Palette(const []);
    while (boxes.length < count) {
      (int, int Function(Rgba))? widest;
      var most = 0;
      for (final (i, box) in boxes.indexed) {
        for (final channel in [redOf, greenOf, blueOf]) {
          final values = box.map(channel);
          final span = values.reduce(math.max) - values.reduce(math.min);
          if (span > most) (widest, most) = ((i, channel), span);
        }
      }
      if (widest == null) break;
      final (i, channel) = widest;
      final box = [...boxes[i]]..sort((a, b) => channel(a) - channel(b));
      final total = box.fold(0, (n, c) => n + uses[c]!);
      var (cut, seen) = (0, 0);
      while (cut < box.length - 1 && (cut == 0 || seen < total / 2)) {
        seen += uses[box[cut++]]!;
      }
      boxes = [...boxes]..replaceRange(i, i + 1, [box.sublist(0, cut), box.sublist(cut)]);
    }
    return Palette([
      for (final box in boxes)
        () {
          final n = box.fold(0, (sum, c) => sum + uses[c]!);
          int mean(int Function(Rgba) channel) => (box.fold(0, (sum, c) => sum + channel(c) * uses[c]!) / n).round();
          return rgba(mean(redOf), mean(greenOf), mean(blueOf));
        }(),
    ]).sorted();
  }
}

String hexOf(Rgba c) => [redOf(c), greenOf(c), blueOf(c)].map((v) => v.toRadixString(16).padLeft(2, '0')).join();

Rgba? fromHex(String text) {
  final v = RegExp(r'^#?[0-9a-fA-F]{6}$').hasMatch(text) ? int.parse(text.replaceFirst('#', ''), radix: 16) : null;
  return v == null ? null : rgba(v >> 16 & 255, v >> 8 & 255, v & 255);
}

/// The nearest colour a VGA card can show: 64 steps per channel, as the pictures of the original have them.
Rgba toVga(Rgba c) {
  int step(int v) {
    final six = (v / 255 * 63).round();
    return six << 2 | six >> 4;
  }

  return rgba(step(redOf(c)), step(greenOf(c)), step(blueOf(c)), alphaOf(c));
}

double lightness(Rgba c) => 0.299 * redOf(c) + 0.587 * greenOf(c) + 0.114 * blueOf(c);

/// How different two colours look ("redmean").
double distance(Rgba a, Rgba b) {
  if (differ(a, b) == 0) return 0;
  final mean = (redOf(a) + redOf(b)) / 2;
  final (r, g, bl) = (redOf(a) - redOf(b), greenOf(a) - greenOf(b), blueOf(a) - blueOf(b));
  return math.sqrt((2 + mean / 256) * r * r + 4 * g * g + (2 + (255 - mean) / 256) * bl * bl);
}

/// Hue 0..360, saturation and value 0..1.
(double, double, double) toHsv(Rgba c) {
  final (r, g, b) = (redOf(c) / 255, greenOf(c) / 255, blueOf(c) / 255);
  final high = math.max(r, math.max(g, b));
  final span = high - math.min(r, math.min(g, b));
  if (span == 0) return (0, 0, high);
  final h = high == r ? (g - b) / span % 6 : (high == g ? (b - r) / span + 2 : (r - g) / span + 4);
  return (h * 60, span / high, high);
}

Rgba fromHsv(double h, double s, double v, [int alpha = 255]) {
  double channel(int n) {
    final k = (n + h / 60) % 6;
    return v - v * s * math.max(0, math.min(k, math.min(4 - k, 1)));
  }

  int whole(double x) => (x * 255).round().clamp(0, 255);
  return rgba(whole(channel(5)), whole(channel(3)), whole(channel(1)), alpha);
}

/// Every colour of a picture turned by [hue] degrees, and its saturation, lightness and contrast changed (-1 to 1).
Raster adjusted(Raster r, {double hue = 0, double saturation = 0, double light = 0, double contrast = 0}) {
  final known = <Rgba, Rgba>{};
  Rgba change(Rgba c) {
    if (alphaOf(c) == 0) return c;
    final (h, s, v) = toHsv(c);
    final turned = fromHsv((h + hue) % 360, (s * (1 + saturation)).clamp(0.0, 1.0), v);
    int tone(int x) => (((x / 255 - 0.5) * (1 + contrast) + 0.5 + light * 0.5) * 255).round().clamp(0, 255);
    return rgba(tone(redOf(turned)), tone(greenOf(turned)), tone(blueOf(turned)), alphaOf(c));
  }

  final out = r.copy();
  for (var i = 0; i < out.pixels.length; i++) {
    out.pixels[i] = known.putIfAbsent(out.pixels[i], () => change(out.pixels[i]));
  }
  return out;
}
