import 'dart:typed_data';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import '../../graphics/picture_head.dart';
import '../../graphics/png.dart';
import '../../graphics/raster.dart';

/// Pixels as the image the canvas can draw, a moment later.
Future<ui.Image> imageOf(Raster r) async {
  final buffer = await ui.ImmutableBuffer.fromUint8List(_premultiplied(r));
  final descriptor = ui.ImageDescriptor.raw(buffer, width: r.width, height: r.height, pixelFormat: ui.PixelFormat.rgba8888);
  final codec = await descriptor.instantiateCodec();
  final image = (await codec.getNextFrame()).image;
  codec.dispose();
  descriptor.dispose();
  buffer.dispose();
  return image;
}

/// The pixels of a picture file: a PNG, or what else the platform can read, a WebP or a JPEG. Null when it is none.
Future<Raster?> readPicture(Uint8List bytes, {int maxPixels = 4096 * 4096}) async {
  if (readPng(bytes, maxPixels: maxPixels) case final png?) return png;
  final head = pictureHead(bytes);
  if (head != null && head.width * head.height > maxPixels) return null;
  try {
    final codec = await ui.instantiateImageCodec(bytes);
    final image = (await codec.getNextFrame()).image;
    codec.dispose();
    final (w, h) = (image.width, image.height);
    final pixels = w * h > maxPixels ? null : await image.toByteData(format: ui.ImageByteFormat.rawStraightRgba);
    image.dispose();
    return pixels == null ? null : (Raster(w, h)..pixels.setAll(0, pixels.buffer.asUint32List(pixels.offsetInBytes, w * h)));
  } on Object {
    // The platform names every damage in its own way.
    return null;
  }
}

Uint8List _premultiplied(Raster r) {
  final out = Uint32List(r.pixels.length);
  for (var i = 0; i < out.length; i++) {
    final c = r.pixels[i];
    final a = alphaOf(c);
    out[i] = a == 255 ? c : (a == 0 ? 0 : rgba(redOf(c) * a ~/ 255, greenOf(c) * a ~/ 255, blueOf(c) * a ~/ 255, a));
  }
  return out.buffer.asUint8List();
}

/// The image of a picture that is being drawn. It follows as fast as the images can be made; states in between are
/// left out.
class LiveImage extends ChangeNotifier {
  ui.Image? image;
  Raster? _next;
  bool _busy = false;
  bool _gone = false;

  void show(Raster r) {
    _next = r;
    if (!_busy) _work();
  }

  Future<void> _work() async {
    _busy = true;
    while (_next != null && !_gone) {
      final r = _next!;
      _next = null;
      final made = await imageOf(r);
      if (_gone) return made.dispose();
      image?.dispose();
      image = made;
      notifyListeners();
    }
    _busy = false;
  }

  @override
  void dispose() {
    _gone = true;
    image?.dispose();
    image = null;
    super.dispose();
  }
}
