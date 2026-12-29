import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:morgan_editor/models/event_trace.dart';
import 'package:morgan_editor/models/test_party.dart';
import 'package:morgan_editor/ui/shell/test_events_panel.dart';
import 'window.dart';

String rule(String id, Map<String, bool> parts, {int round = 1, String moment = 'move', bool? met, int count = 0}) => jsonEncode({
      'rule': 'events', 'index': 0, 'id': id, 'level': 1, 'round': round, 'moment': moment, 'count': count, 'met': met ?? parts['if'], 'parts': parts, //
    });
String acted(int index, int action) => jsonEncode({'acted': index, 'action': action, 'level': 1, 'round': 1});

void main() {
  test('conditions below a "not" are right when they are not met', () {
    final t = EventTrace()..read(rule('a', {'if': true, 'if/all/0': true, 'if/all/1': true, 'if/all/1/not': false}));
    expect(t.rules.single.conditions, {'if/all/0': true, 'if/all/1/not': true});
  });

  test('the end of a turn that is played again counts once, moves count each time', () {
    final t = EventTrace()
      ..read(rule('a', {'if': false}, moment: 'round'))
      ..read(rule('a', {'if': true}, moment: 'round'))
      ..read(rule('a', {'if': false}))
      ..read(rule('a', {'if': true}))
      ..read('no JSON');
    expect([for (final r in t.rules) (r.moment, r.met)], [('round', true), ('move', false), ('move', true)]);
  });

  test('what is looked at in every round is told once, with its rounds', () {
    String again(int round) => jsonEncode({'again': 'events', 'index': 0, 'level': 1, 'round': round});
    final t = EventTrace()
      ..read(rule('a', {'if': false}, round: 2))
      ..read(again(3))
      ..read(again(3))
      ..read(again(4));
    expect([for (final r in t.rules) (r.round, r.until, r.times)], [(2, 4, 3)]);
    t.read(rule('a', {'if': true}, round: 5));
    t.read(again(6));
    expect([for (final r in t.rules) (r.round, r.until, r.times)], [(2, 4, 3), (5, 5, 1)]);
  });

  test('another game that is still open is not heard', () {
    String of(String run) => jsonEncode({'run': run, ...jsonDecode(rule('a', {'if': true})) as Map});
    final t = EventTrace('neu')
      ..read(of('alt'))
      ..read(of('neu'))
      ..read(rule('a', {'if': true}));
    expect(t.rules, hasLength(1));
  });

  setUpWindow();

  /// Starts a test play; what is said to the result is the game that was started.
  void Function(String line) play() {
    final hear = w.startTrace();
    return (line) => hear(jsonEncode({'run': w.trace!.run, ...jsonDecode(line) as Map}));
  }

  void events() {
    newMap();
    p.edit(() => p.mission!['events'] = <dynamic>[
          {'id': 'a', 'name': 'Falle', 'at': 'move', 'if': {'all': [{'type': 'round', 'n': 1}, {'type': 'le', 'who': 'hero:Raven', 'below': 5}]}, 'do': [{'type': 'treasure', 'gold': 5}]},
        ], rebuild: true);
  }

  window('the panel lists what the events did while the game runs, and leads to each part', (tester) async {
    events();
    await show(tester);
    w.showPanel(BottomTab.events);
    await tester.pumpAndSettle();
    final hear = play();
    hear(rule('a', {'if': false, 'if/all/0': true, 'if/all/1': false}));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 conditions met'), findsOneWidget);
    await tester.tap(find.textContaining('1 of 2 conditions met'));
    await tester.pumpAndSettle();
    expect(w.active, DocRef.mission(1));
    await tester.tap(find.descendant(of: find.byType(ListView), matching: find.textContaining('less than 5 LE')).last);
    await tester.pumpAndSettle();
    expect(mission().selected, sel('events', 0, 'if/all/1'));
    hear(rule('a', {'if': true, 'if/all/0': true, 'if/all/1': true}));
    hear(acted(0, 0));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 action'), findsOneWidget);
    // The list goes on telling what was tested.
    p.edit(() => (p.mission!['events'][0] as Json)
      ..['name'] = 'Neuer Name'
      ..['do'] = <dynamic>[{'type': 'win'}]);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byType(TestEventsPanel), matching: find.textContaining('Falle')), findsWidgets);
    expect(find.text('Changed since this test'), findsWidgets);
    await tester.tap(find.text('Only what happened'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of 2 conditions met'), findsNothing);
  });

  window('the party that wins a mission can play the next one', (tester) async {
    events();
    newMap();
    play()(jsonEncode({'won': 1, 'next': 2, 'party': {'gold': 45.0, 'bag': [6.0], 'heroes': {'Raven': {'xp': 12.0, 'class': 3.0, 'items': [1.0, 0.0, 0.0]}}}}));
    final parties = w.partiesOf(p.missionOf(2)!);
    final played = parties.all.firstWhere((x) => x.name == TestParties.fromPlay);
    expect(played.party, {'gold': 45, 'bag': [6], 'heroes': {'Raven': {'xp': 12, 'class': 3, 'items': [1, 0, 0]}}});
    expect(TestParties.missing(p, played.party), isEmpty);
    w.keepParties(parties..active = played);
    p.selectLevel(2);
    await show(tester, DocRef.mission(2));
    await openParties(tester);
    expect(find.text('In the bag'), findsOneWidget);
    expect(find.text('${p.items[6]['name']}'), findsWidgets);
  });
}
