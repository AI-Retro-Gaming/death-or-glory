import 'dart:async';
import 'dart:math' as math;
import 'package:archive/archive.dart';
import 'package:flutter/foundation.dart';
import '../models/campaign_edits.dart';
import '../models/studio_project.dart';

/// An own campaign as the browser keeps it.
class KeptCampaign {
  final String id;

  /// Its compact file.
  final Uint8List bytes;

  /// Another one, and a higher one, with every change that is kept: a tab of the editor sees by it that another one has
  /// changed the campaign, or has made a new one under its id.
  final int revision;

  /// The file it was last opened from or saved to ('' = none), whether it differs from that, and what the browser
  /// gave to write there again.
  final String file;
  final bool unsaved;
  final Object? handle;

  /// When it was kept, and by which tab of the editor.
  final DateTime? time;
  final String tab;

  const KeptCampaign({required this.id, required this.bytes, required this.revision, this.file = '', this.unsaved = true, this.handle, this.time, this.tab = ''});
}

/// All that is kept: the campaigns, their order in the editor, and the one that was open.
typedef ShelfContent = ({List<KeptCampaign> campaigns, List<String> order, String open});

/// Where the browser build keeps campaigns: the browser's database, or a map in tests.
abstract class CampaignShelf {
  Future<ShelfContent> read();

  /// Keeps [changed] and forgets [gone] with their earlier versions. [seen] has the revisions this tab knows, none for a new campaign. What another
  /// tab has kept or deleted since then stays as it is; the ids of these come back.
  Future<Set<String>> write(List<KeptCampaign> changed, Set<String> gone, List<String> order, String open, {required Map<String, int> seen});

  /// The revisions of the campaigns, by id: a look at them does not read the campaigns.
  Future<Map<String, int>> revisions() async => {for (final c in (await read()).campaigns) c.id: c.revision};

  /// Whether two handles belong to the same file; two folders can have files of one name.
  Future<bool> isSameFile(Object a, Object b) async => identical(a, b);

  /// Compresses the content of a campaign (zlib), as fast as the place can.
  Future<Uint8List> compress(Uint8List raw) async => Uint8List.fromList(const ZLibEncoder().encodeBytes(raw));
}

class MapShelf extends CampaignShelf {
  final Map<String, KeptCampaign> campaigns = {};
  List<String> _order = [];
  String _open = '';

  @override
  Future<ShelfContent> read() async => (campaigns: campaigns.values.toList(), order: _order, open: _open);

  @override
  Future<Set<String>> write(List<KeptCampaign> changed, Set<String> gone, List<String> order, String open, {required Map<String, int> seen}) async {
    final refused = <String>{};
    for (final c in changed) {
      campaigns[c.id]?.revision == seen[c.id] ? campaigns[c.id] = c : refused.add(c.id);
    }
    for (final id in gone.where(campaigns.containsKey)) {
      campaigns[id]!.revision == seen[id] ? campaigns.remove(id) : refused.add(id);
    }
    _order = order;
    _open = open;
    return refused;
  }
}

/// "14:05".
String clockOf(DateTime t) => '${'${t.hour}'.padLeft(2, '0')}:${'${t.minute}'.padLeft(2, '0')}';

/// What another tab of the editor has made of a campaign that was changed or deleted here: [time] and [tab] say when and
/// where it was kept, [revision] what is decided about, null when it was deleted there.
typedef OtherState = ({String name, DateTime? time, String tab, int? revision, bool deletedHere});

extension Deleted on OtherState {
  bool get deletedThere => revision == null;
}

/// Of two states of a campaign: the one of this tab, that of the other one, or both, the own one as a copy.
enum WhichState { mine, other, both }

/// How far the browser is with keeping what was changed.
class Keeping {
  /// Something is still to be kept.
  final bool pending;

  /// Why the last attempt failed, '' when it did not.
  final String problem;

  /// By id, why a campaign is not kept: the game could not read it. The last state of it that was good is.
  final Map<String, String> refused;

  /// By id, the campaigns another tab of the editor has changed as well: they are not kept or forgotten until the user
  /// has chosen ([Autosave.resolve]).
  final Map<String, OtherState> elsewhere;

  const Keeping({this.pending = false, this.problem = '', this.refused = const {}, this.elsewhere = const {}});

  bool get safe => !pending && problem.isEmpty && refused.isEmpty && elsewhere.isEmpty;
}

/// What came back from the shelf: the campaigns, the one that was open, and those that could not be opened.
typedef Restored = ({List<CampaignFile> files, String? selected, List<String> closed});

/// Keeps every own campaign of a project on a shelf, a moment after each change.
class Autosave {
  static const Duration delay = Duration(milliseconds: 700);

  final CampaignShelf shelf;
  final CampaignCodec codec;

  /// Called when something new is on the shelf.
  final VoidCallback? onKept;
  StudioProject? _project;
  Timer? _timer;
  Future<void> _last = Future.value();

  /// By id: the revision this tab has read or written last, and the state it was in.
  final Map<String, int> _revisions = {};
  final Map<String, Object> _states = {};
  String _open = '';

  /// By id: the state of a campaign that could not be written, and what was said about it ([Keeping.refused]).
  final Map<String, (Object, String)> _refused = {};

  final ValueNotifier<Keeping> keeping = ValueNotifier(const Keeping());

  /// What this tab is called in others.
  final String tab;

  Autosave(this.shelf, this.codec, {this.onKept, this.tab = ''});

  static Object _stateOf(CampaignFile f) => (f.stamp, f.savedAs, f.dirty, f.handle);

  /// The campaigns kept before, in their order; those it does not name follow.
  Future<Restored> restore(Originals originals) async {
    final content = await shelf.read();
    int place(String id) => switch (content.order.indexOf(id)) { -1 => content.order.length, final i => i };
    final kept = [...content.campaigns]..sort((a, b) => place(a.id) != place(b.id) ? place(a.id) - place(b.id) : a.id.compareTo(b.id));
    final files = <CampaignFile>[];
    final closed = <String>[];
    for (final c in kept) {
      final (doc, problem) = _read(c, originals);
      if (doc == null) {
        closed.add('"${c.id}", kept in this browser: $problem');
        continue;
      }
      final f = CampaignFile(doc, savedAs: c.file, dirty: c.unsaved)..handle = c.handle;
      files.add(f);
      _revisions[c.id] = c.revision;
      _states[c.id] = _stateOf(f);
    }
    return (files: files, selected: files.any((f) => f.id == content.open) ? content.open : null, closed: closed);
  }

  (Json?, String) _read(KeptCampaign c, Originals originals) {
    Object? doc;
    try {
      doc = codec.decode(c.bytes);
    } on FormatException {
      return (null, 'its data is damaged');
    }
    final problem = campaignProblem(doc, originals);
    if (problem.isNotEmpty) return (null, problem);
    return (doc as Json)['id'] == c.id ? (doc, '') : (null, 'it is another campaign, "${doc['id']}"');
  }

  /// Keeps the campaigns of the project from now on.
  Future<void> follow(StudioProject project) {
    _project = project;
    project.addListener(_changed);
    return flush();
  }

  void _changed() {
    if (!_differs()) return;
    if (!keeping.value.pending) _say(pending: true);
    _timer?.cancel();
    _timer = Timer(delay, flush);
  }

  List<CampaignFile> get _own => [for (final f in _project?.files ?? const <CampaignFile>[]) if (!f.locked) f];

  /// Something is still to be kept, apart from the campaigns [besides], about which the user is asked.
  bool _differs([Set<String> besides = const {}]) =>
      _open != _project?.file.id ||
      _own.any((f) => !besides.contains(f.id) && ![_states[f.id], _refused[f.id]?.$1].contains(_stateOf(f))) ||
      _states.keys.any((id) => !besides.contains(id) && !_own.any((f) => f.id == id));

  void _say({bool? pending, String? problem, Map<String, OtherState>? elsewhere}) {
    final now = keeping.value;
    keeping.value = Keeping(
        pending: pending ?? now.pending, problem: problem ?? now.problem, refused: {for (final MapEntry(:key, :value) in _refused.entries) key: value.$2}, elsewhere: elsewhere ?? now.elsewhere);
  }

  /// Keeps what has changed since the last time, and forgets campaigns that are no longer open. One after the other.
  Future<void> flush() {
    _timer?.cancel();
    return _inTurn(_keep);
  }

  /// What fails is said, and the next one has its turn.
  Future<void> _inTurn(Future<void> Function() work) => _last = _last.then((_) async {
        try {
          await work();
        } on Object catch (e) {
          _say(problem: '$e');
        }
      });

  /// Tries again after a problem.
  Future<void> retry() {
    _timer?.cancel();
    return _inTurn(() async {
      await _look();
      await _keep();
    });
  }

  Future<void> _keep() async {
    final p = _project;
    if (p == null) return;
    for (final f in _own.where((f) => _states[f.id] != _stateOf(f)).toList()) {
      await Base64Bytes.prepare(f.doc);
    }
    final waiting = keeping.value.elsewhere;
    final own = _own;
    final states = {for (final f in own) f.id: _stateOf(f)};
    final changed = [for (final f in own) if (!waiting.containsKey(f.id) && _states[f.id] != states[f.id]) f];
    final gone = {for (final id in _states.keys) if (!states.containsKey(id) && !waiting.containsKey(id)) id};
    final open = p.file.id;
    try {
      final now = DateTime.now();
      // All of them as they are at this moment; the user goes on working while they are compressed.
      _refused.removeWhere((id, was) => waiting.containsKey(id) || states[id] != was.$1);
      final contents = [
        for (final f in changed)
          if (!_refused.containsKey(f.id))
            if (_rawOf(p, f) case final raw?) (f.id, raw, f.savedAs, f.dirty, f.handle),
      ];
      final kept = [
        for (final (id, raw, file, unsaved, handle) in contents)
          KeptCampaign(
              id: id, bytes: codec.wrap(await shelf.compress(raw)), revision: math.max((_revisions[id] ?? 0) + 1, now.millisecondsSinceEpoch), file: file, unsaved: unsaved, handle: handle, time: now, tab: tab),
      ];
      final refused = kept.isEmpty && gone.isEmpty && open == _open
          ? const <String>{}
          : await shelf.write(kept, gone, [for (final f in own) f.id], open, seen: _revisions);
      for (final c in kept.where((c) => !refused.contains(c.id))) {
        _revisions[c.id] = c.revision;
        _states[c.id] = states[c.id]!;
      }
      for (final id in gone.where((id) => !refused.contains(id))) {
        _states.remove(id);
        _revisions.remove(id);
      }
      _open = open;
      if (kept.length + gone.length > refused.length) onKept?.call();
      _say(problem: '', elsewhere: {...waiting, if (refused.isNotEmpty) ..._others(await shelf.read(), refused)});
    } on Object catch (e) {
      _say(problem: '$e');
    }
    // What was changed meanwhile has its turn after this, or its timer still runs.
    final now = keeping.value;
    if (now.problem.isNotEmpty || !_differs({...now.elsewhere.keys})) _say(pending: false);
  }

  Uint8List? _rawOf(StudioProject p, CampaignFile f) {
    try {
      return codec.encodeRaw(p.slim(f.doc));
    } on FormatException catch (e) {
      _refused[f.id] = (_stateOf(f), e.message);
      return null;
    }
  }

  /// What the shelf has of these campaigns.
  Map<String, OtherState> _others(ShelfContent content, Iterable<String> ids) {
    final kept = {for (final c in content.campaigns) c.id: c};
    String nameOf(String id) {
      final here = _own.where((f) => f.id == id).firstOrNull;
      if (here != null) return here.name;
      final (doc, _) = _read(kept[id]!, _project!.originals);
      return '${doc?['name'] ?? id}';
    }

    return {
      for (final id in ids)
        id: (name: nameOf(id), time: kept[id]?.time, tab: kept[id]?.tab ?? '', revision: kept[id]?.revision, deletedHere: !_own.any((f) => f.id == id)),
    };
  }

  /// Another tab has kept something: what it has changed is not overwritten from here without a question.
  Future<void> look() => _inTurn(_look);

  Future<void> _look() async {
    final now = await shelf.revisions();
    final other = [for (final f in _own) if (_revisions.containsKey(f.id) && now[f.id] != _revisions[f.id]) f.id];
    if (other.isNotEmpty) _say(elsewhere: {...keeping.value.elsewhere, ..._others(await shelf.read(), other)});
  }

  /// Decides about a campaign two tabs have changed; [asked] is the question the user has answered. When one of the two
  /// has changed or deleted it since, nothing happens to either state: the question comes again, about the new one. It
  /// stays, too, when the user has gone on working before the state of this tab could go.
  Future<void> resolve(String id, OtherState asked, WhichState which) {
    final stamp = _own.where((f) => f.id == id).firstOrNull?.stamp;
    return _inTurn(() => _resolve(id, asked, which, stamp));
  }

  Future<void> _resolve(String id, OtherState asked, WhichState which, int? stamp) async {
    // Answered already.
    if (!keeping.value.elsewhere.containsKey(id)) return;
    final p = _project!;
    final content = await shelf.read();
    final kept = content.campaigns.where((c) => c.id == id).firstOrNull;
    final handle = _own.where((f) => f.id == id).firstOrNull?.handle;
    final sameFile = handle != null && kept?.handle != null && await shelf.isSameFile(handle, kept!.handle!);
    final here = _own.where((f) => f.id == id).firstOrNull;
    final nowhere = here == null && kept == null;
    if (!nowhere && (asked.revision != kept?.revision || asked.deletedHere != (here == null))) {
      return _say(elsewhere: {...keeping.value.elsewhere, ..._others(content, [id])});
    }
    if (which != WhichState.mine && here?.stamp != stamp) return;
    if (nowhere || which == WhichState.mine || (kept == null && which == WhichState.both)) {
      kept == null ? _revisions.remove(id) : _revisions[id] = kept.revision;
      // Differs from every state: it is kept again.
      _states[id] = content;
      _settle(id);
      return _keep();
    }
    if (kept == null) {
      // It was deleted there, and is from now on here.
      _states.remove(id);
      _revisions.remove(id);
      _settle(id);
      p.closeId(id);
      _timer?.cancel();
      return _keep();
    }
    final (doc, problem) = _read(kept, p.originals);
    if (doc == null) return _say(problem: problem);
    final mine = here == null ? null : deepCopy(here.doc) as Json;
    if (here == null) {
      p.files.add(CampaignFile(doc, savedAs: kept.file, dirty: kept.unsaved)..handle = kept.handle);
      p.select(p.files.length - 1);
    } else {
      p.replace(here, doc, 'Take the state of the other tab');
      // One Undo brings the own state back: it is not written to a file of the other one without a question.
      here.handle = sameFile ? kept.handle : null;
      here.savedAs = kept.file;
      if (!kept.unsaved) p.markSaved(here, kept.file, '', here.changes);
    }
    _revisions[id] = kept.revision;
    _states[id] = _stateOf(_own.firstWhere((f) => f.id == id));
    _settle(id);
    if (which == WhichState.both && mine != null) {
      final taken = {for (final f in p.files) f.id, for (final c in content.campaigns) c.id};
      final names = {for (final f in p.files) f.name};
      var n = 2;
      while (names.contains('${mine['name'] ?? id} $n')) {
        n++;
      }
      final copy = CampaignFile(mine..['id'] = CampaignEdits.free('$id-$n', taken.contains)..['name'] = '${mine['name'] ?? id} $n', dirty: true);
      p.files.add(copy);
      // Who worked on this campaign goes on with the own version.
      p.select(identical(p.file, here) ? p.files.length - 1 : p.files.indexOf(p.file));
    }
    _timer?.cancel();
    return _keep();
  }

  void _settle(String id) => _say(elsewhere: {...keeping.value.elsewhere}..remove(id));
}
