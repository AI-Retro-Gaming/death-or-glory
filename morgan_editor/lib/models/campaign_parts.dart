import 'dart:convert';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'studio_project.dart';

/// A campaign as separate files, for version control, other programs and work in a team: a mission, a dialogue, a book,
/// own values, a picture and a recording are each a file of their own, pictures as PNG. campaign.json holds the rest, and
/// `{"$file": path}` where a part was taken out. Joined again, the campaign is the same.
abstract class CampaignParts {
  static const String root = 'campaign.json';
  static const String _link = r'$file';

  /// Limits for a ZIP of unknown origin.
  static const int maxSize = 128 << 20;
  static const int maxFiles = 20000;

  /// A part of a part of the campaign is as deep as it goes: a picture, and the PNG in it.
  static const int _maxDepth = 4;

  /// The files by their path below the campaign's folder.
  static Map<String, Uint8List> split(Json doc) {
    final files = <String, Uint8List>{};
    final taken = <String>{};

    /// A path that also file systems without small and capital letters tell from the others.
    String free(String path, String ending) {
      for (var n = 1; ; n++) {
        final name = n == 1 ? '$path$ending' : '$path-$n$ending';
        if (taken.add(name.toLowerCase())) return name;
      }
    }

    Json link(String path, Uint8List bytes) {
      files[path] = bytes;
      return {_link: path};
    }

    /// [value] with its pictures and recordings taken out; [name] tells where in the part they stand.
    Object? withoutFiles(Object? value, String path, String name) => switch (value) {
          final String s when _fileIn(s) != null => link(free(name.isEmpty ? path : '$path.$name', _fileIn(s)!.$1), _fileIn(s)!.$2),
          final Map<dynamic, dynamic> m => {for (final e in m.entries) '${e.key}': withoutFiles(e.value, path, e.key == 'png' || e.key == 'data' ? name : _join(name, '${e.key}'))},
          final List<dynamic> l => [for (final (i, v) in l.indexed) withoutFiles(v, path, _join(name, '${i + 1}'))],
          _ => value,
        };

    Json part(String path, Object? value) {
      final file = free(path, '.json');
      return link(file, _json(withoutFiles(value, file.substring(0, file.length - 5), '')));
    }

    Object? parts(String field, Object? value) => switch ((field, value)) {
          ('missions', final List<dynamic> list) => [
              for (final m in list) part('missions/${'${mapOf(m)['level']}'.padLeft(2, '0')}-${_name('${mapOf(m)['title'] ?? ''}', 'mission')}', m),
            ],
          ('dialogues' || 'books' || 'tables' || 'values' || 'pictures' || 'audio', final Map<dynamic, dynamic> map) => {
              for (final e in map.entries) '${e.key}': part('$field/${_name('${e.key}', 'part')}', e.value),
            },
          _ => value,
        };

    final head = {for (final e in doc.entries) e.key: parts(e.key, e.value)};
    return {root: _json(head), ...files};
  }

  /// The campaign of the files [read] gives by their path; throws a [FormatException] that names what is wrong.
  static Json join(Uint8List? Function(String path) read) {
    Object? load(String path, int depth) {
      final bytes = read(path);
      if (bytes == null) throw FormatException('$path is missing');
      if (!path.toLowerCase().endsWith('.json')) return base64Encode(bytes);
      if (depth > _maxDepth) throw FormatException('$path is part of itself');
      final Object? value;
      try {
        value = jsonDecode(utf8.decode(bytes));
      } on FormatException catch (e) {
        throw FormatException('$path is not JSON: ${e.message}');
      }
      return _resolve(value, (p) => load(p, depth + 1));
    }

    final doc = load(root, 0);
    if (doc is! Json) throw const FormatException('$root holds no campaign');
    return doc;
  }

  /// The paths a campaign.json and its parts name; empty when it is a whole campaign.
  static Set<String> named(Uint8List? Function(String path) read) {
    final found = <String>{};
    void look(String path) {
      final bytes = read(path);
      if (bytes == null || !path.toLowerCase().endsWith('.json')) return;
      try {
        _resolve(jsonDecode(utf8.decode(bytes)), (p) {
          if (found.add(p)) look(p);
          return null;
        });
      } on FormatException {
        // Damaged: it names nothing.
      }
    }

    look(root);
    return found;
  }

  static Uint8List zip(Json doc) {
    final archive = Archive();
    split(doc).forEach((path, bytes) => archive.addFile(ArchiveFile.bytes('${doc['id']}/$path', bytes)));
    return ZipEncoder().encodeBytes(archive);
  }

  static bool isZip(List<int> bytes) => bytes.length > 4 && bytes[0] == 0x50 && bytes[1] == 0x4b && bytes[2] == 3 && bytes[3] == 4;

  static Json unzip(Uint8List bytes) {
    final Archive archive;
    try {
      archive = ZipDecoder().decodeBytes(bytes);
    } on Object {
      throw const FormatException('The ZIP is damaged');
    }
    final files = {for (final f in archive.files) if (f.isFile) f.name.replaceAll('\\', '/'): f};
    if (files.length > maxFiles || files.values.fold(0, (sum, f) => sum + f.size) > maxSize) throw const FormatException('The ZIP is too large');
    // The folder itself may be in it, or folders around it.
    final roots = [for (final name in files.keys) if (name == root || name.endsWith('/$root')) name]..sort((a, b) => a.length - b.length);
    if (roots.isEmpty) throw const FormatException('The ZIP has no $root');
    final folder = roots.first.substring(0, roots.first.length - root.length);
    return join((path) => files['$folder$path']?.readBytes());
  }

  /// A campaign in any of its forms: compact, JSON, or the ZIP of its parts. Null when it is none; throws a
  /// [FormatException] for a damaged ZIP.
  static Object? read(CampaignCodec codec, Uint8List bytes) => isZip(bytes) ? unzip(bytes) : codec.read(bytes);

  static Object? _resolve(Object? value, Object? Function(String path) load) => switch (value) {
        {_link: final String path} when (value as Map).length == 1 => load(path),
        final Map<dynamic, dynamic> m => <String, dynamic>{for (final e in m.entries) '${e.key}': _resolve(e.value, load)},
        final List<dynamic> l => <dynamic>[for (final v in l) _resolve(v, load)],
        _ => value,
      };

  /// How the Base64 of files a campaign holds starts, and their endings.
  static final Map<Pattern, String> _files = {'iVBORw0KGgo': '.png', 'T2dnUw': '.ogg', RegExp('UklGR.{6}XRUJQ'): '.webp', 'UklGR': '.wav', 'SUQz': '.mp3', RegExp('/[/+][I-Po-v]'): '.mp3'};

  static (String, Uint8List)? _fileIn(String text) {
    final ending = text.length < 60 ? null : _files.entries.where((e) => text.startsWith(e.key)).firstOrNull?.value;
    if (ending == null) return null;
    try {
      final bytes = base64Decode(text);
      return base64Encode(bytes) == text ? (ending, bytes) : null;
    } on FormatException {
      return null;
    }
  }

  static String _join(String a, String b) => a.isEmpty ? _name(b, 'x') : '$a.${_name(b, 'x')}';

  /// A text as part of a file name on every system.
  static String _name(String text, String without) {
    const letters = {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss'};
    var s = text.toLowerCase().replaceAllMapped(RegExp('[äöüß]'), (m) => letters[m[0]]!).replaceAll(RegExp('[^a-z0-9_]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (s.length > 48) s = s.substring(0, 48);
    // Names Windows keeps for itself.
    if (RegExp(r'^(con|prn|aux|nul|com\d|lpt\d)$').hasMatch(s)) s = '${s}_';
    return s.isEmpty ? without : s;
  }

  static Uint8List _json(Object? value) => utf8.encode('${_lines(value, '')}\n');

  /// JSON in lines a comparison of two versions can work with: what is short stays on one.
  static String _lines(Object? value, String indent) {
    final short = jsonEncode(value);
    if (short.length + indent.length <= 140 || value is! Map && value is! List) return short;
    final deeper = '$indent  ';
    if (value is List) {
      // Cells and numbers side by side, as many as go on a line.
      if (value.every((v) => v is num || v is List && v.every((n) => n is num))) {
        final lines = <String>[''];
        for (final v in value) {
          final s = jsonEncode(v);
          if (lines.last.isNotEmpty && lines.last.length + s.length + deeper.length > 138) lines.add('');
          lines.last = lines.last.isEmpty ? s : '${lines.last}, $s';
        }
        return '[\n$deeper${lines.join(',\n$deeper')}\n$indent]';
      }
      return '[\n${[for (final v in value) '$deeper${_lines(v, deeper)}'].join(',\n')}\n$indent]';
    }
    return '{\n${[for (final e in (value as Map).entries) '$deeper${jsonEncode('${e.key}')}: ${_lines(e.value, deeper)}'].join(',\n')}\n$indent}';
  }
}
