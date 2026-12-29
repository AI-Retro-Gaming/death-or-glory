import 'dart:async';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/event_words.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/services/campaign_shelf.dart';
import 'game_data.dart';

class _FailingShelf extends MapShelf {
  bool fails = false;

  @override
  Future<ShelfContent> read() => fails ? Future.error('the storage does not answer') : super.read();
}

/// Compresses when it is told to.
class _SlowShelf extends MapShelf {
  Completer<void> goOn = Completer()..complete();

  @override
  Future<Uint8List> compress(Uint8List raw) async {
    await goOn.future;
    return super.compress(raw);
  }
}

void main() {
  late StudioProject p;
  late MapShelf shelf;
  late Autosave autosave;
  var told = 0;
  setUp(() async {
    p = openProject();
    shelf = MapShelf();
    told = 0;
    autosave = Autosave(shelf, p.originals.codec, onKept: () => told++);
    await autosave.follow(p);
  });

  /// What the user answers to the question he sees now.
  Future<void> answer(String id, WhichState which) => autosave.resolve(id, autosave.keeping.value.elsewhere[id]!, which);

  /// A tab opened now.
  Future<(StudioProject, Autosave)> tab() async {
    final a = Autosave(shelf, p.originals.codec, tab: 'the other one');
    final restored = await a.restore(p.originals);
    final project = StudioProject()..open(p.originals, restored.files);
    await a.follow(project);
    return (project, a);
  }

  void rename(StudioProject project, String name) => project.edit(() => project.doc['name'] = name);
  Object? kept(String id) => p.originals.codec.decode(shelf.campaigns[id]!.bytes);

  test('every own campaign is kept in the compact form the game reads, the original one is not', () async {
    rename(p, 'Probe 2');
    expect(autosave.keeping.value.pending, isTrue);
    await autosave.flush();
    expect(autosave.keeping.value.safe, isTrue);
    expect(kept('probe'), equals(p.slim(p.doc)));
    expect(shelf.campaigns.keys, ['probe']);
    expect(told, 2, reason: 'the game hears of every change that is kept');
    final revision = shelf.campaigns['probe']!.revision;
    await autosave.flush();
    expect(shelf.campaigns['probe']!.revision, revision, reason: 'nothing has changed since');
  });

  test('a file that is written late is not tied to the campaign that has come from another one since', () {
    final f = p.file;
    var link = f.link;
    p.written(f, 'a.dogcampaign', 'handle of a', changes: f.changes, link: link);
    expect((f.savedAs, f.handle, f.dirty), ('a.dogcampaign', 'handle of a', false));
    link = f.link;
    final changes = f.changes;
    p.importCampaign({...p.doc, 'name': 'Probe aus b'});
    f.handle = null;
    p.markSaved(f, 'b.json', '', f.changes);
    p.written(f, 'a.dogcampaign', 'handle of a', changes: changes, link: link);
    expect((f.savedAs, f.handle, f.dirty), ('b.json', null, false));
  });

  test('a change is kept by itself, a moment later', () async {
    rename(p, 'Probe 2');
    await Future<void>.delayed(Autosave.delay * 1.5);
    expect((kept('probe') as Json)['name'], 'Probe 2');
  });

  test('a reload brings the campaigns back in their order, with their files', () async {
    p.addCampaign('Aaa');
    p.markSaved(p.file..handle = 'the file', 'aaa.dogcampaign', '', p.file.changes);
    p.select(1);
    await autosave.flush();
    final r = await Autosave(shelf, p.originals.codec).restore(p.originals);
    expect(r.files.map((f) => f.id), ['probe', 'aaa']);
    expect(r.files.map((f) => f.dirty), [true, false]);
    expect((r.files.last.savedAs, r.files.last.handle), ('aaa.dogcampaign', 'the file'));
    expect(r.selected, 'probe');
    expect(r.closed, isEmpty);
  });

  test('a deleted campaign is forgotten; a damaged one is named and stays', () async {
    p.addCampaign('Zweite');
    await autosave.flush();
    p.closeFile();
    await autosave.flush();
    expect(shelf.campaigns.keys, ['probe']);
    shelf.campaigns['bad'] = KeptCampaign(id: 'bad', bytes: Uint8List(3), revision: 1);
    final a = Autosave(shelf, p.originals.codec);
    final r = await a.restore(p.originals);
    expect(r.files.map((f) => f.id), ['probe']);
    expect(r.closed.single, startsWith('"bad"'));
    await a.follow(StudioProject()..open(p.originals, r.files));
    expect(shelf.campaigns.keys, contains('bad'), reason: 'what the editor could not open stays');
  });

  test('a browser that keeps nothing is named, and named no more once it works again', () async {
    final full = _FullShelf();
    final a = Autosave(full, p.originals.codec);
    await a.follow(p);
    expect(a.keeping.value.problem, 'its storage is full');
    expect(a.keeping.value.safe, isFalse);
    full.full = false;
    rename(p, 'Probe 3');
    await a.flush();
    expect(a.keeping.value.safe, isTrue);
    expect((p.originals.codec.decode(full.campaigns['probe']!.bytes) as Json)['name'], 'Probe 3');
  });

  test('a campaign the game could not read is not kept: the last one that was not too large stays, and the others are kept', () async {
    final codec = p.originals.codec;
    final small = codec.encodeRaw(p.slim(p.doc)).length + 2000;
    shelf = MapShelf();
    final a = Autosave(shelf, CampaignCodec(codec.words, limit: small));
    await a.follow(p);
    final f = p.file;
    rename(p, 'Before');
    await a.flush();
    p.edit(() => p.doc['description'] = [for (var i = 0; i < 1000; i++) '$i'].join(' '));
    p.addCampaign('Second');
    await a.flush();
    expect(a.keeping.value.refused['probe'], contains('"Before" is too large'));
    expect((a.keeping.value.safe, a.keeping.value.pending), (false, false));
    expect(f.dirty, isTrue);
    expect((kept('probe') as Json)['name'], 'Before');
    expect((kept('probe') as Json)['description'], isNot(contains('999')));
    expect((kept('second') as Json)['name'], 'Second');
    rename(p, 'Second again');
    await a.flush();
    expect((kept('second') as Json)['name'], 'Second again');
    expect(a.keeping.value.refused['probe'], contains('"Before" is too large'), reason: 'it still is');
    p.selectId('probe');
    p.edit(() => p.doc['description'] = 'Short');
    await a.flush();
    expect((a.keeping.value.safe, (kept('probe') as Json)['description']), (true, 'Short'));
  });

  test('conditions too deep in one another are named, and nothing replaces the last state that could be read', () async {
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    Json inside(int groups, Json c) => groups == 0 ? c : {'all': <dynamic>[inside(groups - 1, c)]};
    const there = {'type': 'at', 'who': <dynamic>['hero:Raven'], 'rect': <dynamic>[1, 1, 3, 3]};
    // The event is the fourth level, its condition the fifth, and each group two more: its list and what is in it.
    void put(int groups, Json condition) => p.edit(() => p.mission!['events'] = <dynamic>[
          <String, dynamic>{'id': 'rescue', 'name': 'Rescue', 'at': 'round', 'if': inside(groups, condition), 'do': <dynamic>[]},
        ]);
    put(4, there);
    await autosave.flush();
    expect(autosave.keeping.value.safe, isTrue);
    List<Finding> deep() => [for (final f in Checker.run(p, readFont())) if (f.text.contains('too deep')) f];
    expect(deep(), isEmpty);
    expect(hasRoomFor(there, 'if/all/0/all/0'), isTrue);
    expect(hasRoomFor(there, 'if/all/0/all/0/all/0/all/0'), isFalse, reason: 'the button for it is off');

    put(4, {'all': <dynamic>[there, <String, dynamic>{'type': 'round', 'n': 1}]});
    await autosave.flush();
    expect(autosave.keeping.value.refused.values.single, endsWith('too deep in one another: mission 1, events "Rescue"'));
    expect((autosave.keeping.value.safe, autosave.keeping.value.pending, p.file.dirty), (false, false, true));
    expect(((kept('probe') as Json)['missions'] as List).single['events'][0]['if'], equals(inside(4, there)));
    expect((deep().single.level, deep().single.spot.list, deep().single.spot.index), (1, 'events', 0));

    p.undo();
    await autosave.flush();
    expect(autosave.keeping.value.safe, isTrue);
    expect(deep(), isEmpty);
  });

  test('what is changed while the campaign is compressed is still to be kept, until it is', () async {
    final slow = _SlowShelf();
    final a = Autosave(slow, p.originals.codec);
    await a.follow(p);
    final first = slow.goOn = Completer();
    rename(p, 'First');
    final one = a.flush();
    await pumpEventQueue();
    rename(p, 'Second');
    final two = a.flush();
    final second = slow.goOn = Completer();
    first.complete();
    await one;
    expect((a.keeping.value.pending, a.keeping.value.safe), (true, false));
    second.complete();
    await two;
    expect((a.keeping.value.pending, a.keeping.value.safe), (false, true));
    expect((p.originals.codec.decode(slow.campaigns['probe']!.bytes) as Json)['name'], 'Second');
  });

  test('a failure of the storage does not end the keeping', () async {
    final broken = _FailingShelf();
    final a = Autosave(broken, p.originals.codec);
    await a.follow(p);
    broken.fails = true;
    await a.look();
    expect(a.keeping.value.problem, 'the storage does not answer');
    await a.retry();
    expect(a.keeping.value.safe, isFalse);
    broken.fails = false;
    rename(p, 'Probe 4');
    await a.retry();
    expect(a.keeping.value.safe, isTrue);
    expect((p.originals.codec.decode(broken.campaigns['probe']!.bytes) as Json)['name'], 'Probe 4');
  });

  group('two tabs', () {
    late StudioProject q;
    late Autosave other;
    setUp(() async {
      (q, other) = await tab();
      rename(q, 'Theirs');
      await other.flush();
    });

    test('nothing the other tab has kept is overwritten without a question', () async {
      rename(p, 'Mine');
      await autosave.flush();
      final conflict = autosave.keeping.value.elsewhere['probe']!;
      expect((conflict.name, conflict.tab, conflict.deletedHere, conflict.deletedThere), ('Mine', 'the other one', false, false));
      expect(conflict.time, isNotNull);
      expect((kept('probe') as Json)['name'], 'Theirs');
      rename(p, 'Mine too');
      await autosave.flush();
      expect((kept('probe') as Json)['name'], 'Theirs', reason: 'still not');
    });

    test('this one counts', () async {
      rename(p, 'Mine');
      await autosave.flush();
      await answer('probe', WhichState.mine);
      expect(autosave.keeping.value.safe, isTrue);
      expect((kept('probe') as Json)['name'], 'Mine');
      await other.look();
      expect(other.keeping.value.elsewhere.keys, ['probe'], reason: 'the other tab is asked in its turn');
    });

    test('only the state that was told about is replaced', () async {
      rename(p, 'Mine');
      await autosave.flush();
      rename(q, 'Theirs, later');
      await other.flush();
      await answer('probe', WhichState.mine);
      expect((kept('probe') as Json)['name'], 'Theirs, later');
      expect(autosave.keeping.value.elsewhere.keys, ['probe'], reason: 'asked again');
      await answer('probe', WhichState.mine);
      expect(((kept('probe') as Json)['name'], autosave.keeping.value.safe), ('Mine', true));
    });

    test('an answer counts for the question it was given to, and once', () async {
      rename(p, 'Mine');
      await autosave.flush();
      final asked = autosave.keeping.value.elsewhere['probe']!;
      rename(q, 'Theirs, later');
      await other.flush();
      // The new state is noticed just before the answer has its turn.
      final looked = autosave.look();
      await autosave.resolve('probe', asked, WhichState.mine);
      await looked;
      expect((kept('probe') as Json)['name'], 'Theirs, later');
      final again = autosave.keeping.value.elsewhere['probe']!;
      final (first, second) = (autosave.resolve('probe', again, WhichState.mine), autosave.resolve('probe', again, WhichState.other));
      await first;
      await second;
      expect(((kept('probe') as Json)['name'], p.doc['name'], autosave.keeping.value.safe), ('Mine', 'Mine', true));
    });

    test('what is changed here after the answer is not closed or replaced by it', () async {
      await autosave.look();
      final replaced = answer('probe', WhichState.other);
      rename(p, 'Mine, later');
      await replaced;
      expect((p.doc['name'], autosave.keeping.value.elsewhere.keys.single), ('Mine, later', 'probe'));
      await answer('probe', WhichState.mine);
      await other.look();
      for (final e in {...other.keeping.value.elsewhere}.entries) {
        await other.resolve(e.key, e.value, WhichState.other);
      }
      rename(q, 'Theirs, again');
      await other.flush();
      await autosave.look();
      final both = answer('probe', WhichState.both);
      rename(p, 'Mine, still');
      await both;
      expect([for (final f in p.files) if (!f.locked) f.name], ['Mine, still'], reason: 'nothing is set aside either');
      expect(autosave.keeping.value.elsewhere.keys, ['probe']);
      await answer('probe', WhichState.mine);
      await other.look();
      for (final e in {...other.keeping.value.elsewhere}.entries) {
        await other.resolve(e.key, e.value, WhichState.other);
      }
      q.closeId('probe');
      await other.flush();
      await autosave.look();
      final deleted = answer('probe', WhichState.other);
      rename(p, 'Mine, last');
      await deleted;
      expect(p.files.map((f) => f.id), contains('probe'));
      expect(autosave.keeping.value.elsewhere['probe']!.deletedThere, isTrue);
    });

    test('the file of the other tab is taken over only when it is the same one', () async {
      Future<Object?> after(Object? mine, Object theirs) async {
        p.file
          ..savedAs = 'probe.dogcampaign'
          ..handle = mine;
        rename(q, '${q.doc['name']}!');
        q.markSaved(q.file, 'probe.dogcampaign', '', q.file.changes);
        q.file.handle = theirs;
        await other.flush();
        await autosave.flush();
        await autosave.look();
        await answer('probe', WhichState.other);
        await other.look();
        for (final e in {...other.keeping.value.elsewhere}.entries) {
          await other.resolve(e.key, e.value, WhichState.other);
        }
        return p.file.handle;
      }

      final file = Object();
      expect(await after(file, file), same(file));
      expect(await after(file, Object()), isNull, reason: 'a file of the same name in another folder');
      expect(await after(null, Object()), isNull);
    });

    test('a campaign the other tab has deleted, or made anew under its id, does not come back by itself', () async {
      await autosave.look();
      await answer('probe', WhichState.other);
      final before = shelf.campaigns['probe']!.revision;
      q.closeId('probe');
      await other.flush();
      rename(p, 'Mine');
      await autosave.flush();
      expect(shelf.campaigns, isEmpty);
      expect(autosave.keeping.value.elsewhere['probe']!.deletedThere, isTrue);
      // Its revision is the time it was made.
      await Future<void>.delayed(const Duration(milliseconds: 5));
      final (r, third) = await tab();
      r.addCampaign('Probe');
      rename(r, 'Another one');
      await third.flush();
      expect(shelf.campaigns['probe']!.revision, greaterThan(before));
      await answer('probe', WhichState.mine);
      expect((kept('probe') as Json)['name'], 'Another one');
    });

    test('the other one counts, as a step that can be undone', () async {
      await autosave.look();
      expect(autosave.keeping.value.elsewhere.keys, ['probe']);
      await answer('probe', WhichState.other);
      expect(p.doc['name'], 'Theirs');
      expect(autosave.keeping.value.safe, isTrue);
      p.undo();
      await autosave.flush();
      expect((kept('probe') as Json)['name'], 'Probe');
    });

    test('both stay: the own one as a campaign beside the other', () async {
      rename(p, 'Mine');
      await autosave.flush();
      await answer('probe', WhichState.both);
      expect(autosave.keeping.value.safe, isTrue);
      expect([for (final id in shelf.campaigns.keys) (id, (kept(id) as Json)['name'])], [('probe', 'Theirs'), ('probe-2', 'Mine 2')]);
      expect((p.file.id, p.files.map((f) => f.id).toSet().length), ('probe-2', p.files.length), reason: 'the work goes on with the own one');
    });

    test('what was deleted there while the user decided is not lost: he is asked again', () async {
      rename(p, 'Mine');
      await autosave.flush();
      q.closeId('probe');
      await other.flush();
      await answer('probe', WhichState.both);
      expect((p.doc['name'], shelf.campaigns.isEmpty), ('Mine', true));
      expect(autosave.keeping.value.elsewhere['probe']!.deletedThere, isTrue);
      await answer('probe', WhichState.both);
      expect(((kept('probe') as Json)['name'], autosave.keeping.value.safe), ('Mine', true));
    });

    test('Undo after taking the other state does not write to its file', () async {
      q.markSaved(q.file, 'theirs.dogcampaign', '', q.file.changes);
      q.file.handle = 'a handle';
      await other.flush();
      await autosave.look();
      await answer('probe', WhichState.other);
      expect((p.file.savedAs, p.file.handle, p.file.dirty), ('theirs.dogcampaign', null, false));
      p.undo();
      expect((p.doc['name'], p.file.dirty), ('Probe', true));
    });

    test('one campaign is decided about, the next one waits', () async {
      p.addCampaign('Zweite');
      await autosave.flush();
      final (r, third) = await tab();
      r.selectId('zweite');
      rename(r, 'Zweite, theirs');
      await third.flush();
      rename(p, 'Zweite, mine');
      p.selectId('probe');
      rename(p, 'Mine');
      await autosave.flush();
      expect(autosave.keeping.value.elsewhere.keys, unorderedEquals(['probe', 'zweite']));
      await answer('zweite', WhichState.mine);
      expect(autosave.keeping.value.elsewhere.keys, ['probe']);
      expect(((kept('zweite') as Json)['name'], (kept('probe') as Json)['name']), ('Zweite, mine', 'Theirs'));
    });

    test('what the other tab has changed is not deleted without a question', () async {
      p.selectId('probe');
      p.closeFile();
      await autosave.flush();
      expect(autosave.keeping.value.elsewhere['probe']!.deletedHere, isTrue);
      expect((kept('probe') as Json)['name'], 'Theirs');
      await answer('probe', WhichState.other);
      expect((p.file.id, p.file.name, autosave.keeping.value.safe), ('probe', 'Theirs', true));
      p.closeFile();
      await autosave.flush();
      expect(shelf.campaigns, isEmpty);
    });

    test('a campaign deleted in the other tab can stay or go', () async {
      Future<void> deletedThere() async {
        await other.look();
        for (final id in [...other.keeping.value.elsewhere.keys]) {
          await other.resolve(id, other.keeping.value.elsewhere[id]!, WhichState.other);
        }
        q.selectId('probe');
        q.closeFile();
        await other.flush();
        await autosave.look();
        expect(autosave.keeping.value.elsewhere['probe']!.deletedThere, isTrue);
      }

      await deletedThere();
      await answer('probe', WhichState.mine);
      expect(shelf.campaigns.keys, ['probe']);
      (q, other) = await tab();
      await deletedThere();
      await answer('probe', WhichState.other);
      expect(p.files.map((f) => f.id), isNot(contains('probe')));
      expect((shelf.campaigns.isEmpty, autosave.keeping.value.safe), (true, true));
    });
  });

  test('no campaign file is written without the words of the form', () {
    expect(() => const CampaignCodec([]).encode(p.doc), throwsStateError);
  });
}

/// A shelf that is full until told otherwise.
class _FullShelf extends MapShelf {
  bool full = true;

  @override
  Future<Set<String>> write(List<KeptCampaign> changed, Set<String> gone, List<String> order, String open, {required Map<String, int> seen}) async =>
      full ? throw 'its storage is full' : super.write(changed, gone, order, open, seen: seen);
}
