import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';

/// Compact binary form of a value as JSON knows it, the same as the game's morgan_godot/src/app/CompactCodec.gd,
/// which describes the layout. A file is a mark of four letters, the version of its form, then one value,
/// compressed with Deflate (zlib). Whole numbers use arithmetic, not bit operators: in a browser those cut at 32 bits.
class CompactCodec {
  static const int maxDepth = 16;

  /// Texts at least this long that are Base64 are written as their bytes (where the form allows it).
  static const int minBase64 = 16;

  static const int _number = 0, _negative = 1, _text = 2, _knownText = 3, _list = 4, _dict = 5, _special = 6, _table = 7;
  static const int _null = 0, _false = 1, _true = 2, _fraction = 3, _bytes = 4, _base64 = 5;

  static final RegExp _numberKey = RegExp(r'^(0|[1-9][0-9]{0,8})$');

  /// `value` in the form [mark] (four letters) of [version], whose texts start with [words]; with [base64], long
  /// Base64 texts are written as their bytes.
  static Uint8List encode(Object? value, String mark, int version, List<String> words, {bool base64 = false}) {
    return wrap(const ZLibEncoder().encodeBytes(encodeRaw(value, words, base64: base64), level: 9), mark, version);
  }

  /// The file around content that is compressed already.
  static Uint8List wrap(List<int> compressed, String mark, int version) => (BytesBuilder(copy: false)
        ..add(ascii.encode(mark))
        ..addByte(version)
        ..add(compressed))
      .takeBytes();

  /// The value without mark and compression.
  static Uint8List encodeRaw(Object? value, List<String> words, {bool base64 = false}) {
    return (_Writer(words, base64)..put(value)).bytes();
  }

  /// The way, by keys and places in lists, to the first part of [value] that lies too deep in others to be read again, null
  /// when there is none. [depth]: how deep the value itself lies.
  static List<Object>? tooDeep(Object? value, [int depth = 0]) {
    if (value is! List && value is! Map || value is List && _Writer.isBytes(value)) return null;
    if (depth >= maxDepth) return const [];
    // The rows of a table do not count, only their fields.
    final parts = value is Map && _Writer.isTable(value)
        ? [for (final e in value.entries) for (final f in (e.value as Map).entries) (<Object>['${e.key}', '${f.key}'], f.value)]
        : [
            if (value is Map) for (final e in value.entries) (<Object>['${e.key}'], e.value),
            if (value is List) for (final (i, v) in value.indexed) (<Object>[i], v),
          ];
    for (final (way, part) in parts) {
      if (tooDeep(part, depth + 1) case final rest?) return [...way, ...rest];
    }
    return null;
  }

  static bool isEncoded(List<int> bytes, String mark) {
    final m = ascii.encode(mark);
    if (bytes.length < m.length) return false;
    for (var i = 0; i < m.length; i++) {
      if (bytes[i] != m[i]) return false;
    }
    return true;
  }

  /// The value, or null when the bytes are damaged, of another form or version, or unpack to more than [limit] bytes.
  static Object? decode(List<int> bytes, String mark, int version, List<String> words, int limit) {
    final head = mark.length + 1;
    if (!isEncoded(bytes, mark) || bytes.length <= head || bytes[head - 1] != version) return null;
    final Uint8List raw;
    try {
      raw = const ZLibDecoder().decodeBytes(bytes.sublist(head), verify: true, maxOutputSize: limit);
    } on Object {
      return null;
    }
    if (raw.length > limit) return null;
    return decodeRaw(raw, words);
  }

  /// The value of bytes without mark and compression, null when they are damaged.
  static Object? decodeRaw(Uint8List raw, List<String> words) {
    final r = _Reader(raw, words);
    try {
      final value = r.take(0);
      return r.failed || r.pos != raw.length ? null : value;
    } on Object {
      return null;
    }
  }
}

/// The bytes of pictures and sounds, kept from one time a campaign is written to the next: few of them change, and to read
/// all of a large campaign takes half a second in a browser.
abstract final class Base64Bytes {
  /// Shorter texts are read each time.
  static const int least = 2048;
  static const int _most = 96 << 20;
  static final Map<(int, String), (String, Uint8List)> _kept = {};
  static int _size = 0;

  /// Null when the text is no Base64.
  static Uint8List? of(String text) {
    final middle = text.length ~/ 2;
    final key = (text.length, text.substring(middle, middle + 24));
    final kept = _kept[key];
    if (kept != null && kept.$1 == text) return kept.$2;
    final bytes = _Writer.bytesOfBase64(text);
    if (bytes == null) return null;
    if ((_size += bytes.length) > _most) {
      _kept.clear();
      _size = bytes.length;
    }
    _kept[key] = (text, bytes);
    return bytes;
  }

  /// Reads those of a campaign in short steps: the window goes on drawing in between.
  static Future<void> prepare(Map<String, dynamic> doc) async {
    final texts = [
      for (final list in const ['pictures', 'audio'])
        if (doc[list] case final Map records)
          for (final record in records.values)
            if (record is Map) ...record.values.whereType<String>().where((t) => t.length >= least && t.length % 4 == 0),
    ];
    final watch = Stopwatch()..start();
    for (final text in texts) {
      of(text);
      if (watch.elapsedMilliseconds < 8) continue;
      await Future<void>.delayed(Duration.zero);
      watch.reset();
    }
  }
}

class _Writer {
  final BytesBuilder _out = BytesBuilder(copy: false);
  final Map<String, int> _indices = {};
  final bool _base64;

  _Writer(List<String> words, this._base64) {
    for (var i = 0; i < words.length; i++) {
      _indices[words[i]] = i;
    }
  }

  Uint8List bytes() => _out.toBytes();

  void putInt(int n) {
    while (n > 127) {
      _out.addByte(n % 128 + 128);
      n = n ~/ 128;
    }
    _out.addByte(n);
  }

  void head(int kind, int arg) => putInt(arg * 8 + kind);

  void text(String text) {
    // What is written as bytes has no number. That is seen first for long texts, which take their time to look up.
    final isLong = _base64 && text.length >= Base64Bytes.least;
    if (!isLong) {
      if (_indices[text] case final known?) return head(CompactCodec._knownText, known);
    }
    if (_base64 && text.length >= CompactCodec.minBase64 && text.length % 4 == 0) {
      if (isLong ? Base64Bytes.of(text) : bytesOfBase64(text) case final raw?) {
        head(CompactCodec._special, CompactCodec._base64);
        putInt(raw.length);
        _out.add(raw);
        return;
      }
    }
    if (isLong) {
      if (_indices[text] case final known?) return head(CompactCodec._knownText, known);
    }
    _indices[text] = _indices.length;
    final utf = utf8.encode(text);
    head(CompactCodec._text, utf.length);
    _out.add(utf);
  }

  /// The value of each character of Base64 by its code, 255 for all others.
  static final Uint8List _values = () {
    const letters = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/';
    final values = Uint8List(128)..fillRange(0, 128, 255);
    for (var i = 0; i < 64; i++) {
      values[letters.codeUnitAt(i)] = i;
    }
    return values;
  }();

  /// The bytes of [text], whose length is a multiple of four; null when it is not exactly what those bytes are in Base64.
  /// Pictures and sounds make nearly all of a campaign, so it is one pass that ends at the first wrong character.
  static Uint8List? bytesOfBase64(String text) {
    final values = _values;
    final filled = text.endsWith('==') ? 2 : (text.endsWith('=') ? 1 : 0);
    final out = Uint8List(text.length ~/ 4 * 3 - filled);
    final letters = text.length - filled;
    var (at, bits, held) = (0, 0, 0);
    for (var i = 0; i < letters; i++) {
      final code = text.codeUnitAt(i);
      final value = code < 128 ? values[code] : 255;
      if (value == 255) return null;
      held = (held << 6 | value) & 0xFFFF;
      bits += 6;
      if (bits >= 8) {
        bits -= 8;
        out[at++] = held >> bits & 0xFF;
      }
    }
    return held & ((1 << bits) - 1) == 0 ? out : null;
  }

  void key(String key) {
    if (CompactCodec._numberKey.hasMatch(key)) return head(CompactCodec._number, int.parse(key));
    text(key);
  }

  void put(Object? v) {
    switch (v) {
      case null:
        head(CompactCodec._special, CompactCodec._null);
      case bool b:
        head(CompactCodec._special, b ? CompactCodec._true : CompactCodec._false);
      case num n:
        if (n != n.floorToDouble() || n.abs() > 1e15) {
          head(CompactCodec._special, CompactCodec._fraction);
          final data = ByteData(8)..setFloat64(0, n.toDouble(), Endian.little);
          _out.add(data.buffer.asUint8List());
        } else if (n >= 0) {
          head(CompactCodec._number, n.toInt());
        } else {
          head(CompactCodec._negative, -n.toInt() - 1);
        }
      case String s:
        text(s);
      case List list:
        if (isBytes(list)) {
          head(CompactCodec._special, CompactCodec._bytes);
          putInt(list.length);
          _out.add([for (final x in list) (x as num).toInt()]);
        } else {
          head(CompactCodec._list, list.length);
          list.forEach(put);
        }
      case Map map:
        if (isTable(map)) {
          _table(map);
        } else {
          head(CompactCodec._dict, map.length);
          for (final k in map.keys) {
            key('$k');
          }
          map.values.forEach(put);
        }
      default:
        throw ArgumentError('Not a JSON value: $v');
    }
  }

  /// What is written in another form than others of its kind: a list as bytes, a dictionary as a table.
  static bool isBytes(List<dynamic> list) => list.length > 16 && list.every(_isByte);
  static bool isTable(Map<dynamic, dynamic> map) => map.length > 1 && map.values.every((x) => x is Map && x.isNotEmpty);
  static bool _isByte(Object? x) => x is num && x >= 0 && x < 256 && x == x.floorToDouble();

  /// Rows with the same fields form a group, whose values follow field by field.
  void _table(Map table) {
    final fields = <List<String>>[];
    final groups = <List<Map>>[];
    head(CompactCodec._table, table.length);
    for (final e in table.entries) {
      final row = e.value as Map;
      final names = [for (final k in row.keys) '$k'];
      var group = fields.indexWhere((f) => _same(f, names));
      if (group < 0) {
        group = fields.length;
        fields.add(names);
        groups.add([]);
      }
      groups[group].add(row);
      key('${e.key}');
      putInt(group);
      if (groups[group].length == 1) {
        putInt(names.length);
        names.forEach(key);
      }
    }
    for (var g = 0; g < groups.length; g++) {
      for (final field in fields[g]) {
        for (final row in groups[g]) {
          put(row[field]);
        }
      }
    }
  }

  static bool _same(List<String> a, List<String> b) {
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (a[i] != b[i]) return false;
    }
    return true;
  }
}

class _Reader {
  final Uint8List _buf;
  final List<String> _texts;
  int pos = 0;
  bool failed = false;

  _Reader(this._buf, List<String> words) : _texts = [...words];

  Object? fail() {
    failed = true;
    return null;
  }

  /// A whole number; 0 after the end of the data.
  int takeInt() {
    var n = 0;
    var factor = 1;
    for (var shift = 0; shift < 63; shift += 7) {
      if (pos >= _buf.length) break;
      final b = _buf[pos++];
      n += b % 128 * factor;
      factor *= 128;
      if (b < 128) return n;
    }
    failed = true;
    return 0;
  }

  /// A count of things that take at least a byte each.
  int takeCount(int n) {
    if (n < 0 || n > _buf.length - pos) {
      failed = true;
      return 0;
    }
    return n;
  }

  Uint8List takeBytes(int n) {
    n = takeCount(n);
    pos += n;
    return Uint8List.sublistView(_buf, pos - n, pos);
  }

  String takeKey() {
    final v = take(CompactCodec.maxDepth);
    if (v is int || v is String) return '$v';
    failed = true;
    return '';
  }

  Object? take(int depth) {
    final h = takeInt();
    if (failed) return null;
    var arg = h ~/ 8;
    final kind = h % 8;
    switch (kind) {
      case CompactCodec._number:
        return arg;
      case CompactCodec._negative:
        return -arg - 1;
      case CompactCodec._text:
        final bytes = takeBytes(arg);
        if (failed) return null;
        _texts.add(utf8.decode(bytes, allowMalformed: true));
        return _texts.last;
      case CompactCodec._knownText:
        return arg < _texts.length ? _texts[arg] : fail();
      case CompactCodec._special:
        return _special(arg);
    }
    if (depth >= CompactCodec.maxDepth) return fail();
    arg = takeCount(arg);
    switch (kind) {
      case CompactCodec._list:
        final list = <dynamic>[];
        for (var i = 0; i < arg; i++) {
          list.add(take(depth + 1));
          if (failed) return null;
        }
        return list;
      case CompactCodec._dict:
        final keys = [for (var i = 0; i < arg; i++) takeKey()];
        final dict = <String, dynamic>{};
        for (final k in keys) {
          dict[k] = take(depth + 1);
          if (failed) return null;
        }
        return dict;
    }
    return _takeTable(arg, depth);
  }

  Object? _special(int what) {
    switch (what) {
      case CompactCodec._null:
        return null;
      case CompactCodec._false:
        return false;
      case CompactCodec._true:
        return true;
      case CompactCodec._fraction:
        final bytes = takeBytes(8);
        if (failed) return null;
        return ByteData.sublistView(bytes).getFloat64(0, Endian.little);
      case CompactCodec._bytes:
        final bytes = takeBytes(takeInt());
        return failed ? null : <dynamic>[...bytes];
      case CompactCodec._base64:
        final bytes = takeBytes(takeInt());
        return failed ? null : base64Encode(bytes);
    }
    return fail();
  }

  Object? _takeTable(int count, int depth) {
    final table = <String, dynamic>{};
    final fields = <List<String>>[];
    final groups = <List<Map<String, dynamic>>>[];
    for (var i = 0; i < count; i++) {
      final k = takeKey();
      final group = takeInt();
      if (failed || group > fields.length) return fail();
      if (group == fields.length) {
        final n = takeCount(takeInt());
        fields.add([for (var j = 0; j < n; j++) takeKey()]);
        groups.add([]);
      }
      final row = <String, dynamic>{};
      table[k] = row;
      groups[group].add(row);
    }
    for (var g = 0; g < groups.length; g++) {
      for (final field in fields[g]) {
        for (final row in groups[g]) {
          row[field] = take(depth + 1);
          if (failed) return null;
        }
      }
    }
    return table;
  }
}

/// Campaign files to pass on (*.dogcampaign), as the game's CampaignCodec.gd: the compact form marked "DOGC", whose
/// texts start with the words of data/campaign_words.json for its version; maps and other Base64 texts are kept as
/// their bytes.
class CampaignCodec {
  static const String mark = 'DOGC';
  static const int version = 1;
  static const String ending = 'dogcampaign';

  /// Limit for the unpacked content.
  static const int maxSize = 64 << 20;

  /// The words of [version] from the content of campaign_words.json.
  static List<String> wordsOf(Object? lists) {
    final words = lists is Map ? lists['$version'] : null;
    if (words is! List || words.isEmpty) throw const FormatException('campaign_words.json has no words for version $version');
    return [for (final w in words) '$w'];
  }

  final List<String> words;

  /// What the content of a file may take at most: nobody could read a larger one.
  final int limit;
  const CampaignCodec(this.words, {this.limit = maxSize});

  Uint8List encode(Map<String, dynamic> doc) => wrap(const ZLibEncoder().encodeBytes(encodeRaw(doc), level: 9));

  /// The content of a file before it is compressed, and the file around the compressed content, for those who can compress
  /// beside the window ([CampaignShelf.compress]). A campaign that could not be read again is a [FormatException].
  Uint8List encodeRaw(Map<String, dynamic> doc) {
    if (words.isEmpty) throw StateError('No words for campaign files: campaign_words.json was not loaded');
    final name = '"${doc['name'] ?? doc['id']}"';
    if (CompactCodec.tooDeep(doc) case final way?) throw FormatException('$name has parts too deep in one another: ${_placeOf(doc, way)}');
    final raw = CompactCodec.encodeRaw(doc, words, base64: true);
    if (raw.length > limit) {
      String size(int bytes) => (bytes / (1 << 20)).toStringAsFixed(1);
      throw FormatException('$name is too large: ${size(raw.length)} MB, and the game reads at most ${size(limit)} MB');
    }
    return raw;
  }

  /// 'mission 3, events "The gate opens"'.
  static String _placeOf(Map<String, dynamic> doc, List<Object> way) {
    if (way case ['missions', final int i, final String list, final int k, ...]) {
      final mission = (doc['missions'] as List)[i] as Map;
      final record = (mission[list] as List)[k];
      return 'mission ${mission['level']}, $list ${record is Map && record['name'] != null ? '"${record['name']}"' : k + 1}';
    }
    return way.take(3).join(' / ');
  }

  Uint8List wrap(List<int> compressed) => CompactCodec.wrap(compressed, mark, version);

  static bool isEncoded(List<int> bytes) => CompactCodec.isEncoded(bytes, mark);

  /// The campaign, null when the bytes are damaged, of another version or no dictionary.
  Map<String, dynamic>? decode(List<int> bytes) {
    final v = CompactCodec.decode(bytes, mark, version, words, maxSize);
    return v is Map<String, dynamic> ? v : null;
  }

  /// A campaign file in either form: compact, or JSON text. Null when it is neither.
  Object? read(List<int> bytes) {
    if (isEncoded(bytes)) return decode(bytes);
    try {
      return jsonDecode(utf8.decode(bytes));
    } on FormatException {
      return null;
    }
  }
}
