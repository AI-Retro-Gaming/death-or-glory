import 'package:flutter/material.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/loot.dart';
import 'package:morgan_editor/models/test_party.dart';
import 'package:morgan_editor/services/editor_memory.dart';
import 'package:flutter/services.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'package:morgan_editor/ui/shell/explorer.dart';
import 'package:morgan_editor/ui/shell/tabs.dart';
import 'package:morgan_editor/models/spot.dart';
import 'package:morgan_editor/ui/shell/bottom_panel.dart';
import 'window.dart';

/// The parties of a test play, the tabs, the panels, and what the editor remembers of them.
void main() {
  setUpWindow();

  test('a mission has the parties that follow from the campaign, and own ones', () {
    p.addCampaign('Kopie', from: p.files.first);
    final later = p.file.listed[2];
    final parties = TestParties(p, later, null);
    expect(parties.all.map((x) => x.name), [TestParties.atStart, TestParties.withLoot]);
    expect(parties.active.party['gold'], intOf(p.doc['starting_gold'], 300));
    final loot = parties.all[1];
    final economy = p.economy.firstWhere((e) => identical(e.mission, later));
    expect(loot.party['gold'], economy.before.gold);
    expect(TestParties(p, p.file.listed.first, null).all, hasLength(1), reason: 'nothing comes before the first mission');

    final own = parties.add(loot);
    own.party['gold'] = 5;
    expect((parties.active.name, parties.active.party['gold'], parties.all[1].party['gold']), ('Party 1', 5, economy.before.gold));
    expect(parties.rename(own, TestParties.atStart), isFalse);
    expect(parties.rename(own, 'Poor'), isTrue);
    expect(TestParties(p, later, parties.kept).active.name, 'Poor');
    parties.remove(parties.active);
    expect(parties.active.name, TestParties.atStart);
  });

  test('a party that names what the campaign lost is repaired field by field', () {
    final party = <String, dynamic>{
      'gold': 10,
      'heroes': <String, dynamic>{
        p.heroKeys.first: <String, dynamic>{'class': 9999, 'xp': 7, 'items': <dynamic>[1, 9999, 0]},
        'Nobody': <String, dynamic>{'xp': 1},
      },
    };
    expect(TestParties.missing(p, party), hasLength(3));
    TestParties.repair(p, party);
    expect(party['heroes'], {
      p.heroKeys.first: {'xp': 7, 'items': [1, 0, 0]},
    });
    expect(TestParties.missing(p, party), isEmpty);
  });

  test('the memory writes each key by itself, the last value only', () async {
    final written = <(String, Object?)>[];
    final memory = EditorMemory({'a': 1}, (key, value) async => written.add((key, value)));
    memory['a'] = 2;
    memory['b'] = {'x': 1};
    memory['a'] = 3;
    memory['b'] = null;
    expect(written, isEmpty);
    await memory.flush();
    expect(written, [('a', 3), ('b', null)]);
    expect(memory['b'], isNull);
  });

  window('a change of a party the campaign gives makes an own one, that the editor keeps', (tester) async {
    newMap();
    await show(tester, here());
    await openParties(tester);
    await type(tester, 'Gold', '777');
    expect(find.text('Party 1'), findsWidgets);
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    final kept = w.partiesOf(p.mission!);
    expect((kept.active.name, kept.active.party['gold']), ('Party 1', 777));
    expect(p.canUndo, isTrue);
    expect(p.file.dirty, isTrue, reason: 'by the new mission');
    await openParties(tester);
    expect(find.descendant(of: field('Gold'), matching: find.text('777')), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  window('the active tab is in sight, and the list names all documents', (tester) async {
    await show(tester, null, const Size(1100, 800));
    for (final kind in ['heroes', 'classes', 'units', 'items', 'spells', 'terrain', 'enemy_equipment_names']) {
      w.open(DocRef.table(kind));
    }
    w.open(DocRef.campaign);
    w.open(const DocRef.table('enemy_equipment_names'));
    await tester.pumpAndSettle();
    Finder tab(DocRef ref) => find.descendant(of: find.byType(DocTabs), matching: find.text(w.titleOf(ref), skipOffstage: false), skipOffstage: false);
    bool visible(DocRef ref) {
      final row = tester.getRect(find.byType(DocTabs));
      final at = tester.getRect(tab(ref));
      return at.left >= row.left && at.right <= row.right;
    }

    expect(visible(w.active), isTrue);
    w.open(w.tabs.first);
    await tester.pumpAndSettle();
    expect(visible(w.active), isTrue);
    expect(visible(w.tabs.last), isFalse);
    await tester.tap(find.byIcon(Icons.expand_more).first);
    await tester.pumpAndSettle();
  });

  window('the halves of the left panel fold away, and each kind of document remembers it', (tester) async {
    p.addCampaign('Kopie', from: p.files.first);
    await show(tester, DocRef.mission(1));
    expect(find.byType(Explorer), findsOneWidget);
    await tester.tap(find.text('Project').first);
    await tester.pumpAndSettle();
    expect(find.byType(Explorer), findsNothing);
    w.open(const DocRef.table('items'));
    await tester.pumpAndSettle();
    expect(find.byType(Explorer), findsOneWidget);
    w.open(DocRef.mission(2));
    await tester.pumpAndSettle();
    expect(find.byType(Explorer), findsNothing);
    final again = Workspace(p, GameAssets(), memory: w.memory);
    expect(again.splitOf(DocKind.mission).project, isFalse);
    await tester.pump();
    again.dispose();
  });

  window('the rows of the campaign stay in place from one document to the next', (tester) async {
    p.addCampaign('Kopie', from: p.files.first);
    await show(tester, DocRef.campaign);
    double top() => tester.getTopLeft(find.descendant(of: find.byType(Explorer), matching: find.textContaining('Missions', findRichText: true)).first).dy;
    final at = top();
    w.open(DocRef.mission(1));
    await tester.pumpAndSettle();
    expect(top(), at);
  });

  window('F4 goes through the findings as they are listed, to the very field', (tester) async {
    w.assets.font = BitmapFont(mapOf(mapOf(readAsset('dos/font/gothic1.json'))['glyphs']));
    newMap();
    p.edit(() {
      final m = p.mission!;
      m['briefing'] = <String, dynamic>{'taunt': 'Ha', 'goal_en': 'x ' * 900};
      m['story'] = <String, dynamic>{'pages': <dynamic>['Eins', 'zwei ' * 900]};
      m['events'] = <dynamic>[
        <String, dynamic>{
          'id': 'a', 'name': 'Falle', 'at': 'move',
          'if': <String, dynamic>{'all': <dynamic>[<String, dynamic>{'type': 'round', 'n': 2}, <String, dynamic>{'type': 'at', 'who': <dynamic>['hero:Cerano']}]},
          'do': <dynamic>[<String, dynamic>{'type': 'treasure', 'gold': 5}],
        },
      ];
    });
    await show(tester, here());
    w.check();
    Finding of(String text) => w.shownProblems.firstWhere((f) => f.text.contains(text));

    Future<void> go(Finding f) async {
      w.showProblem(f);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    expect(w.shownProblems.map((f) => f.error).toList(), [...w.shownProblems.where((f) => f.error).map((_) => true), ...w.shownProblems.where((f) => !f.error).map((_) => false)]);
    final goal = of('Briefing, goal (English)');
    expect((goal.spot.field, goal.level), ('briefing/goal_en', p.level));
    await go(goal);
    expect(mission().view, MissionView.story);
    bool typed(String id) => FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<BoundText>()?.id == id;
    expect(typed('mission${p.level}/briefing/goal_en'), isTrue);

    final page = of('Story, page 2');
    await go(page);
    expect(typed('story/${p.level}/pages/1'), isTrue);

    await go(of('no place is chosen'));
    expect((mission().view, mission().chosen?.key), (MissionView.events, 'if/all/1'));

    // Forwards and back in the order of the list, also with the filter of the panel.
    w.finding = null;
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.pump();
    expect(w.finding!.isSame(w.shownProblems[1]), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
    await tester.sendKeyEvent(LogicalKeyboardKey.f4);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(w.finding!.isSame(w.shownProblems.first), isTrue);
    w.update(() => w.problemsHere = true);
    expect(w.shownProblems.every((f) => f.level == p.level), isTrue);
  });

  window('findings with the same cause are one line, which F4 opens', (tester) async {
    newMap();
    p.edit(() => p.mission!['events'] = <dynamic>[
          for (var i = 0; i < 5; i++) <String, dynamic>{'id': 'e$i', 'at': 'move', 'if': <String, dynamic>{'type': 'round', 'n': i}, 'do': <dynamic>[<String, dynamic>{'type': 'sound', 'sound': 'volley'}]},
        ]);
    await show(tester, here());
    w.check();
    w.showPanel(BottomTab.problems);
    await tester.pumpAndSettle();
    const cause = 'There is no sound "volley"';
    expect(find.descendant(of: find.byType(ProblemList), matching: find.textContaining(cause)), findsOneWidget);
    expect(find.textContaining('5 places'), findsOneWidget);
    expect(w.causes, lessThan(w.errors + w.warnings));
    w.showProblem(w.shownProblems.firstWhere((f) => f.cause == cause));
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(ProblemList), matching: find.textContaining('there is no sound "volley"')), findsWidgets);
    w.update(() => w.problemKind = FindingKind.text);
    expect(w.shownProblems.any((f) => f.cause == cause), isFalse);
  });

  window('a finding opens the section it is in, and only that one', (tester) async {
    newMap();
    p.edit(() => p.mission!['fog'] = <String, dynamic>{'open': <dynamic>[1]});
    await show(tester, here());
    mission().turnTo(MissionView.settings);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Fog of war').first);
    await tester.tap(find.text('Mission rules'));
    await tester.pumpAndSettle();
    expect(find.text('Without fog'), findsNothing);
    w.check();
    w.showProblem(w.problems.firstWhere((f) => f.text.startsWith('Fog')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text('Without fog'), findsOneWidget);
    expect(find.text('Must survive'), findsNothing);
  });

  window('one click makes room for all who have no free cell', (tester) async {
    newMap();
    await show(tester, here());
    p.edit(() => p.mission!
      ..remove('make_room')
      ..['army'] = <dynamic>[for (var i = 0; i < 4; i++) <String, dynamic>{...CampaignEdits.newLeader(), 'squad_count': 8}]
      ..['initial_enemies'] = <dynamic>[for (var i = 0; i < 4; i++) <String, dynamic>{'slot': i, 'x': 9, 'y': 9 + i}]);
    w.check();
    final before = w.problems.where((f) => f.needsRoom).length;
    expect(before, greaterThan(3));
    w.showPanel(BottomTab.problems);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Make room').first);
    await tester.pumpAndSettle();
    expect(p.mission!['make_room'], isTrue);
    w.check();
    expect(w.problems.where((f) => f.needsRoom), isEmpty);
    p.undo();
    expect(p.mission!.containsKey('make_room'), isFalse);
  });
}
