import 'dart:convert';
import 'dart:typed_data';

/// What the first bytes of a picture file say: whether it is a WebP or a PNG, and its size.
typedef PictureHead = ({bool webp, int width, int height});

/// Null when the bytes are neither a PNG nor one of the three forms of a WebP.
PictureHead? pictureHead(Uint8List bytes) {
  if (bytes.length < 31) return null;
  final view = ByteData.sublistView(bytes);
  if (view.getUint32(0) == 0x89504E47 && view.getUint32(4) == 0x0D0A1A0A) return (webp: false, width: view.getUint32(16), height: view.getUint32(20));
  String name(int at) => latin1.decode(Uint8List.sublistView(bytes, at, at + 4));
  if (name(0) != 'RIFF' || name(8) != 'WEBP') return null;
  int three(int at) => bytes[at] | bytes[at + 1] << 8 | bytes[at + 2] << 16;
  return switch (name(12)) {
    'VP8 ' => (webp: true, width: view.getUint16(26, Endian.little) & 0x3FFF, height: view.getUint16(28, Endian.little) & 0x3FFF),
    'VP8L' => (webp: true, width: (three(21) & 0x3FFF) + 1, height: (three(22) >> 6 & 0x3FFF) + 1),
    'VP8X' => (webp: true, width: three(24) + 1, height: three(27) + 1),
    _ => null,
  };
}

/// The same for a file as Base64; no more of it is read than needed.
PictureHead? pictureHeadOf(Object? text) {
  if (text is! String || text.isEmpty) return null;
  try {
    return pictureHead(base64Decode(text.length > 64 ? text.substring(0, 64) : text));
  } on FormatException {
    return null;
  }
}
