import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'package:flutter/foundation.dart';
import '../models/campaign_edits.dart';
import '../models/campaign_parts.dart';
import '../models/studio_project.dart';
import 'campaign_shelf.dart';
import 'file_dialog.dart';
import 'studio_storage.dart';

bool get available => Platform.isWindows || Platform.isMacOS || Platform.isLinux;
bool get inBrowser => false;

const String _backup = '.backup';

/// Campaign files whose state before this run of the editor is in the backup folder.
final Set<String> _backedUp = {};

Future<void> _last = Future.value();

/// Saves and deletions wait for each other.
Future<T> _inTurn<T>(Future<T> Function() work) {
  final result = _last.then((_) => work());
  _last = result.then((_) {}, onError: (_) {});
  return result;
}

File _settingsFile() {
  final env = Platform.environment;
  if (Platform.isWindows) return File('${env['APPDATA'] ?? env['USERPROFILE'] ?? '.'}\\MorganStudio\\settings.json');
  final home = env['HOME'] ?? '.';
  if (Platform.isMacOS) return File('$home/Library/Application Support/MorganStudio/settings.json');
  return File('${env['XDG_CONFIG_HOME'] ?? '$home/.config'}/morgan_studio/settings.json');
}

Future<StudioSettings> loadSettings() async {
  try {
    return StudioSettings.fromJson(mapOf(jsonDecode(await _settingsFile().readAsString())));
  } on Exception {
    // None stored yet, or not readable: the next change writes them anew.
    return const StudioSettings();
  }
}

Future<String?> saveSettings(StudioSettings s) async {
  try {
    await _inTurn(() => _write(_settingsFile(), const JsonEncoder.withIndent('  ').convert(s.toJson())));
    return null;
  } on FileSystemException catch (e) {
    return 'The settings could not be stored: ${e.message}';
  }
}

File _memoryFile() => File('${_settingsFile().parent.path}${Platform.pathSeparator}workspace.json');

Future<Map<String, Object?>> loadMemory() async {
  try {
    return {...mapOf(jsonDecode(await _memoryFile().readAsString()))};
  } on Exception {
    return {};
  }
}

/// Another window may have stored something meanwhile: only this key is changed.
Future<void> remember(String key, Object? value) => _inTurn(() async {
      final now = await loadMemory();
      value == null ? now.remove(key) : now[key] = value;
      try {
        await _write(_memoryFile(), const JsonEncoder.withIndent('  ').convert(now));
      } on FileSystemException {
        // The panels stand as usual next time: nothing worth a message.
      }
    });

bool _isDataRoot(String path) => File('$path/dog_extracted/levels.json').existsSync();

String? findDataRoot(StudioSettings s) {
  for (final given in [s.dataRoot, Platform.environment['MORGAN_DATA_ROOT'] ?? '']) {
    if (given.isNotEmpty) return _isDataRoot(given) ? given.replaceAll('\\', '/') : null;
  }
  for (final start in [Directory.current, File(Platform.resolvedExecutable).parent]) {
    for (var d = start.absolute; ; d = d.parent) {
      final path = '${d.path}/morgan_godot/data'.replaceAll('\\', '/');
      if (_isDataRoot(path)) return path;
      if (d.parent.path == d.path) break;
    }
  }
  return null;
}

String _game(StudioProject project) => Directory(project.dataRoot).parent.path;

Future<List<String>> load(StudioProject project, String root) async {
  if (!_isDataRoot(root)) throw FormatException('No dog_extracted/levels.json in $root');
  final tables = <String, dynamic>{
    for (final name in kOriginalFiles) name: await readJson('$root/dog_extracted/$name.json'),
  };
  final template = await readJson('$root/templates/original_missions.json') as Json;
  final schema = CampaignSchema.fromJson(await readJson('$root/campaign_schema.json'));
  final codec = CampaignCodec(CampaignCodec.wordsOf(await readJson('$root/campaign_words.json')));
  final portraits = [
    for (final path in _files(Directory('${Directory(root).parent.path}/assets/dos/portraits'), '.png')) Uri.file(path).pathSegments.last.replaceFirst('.png', ''),
  ];
  final originals = Originals(tables, template, equipmentWorth: await readJson('$root/equipment_values.json'), portraits: portraits, schema: schema, codec: codec);
  final campaigns = <CampaignFile>[];
  final closed = <String>[];
  for (final path in _files(Directory('$root/campaigns'), '.json')) {
    final name = File(path).uri.pathSegments.last;
    try {
      final text = await File(path).readAsString();
      final doc = jsonDecode(text);
      var problem = campaignProblem(doc, originals);
      final same = problem.isEmpty ? campaigns.where((c) => c.id == doc['id']).firstOrNull : null;
      if (same != null) problem = 'It has the same key as ${same.savedAs}, "${same.id}"';
      problem.isEmpty ? campaigns.add(CampaignFile(doc as Json, savedAs: name, savedText: text)) : closed.add('$name: $problem');
    } on FormatException catch (e) {
      closed.add('$name is not JSON: ${e.message}');
    } on FileSystemException catch (e) {
      closed.add('$name cannot be read: ${e.message}');
    }
  }
  project.open(originals, campaigns, root: root);
  return closed;
}

List<String> _files(Directory dir, String ending) =>
    dir.existsSync() ? (dir.listSync().whereType<File>().map((f) => f.path).where((p) => p.endsWith(ending)).toList()..sort()) : [];

Future<Object?> readJson(String path) async {
  final text = await File(path).readAsString();
  try {
    return jsonDecode(text);
  } on FormatException catch (e) {
    throw FormatException('$path is not JSON: ${e.message}');
  }
}

/// Writes a file by way of a temporary one, so that a crash leaves the old or the new content.
Future<void> _write(File target, String text) async {
  await target.parent.create(recursive: true);
  final tmp = File('${target.path}.tmp');
  await tmp.writeAsString(text, flush: true);
  await tmp.rename(target.path);
}

Future<void> writeCampaign(String path, Json doc) => _write(File(path), encodeCampaign(doc));

/// A campaign file in any of its forms; of one in separate files the path is that of its campaign.json.
Future<Object?> readCampaign(StudioProject project, String path) async {
  final read = _partsIn(File(path).parent.path);
  if (File(path).uri.pathSegments.last == CampaignParts.root && CampaignParts.named(read).isNotEmpty) return CampaignParts.join(read);
  return CampaignParts.read(project.originals.codec, await File(path).readAsBytes());
}

/// The files of a folder by their path in it; none outside of it.
Uint8List? Function(String path) _partsIn(String folder) => (path) {
      if (path.contains(':') || path.startsWith(RegExp(r'[/\\]')) || path.split(RegExp(r'[/\\]')).contains('..')) return null;
      final file = File('$folder/$path');
      return file.existsSync() ? file.readAsBytesSync() : null;
    };

/// Writes the campaign as separate files into [folder]. Files of an earlier version of the same campaign that it has
/// no more are removed; a folder with anything else in the campaign's place is left alone.
Future<void> writeParts(StudioProject project, String folder, Json doc) async {
  final dir = Directory(folder);
  final old = <String>{};
  if (dir.existsSync() && dir.listSync().isNotEmpty) {
    final read = _partsIn(folder);
    Object? before;
    try {
      before = jsonDecode(utf8.decode(read(CampaignParts.root) ?? const []));
    } on FormatException {
      before = null;
    }
    if (before is! Json || before['id'] != doc['id']) throw FormatException('$folder holds something else');
    old.addAll(CampaignParts.named(read).where((path) => read(path) != null));
  }
  final files = CampaignParts.split(project.slim(doc));
  for (final MapEntry(key: path, value: bytes) in files.entries) {
    final target = File('$folder/$path');
    // An unchanged file keeps its date.
    if (target.existsSync() && listEquals(target.readAsBytesSync(), bytes)) continue;
    await target.parent.create(recursive: true);
    final tmp = File('${target.path}.tmp');
    await tmp.writeAsBytes(bytes, flush: true);
    await tmp.rename(target.path);
  }
  final now = {for (final path in files.keys) path.toLowerCase()};
  for (final path in old.where((path) => !now.contains(path.toLowerCase()))) {
    await File('$folder/$path').delete();
  }
}

Future<String> toParts(StudioProject project) async {
  final chosen = await FileDialog.folder('The campaign gets a folder "${project.file.id}" in the one you choose');
  if (chosen == null) return '';
  final folder = '$chosen${Platform.pathSeparator}${project.file.id}';
  await writeParts(project, folder, project.doc);
  return 'Written: $folder';
}

Future<void> exportCampaign(StudioProject project, String path, Json doc) async {
  final slim = project.slim(doc);
  if (path.toLowerCase().endsWith('.json')) return writeCampaign(path, slim);
  final target = File(path);
  await target.parent.create(recursive: true);
  final tmp = File('$path.tmp');
  await tmp.writeAsBytes(await _encoded(project.originals.codec, slim), flush: true);
  await tmp.rename(target.path);
}

Future<List<ChosenFile>> choose(String what, List<String> endings, bool many) async => [
      for (final path in await FileDialog.open(what, endings, many: many)) (name: File(path).uri.pathSegments.last, bytes: await File(path).readAsBytes()),
    ];

Future<String?> put(String name, Uint8List bytes, String what) async {
  final path = await FileDialog.save(what, name);
  if (path == null) return null;
  await File(path).writeAsBytes(bytes, flush: true);
  return path;
}

Future<List<String>> openCampaigns(StudioProject project) async {
  final said = <String>[];
  for (final path in await FileDialog.open('Campaign', const [CampaignCodec.ending, 'json', 'zip'], many: true)) {
    try {
      final leftOut = <String>[];
      final problem = project.importCampaign(await readCampaign(project, path), leftOut: leftOut);
      said.add(problem.isEmpty ? 'Opened: $path${CampaignEdits.leftOutText(leftOut)}' : '$path: $problem');
    } on FormatException catch (e) {
      said.add('$path: ${e.message}');
    }
  }
  return said;
}

Future<String> toFile(StudioProject project, Future<bool> Function(String name) arrived, bool other) async {
  final path = await FileDialog.save('Campaign', '${project.file.id}.${CampaignCodec.ending}');
  if (path == null) return '';
  await exportCampaign(project, path, project.doc);
  return 'Written: $path';
}

void watch(StudioProject project) {}
ValueListenable<Keeping> get keeping => _kept;
final ValueNotifier<Keeping> _kept = ValueNotifier(const Keeping());
Future<void> resolve(String id, OtherState asked, WhichState which) async {}
Future<void> retry() async {}

File _campaignFile(StudioProject project, String name) => File('${project.dataRoot}/campaigns/$name');

/// Copies a campaign file into the backup folder, under its own name or [as].
Future<void> _keep(StudioProject project, File file, {String? as}) async {
  final dir = Directory('${project.dataRoot}/campaigns/$_backup');
  await dir.create(recursive: true);
  // Godot passes a folder with this file by.
  await File('${dir.path}/.gdignore').create();
  await file.copy('${dir.path}/${as ?? file.uri.pathSegments.last}');
}

Future<String> save(StudioProject project) async {
  final written = await saveAll(project);
  return written.isEmpty ? '' : 'Saved: ${written.join(', ')}';
}

/// Writes every changed campaign; returns the names of the files, with what there is to say about them.
Future<List<String>> saveAll(StudioProject project) => _inTurn(() async {
      final written = <String>[];
      for (final f in project.files.where((f) => f.dirty && !f.locked).toList()) {
        // What is changed while the file is written is not in it.
        final changes = f.changes;
        final text = encodeCampaign(project.slim(f.doc));
        final name = '${f.id}.json';
        final target = _campaignFile(project, name);
        var said = name;
        if (target.existsSync()) {
          if (_backedUp.add(target.path)) await _keep(project, target);
          if (f.savedAs != name || !await _holds(target, f.savedText)) {
            final other = '${f.id} ${_stamp(DateTime.now())}.json';
            await _keep(project, target, as: other);
            said = '$name (something else had changed the file; that state is now $_backup/$other)';
          }
        }
        await _write(target, text);
        await _removeOld(project, f.savedAs, target);
        project.markSaved(f, name, text, changes);
        written.add(said);
      }
      return written;
    });

Future<bool> _holds(File file, String text) async {
  try {
    return await file.readAsString() == text;
  } on FileSystemException {
    return false;
  }
}

/// "2026-12-20 140305", for the names of files.
String _stamp(DateTime t) => t.toIso8601String().substring(0, 19).replaceFirst('T', ' ').replaceAll(':', '');

/// Removes the file a campaign had before if that had another name than [now].
Future<void> _removeOld(StudioProject project, String name, File now) async {
  final old = _campaignFile(project, name);
  if (name.isEmpty || !old.existsSync() || FileSystemEntity.identicalSync(old.path, now.path)) return;
  await _keep(project, old);
  await old.delete();
}

Future<void> deleteFile(StudioProject project, CampaignFile file) => _inTurn(() async {
      final saved = _campaignFile(project, file.savedAs);
      if (file.locked || file.savedAs.isEmpty || !saved.existsSync()) return;
      await _keep(project, saved);
      await saved.delete();
    });

// --------------------------------------------------------------- versions

File _versionFile(StudioProject project, String id, String key) =>
    File('${project.dataRoot}/campaigns/$_backup/versions/$id/$key.${CampaignCodec.ending}');

Future<List<String>> versionKeys(StudioProject project, String id) async => [
      for (final path in _files(_versionFile(project, id, '').parent, '.${CampaignCodec.ending}'))
        File(path).uri.pathSegments.last.replaceFirst(RegExp('\\.${CampaignCodec.ending}\$'), ''),
    ];

Future<Uint8List?> version(StudioProject project, String id, String key) async {
  final file = _versionFile(project, id, key);
  return file.existsSync() ? file.readAsBytes() : null;
}

/// Beside the window: a large campaign takes longer than one frame.
Future<Uint8List> packed(StudioProject project, Json doc) => _encoded(project.originals.codec, project.slim(doc));
Future<Uint8List> _encoded(CampaignCodec codec, Json slim) => Isolate.run(() => codec.encode(slim));

Future<void> putVersion(StudioProject project, String id, String key, Uint8List? bytes) => _inTurn(() async {
      final file = _versionFile(project, id, key);
      if (bytes == null) {
        if (file.existsSync()) await file.delete();
        return;
      }
      await file.parent.create(recursive: true);
      await File('${project.dataRoot}/campaigns/$_backup/.gdignore').create();
      final tmp = File('${file.path}.tmp');
      await tmp.writeAsBytes(bytes, flush: true);
      await tmp.rename(file.path);
    });

Future<List<int>?> asset(StudioProject project, String path) async {
  final f = File('${_game(project)}/assets/$path');
  return f.existsSync() ? f.readAsBytes() : null;
}

Process? _player;
int _turn = 0;

/// The programs of the system play files only.
Future<void> playSound(Uint8List bytes, String format, double volume, double seconds) async {
  stopSound();
  final folder = Directory('${Directory.systemTemp.path}/morgan_studio')..createSync(recursive: true);
  final file = File('${folder.path}/sound-${_turn = 1 - _turn}.$format').absolute;
  try {
    await file.writeAsBytes(bytes);
    _player = switch (Platform.operatingSystem) {
      'windows' => await Process.start('powershell', [
          '-NoProfile',
          '-Command',
          'Add-Type -AssemblyName PresentationCore; \$p = New-Object System.Windows.Media.MediaPlayer; \$p.Volume = $volume; '
              "\$p.Open([uri]'${forPowerShell(file.path.replaceAll('/', '\\'))}'); \$p.Play(); Start-Sleep -Seconds ${seconds.ceil() + 1}",
        ]),
      'macos' => await Process.start('afplay', ['-v', '$volume', file.path]),
      _ => await Process.start('ffplay', ['-nodisp', '-autoexit', '-volume', '${(volume * 100).round()}', file.path]),
    };
  } on IOException {
    // No player, or the file before is still in use: a sound that does not play is no reason to stop editing.
  }
}

void stopSound() {
  _player?.kill();
  _player = null;
}

Timer? _hearing;

/// Reads what the game has written since the last look. It is a program of its own and may run for hours.
void _hear(File trace, void Function(String line) hear) {
  _hearing?.cancel();
  var read = 0;
  _hearing = Timer.periodic(const Duration(milliseconds: 700), (_) {
    final String text;
    try {
      if (!trace.existsSync() || trace.lengthSync() <= read) return;
      final file = trace.openSync()..setPositionSync(read);
      final bytes = file.readSync(trace.lengthSync() - read);
      file.closeSync();
      // Up to the last whole line.
      final end = bytes.lastIndexOf(10) + 1;
      read += end;
      text = utf8.decode(bytes.sublist(0, end), allowMalformed: true);
    } on FileSystemException {
      // The game is writing: the next look finds it.
      return;
    }
    const LineSplitter().convert(text).where((l) => l.isNotEmpty).forEach(hear);
  });
}

void endTestPlay() => _hearing?.cancel();

Future<String> testPlay(StudioProject project, StudioSettings settings, Json party, void Function(String line) hear) async {
  final env = Platform.environment['GODOT_BIN'] ?? '';
  final godot = settings.godotPath.isNotEmpty ? settings.godotPath : (env.isNotEmpty ? env : 'godot');
  final dir = (await Directory.systemTemp.createTemp('morgan_test_play')).path.replaceAll('\\', '/');
  // The game knows the original campaign by its id and would not take it from a file.
  await writeCampaign('$dir/campaign.json', {...project.doc, if (project.locked) 'id': 'test-play'});
  await _write(File('$dir/play.json'), jsonEncode({...party, 'campaign': '$dir/campaign.json'}));
  try {
    await Process.start(godot, ['--path', _game(project), '--', '--test-play=$dir/play.json'], mode: ProcessStartMode.detached);
    _hear(File('$dir/trace.jsonl'), hear);
    return 'The game starts';
  } on ProcessException {
    return 'Godot could not be started ($godot). Set it in the settings.';
  }
}
