import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'package:flutter/foundation.dart';
import 'package:web/web.dart' as web;
import '../models/campaign_edits.dart';
import '../models/campaign_parts.dart';
import '../models/studio_project.dart';
import 'browser_database.dart';
import 'campaign_shelf.dart';
import 'studio_storage.dart';

/// The browser build: the game's data comes from game/ next to the page; the browser's database keeps the campaigns
/// (campaign_shelf.dart), which the web game lists as well; files are opened and written when the user asks for it.
bool get available => true;
bool get inBrowser => true;

/// The data folder on the server, relative to the page.
const String _root = 'game/data';

Future<StudioSettings> loadSettings() async => const StudioSettings();
Future<String?> saveSettings(StudioSettings s) async => 'The browser build keeps no settings';
String? findDataRoot(StudioSettings s) => _root;

Future<Map<String, Object?>> loadMemory() async {
  try {
    return await _database.memory();
  } on Object {
    // Without a database the editor starts as at the first time.
    return {};
  }
}

Future<void> remember(String key, Object? value) async {
  try {
    await _database.remember(key, value);
  } on Object {
    // The bar already says that this browser keeps nothing.
  }
}

// ------------------------------------------------------------------- reading

Future<Uint8List?> _fetch(String url) async {
  try {
    final response = await web.window.fetch(url.toJS).toDart;
    if (!response.ok) return null;
    return (await response.arrayBuffer().toDart).toDart.asUint8List();
  } on Object {
    return null;
  }
}

Future<Object?> readJson(String path) async {
  final bytes = await _fetch(path);
  if (bytes == null) throw FormatException('$path cannot be loaded');
  try {
    return jsonDecode(utf8.decode(bytes));
  } on FormatException catch (e) {
    throw FormatException('$path is not JSON: ${e.message}');
  }
}

String _game(StudioProject project) => project.dataRoot.substring(0, project.dataRoot.lastIndexOf('/'));

Future<List<int>?> asset(StudioProject project, String path) => _fetch('${_game(project)}/assets/$path');

Future<List<String>> load(StudioProject project, String root) async {
  final names = [...kOriginalFiles];
  final tables = await Future.wait(names.map((name) => readJson('$root/dog_extracted/$name.json')));
  final template = await readJson('$root/templates/original_missions.json') as Json;
  final schema = CampaignSchema.fromJson(await readJson('$root/campaign_schema.json'));
  final codec = CampaignCodec(CampaignCodec.wordsOf(await readJson('$root/campaign_words.json')));
  final manifest = mapOf(await readJson('${root.substring(0, root.lastIndexOf('/'))}/manifest.json'));
  final originals = Originals({for (var i = 0; i < names.length; i++) names[i]: tables[i]}, template,
      equipmentWorth: await readJson('$root/equipment_values.json'), portraits: [for (final p in listOf(manifest['portraits'])) '$p'], schema: schema, codec: codec);
  final autosave = _autosave = Autosave(_database, codec, onKept: () => BrowserDatabase.channel.postMessage(null), tab: 'opened at ${clockOf(DateTime.now())}');
  try {
    await _database.takeOldCopies();
    final restored = await autosave.restore(originals);
    project.open(originals, restored.files, root: root);
    if (restored.selected != null) project.selectId(restored.selected!);
    return restored.closed;
  } on Object catch (e) {
    // Private windows of some browsers have no database: the editor works, and the bar says that nothing is kept.
    project.open(originals, [], root: root);
    return ['The campaigns this browser keeps cannot be read: $e'];
  }
}

// --------------------------------------------------------------- database

final BrowserDatabase _database = BrowserDatabase();
Autosave? _autosave;

void watch(StudioProject project) {
  final autosave = _autosave!;
  unawaited(autosave.follow(project));
  web.window.addEventListener(
      'beforeunload',
      ((web.BeforeUnloadEvent e) {
        if (autosave.keeping.value.safe) return;
        unawaited(autosave.flush());
        e.preventDefault();
        e.returnValue = '';
      }).toJS);
  web.window.document.addEventListener(
      'visibilitychange',
      ((web.Event _) {
        if (web.window.document.visibilityState == 'hidden') unawaited(autosave.flush());
      }).toJS);
  BrowserDatabase.channel.onmessage = ((web.Event _) => unawaited(autosave.look())).toJS;
}

ValueListenable<Keeping> get keeping => _autosave?.keeping ?? _none;
final ValueNotifier<Keeping> _none = ValueNotifier(const Keeping());

bool _asked = false;

/// The browser is asked once not to clear this storage when it needs room.
Future<void> keepNow() async {
  await _autosave?.flush();
  if (_asked) return;
  _asked = true;
  try {
    await web.window.navigator.storage.persist().toDart;
  } on Object {
    // An old browser: it keeps the data as long as it likes.
  }
}

Future<void> resolve(String id, OtherState asked, WhichState which) async => _autosave?.resolve(id, asked, which);
Future<void> retry() async => _autosave?.retry();

// -------------------------------------------------------------------- files

@JS('showSaveFilePicker')
external JSPromise<web.FileSystemFileHandle> _showSaveFilePicker(JSAny options);

@JS('showOpenFilePicker')
external JSPromise<JSArray<web.FileSystemFileHandle>> _showOpenFilePicker(JSAny options);

bool _has(String name) => web.window.has(name);

JSAny _types(String what, List<String> endings) => {
      'description': what,
      'accept': {
        for (final e in endings) (_mimes[e] ?? 'application/octet-stream'): ['.$e'],
      },
    }.jsify()!;

const Map<String, String> _mimes = {'zip': 'application/zip', 'json': 'application/json', 'png': 'image/png', 'gpl': 'text/plain'};

@JS()
extension type _WithPermission._(JSObject _) implements JSObject {
  external JSPromise<JSString> requestPermission(JSAny options);
}

/// The browser lets the page write to the file again; after a reload it asks the user.
Future<bool> _allowed(web.FileSystemFileHandle handle) async {
  if (!handle.has('requestPermission')) return true;
  try {
    return (await (handle as _WithPermission).requestPermission({'mode': 'readwrite'}.jsify()!).toDart).toDart == 'granted';
  } on Object {
    return false;
  }
}

bool _aborted(Object e) => '$e'.contains('AbortError');

/// A file the user chooses for [name]; null when he chose none. Throws where the browser has no such dialog.
Future<web.FileSystemFileHandle?> _place(String name, String what) async {
  try {
    return await _showSaveFilePicker({'suggestedName': name, 'types': [_types(what, [name.split('.').last])]}.jsify()!).toDart;
  } on Object catch (e) {
    if (_aborted(e)) return null;
    rethrow;
  }
}

Future<void> _fill(web.FileSystemFileHandle handle, Uint8List bytes) async {
  final writable = await handle.createWritable().toDart;
  await writable.write(bytes.toJS).toDart;
  await writable.close().toDart;
}

Future<String?> put(String name, Uint8List bytes, String what) async {
  if (_has('showSaveFilePicker')) {
    final handle = await _place(name, what);
    if (handle != null) await _fill(handle, bytes);
    return handle?.name;
  }
  _download(name, bytes);
  return name;
}

/// Writes [f] to its file, or to one the user chooses ([ask], or when it has none yet). Returns the name of the file,
/// null when it is in none.
Future<String?> _write(StudioProject project, CampaignFile f, Future<bool> Function(String name) arrived, {bool ask = false}) async {
  final (changes, link) = (f.changes, f.link);
  final bytes = await packed(project, f.doc);
  var name = f.savedAs.isEmpty ? '${f.id}.${CampaignCodec.ending}' : f.savedAs.replaceFirst(RegExp(r'\.json$'), '.${CampaignCodec.ending}');
  var handle = ask ? null : f.handle as web.FileSystemFileHandle?;
  if (handle != null && !await _allowed(handle)) handle = null;
  if (handle == null && _has('showSaveFilePicker')) {
    try {
      handle = await _place(name, 'Campaign');
      if (handle == null) return null;
    } on Object {
      // Not allowed without a click, or not on this page: the download below.
    }
  }
  if (handle != null) {
    await _fill(handle, bytes);
    name = handle.name;
  } else {
    _download(name, bytes);
    if (!await arrived(name)) return null;
  }
  project.written(f, name, handle, changes: changes, link: link);
  return name;
}

void _download(String name, Uint8List bytes) {
  final url = web.URL.createObjectURL(web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: 'application/octet-stream')));
  (web.HTMLAnchorElement()
        ..href = url
        ..download = name)
      .click();
  Timer(const Duration(seconds: 30), () => web.URL.revokeObjectURL(url));
}

Future<String> save(StudioProject project) async {
  await keepNow();
  final now = keeping.value;
  return now.safe ? 'Saved in this browser' : '';
}

Future<String> toFile(StudioProject project, Future<bool> Function(String name) arrived, bool other) async {
  if (project.locked) return '';
  final name = await _write(project, project.file, arrived, ask: other);
  return name == null ? '' : 'Written to $name';
}

Future<String> toParts(StudioProject project) async {
  final name = await put('${project.file.id}.zip', CampaignParts.zip(project.slim(project.doc)), 'Separate files');
  return name == null ? '' : 'Written to $name';
}

/// Files the user chooses: name, bytes and, where the browser gives one, the handle to write back to.
Future<List<(String, Uint8List, web.FileSystemFileHandle?)>> _choose(String what, List<String> endings, {bool many = true}) async {
  if (_has('showOpenFilePicker')) {
    try {
      final options = {'multiple': many, 'types': [_types(what, endings)]}.jsify()!;
      final handles = (await _showOpenFilePicker(options).toDart).toDart;
      return [
        for (final h in handles) await _read(await h.getFile().toDart, h),
      ];
    } on Object catch (e) {
      if (_aborted(e)) return [];
    }
  }
  final input = web.HTMLInputElement()
    ..type = 'file'
    ..multiple = many
    ..accept = endings.map((e) => '.$e').join(',');
  final chosen = Completer<List<web.File>>();
  input
    ..addEventListener('change', ((web.Event _) {
      final list = input.files;
      chosen.complete([for (var i = 0; i < (list?.length ?? 0); i++) list!.item(i)!]);
    }).toJS)
    ..addEventListener('cancel', ((web.Event _) => chosen.complete([])).toJS)
    ..click();
  return [for (final f in await chosen.future) await _read(f, null)];
}

Future<(String, Uint8List, web.FileSystemFileHandle?)> _read(web.File f, web.FileSystemFileHandle? h) async =>
    (f.name, (await f.arrayBuffer().toDart).toDart.asUint8List(), h);

Future<List<ChosenFile>> choose(String what, List<String> endings, bool many) async =>
    [for (final (name, bytes, _) in await _choose(what, endings, many: many)) (name: name, bytes: bytes)];

Future<List<String>> openCampaigns(StudioProject project) async {
  final said = <String>[];
  for (final (name, bytes, handle) in await _choose('Campaign', const [CampaignCodec.ending, 'json', 'zip'])) {
    // One campaign can come twice, from two files.
    final open = {for (final f in project.files) f.id: f.handle};
    final leftOut = <String>[];
    String problem;
    try {
      problem = project.importCampaign(CampaignParts.read(project.originals.codec, bytes), leftOut: leftOut);
    } on FormatException catch (e) {
      problem = e.message;
    }
    if (problem.isNotEmpty) {
      said.add('$name: $problem');
      continue;
    }
    final f = project.file;
    // The first save asks for a file: always after a JSON file or a ZIP, which are not written over with the compact
    // form, and when the campaign was open from another file, which one Undo brings back.
    final own = handle != null && CampaignCodec.isEncoded(bytes) && (!open.containsKey(f.id) || open[f.id] != null && await _database.isSameFile(open[f.id]!, handle));
    f.handle = own ? handle : null;
    if (CampaignParts.isZip(bytes)) {
      f.savedAs = '';
    } else if (leftOut.isEmpty) {
      project.markSaved(f, name, '', f.changes);
    } else {
      f.savedAs = name;
    }
    said.add('Opened: $name${CampaignEdits.leftOutText(leftOut)}');
  }
  return said;
}

/// The database forgets the campaign, with its earlier versions, when the project has it no more.
Future<void> deleteFile(StudioProject project, CampaignFile file) async {}

Future<List<String>> versionKeys(StudioProject project, String id) => _database.versions(id);
Future<Uint8List?> version(StudioProject project, String id, String key) => _database.version(id, key);
Future<Uint8List> packed(StudioProject project, Json doc) async {
  final codec = project.originals.codec;
  await Base64Bytes.prepare(doc);
  return codec.wrap(await _database.compress(codec.encodeRaw(project.slim(doc))));
}

Future<void> putVersion(StudioProject project, String id, String key, Uint8List? bytes) => _database.putVersion(id, key, bytes);

// ------------------------------------------------------------ sound, play

web.HTMLAudioElement? _sound;

Future<void> playSound(Uint8List bytes, String format, double volume, double seconds) async {
  stopSound();
  final file = web.Blob([bytes.toJS].toJS, web.BlobPropertyBag(type: const {'ogg': 'audio/ogg', 'mp3': 'audio/mpeg', 'wav': 'audio/wav'}[format]!));
  final audio = _sound = web.HTMLAudioElement()
    ..src = web.URL.createObjectURL(file)
    ..volume = volume;
  try {
    await audio.play().toDart;
  } on Object {
    // A sound that does not play is no reason to stop editing.
  }
}

void stopSound() {
  if (_sound case final sound?) {
    sound.pause();
    web.URL.revokeObjectURL(sound.src);
  }
  _sound = null;
}

/// The web game, one folder up, reads the party and the campaign from the database.
final web.BroadcastChannel _playing = web.BroadcastChannel('morgan-studio-play');
void endTestPlay() => _playing.onmessage = null;

Future<String> testPlay(StudioProject project, StudioSettings settings, Json party, void Function(String line) hear) async {
  final run = '${party['run']}';
  await _database.handOver(run, await packed(project, {...project.doc, if (project.locked) 'id': 'test-play'}), party);
  _playing.onmessage = ((web.MessageEvent e) => hear((e.data as JSString).toDart)).toJS;
  final tab = web.window.open('../index.html?test-play=$run', 'morgan-test-play');
  return tab == null ? 'The browser kept the game from opening: allow pop-ups for this page.' : 'The game opens in another tab';
}
