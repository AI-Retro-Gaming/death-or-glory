import 'dart:async';
import 'dart:convert';
import 'dart:js_interop';
import 'dart:js_interop_unsafe';
import 'dart:typed_data';
import 'package:web/web.dart' as web;
import '../models/event_trace.dart';
import '../models/studio_project.dart';
import 'campaign_shelf.dart';

/// The browser's database (IndexedDB) of the editor. The web game on the same address reads it: BrowserStore.gd
/// describes it.
class BrowserDatabase extends CampaignShelf {
  static const String name = 'morgan-studio';
  static const String _campaigns = 'campaigns';
  static const String _state = 'state';

  /// Where the editor and the game tell each other that something has changed.
  static final web.BroadcastChannel channel = web.BroadcastChannel(name);

  web.IDBDatabase? _open;

  Future<web.IDBDatabase> get _db async {
    final open = _open;
    if (open != null) return open;
    final request = web.window.indexedDB.open(name, 1);
    request.onupgradeneeded = ((web.Event _) {
      final db = request.result as web.IDBDatabase;
      db.createObjectStore(_campaigns);
      db.createObjectStore(_state);
    }).toJS;
    final db = await _done(request) as web.IDBDatabase;
    // A browser under pressure closes it; the next use opens it again.
    db.onclose = ((web.Event _) => _open = null).toJS;
    return _open = db;
  }

  static Future<JSAny?> _done(web.IDBRequest request) {
    final done = Completer<JSAny?>();
    request
      ..onsuccess = ((web.Event _) => done.complete(request.result)).toJS
      ..onerror = ((web.Event _) => done.completeError(_Refused(request.error?.message ?? 'unknown reason'))).toJS;
    return done.future;
  }

  static Future<void> _written(web.IDBTransaction t) {
    final done = Completer<void>();
    void fail(web.Event _) {
      if (!done.isCompleted) done.completeError(_Refused(t.error?.name == 'QuotaExceededError' ? 'its storage is full' : t.error?.message ?? 'unknown reason'));
    }

    t
      ..oncomplete = ((web.Event _) => done.complete()).toJS
      ..onabort = fail.toJS
      ..onerror = fail.toJS;
    return done.future;
  }

  static String _text(JSObject o, String key) => (o[key] as JSString?)?.toDart ?? '';

  @override
  Future<ShelfContent> read() async {
    final t = (await _db).transaction([_campaigns.toJS, _state.toJS].toJS, 'readonly');
    final store = t.objectStore(_campaigns);
    final keys = _done(store.getAllKeys());
    final values = _done(store.getAll());
    final state = _done(t.objectStore(_state).get('studio'.toJS));
    final ids = (await keys as JSArray<JSString>).toDart;
    final records = (await values as JSArray<JSObject>).toDart;
    final s = await state as JSObject?;
    return (
      campaigns: [
        for (final (i, r) in records.indexed)
          KeptCampaign(
            id: ids[i].toDart,
            bytes: (r['campaign'] as JSUint8Array).toDart,
            revision: (r['revision'] as JSNumber).toDartInt,
            file: _text(r, 'file'),
            unsaved: (r['unsaved'] as JSBoolean).toDart,
            handle: r['handle'],
            time: r.has('time') ? DateTime.fromMillisecondsSinceEpoch((r['time'] as JSNumber).toDartInt) : null,
            tab: _text(r, 'tab'),
          ),
      ],
      order: [for (final id in (s?['order'] as JSArray<JSString>?)?.toDart ?? const <JSString>[]) id.toDart],
      open: s == null ? '' : _text(s, 'open'),
    );
  }

  /// The revisions of all campaigns. They stand beside the campaigns as well, which are read only when one is missing there.
  static void _known(web.IDBTransaction t, void Function(Map<String, int> now) then) {
    final store = t.objectStore(_campaigns);
    final keys = store.getAllKeys();
    final state = t.objectStore(_state).get('studio'.toJS);
    state.onsuccess = ((web.Event _) {
      final ids = [for (final key in (keys.result as JSArray<JSString>).toDart) key.toDart];
      final kept = (state.result as JSObject?)?['revisions'] as JSObject?;
      if (kept != null && ids.every(kept.has)) return then({for (final id in ids) id: (kept[id] as JSNumber).toDartInt});
      final all = store.getAll();
      all.onsuccess = ((web.Event _) => then({
            for (final (i, r) in (all.result as JSArray<JSObject>).toDart.indexed) ids[i]: (r['revision'] as JSNumber).toDartInt,
          })).toJS;
    }).toJS;
  }

  @override
  Future<Map<String, int>> revisions() async {
    final t = (await _db).transaction([_campaigns.toJS, _state.toJS].toJS, 'readonly');
    final done = _written(t);
    var found = const <String, int>{};
    _known(t, (now) => found = now);
    await done;
    return found;
  }

  @override
  Future<Set<String>> write(List<KeptCampaign> changed, Set<String> gone, List<String> order, String open, {required Map<String, int> seen}) async {
    final refused = <String>{};
    final t = (await _db).transaction([_campaigns.toJS, _state.toJS].toJS, 'readwrite');
    final written = _written(t);
    final store = t.objectStore(_campaigns);
    // Inside the answers: a transaction ends when nothing is asked of it.
    _known(t, (now) {
      for (final c in changed) {
        if (now[c.id] != seen[c.id]) {
          refused.add(c.id);
          continue;
        }
        final record = JSObject()
          ..['campaign'] = c.bytes.toJS
          ..['revision'] = c.revision.toJS
          ..['file'] = c.file.toJS
          ..['unsaved'] = c.unsaved.toJS
          ..['tab'] = c.tab.toJS;
        if (c.time != null) record['time'] = c.time!.millisecondsSinceEpoch.toJS;
        if (c.handle != null) record['handle'] = c.handle as JSAny;
        store.put(record, c.id.toJS);
        now[c.id] = c.revision;
      }
      for (final id in gone) {
        if (now[id] != null && now[id] != seen[id]) {
          refused.add(id);
          continue;
        }
        store.delete(id.toJS);
        t.objectStore(_state).delete(_under(_version(id)));
        now.remove(id);
      }
      final state = JSObject()
        ..['order'] = [for (final id in order) id.toJS].toJS
        ..['open'] = open.toJS
        ..['revisions'] = now.jsify();
      t.objectStore(_state).put(state, 'studio'.toJS);
    });
    await written;
    return refused;
  }

  @override
  Future<bool> isSameFile(Object a, Object b) async => (await (a as web.FileSystemFileHandle).isSameEntry(b as web.FileSystemFileHandle).toDart).toDart;

  static const String _testPlay = 'test-play';

  /// A mission to play for the web game, under the mark of its [run]: the compact file of the campaign, and {"level",
  /// "gold", "bag", "heroes"}. Those of more than ten minutes ago go: each is as large as its campaign.
  Future<void> handOver(String run, Uint8List campaign, Json party) async {
    final t = (await _db).transaction(_state.toJS, 'readwrite');
    final written = _written(t);
    final play = JSObject()
      ..['campaign'] = campaign.toJS
      ..['party'] = jsonEncode(party).toJS;
    final old = EventTrace.runAt(DateTime.now().subtract(const Duration(minutes: 10)));
    t.objectStore(_state)
      ..delete(web.IDBKeyRange.bound(_testPlay.toJS, '$_testPlay/$old'.toJS))
      ..put(play, '$_testPlay/$run'.toJS);
    await written;
  }

  /// The browser compresses in a worker, beside the window: a large campaign does not stop the typing.
  static const String _compressing = '''
onmessage = async (e) => {
  try {
    const packed = await new Response(new Blob([e.data]).stream().pipeThrough(new CompressionStream('deflate'))).arrayBuffer();
    postMessage(packed, [packed]);
  } catch (_) {
    postMessage(null);
  }
};''';

  @override
  Future<Uint8List> compress(Uint8List raw) async {
    if (!globalContext.has('CompressionStream')) return super.compress(raw);
    final script = web.URL.createObjectURL(web.Blob([_compressing.toJS].toJS, web.BlobPropertyBag(type: 'text/javascript')));
    final done = Completer<Uint8List>();
    void refuse() => done.completeError(const _Refused('the campaign could not be compressed'));
    final worker = web.Worker(script.toJS)
      ..onmessage = ((web.MessageEvent e) => e.data == null ? refuse() : done.complete((e.data as JSArrayBuffer).toDart.asUint8List())).toJS
      ..onerror = ((web.Event _) => refuse()).toJS;
    try {
      worker.postMessage(raw.toJS);
      return await done.future;
    } on _Refused {
      return super.compress(raw);
    } finally {
      worker.terminate();
      web.URL.revokeObjectURL(script);
    }
  }

  static const String _memory = 'memory/';

  /// What the editor remembers by itself: JSON texts with keys of their own in the store of the state.
  Future<Map<String, Object?>> memory() async {
    final store = (await _db).transaction(_state.toJS, 'readonly').objectStore(_state);
    // Only these: the versions in the same store can be large.
    final range = _under(_memory);
    final keys = _done(store.getAllKeys(range));
    final values = _done(store.getAll(range));
    final names = (await keys as JSArray<JSString>).toDart;
    final texts = (await values as JSArray<JSString>).toDart;
    return {for (final (i, name) in names.indexed) name.toDart.substring(_memory.length): jsonDecode(texts[i].toDart)};
  }

  /// All keys that begin with [prefix].
  static web.IDBKeyRange _under(String prefix) => web.IDBKeyRange.bound(prefix.toJS, '$prefix\uFFFF'.toJS);

  Future<void> remember(String key, Object? value) async {
    final t = (await _db).transaction(_state.toJS, 'readwrite');
    final written = _written(t);
    final store = t.objectStore(_state);
    value == null ? store.delete('$_memory$key'.toJS) : store.put(jsonEncode(value).toJS, '$_memory$key'.toJS);
    await written;
  }

  static String _version(String id, [String key = '']) => 'version/$id/$key';

  /// The keys of the earlier versions of a campaign (kept_versions.dart), which lie in the store of the state as well.
  Future<List<String>> versions(String id) async {
    final keys = await _done((await _db).transaction(_state.toJS, 'readonly').objectStore(_state).getAllKeys(_under(_version(id))));
    return [for (final key in (keys as JSArray<JSString>).toDart) key.toDart.substring(_version(id).length)];
  }

  Future<Uint8List?> version(String id, String key) async =>
      (await _done((await _db).transaction(_state.toJS, 'readonly').objectStore(_state).get(_version(id, key).toJS)) as JSUint8Array?)?.toDart;

  Future<void> putVersion(String id, String key, Uint8List? bytes) async {
    final t = (await _db).transaction(_state.toJS, 'readwrite');
    final written = _written(t);
    final store = t.objectStore(_state);
    bytes == null ? store.delete(_version(id, key).toJS) : store.put(bytes.toJS, _version(id, key).toJS);
    await written;
  }

  /// Takes over what the editor kept in localStorage before it had a database.
  Future<void> takeOldCopies() async {
    const prefix = 'morgan.campaign.';
    final old = web.window.localStorage;
    final keys = [for (var i = 0; i < old.length; i++) old.key(i)].nonNulls.where((k) => k.startsWith('morgan.')).toList();
    final campaigns = <KeptCampaign>[];
    for (final key in keys.where((k) => k.startsWith(prefix))) {
      try {
        campaigns.add(KeptCampaign(id: key.substring(prefix.length), bytes: base64Decode(old.getItem(key) ?? ''), revision: 1));
      } on FormatException {
        // Nothing that could be opened.
      }
    }
    if (campaigns.isNotEmpty) await write(campaigns, const {}, [for (final c in campaigns) c.id], campaigns.first.id, seen: const {});
    for (final key in keys) {
      old.removeItem(key);
    }
  }
}

class _Refused implements Exception {
  final String reason;
  const _Refused(this.reason);

  @override
  String toString() => reason;
}
