import 'dart:async';
import 'package:flutter/foundation.dart';
import '../models/campaign_edits.dart';
import '../models/campaign_parts.dart';
import '../models/studio_project.dart';
import 'studio_storage.dart';

/// An earlier version of a campaign. Its key is the time it was kept, and the name the user gave it:
/// "2026-12-21 140305 Before the new bridge".
@immutable
class KeptVersion {
  final String key;
  const KeptVersion(this.key);

  factory KeptVersion.at(DateTime time, [String name = '']) {
    final stamp = time.toIso8601String().substring(0, 19).replaceFirst('T', ' ').replaceAll(':', '');
    return KeptVersion('$stamp ${name.replaceAll(RegExp(r'[\\/:*?"<>|\x00-\x1f]'), '-')}'.trim());
  }

  static final RegExp _form = RegExp(r'^(\d{4}-\d\d-\d\d) (\d\d)(\d\d)(\d\d)(?: (.+))?$');
  static bool isKey(String text) => _form.hasMatch(text);

  DateTime get time {
    final m = _form.firstMatch(key)!;
    return DateTime.parse('${m[1]} ${m[2]}:${m[3]}:${m[4]}');
  }

  /// '' for one the editor has kept by itself.
  String get name => _form.firstMatch(key)![5] ?? '';

  /// "2026-12-21, 14:03  Before the new bridge".
  String get label {
    final m = _form.firstMatch(key)!;
    return '${m[1]}, ${m[2]}:${m[3]}  ${name.isEmpty ? 'kept automatically' : name}';
  }
}

/// The earlier versions of the campaigns: those the user keeps, and of every hour of work the state before it.
class KeptVersions {
  static const int most = 20;

  /// Together they take no more room than this; of a large campaign there are fewer, but always [_fewest].
  static const int _room = 100 << 20;
  static const int _fewest = 3;
  static const Duration _apart = Duration(hours: 1);
  static const int longestName = 60;

  final StudioProject project;
  final DateTime Function() now;

  /// When each campaign was last kept by itself, and the state it was in when that was last looked at.
  final Map<String, DateTime> _kept = {};
  final Map<String, int> _seen = {};
  Future<void> _last = Future.value();

  KeptVersions(this.project, {this.now = DateTime.now});

  /// Keeps versions by itself from now on.
  void follow() => project.addListener(look);
  void stop() => project.removeListener(look);

  @visibleForTesting
  Future<void> get done => _last;

  @visibleForTesting
  void look() {
    final f = project.file;
    final before = f.before;
    if (f.locked || before == null || _seen[f.id] == f.stamp) return;
    _seen[f.id] = f.stamp;
    final time = now();
    if (_kept[f.id] case final DateTime last when time.difference(last) < _apart) return;
    _kept[f.id] = time;
    final id = f.id;
    _last = _last.then((_) => _keepAutomatic(id, before, time)).catchError((Object _) {
      // Without room for it there is no such version; the campaign itself is not touched.
    });
  }

  Future<void> _keepAutomatic(String id, Json doc, DateTime time) async {
    final own = [for (final v in await of(id)) if (v.name.isEmpty) v];
    if (own.isNotEmpty && time.difference(own.first.time) < _apart) return;
    final size = await _put(id, KeptVersion.at(time), doc);
    for (final v in own.skip((_room ~/ size).clamp(_fewest, most) - 1)) {
      await forget(id, v);
    }
  }

  /// The size of the file.
  Future<int> _put(String id, KeptVersion v, Json doc) async {
    final bytes = await StudioStorage.packed(project, doc);
    await StudioStorage.putVersion(project, id, v.key, bytes);
    return bytes.length;
  }

  /// The newest first.
  Future<List<KeptVersion>> of(String id) async =>
      [for (final key in await StudioStorage.versionKeys(project, id)) if (KeptVersion.isKey(key)) KeptVersion(key)]..sort((a, b) => b.key.compareTo(a.key));

  /// Keeps the open campaign as it is now.
  Future<KeptVersion> keep(String name) async {
    final v = KeptVersion.at(now(), name.length > longestName ? name.substring(0, longestName) : name);
    await _put(project.file.id, v, project.doc);
    return v;
  }

  Future<void> forget(String id, KeptVersion v) => StudioStorage.putVersion(project, id, v.key, null);

  /// The campaign as it was; throws a FormatException when it cannot be read.
  Future<Json> read(String id, KeptVersion v) async {
    final bytes = await StudioStorage.version(project, id, v.key);
    if (bytes == null) throw const FormatException('This version is gone');
    return parse(project, bytes);
  }

  /// A campaign from the bytes of a file.
  static Json parse(StudioProject project, Uint8List bytes) {
    final doc = CampaignParts.read(project.originals.codec, bytes);
    final problem = campaignProblem(doc, project.originals);
    if (problem.isNotEmpty) throw FormatException(problem);
    return doc as Json;
  }
}
