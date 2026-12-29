import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:morgan_editor/models/book_edits.dart';
import 'package:morgan_editor/models/table_records.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'package:morgan_editor/ui/shell/shell.dart';
import 'package:morgan_editor/ui/transfer_dialog.dart';
import 'window.dart';

/// Taking missions, leaders and rules over from another campaign: nothing is put in the place of something else unasked.
void main() {
  setUpWindow();

  /// A campaign with a mission in which an added hero called Ilse starts.
  (CampaignFile, Json) withIlse() {
    final at = p.addRecord('start_armies', name: 'Ilse');
    newMap();
    p.edit(() => p.mission!['own_heroes'] = <dynamic>[<String, dynamic>{'hero': kHeroKeys[at], 'x': 3, 'y': 3}]);
    return (p.file, p.mission!);
  }

  void fill() {
    while (p.canAddRecord('start_armies')) {
      p.addRecord('start_armies', name: 'Statist ${p.heroKeys.length}');
    }
  }

  test('a hero without a place waits for a decision, and nothing is changed before', () {
    final (from, mission) = withIlse();
    p.addCampaign('Voll');
    fill();
    final before = p.file.stamp;
    final plan = p.planTransfer(from, (t) => t.mission(mission));
    expect((plan.isDecided, p.file.stamp, p.file.missions.length), (false, before, 0));
    final choice = plan.choices.values.single;
    expect(choice.what, 'Hero Ilse');
    expect(choice.options.map((o) => o.$1), allOf(contains('Hero10'), isNot(contains('new'))));
    final done = p.planTransfer(from, (t) => t.mission(mission), answers: {choice.key: 'Hero10'});
    expect(done.isDecided, isTrue);
    p.copyMission(from, mission, answers: {choice.key: 'Hero10'});
    expect(p.mission!['own_heroes'][0]['hero'], 'Hero10');
  });

  test('another hero of the same name can be used, or come beside him', () {
    final (from, mission) = withIlse();
    p.addCampaign('Zweite');
    final own = p.addRecord('start_armies', name: 'Ilse');
    expect(p.planTransfer(from, (t) => t.mission(mission)).needsReview, isFalse, reason: 'they are the same');
    p.edit(() => p.hero(kHeroKeys[own])['ap'] = 40);
    final plan = p.planTransfer(from, (t) => t.mission(mission));
    expect(plan.choices.values.single.answer, kHeroKeys[own]);
    p.copyMission(from, mission, answers: {plan.choices.keys.single: 'new'});
    expect(p.mission!['own_heroes'][0]['hero'], kHeroKeys[own + 1]);
    expect(p.heroKeys, hasLength(10));
  });

  test('a namesake says what is different, down to equipment, figure and units', () {
    final (from, mission) = withIlse();
    p.edit(() => p.hero(p.heroKeys.last)
      ..['equip_slots'] = <dynamic>[2, 0, 0]
      ..['recruit_types'] = <dynamic>[1]);
    p.addCampaign('Zweite');
    p.addRecord('start_armies', name: 'Ilse');
    p.edit(() => p.hero(p.heroKeys.last)
      ..['equip_slots'] = <dynamic>[1, 0, 0]
      ..['recruit_types'] = <dynamic>[1]
      ..['portrait_id'] = 103);
    final choice = p.planTransfer(from, (t) => t.mission(mission)).choices.values.single;
    expect(choice.why, contains('equipment ${p.items[2]['name']} instead of ${p.items[1]['name']}; another figure'));
    expect(choice.why, isNot(contains('units to buy')));
  });

  test('a promotion this campaign does not have asks for one it has', () {
    final (from, mission) = withIlse();
    p.edit(() {
      p.hero(p.heroKeys.last)['next_classes'] = <dynamic>[1, 2];
      (p.ownTable('classes') as List)[2] = {...mapOf(p.classes[2]), 'title': 'Windreiterin'};
    });
    p.addCampaign('Zweite');
    final plan = p.planTransfer(from, (t) => t.mission(mission));
    final choice = plan.choices.values.single;
    expect((choice.what, plan.isDecided), ('Promotion of Ilse to Windreiterin', false));
    p.copyMission(from, mission, answers: {choice.key: '5'});
    expect(p.hero(p.heroKeys.last)['next_classes'], [1, 5]);
  });

  test('a spell that works otherwise here says how', () {
    final (from, mission) = withIlse();
    p.edit(() {
      p.hero(p.heroKeys.last)['spell_mask_hex'] = '0xFFFFFFFF';
      (mapOf(p.ownTable('spells'))['spells'] as List)[1]['mp_cost'] = [9, 9, 9];
    });
    p.addCampaign('Zweite');
    expect(p.planTransfer(from, (t) => t.mission(mission)).notes.single, endsWith('In the other one it has MP cost 9/9/9 instead of 2/4/8'));
  });

  test('chapters another mission opens ask for one of this campaign', () {
    newMap();
    final book = p.addBook('Chronik', chapters: [
      {'title': 'Eins', 'parts': <dynamic>[]},
      {'title': 'Zwei', 'from': 2, 'parts': <dynamic>[]},
    ]);
    p.edit(() => p.mission!['events'] = <dynamic>[
          <String, dynamic>{'id': 'e', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'book', 'book': book}]},
        ]);
    final (from, mission) = (p.file, p.mission!);
    p.addMission(title: 'Später', width: 10, height: 10, tileSet: 1, ground: 0);
    p.addCampaign('Ziel');
    p.addMission(title: 'Hier', width: 10, height: 10, tileSet: 1, ground: 0);
    final choice = p.planTransfer(from, (t) => t.mission(mission)).choices.values.single;
    expect((choice.what, choice.answer), ('Chapters that open with "Später"', ''));
    p.copyMission(from, mission, answers: {choice.key: '1'});
    expect(p.chaptersOf(book)[1]['from'], 1);
    p.undo();
    p.copyMission(from, mission);
    expect(p.chaptersOf(book)[1].containsKey('from'), isFalse);
  });

  window('a pasted leader asks about what he needs, Import waits for the answer', (tester) async {
    final (from, _) = withIlse();
    p.setLeader(0, CampaignEdits.newLeader()..['name'] = 'Murg');
    p.edit(() => p.mission!['events'] = <dynamic>[
          <String, dynamic>{'id': 'e', 'name': 'Ruf', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'leave', 'who': <dynamic>['hero:Hero9']}]},
        ]);
    mission()
      ..show(sel('events', 0))
      ..copy();
    p.addCampaign('Voll');
    fill();
    newMap();
    await show(tester, here());
    final s = mission();
    expect(s.canPaste, isFalse, reason: 'an event has no place on the map');
    s.turnTo(MissionView.events);
    await tester.pump();
    expect(s.canPaste, isTrue);
    s.paste(tester.element(find.byType(StudioShell)));
    await tester.pumpAndSettle();
    expect(find.text('One choice is open'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Import')).onPressed, isNull);
    await tester.tap(find.text('Choose'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Replace him by Statist 9'));
    await tester.pumpAndSettle();
    expect(p.mission!['events'], anyOf(isNull, isEmpty));
    await tester.tap(find.text('Import'));
    await tester.pumpAndSettle();
    expect(p.mission!['events'][0]['do'][0]['who'], ['hero:Hero10']);
    expect(from.missions, hasLength(1));
  });

  test('what came is told in words', () {
    final (from, mission) = withIlse();
    p.addCampaign('Ziel');
    expect(broughtBy(p.copyMission(from, mission)), '1 hero');
  });

  window('keys delete only what the view shows', (tester) async {
    newMap();
    p.edit(() => p.mission!
      ..['chests'] = <dynamic>[<String, dynamic>{'x': 4, 'y': 5, 'gold': 70}]
      ..['events'] = <dynamic>[<String, dynamic>{'id': 'e', 'at': 'round', 'do': <dynamic>[]}]);
    await show(tester, here());
    final s = mission()..select(sel('chests', 0));
    s.turnTo(MissionView.events);
    expect(s.chosen, sel('events', 0));
    for (final view in [MissionView.settings, MissionView.story]) {
      s.turnTo(view);
      expect((s.chosen, s.canCopy, s.canDelete, s.canDuplicate, s.canPaste), (null, false, false, false, false));
      w.focus.requestFocus();
      await tester.pump();
      await tester.sendKeyEvent(LogicalKeyboardKey.delete);
      await tester.pump();
    }
    expect([p.mission!['events'], p.mission!['chests']], [hasLength(1), hasLength(1)]);
    s.turnTo(MissionView.map);
    expect(s.chosen, sel('chests', 0), reason: 'the map keeps its own selection');
    s.turnTo(MissionView.events);
    s.delete();
    expect([p.mission!['events'], p.mission!['chests']], [isEmpty, hasLength(1)]);
  });
}
