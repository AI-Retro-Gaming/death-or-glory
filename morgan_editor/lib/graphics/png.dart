import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'raster.dart';

const List<int> _signature = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A];

/// Bytes per pixel of the colour types: grey, RGB, palette, grey with alpha, RGBA.
const Map<int, int> _channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4};

/// Reads a PNG; null when it is none, damaged, larger than [maxPixels], or of a kind this reader leaves to the
/// platform (interlaced, 16 bits per channel).
Raster? readPng(Uint8List data, {int maxPixels = 4096 * 4096}) {
  try {
    return _read(data, maxPixels);
  } on Object {
    // A damaged file can fail anywhere: in its numbers, its lengths or the inflating.
    return null;
  }
}

Raster? _read(Uint8List data, int maxPixels) {
  if (data.length < 45) return null;
  for (var i = 0; i < 8; i++) {
    if (data[i] != _signature[i]) return null;
  }
  final view = ByteData.sublistView(data);
  var (width, height, depth, type) = (0, 0, 0, -1);
  Uint8List palette = Uint8List(0);
  Uint8List clear = Uint8List(0);
  final packed = BytesBuilder(copy: false);
  for (var at = 8; at + 12 <= data.length;) {
    final length = view.getUint32(at);
    final name = latin1.decode(Uint8List.sublistView(data, at + 4, at + 8));
    final body = Uint8List.sublistView(data, at + 8, at + 8 + length);
    switch (name) {
      case 'IHDR':
        width = view.getUint32(at + 8);
        height = view.getUint32(at + 12);
        depth = body[8];
        type = body[9];
        final known = _channels.containsKey(type) && (depth == 8 || (depth < 8 && (type == 0 || type == 3)));
        if (!known || body[12] != 0 || width == 0 || height == 0 || width * height > maxPixels) return null;
      case 'PLTE':
        palette = body;
      case 'tRNS':
        clear = body;
      case 'IDAT':
        packed.add(body);
      case 'IEND':
        at = data.length;
        continue;
    }
    at += 12 + length;
  }
  if (type < 0) return null;
  final channels = _channels[type]!;
  final row = (width * channels * depth + 7) ~/ 8;
  final raw = const ZLibDecoder().decodeBytes(packed.takeBytes());
  if (raw.length < (row + 1) * height) return null;
  final lines = _unfilter(raw, row, height, math.max(1, channels * depth ~/ 8));
  final out = Raster(width, height);
  final top = (1 << depth) - 1;
  // The one colour that counts as clear in a picture without alpha.
  final int? key = switch (type) {
    0 when clear.length >= 2 => clear[1],
    2 when clear.length >= 6 => clear[1] | clear[3] << 8 | clear[5] << 16,
    _ => null,
  };
  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final i = y * row + x * channels;
      out.pixels[y * width + x] = switch (type) {
        2 => () {
            final c = rgba(lines[i], lines[i + 1], lines[i + 2]);
            return (c & 0xFFFFFF) == key ? kClear : c;
          }(),
        6 => rgba(lines[i], lines[i + 1], lines[i + 2], lines[i + 3]),
        4 => rgba(lines[i], lines[i], lines[i], lines[i + 1]),
        _ => () {
            final v = depth == 8 ? lines[y * row + x] : lines[y * row + x * depth ~/ 8] >> (8 - depth - x * depth % 8) & top;
            if (type == 3) return rgba(palette[v * 3], palette[v * 3 + 1], palette[v * 3 + 2], v < clear.length ? clear[v] : 255);
            final grey = v * 255 ~/ top;
            return v == key ? kClear : rgba(grey, grey, grey);
          }(),
      };
    }
  }
  return out;
}

Uint8List _unfilter(List<int> raw, int row, int height, int step) {
  final out = Uint8List(row * height);
  for (var y = 0; y < height; y++) {
    final from = y * (row + 1);
    final to = y * row;
    final filter = raw[from];
    if (filter > 4) throw const FormatException('Unknown filter');
    for (var i = 0; i < row; i++) {
      final a = i >= step ? out[to + i - step] : 0;
      final b = y > 0 ? out[to + i - row] : 0;
      final c = i >= step && y > 0 ? out[to + i - row - step] : 0;
      final guess = switch (filter) { 0 => 0, 1 => a, 2 => b, 3 => (a + b) ~/ 2, _ => _paeth(a, b, c) };
      out[to + i] = raw[from + 1 + i] + guess & 0xFF;
    }
  }
  return out;
}

int _paeth(int a, int b, int c) {
  final p = a + b - c;
  final (pa, pb, pc) = ((p - a).abs(), (p - b).abs(), (p - c).abs());
  return pa <= pb && pa <= pc ? a : (pb <= pc ? b : c);
}

/// Writes a PNG as small as it goes: with a palette for up to 256 colours, else with full colours.
Uint8List writePng(Raster r) {
  final colours = r.pixels.map((c) => alphaOf(c) == 0 ? kClear : c).toSet();
  final out = BytesBuilder()..add(_signature);
  void chunk(String name, List<int> body) {
    final named = Uint8List.fromList([...latin1.encode(name), ...body]);
    out
      ..add((ByteData(4)..setUint32(0, body.length)).buffer.asUint8List())
      ..add(named)
      ..add((ByteData(4)..setUint32(0, getCrc32(named))).buffer.asUint8List());
  }

  Uint8List head(int depth, int type) => (ByteData(13)
        ..setUint32(0, r.width)
        ..setUint32(4, r.height)
        ..setUint8(8, depth)
        ..setUint8(9, type))
      .buffer
      .asUint8List();

  if (colours.length <= 256) {
    // Those with alpha stand first: the list of alphas ends with the last of them.
    final list = colours.toList()..sort((a, b) => alphaOf(a) != alphaOf(b) ? alphaOf(a) - alphaOf(b) : a - b);
    final index = {for (final (i, c) in list.indexed) c: i};
    final depth = list.length <= 2 ? 1 : (list.length <= 4 ? 2 : (list.length <= 16 ? 4 : 8));
    final row = (r.width * depth + 7) ~/ 8;
    final lines = Uint8List((row + 1) * r.height);
    for (var y = 0; y < r.height; y++) {
      for (var x = 0; x < r.width; x++) {
        final c = r.pixels[y * r.width + x];
        lines[y * (row + 1) + 1 + x * depth ~/ 8] |= index[alphaOf(c) == 0 ? kClear : c]! << (8 - depth - x * depth % 8);
      }
    }
    final alphas = [for (final c in list) if (alphaOf(c) < 255) alphaOf(c)];
    chunk('IHDR', head(depth, 3));
    chunk('PLTE', [for (final c in list) ...[redOf(c), greenOf(c), blueOf(c)]]);
    if (alphas.isNotEmpty) chunk('tRNS', alphas);
    chunk('IDAT', const ZLibEncoder().encodeBytes(lines, level: 9));
  } else {
    chunk('IHDR', head(8, 6));
    chunk('IDAT', const ZLibEncoder().encodeBytes(_filtered(r.bytes, r.width * 4, r.height), level: 9));
  }
  chunk('IEND', const []);
  return out.toBytes();
}

/// Every line with the filter that leaves the smallest differences.
Uint8List _filtered(Uint8List bytes, int row, int height) {
  const step = 4;
  final out = Uint8List((row + 1) * height);
  final line = Uint8List(row);
  for (var y = 0; y < height; y++) {
    var best = -1;
    for (var filter = 0; filter <= 4; filter++) {
      var sum = 0;
      for (var i = 0; i < row; i++) {
        final at = y * row + i;
        final a = i >= step ? bytes[at - step] : 0;
        final b = y > 0 ? bytes[at - row] : 0;
        final c = i >= step && y > 0 ? bytes[at - row - step] : 0;
        final guess = switch (filter) { 0 => 0, 1 => a, 2 => b, 3 => (a + b) ~/ 2, _ => _paeth(a, b, c) };
        final v = bytes[at] - guess & 0xFF;
        line[i] = v;
        sum += v < 128 ? v : 256 - v;
      }
      if (best >= 0 && sum >= best) continue;
      best = sum;
      out[y * (row + 1)] = filter;
      out.setRange(y * (row + 1) + 1, (y + 1) * (row + 1), line);
    }
  }
  return out;
}
