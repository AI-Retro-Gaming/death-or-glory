import 'dart:io';
import 'package:flutter/material.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/campaign_diff.dart';
import 'package:morgan_editor/models/restore_plan.dart';
import 'package:morgan_editor/services/kept_versions.dart';
import 'package:morgan_editor/models/word_diff.dart';
import 'package:morgan_editor/services/studio_storage.dart';
import 'window.dart';

/// "group / label: before > now" of every difference.
List<String> lines(List<Difference> found) => [for (final d in found) '${d.group} / ${d.label}: ${d.kind == DiffKind.changed ? '${d.before} > ${d.now}' : d.kind.name}'];

void main() {
  group('the comparison', () {
    late StudioProject p;
    late Json old;
    setUp(() {
      p = StudioProject()..open(readOriginals(), []);
      p.addCampaign('Kopie', from: p.files.first);
      old = deepCopy(p.doc) as Json;
    });

    List<String> after(VoidCallback change) {
      p.edit(change);
      return lines(CampaignDiff.of(p, old));
    }

    test('finds nothing in the same campaign', () => expect(CampaignDiff.of(p, old), isEmpty));

    test('names a field, what it was and what it is, and leads there', () {
      final leader = listOf(p.mission!['army']).first as Json;
      final before = leader['ap'];
      expect(after(() => leader['ap'] = 99), ['${p.missionLabel(p.mission!)} / Slot 1, ${leader['name']}, AP: $before > 99']);
      final spot = CampaignDiff.of(p, old).single.spot;
      expect((spot.area, spot.level, spot.list, spot.index, spot.field), (Area.army, 1, 'army', 0, 'ap'));
    });

    test('follows missions by their level and events by their id, whatever their order', () {
      final missions = p.doc['missions'] as List;
      final events = missions.first['events'] as List;
      expect(events.length, greaterThan(2));
      final first = events.first as Json;
      final name = '${first['name'] ?? first['id']}';
      final found = after(() {
        missions.add(missions.removeAt(1));
        events
          ..removeAt(0)
          ..add(first);
        first['once'] = !(first['once'] == true);
      });
      final mission = p.missionLabel(p.mission!);
      expect(found, hasLength(3));
      expect(found.first, matches(r'^Campaign / Mission .*: moved$'));
      expect(found[1], startsWith('$mission / Event $name, Once: '));
      expect(found.last, '$mission / Event $name: moved');
      final moved = CampaignDiff.of(p, old).last;
      expect((moved.before, moved.now), ('event 1', 'event ${events.length}'));
    });

    test('takes back whatever it finds', () {
      final level = [for (final x in p.file.missions) if (listOf(x['initial_enemies']).length > 1 && listOf(x['events']).length > 1) intOf(x['level'])].first;
      Json m() => p.missionOf(level)!;
      final changes = <void Function()>[
        () => p.doc['starting_gold'] = 1,
        () => p.doc['intro'] = deepCopy({'text': 'Neu'}),
        () => (p.doc['missions'] as List).insert(0, (p.doc['missions'] as List).removeLast()),
        () => (p.doc['missions'] as List).removeAt(1),
        () => m()['title'] = 'Anders',
        () => m()['map'] = (TileGrid.ofMission(m())..setTile(2, 2, 77)).encode(),
        () => (m()['army'] as List)[0]['ap'] = 99,
        () => (m()['army'] as List)[1] = null,
        () => (m()['events'] as List).insert(1, deepCopy({'id': 'neu', 'at': 'round_start', 'do': []})),
        () => (m()['events'] as List).removeAt(0),
        () => (m()['events'] as List).add((m()['events'] as List).removeAt(0)),
        () => (m()['initial_enemies'] as List).insert(0, (m()['initial_enemies'] as List).removeLast()),
        () => (m()['initial_enemies'] as List).removeAt(0),
        () => m()['victory'] = deepCopy([{'if': {'type': 'round', 'from': 3}}]),
        () => (p.ownTable('items') as List)[1]['ap_bonus'] = 1234,
        () => p.doc['dialogues'] = deepCopy({'a': {'pages': [{'text': 'x'}]}}),
      ];
      for (final (i, change) in changes.indexed) {
        p.edit(change);
        final found = CampaignDiff.of(p, old);
        expect(found, isNotEmpty, reason: 'change $i');
        p.edit(() {
          for (var left = 50; left > 0; left--) {
            final next = CampaignDiff.of(p, old).firstOrNull;
            if (next == null) break;
            expect(next.restore, isNotNull, reason: 'change $i, ${next.label}');
            next.restore!();
          }
        });
        expect(lines(CampaignDiff.of(p, old)), isEmpty, reason: 'change $i');
        p.undo();
        p.undo();
      }
    });

    test('a new order can be taken back one by one', () {
      Json m() => p.missionOf(1)!;
      p.edit(() => m()['events'] = <dynamic>[for (final id in ['a', 'b', 'c', 'd']) <String, dynamic>{'id': id, 'at': 'round', 'do': <dynamic>[]}]);
      old = deepCopy(p.doc) as Json;
      p.edit(() => m()['events'] = [...(m()['events'] as List).reversed]);
      for (var left = 3; left > 0; left--) {
        final found = CampaignDiff.of(p, old);
        expect((found.length, found.every((d) => d.before != d.now)), (left, true));
        final plan = RestorePlan(p, old, found.last, const BitmapFont({}));
        expect(plan.left.length + plan.broken.length, 0);
        p.replace(p.file, plan.doc, 'Take back');
      }
      expect(CampaignDiff.of(p, old), isEmpty);
    });

    test('what a change needs is said before it is taken back', () {
      Json m() => p.missionOf(1)!;
      final slot = listOf(m()['army']).indexWhere((l) => l != null);
      p.edit(() => (m()['events'] as List).insert(0, <String, dynamic>{'id': 'neu', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'dialogue', 'dialogue': 'ruf'}]}));
      p.edit(() => mapOf(p.doc.putIfAbsent('dialogues', () => <String, dynamic>{}))['ruf'] = <String, dynamic>{'pages': <dynamic>[<String, dynamic>{'speaker': 'slot:$slot', 'text': 'Halt!'}]});
      final d = CampaignDiff.of(p, old).firstWhere((d) => d.group == 'Dialogue ruf');
      final plan = RestorePlan(p, old, d, const BitmapFont({}));
      expect(plan.broken, isNotEmpty);
      expect(mapOf(p.doc['dialogues']), contains('ruf'), reason: 'nothing is changed yet');
      expect(RestorePlan(p, old, d, const BitmapFont({}), document: true).left, isEmpty);
    });

    test('the one that was chosen is taken back, also beside another one with the same name', () {
      Json m() => p.missionOf(1)!;
      Json event(String id) => <String, dynamic>{'id': id, 'name': 'Falle', 'at': 'round', 'do': <dynamic>[]};
      p.edit(() => (m()['events'] as List).addAll([event('x1'), event('x2')]));
      final chosen = CampaignDiff.of(p, old).last;
      final plan = RestorePlan(p, old, chosen, const BitmapFont({}));
      expect(plan.left, isEmpty);
      final events = listOf((listOf(plan.doc['missions']).first as Json)['events']);
      expect([for (final e in events) if (e['name'] == 'Falle') e['id']], ['x1']);
    });

    test('entries without a key are known by what is in them', () {
      Json m() => p.missionOf(1)!;
      p.edit(() => m()['chests'] = <dynamic>[]);
      old = deepCopy(p.doc) as Json;
      p.edit(() => m()['chests'] = <dynamic>[for (final gold in [10, 20, 20]) <String, dynamic>{'x': 5, 'y': 5, 'gold': gold}]);
      for (final (i, left) in const [(0, [20, 20]), (2, [10, 20])]) {
        final plan = RestorePlan(p, old, CampaignDiff.of(p, old)[i], const BitmapFont({}));
        expect(plan.left, isEmpty);
        expect([for (final c in listOf((listOf(plan.doc['missions']).first as Json)['chests'])) c['gold']], left);
      }
    });

    test('of equal actions the chosen one is taken back', () {
      Json m() => p.missionOf(1)!;
      p.edit(() => m()['events'] = <dynamic>[<String, dynamic>{'id': 'a', 'at': 'round', 'do': <dynamic>[]}]);
      old = deepCopy(p.doc) as Json;
      Json sound() => <String, dynamic>{'type': 'sound', 'sound': 'bell'};
      p.edit(() => m()['events'][0]['do'] = <dynamic>[sound(), <String, dynamic>{'type': 'quake'}, sound()]);
      for (final (i, left) in const [(0, 'quake, sound'), (1, 'sound, sound'), (2, 'sound, quake')]) {
        final plan = RestorePlan(p, old, CampaignDiff.of(p, old)[i], const BitmapFont({}));
        expect(plan.left, isEmpty);
        expect([for (final a in (listOf(plan.doc['missions']).first as Json)['events'][0]['do']) a['type']].join(', '), left);
      }
    });

    test('all of a document is as it was, whatever it is called, but for records that others count on', () {
      p.edit(() => p.doc['books'] = <String, dynamic>{'b': <String, dynamic>{'title': 'Alt', 'chapters': <dynamic>[<String, dynamic>{'title': 'Eins', 'parts': <dynamic>[<String, dynamic>{'text': 'Es war'}]}]}});
      old = deepCopy(p.doc) as Json;
      p.edit(() {
        final book = mapOf(p.doc['books'])['b'] as Json;
        book['title'] = 'Neu';
        (listOf(book['chapters']).first as Json)['title'] = 'Zwei';
        final items = p.ownTable('items') as List;
        (items[1] as Json)['ap_bonus'] = 99;
        items.add(<String, dynamic>{'name': 'Glocke'});
      });
      RestorePlan plan(String group) => RestorePlan(p, old, CampaignDiff.of(p, old).firstWhere((d) => d.group == group), const BitmapFont({}), document: true);
      final book = plan('Book Neu');
      expect((book.left.length, book.stay.length, sameJson(book.doc['books'], old['books'])), (0, 0, true));
      final items = plan('Database: Item');
      expect((items.left.length, items.stay.single.label), (0, 'Glocke'));
    });

    test('marks the words that differ', () {
      final (a, b) = wordDiff('Der alte Mann geht heim.', 'Der junge Mann geht nicht heim.');
      expect([for (final x in a) if (x.differs) x.text], ['alte']);
      expect([for (final x in b) if (x.differs) x.text.trim()], ['junge', 'nicht']);
      expect(a.map((x) => x.text).join(), 'Der alte Mann geht heim.');
      expect(b.map((x) => x.text).join(), 'Der junge Mann geht nicht heim.');
    });

    test('tells a new entry of a list from a changed one', () {
      final page = {'speaker': 'hero:Raven', 'text': 'Neu'};
      final dialogues = {
        'a': {
          'pages': [
            for (final t in ['1', '2', '3']) {'speaker': 'hero:Raven', 'text': t},
          ],
        },
      };
      p.edit(() => p.doc['dialogues'] = dialogues);
      old = deepCopy(p.doc) as Json;
      expect(after(() => (dialogues['a']!['pages']! as List).insert(1, page)), ['Dialogue a / Page 2: added']);
      p.undo();
      final pages = mapOf(mapOf(p.doc['dialogues'])['a'])['pages'] as List;
      expect(after(() => (pages[2] as Json)['text'] = 'drei'), ['Dialogue a / Page 3, Text: 3 > drei']);
    });

    test('counts the cells of a map', () {
      p.editGrid(1, (g) {
        g.setTile(3, 4, g.tile(3, 4) + 1);
        g.setTile(5, 4, g.tile(5, 4) + 1);
      });
      final d = CampaignDiff.of(p, old).single;
      expect((d.label, d.now, d.spot.cell), ('Map', '2 cells with another tile', (3, 4)));
    });

    test('compares tables with the original one while the campaign had none of its own', () {
      final found = after(() => (p.ownTable('items') as List)[1]['ap_bonus'] = 1234);
      expect(found.single, startsWith('Database: Item / ${p.items[1]['name']}, AP: '));
      expect(found.single, endsWith('> 1234'));
    });

    test('names parts of a condition', () {
      final event = listOf(p.mission!['events']).first as Json;
      p.edit(() => event['if'] = {'all': [{'type': 'round', 'from': 2}, {'type': 'round', 'to': 9}]});
      old = deepCopy(p.doc) as Json;
      p.edit(() => (event['if'] as Json)['all'][1]['to'] = 7);
      final d = CampaignDiff.of(p, old).single;
      expect(d.label, contains('when, part 2, To'));
      expect((d.before, d.now, d.spot.condition, d.spot.field), ('9', '7', 'if/all/1', 'to'));
    });
  });

  group('kept versions', () {
    late Directory dir;
    late StudioProject p;
    late DateTime now;
    late KeptVersions versions;
    setUp(() async {
      dir = copyGame();
      p = StudioProject();
      await StudioStorage.load(p, '${dir.path}/data');
      p.addCampaign('Probe');
      now = DateTime(2026, 12, 21, 14, 3, 5);
      versions = KeptVersions(p, now: () => now)..follow();
    });
    tearDown(() => dir.deleteSync(recursive: true));

    Future<List<String>> labels() async {
      await versions.done;
      return [for (final v in await versions.of('probe')) v.label];
    }

    test('of every hour of work the state before it', () async {
      p.edit(() => p.doc['starting_gold'] = 1);
      p.edit(() => p.doc['starting_gold'] = 2);
      now = now.add(const Duration(minutes: 70));
      p.edit(() => p.doc['starting_gold'] = 3);
      expect(await labels(), ['2026-12-21, 15:13  kept automatically', '2026-12-21, 14:03  kept automatically']);
      final kept = await versions.of('probe');
      expect((await versions.read('probe', kept.first))['starting_gold'], 2);
      expect((await versions.read('probe', kept.last))['starting_gold'], 300);
      expect(File('${dir.path}/data/campaigns/.backup/versions/probe/${kept.first.key}.dogcampaign').existsSync(), isTrue);
    });

    test('another run of the editor within the hour keeps none, and old ones go', () async {
      for (var i = 0; i < KeptVersions.most + 3; i++) {
        p.edit(() => p.doc['starting_gold'] = i);
        await versions.done;
        now = now.add(const Duration(hours: 2));
      }
      await versions.keep('Fertig: Teil 1/2');
      expect(await labels(), hasLength(KeptVersions.most + 1));
      now = now.subtract(const Duration(minutes: 90));
      versions.stop();
      final again = KeptVersions(p, now: () => now)..follow();
      p.edit(() => p.doc['starting_gold'] = 77);
      await again.done;
      expect(await labels(), hasLength(KeptVersions.most + 1));
      expect((await labels()).first, endsWith('Fertig- Teil 1-2'));
      await versions.forget('probe', (await versions.of('probe')).first);
      expect(await labels(), hasLength(KeptVersions.most));
    });
  });

  group('the panel', () {
    setUpWindow();

    window('lists what differs since the campaign was opened, and leads there', (tester) async {
      newMap();
      p.edit(() => p.doc['starting_gold'] = 450, name: 'Gold');
      await show(tester);
      w.showPanel(BottomTab.compare);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Choose a version'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('As it was opened'));
      await tester.pumpAndSettle();
      expect(lines(w.comparison!.found), hasLength(2));
      expect(find.text('2 differences'), findsOneWidget);
      await tester.tap(find.text('Mission Probe'));
      await tester.pumpAndSettle();
      expect(w.active, DocRef.mission(1));
      await tester.tap(find.text('Starting gold'));
      await tester.pumpAndSettle();
      expect(w.active, DocRef.campaign);
      p.undo();
      await tester.pumpAndSettle(const Duration(seconds: 1));
      expect(find.text('1 difference'), findsOneWidget);
    });

    window('takes one change back, or all of a document, and shows the cells of a map', (tester) async {
      newMap();
      final old = deepCopy(p.doc) as Json;
      p.edit(() {
        p.doc['starting_gold'] = 450;
        p.mission!
          ..['title'] = 'Anders'
          ..['briefing'] = {'goal': 'Neu'};
      });
      p.editGrid(1, (g) => g.setTile(3, 4, g.tile(3, 4) + 1));
      await show(tester);
      w.showPanel(BottomTab.compare);
      w.compareWith('Vorher', old);
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Map').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Map').last);
      await tester.pumpAndSettle();
      expect(find.text('1 cell differs from "Vorher"'), findsOneWidget);
      await tester.tap(find.text('Before'));
      await tester.pumpAndSettle();
      expect(w.comparison!.asBefore, isTrue);
      await tester.tap(find.byTooltip('Make all of "${p.missionLabel(p.mission!)}" as it was'));
      await tester.pumpAndSettle();
      expect(lines(w.comparison!.found), ['Campaign / Starting gold: 300 > 450']);
      await tester.tap(find.byTooltip('Make it as it was'));
      await tester.pumpAndSettle();
      expect(w.comparison!.found, isEmpty);
      p.undo();
      p.undo();
      expect(p.mission!['title'], 'Anders');
      await tester.pumpAndSettle(const Duration(seconds: 1));
    });

    window('goes back to a version in one step that can be undone', (tester) async {
      newMap();
      await show(tester);
      w.showPanel(BottomTab.history);
      w.compareWith('Vorher', p.earlier(-1));
      await tester.pumpAndSettle();
      await tester.tap(find.text('This version'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go back to it...'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Go back'));
      await tester.pumpAndSettle();
      expect(p.file.missions, isEmpty);
      p.undo();
      expect(p.file.missions, hasLength(1));
      await tester.pumpAndSettle();
    });
  });
}
