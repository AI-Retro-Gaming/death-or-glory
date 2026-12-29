import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:morgan_editor/models/own_templates.dart';
import 'package:morgan_editor/ui/canvas_view.dart';
import 'package:morgan_editor/ui/map_painter.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'window.dart';

void main() {
  setUpWindow();

  Json leader(String name) => CampaignEdits.newLeader()..['name'] = name;

  /// A mission with an ambush of two events that belong together, and one that has nothing to do with them.
  void ambush() {
    newMap();
    p.edit(() {
      p.mission!
        ..['army'] = <dynamic>[leader('Bleibt'), leader('Lauerer')]
        ..['floods'] = <String, dynamic>{'flut': {'waves': [[[7, 7, 3]]]}}
        ..['events'] = <dynamic>[
          {'id': 'a', 'name': 'Falle', 'at': 'move', 'if': {'type': 'at', 'who': ['own'], 'rect': [5, 5, 6, 6]}, 'do': [{'type': 'appear', 'slot': 1, 'x': 8, 'y': 5}, {'type': 'dialogue', 'dialogue': 'ruf'}]},
          {'id': 'b', 'name': 'Danach', 'at': 'round', 'if': {'type': 'event', 'event': 'a', 'rounds': 2}, 'do': [{'type': 'flood', 'flood': 'flut'}, {'type': 'behaviour', 'who': ['slot:1'], 'active': true}]},
          {'id': 'c', 'name': 'Anderes', 'at': 'round', 'if': {'type': 'dead', 'who': ['slot:0']}, 'do': [{'type': 'win'}]},
        ];
      p.doc['dialogues'] = <String, dynamic>{'ruf': {'pages': [{'speaker': 'hero:Raven', 'text': 'Halt!'}]}, 'fremd': {'pages': [{'speaker': 'hero:Raven', 'text': 'Nein'}]}};
    }, rebuild: true);
  }

  Json template() => OwnTemplates.kept(p, 'Falle', OwnTemplates.make(p, OwnTemplates.linked(listOf(p.mission!['events']).cast<Json>(), {1}), 'Falle'));

  test('a template holds the linked events with what they name, and nothing else', () {
    ambush();
    final from = OwnTemplates.read(p, template());
    final m = from.missions.single;
    expect([for (final e in m['events']) e['name']], ['Falle', 'Danach']);
    expect([for (final l in m['army']) l?['name']], [null, 'Lauerer']);
    expect(mapOf(from.doc['dialogues']).keys, ['ruf']);
    expect(p.file.missions, hasLength(1));
  });

  test('its events go into another campaign: free slot, own keys, places moved together', () {
    ambush();
    final kept = template();
    p.addCampaign('Andere');
    newMap();
    p.edit(() => p.mission!
      ..['army'] = <dynamic>[leader('Einer'), leader('Zwei')]
      ..['events'] = <dynamic>[{'id': 'a', 'at': 'round', 'if': {'type': 'round', 'n': 3}, 'do': [{'type': 'win'}]}]);
    final from = OwnTemplates.read(p, kept);
    final plan = p.planTransfer(from, (t) => t.events(p.level, at: (10, 12)));
    expect(plan.choices.values.single.options.first.$2, 'Add him in slot 3');
    expect(listOf(p.mission!['events']), hasLength(1), reason: 'a plan changes nothing');
    p.edit(() => Transfer(p, from).events(p.level, at: (10, 12)));
    final m = p.mission!;
    final [_, trap, after] = listOf(m['events']).cast<Json>();
    expect(m['army'][2]['name'], 'Lauerer');
    expect(trap['if']['rect'], [10, 12, 11, 13]);
    expect((trap['do'][0]['slot'], trap['do'][0]['x'], trap['do'][0]['y']), (2, 13, 12));
    expect({trap['id'], after['id'], 'a'}, hasLength(3));
    expect(after['if']['event'], trap['id']);
    expect(after['do'][1]['who'], ['slot:2']);
    expect(m['floods'][after['do'][0]['flood']]['waves'], [[[12, 14, 3]]]);
    expect(mapOf(p.doc['dialogues'])['ruf']['pages'][0]['text'], 'Halt!');
    expect(w.problems.where((f) => f.error), isEmpty);
  });

  test('what does not fit on the map is counted, and named when it is cut off', () {
    ambush();
    final from = OwnTemplates.read(p, template());
    final shape = TemplateShape.of(from.missions.first)!;
    expect(shape.first, (5, 5));
    expect((shape.outside((5, 5), p.mission!), shape.outside((19, 5), p.mission!)), (0, 2));
    expect(p.planTransfer(from, (t) => t.events(1, at: (19, 5))).notes.single, startsWith('2 of its places lie outside this map'));
  });

  test('who stands on the map keeps his place in his new slot, and nobody is put on the last column', () {
    ambush();
    p.edit(() => p.mission!['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 1, 'x': 9, 'y': 5, 'squad_count': 2, 'units': [[10, 5], [11, 5]]}]);
    final kept = template();
    final from = OwnTemplates.read(p, kept);
    final shape = TemplateShape.withTroops(from, p)!;
    expect(shape.troops, hasLength(2));
    expect(shape.stands, {(8, 5), (9, 5), (10, 5), (11, 5)});
    // The area is one column narrower than the figures.
    expect((shape.outside((13, 5), p.mission!), shape.outside((14, 5), p.mission!)), (0, 1));
    p.edit(() => p.mission!['army'] = <dynamic>[leader('Einer'), leader('Zwei'), leader('Drei')]);
    p.edit(() => Transfer(p, from).events(1, at: (14, 5)));
    final standing = listOf(p.mission!['initial_enemies']).last as Json;
    expect((standing['slot'], standing['x']), (3, 18));
    expect(standing['units'], [[19, 5]]);
  });

  test('where its figures cannot be put is known before: closed cells, and for those at the start others who are there', () {
    ambush();
    p.edit(() => p.mission!['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 1, 'x': 9, 'y': 5, 'squad_count': 1, 'units': [[10, 5]]}]);
    final shape = TemplateShape.withTroops(OwnTemplates.read(p, template()), p)!;
    p.edit(() => p.mission!
      ..['own_heroes'] = <dynamic>[<String, dynamic>{'hero': 'Raven', 'x': 15, 'y': 12, 'recruits': false, 'squad_count': 0}]
      ..['initial_enemies'] = <dynamic>[]
      ..['closed_cells'] = <dynamic>[[14, 12]]
      ..remove('make_room'));
    expect(shape.blockedAt((10, 12), p, p.mission!), {(14, 12), (15, 12)}, reason: 'the leader stands on a closed cell, his unit on Raven');
    expect(shape.blockedAt((10, 15), p, p.mission!), isEmpty);
    p.edit(() => p.mission!['make_room'] = true);
    expect(shape.blockedAt((10, 12), p, p.mission!), isEmpty, reason: 'the game finds cells beside them');
  });

  test('leaders who must survive are named by their new slots', () {
    ambush();
    p.edit(() => listOf(p.mission!['events'])[1]['do'] = <dynamic>[<String, dynamic>{'type': 'must_survive', 'add': <dynamic>['EN[1]', 'EN[0]', 'Raven']}]);
    final from = OwnTemplates.read(p, template());
    expect([for (final l in from.missions.single['army']) l?['name']], ['Bleibt', 'Lauerer']);
    p.edit(() => Transfer(p, from).events(1));
    expect(listOf(listOf(p.mission!['events']).last['do']).last['add'], ['EN[3]', 'EN[2]', 'Raven']);
  });

  test('a part can go to a leader who is there; without a free slot it must', () {
    ambush();
    final from = OwnTemplates.read(p, template());
    p.edit(() => p.mission!['army'] = <dynamic>[for (var i = 0; i < 8; i++) leader('L$i')]);
    expect(p.planTransfer(from, (t) => t.events(1)).isDecided, isFalse);
    p.edit(() => Transfer(p, from, answers: const {'leader/1': '4'}).events(1));
    expect((listOf(p.mission!['events']).last as Json)['do'][1]['who'], ['slot:4']);
  });

  window('kept from an event and used from the menu of templates', (tester) async {
    ambush();
    await show(tester, here());
    mission().show(sel('events', 0), on: MissionView.events);
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Keep as a template...'));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.check_box), findsNWidgets(2));
    await tester.tap(find.text('Keep'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Template'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Falle').last);
    await tester.pumpAndSettle();
    // It is put on the map, where it must fit: its flood lies two rows below its first place, a leader three columns beside.
    final state = mission();
    expect((state.view, state.template?.name), (MissionView.map, 'Falle'));
    final scene = find.byType(CanvasView);
    Offset cell(int x, int y) => tester.getTopLeft(scene) + state.port.offset + cellRect(x, y).center * state.port.zoom;
    final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: cell(19, 5));
    await mouse.moveTo(cell(19, 6));
    await tester.pumpAndSettle();
    expect(find.text('2 cells outside the map'), findsOneWidget);
    await tester.tapAt(cell(19, 6));
    await tester.pumpAndSettle();
    expect((listOf(p.mission!['events']).length, state.template == null), (3, false));
    await tester.tapAt(cell(10, 12));
    await tester.pumpAndSettle();
    await mouse.removePointer();
    expect(find.text('Add "Falle"'), findsOneWidget);
    await tester.tap(find.text('Add'));
    await tester.pumpAndSettle();
    expect(listOf(p.mission!['events']), hasLength(5));
    expect(mission().selected, sel('events', 4));
    await tester.pumpAndSettle(const Duration(seconds: 6));
  });
}
