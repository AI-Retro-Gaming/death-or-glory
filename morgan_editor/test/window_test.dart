import 'dart:ui' show PointerDeviceKind;
import 'package:flutter/gestures.dart' show kSecondaryMouseButton;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/event_words.dart';
import 'package:morgan_editor/ui/canvas_view.dart';
import 'package:morgan_editor/ui/campaign/campaign_page.dart';
import 'package:morgan_editor/ui/database/database_grid.dart';
import 'package:morgan_editor/ui/database/database_page.dart';
import 'package:morgan_editor/ui/dialogue/dialogues_page.dart';
import 'package:morgan_editor/ui/leader_form.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'package:morgan_editor/ui/pictures.dart';
import 'package:morgan_editor/ui/shell/command_palette.dart';
import 'window.dart';

void main() {
  setUpWindow();

  /// The middle of a cell in the window.
  Offset cell(WidgetTester tester, int x, int y) {
    final port = mission().port;
    return tester.getTopLeft(find.byType(CanvasView)) + port.offset + Offset(x * 24 + 12, y * 24 + 12) * port.zoom;
  }

  window('texts and numbers go to the campaign, undo starts the fields anew', (tester) async {
    w.campaign.view = CampaignView.settings;
    await show(tester, DocRef.campaign);
    await type(tester, 'Name', 'Die Brücke');
    expect(p.doc['name'], 'Die Brücke');
    await type(tester, 'Gold at the start', '450');
    expect(p.doc['starting_gold'], 450);
    await type(tester, 'Gold at the start', '4500000');
    expect(p.doc['starting_gold'], 450, reason: 'out of range');
    expect(find.text('0 to 99999'), findsOneWidget);
    p
      ..undo()
      ..undo();
    await tester.pump();
    expect(find.text('0 to 99999'), findsNothing);
    expect(find.descendant(of: field('Name'), matching: find.text('Probe')), findsOneWidget);
  });

  window('typing into the original makes an own version and goes on there', (tester) async {
    p.select(0);
    final own = p.files.length;
    await show(tester, const DocRef.mission(1));
    expect(find.text('Make my own version'), findsOneWidget);
    mission().turnTo(MissionView.story);
    await tester.pump();
    await tester.showKeyboard(field('Title'));
    await type(tester, 'Title', 'Anders');
    await tester.pump();
    expect(p.files.length, own + 1);
    expect(p.locked, isFalse);
    expect(find.text('Make my own version'), findsNothing);
    expect(find.textContaining('is open now'), findsOneWidget);
    expect(w.active, const DocRef.mission(1), reason: 'the same document stays open');
    // The same field still has the keyboard.
    tester.testTextInput.enterText('Anders als gedacht');
    await tester.pump();
    expect(p.mission!['title'], 'Anders als gedacht');
    expect(p.files.first.missions.first['title'], isNot(startsWith('Anders')));
  });

  window('things on the map are chosen and moved, cells are closed', (tester) async {
    newMap();
    await show(tester, here());
    await tester.tapAt(cell(tester, 3, 3));
    await tester.pump();
    expect(mission().chosen?.kind, 'own_heroes', reason: 'Raven stands there');
    await tester.dragFrom(cell(tester, 3, 3), Offset(48, 24) * mission().port.zoom, kind: PointerDeviceKind.mouse);
    await tester.pump();
    expect((p.mission!['own_heroes'] as List).single, {'hero': 'Raven', 'x': 5, 'y': 4});
    p.undo();
    expect((p.mission!['own_heroes'] as List).single, {'hero': 'Raven', 'x': 3, 'y': 3}, reason: 'a drag is one step');
    mission().use(MapTool.closed);
    await tester.pump();
    await tester.tapAt(cell(tester, 7, 7));
    await tester.pump();
    expect(p.mission!['closed_cells'], [[7, 7]]);
    await tester.tapAt(cell(tester, 7, 7));
    await tester.pump();
    expect(p.mission!.containsKey('closed_cells'), isFalse);
  });

  window('a cell is picked once, also when the mouse is drawn over others', (tester) async {
    newMap();
    await show(tester, here());
    mission().show(sel('own_heroes', 0));
    await tester.pump();
    await tester.tap(find.byTooltip('Choose on the map').first);
    await tester.pump();
    expect(find.textContaining('click its cell'), findsOneWidget);
    final mouse = await tester.startGesture(cell(tester, 7, 5), kind: PointerDeviceKind.mouse);
    await mouse.moveBy(const Offset(48, 0));
    await mouse.moveBy(const Offset(48, 0));
    await mouse.up();
    await tester.pump();
    expect((p.mission!['own_heroes'] as List).single, {'hero': 'Raven', 'x': 7, 'y': 5});
    expect(mission().picking, isNull);
    expect(mission().chosen, sel('own_heroes', 0), reason: 'still chosen');
  });

  window('a renamed leader keeps his English name, others keep theirs', (tester) async {
    newMap();
    p.setLeader(0, CampaignEdits.newLeader()..['name'] = 'Murg');
    p.edit(() => p.doc['translations'] = <String, dynamic>{'Murg': 'Morg', 'Mu': 'Moo'});
    await show(tester, here());
    mission().show(sel('slot', 0));
    await tester.pump();
    for (final name in ['Mur', 'Mu', 'M', '', 'G', 'Gu']) {
      await type(tester, 'Name', name);
    }
    expect(p.leader(0)!['name'], 'Gu');
    expect(p.doc['translations'], {'Mu': 'Moo', 'Gu': 'Morg'});
    p.setLeader(1, CampaignEdits.newLeader()..['name'] = 'Gu');
    await tester.pump();
    await type(tester, 'Name', 'Gur');
    expect(p.doc['translations'], {'Mu': 'Moo', 'Gu': 'Morg', 'Gur': 'Morg'});
    p.undo();
    expect(p.doc['translations'], {'Mu': 'Moo', 'Gu': 'Morg'});
  });

  window('a new title replaces the chapter card of a copied mission', (tester) async {
    p.copyMission(p.files.first, p.files.first.missions.firstWhere((m) => m.containsKey('card')));
    await show(tester, here());
    mission().turnTo(MissionView.story);
    await tester.pump();
    await type(tester, 'Title', 'Anders');
    expect(p.mission!.containsKey('card'), isFalse);
  });

  window('an army of the reserve gets another key when it is typed, also without Enter', (tester) async {
    newMap();
    final first = p.addReserve(CampaignEdits.newLeader());
    final second = p.addReserve(CampaignEdits.newLeader());
    await show(tester, here());
    mission().show(sel('reserve', 0, first));
    await tester.pump();
    await type(tester, 'Key', 'wölfe');
    expect((p.mission!['reserve'] as Json).keys, [first, second], reason: 'while it is typed nothing is renamed');
    await tester.tap(field('Name'));
    await tester.pump();
    expect((p.mission!['reserve'] as Json).keys, ['wölfe', second]);
    expect(mission().chosen, sel('reserve', 0, 'wölfe'));
    await type(tester, 'Key', second);
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(find.text('It needs a key of its own'), findsOneWidget);
  });

  window('a typed size waits for its button', (tester) async {
    newMap();
    await show(tester, here());
    await type(tester, 'Columns', '30');
    expect(p.mission!['width'], 20);
    await tester.tap(find.text('Resize'));
    await tester.pump();
    expect(p.mission!['width'], 30);
  });

  window('an emptied English name keeps its row', (tester) async {
    p.edit(() => p.doc['translations'] = <String, dynamic>{'Murg': 'Morg'});
    w.dialogues.kind = TextKind.names;
    await show(tester, DocRef.dialogues);
    final name = find.widgetWithText(TextFormField, 'Morg');
    await tester.enterText(name, '');
    await tester.pump();
    await tester.enterText(find.descendant(of: find.byType(DialoguesBody), matching: find.byType(TextFormField)).last, 'Murk');
    await tester.pump();
    expect(p.doc['translations'], {'Murg': 'Murk'});
  });

  window('a test play starts with the gold it shows, also with items the tables lost, and in the locked campaign', (tester) async {
    newMap();
    p.edit(() => ((p.ownTable('start_armies') as Json)['leaders'][0] as Json)['equip_slots'] = <dynamic>[99, 0, 0]);
    await show(tester, here());
    await openParties(tester);
    expect(find.descendant(of: field('Gold'), matching: find.text('300')), findsOneWidget);
    expect(find.text('No. 99 is missing'), findsWidgets);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    p.select(0);
    await tester.pump(const Duration(milliseconds: 600));
    await openParties(tester);
    await type(tester, 'Gold', '777');
    expect(find.text('777'), findsOneWidget, reason: 'the party is no part of the campaign');
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
  });

  window('an event is built from menus', (tester) async {
    newMap();
    await show(tester, here());
    mission().turnTo(MissionView.events);
    await tester.pump();
    await tester.tap(find.text('Event'));
    await tester.pump();
    await tester.tap(find.text('Action'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(EditableText).last, 'gold');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gold, points or an item').last);
    await tester.pumpAndSettle();
    await type(tester, 'Gold', '75');
    final event = (p.mission!['events'] as List).single;
    expect(event['if'], {'type': 'round', 'n': 1});
    expect(event['do'], [{'type': 'treasure', 'gold': 75}]);
  });

  window('keys belong to the text while one is typed, and to the tools otherwise', (tester) async {
    newMap();
    await show(tester, here());
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();
    expect(mission().tool, MapTool.brush);
    mission().use(MapTool.select);
    await tester.pump();
    await tester.tap(field('Columns'));
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();
    expect(mission().tool, MapTool.select);
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyB);
    await tester.pump();
    expect(mission().tool, MapTool.brush);
  });

  window('tabs open, go back and close; what is deleted closes its tab', (tester) async {
    newMap();
    final level = p.level;
    await show(tester, DocRef.mission(level));
    w.open(DocRef.dialogues);
    await tester.pump();
    w.back();
    await tester.pump();
    expect(w.active, DocRef.mission(level));
    p.removeMission(level);
    await tester.pump();
    await tester.pump();
    expect(w.tabs.any((t) => t.kind == DocKind.mission), isFalse);
    p.undo();
    await tester.pump();
    w.open(DocRef.mission(level));
    await tester.pump(const Duration(milliseconds: 600));
    expect(w.tabs, contains(DocRef.mission(level)));
  });

  window('a problem opens the place it is about', (tester) async {
    newMap();
    p.setLeader(0, CampaignEdits.newLeader()..['name'] = '');
    p.edit(() => (p.mission!['events'] as List).add({'id': 'e', 'at': 'round', 'if': {'type': 'round', 'n': 1}, 'do': [{'type': 'dialogue', 'dialogue': 'nowhere'}]}));
    await show(tester, DocRef.campaign);
    final wrong = w.problems.firstWhere((f) => f.error && f.spot.area == Area.events);
    w.goTo(wrong.spot);
    await tester.pump();
    expect(w.active, here());
    expect(mission().view, MissionView.events);
    expect(mission().chosen?.kind, 'events');
  });

  Future<void> rightClick(WidgetTester tester, Offset at) async {
    await tester.tapAt(at, buttons: kSecondaryMouseButton, kind: PointerDeviceKind.mouse);
    await tester.pumpAndSettle();
  }

  window('the right button chooses, whatever tool is in the hand', (tester) async {
    newMap();
    await show(tester, here());
    final before = p.mission!['map'];
    for (final tool in [MapTool.fill, MapTool.brush, MapTool.closed, MapTool.place]) {
      mission()
        ..takeStamp(TileStamp.one(9))
        ..placing = 'chest'
        ..use(tool);
      await tester.pump();
      await rightClick(tester, cell(tester, 8, 8));
      expect(mission().marked, const CellRect(8, 8, 8, 8));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pumpAndSettle();
      expect(find.text('Copy these tiles'), findsNothing, reason: 'the menu is closed');
      expect(mission().tool, tool, reason: 'and the tool still in the hand');
    }
    expect(p.mission!['map'], before);
    expect(p.mission!.containsKey('closed_cells'), isFalse);
    expect(listOf(p.mission!['chests']), isEmpty);
  });

  window('leaders of the same name are placed by their slot', (tester) async {
    newMap();
    for (var i = 0; i < 3; i++) {
      p.setLeader(i, CampaignEdits.newLeader()..['name'] = 'Ghoul');
    }
    await show(tester, here());
    await rightClick(tester, cell(tester, 9, 6));
    await tester.tap(find.text('Place leader'));
    await tester.pumpAndSettle();
    expect(find.text('Ghoul'), findsNWidgets(3));
    await tester.tap(find.text('Slot 3'));
    await tester.pumpAndSettle();
    expect((p.mission!['initial_enemies'] as List).single, {'slot': 2, 'x': 9, 'y': 6});
  });

  window('a copy is made of what is chosen, or not at all', (tester) async {
    newMap();
    p.edit(() => p.mission!
      ..['chests'] = <dynamic>[<String, dynamic>{'x': 4, 'y': 5, 'gold': 70}]
      ..['waypoint'] = <String, dynamic>{'x': 9, 'y': 9});
    await show(tester, here());
    final s = mission()
      ..select(sel('chests', 0))
      ..copy()
      ..select(sel('waypoint'));
    expect((s.canCopy, s.canDuplicate), (false, false));
    s.duplicate();
    expect(p.mission!['chests'], hasLength(1), reason: 'the chest that was copied before is not meant');
    p.setLeader(0, CampaignEdits.newLeader()..['name'] = 'Murg');
    s
      ..select(sel('slot', 0))
      ..duplicate();
    expect(p.leader(1)!['name'], 'Murg');
    s
      ..select(sel('chests', 0))
      ..duplicate();
    expect((p.mission!['chests'] as List).last, {'x': 5, 'y': 5, 'gold': 70});
    await s.paste(tester.element(find.byType(CanvasView)));
    expect(p.mission!['chests'], hasLength(3), reason: 'the chest is still copied');
  });

  window('a new mission waits for a size that can be', (tester) async {
    await show(tester, DocRef.campaign);
    final count = p.file.missions.length;
    await tester.tap(find.text('New mission').first);
    await tester.pumpAndSettle();
    FilledButton create() => tester.widget(find.widgetWithText(FilledButton, 'Create'));
    await type(tester, 'Columns', '999');
    expect(create().onPressed, isNull);
    expect(find.text('$kMinSize to $kMaxWidth'), findsOneWidget);
    await type(tester, 'Columns', '25');
    expect(create().onPressed, isNotNull);
    await tester.tap(find.text('Create'));
    await tester.pumpAndSettle();
    expect((p.file.missions.length, p.mission!['width']), (count + 1, 25));
  });

  window('Play starts the mission that is chosen in the campaign', (tester) async {
    p.addMission(title: 'Eins', width: 20, height: 20, tileSet: 1, ground: 0);
    p.addMission(title: 'Zwei', width: 20, height: 20, tileSet: 1, ground: 0);
    final (one, two) = (p.file.listed[p.file.listed.length - 2], p.file.listed.last);
    await show(tester, DocRef.campaign);
    w.campaign.update(() => w.campaign.chosen = intOf(one['level']));
    await tester.pump();
    expect(find.text('Play ${p.numberOf(one)}'), findsOneWidget);
    await openParties(tester);
    expect(find.text('Play "Eins"'), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    w.open(DocRef.mission(intOf(two['level'])));
    await tester.pump(const Duration(milliseconds: 600));
    expect(find.text('Play ${p.numberOf(two)}'), findsOneWidget);
  });

  window('a record comes into sight when it is chosen, a filter in its way goes', (tester) async {
    await show(tester, const DocRef.table('items'), const Size(1200, 420));
    final last = p.items.length - 1;
    final state = w.tableAt('items');
    Finder row(int i) => find.descendant(of: find.byType(DatabaseGrid), matching: find.text(DbTable.of('items').nameOf(p, i)));
    expect(row(last), findsNothing);
    w.showSpot(Spot(Area.tables, list: 'items', index: last));
    await tester.pumpAndSettle();
    expect(row(last).hitTestable(), findsWidgets);
    state.update(() => state.filter = 'zzz');
    await tester.pump();
    w.showSpot(const Spot(Area.tables, list: 'items', index: 1));
    await tester.pumpAndSettle();
    expect(state.filter, '');
    expect(row(1).hitTestable(), findsWidgets);
    w.focus.requestFocus();
    await tester.pump();
    for (var i = 0; i < 12; i++) {
      await tester.sendKeyEvent(LogicalKeyboardKey.arrowDown);
      await tester.pump();
    }
    expect(state.selected, 13);
    expect(row(13).hitTestable(), findsWidgets);
  });

  window('the magic of an item is told in words', (tester) async {
    await show(tester, const DocRef.table('items'));
    expect(find.text('MP x 2, LE -1 per round'), findsOneWidget);
    expect(find.text('Command +1, Reach +1'), findsOneWidget);
    expect(find.textContaining('desc'), findsNothing);
  });

  window('the preview of a briefing is as large as the user wants it, and fills the window when enlarged', (tester) async {
    newMap();
    await show(tester, here());
    mission().turnTo(MissionView.story);
    await tester.pumpAndSettle();
    double wide() => tester.getSize(find.byType(GameWindow).last).width - 2;
    expect(wide(), 640, reason: 'there is room for it beside the form');
    await tester.tap(find.text('1×'));
    await tester.pumpAndSettle();
    expect(wide(), 320);
    await tester.tap(find.byTooltip('Enlarge').first);
    await tester.pumpAndSettle();
    expect(wide(), 960);
    await tester.tap(find.byTooltip('Close'));
    await tester.pumpAndSettle();
    expect(find.byType(GameWindow), findsOneWidget);
  });

  window('pictures are found by the names people see', (tester) async {
    List<Hit> found(String text) => placeHits(w).where((h) => h.fits(text)).toList();
    expect(found('parchment').map((h) => h.label), contains('Page of a book (parchment)'));
    expect(found('dialogue rab').map((h) => h.label), contains('Parchment: dialogue, briefing, spells (rab)'));
    expect(found('parchment zzz'), isEmpty);
  });

  window('the preview of the story follows the field that is typed in', (tester) async {
    newMap();
    p.edit(() => p.mission!['story'] = <String, dynamic>{'pages': <dynamic>['Erste', 'Zweite']});
    await show(tester, here());
    mission().turnTo(MissionView.story);
    await tester.pump();
    Finder german(String text) => find.widgetWithText(TextFormField, text);
    GameWindow window() => tester.widget(find.byType(GameWindow));
    List<WindowText> texts() => window().layout(w.assets.font).texts;
    await tester.tap(german('Zweite'));
    await tester.pump();
    expect((texts().first.text, window().english), ('Zweite', false));
    await tester.tap(field('Goal, English'));
    await tester.pump();
    expect((window().background, window().english), ('rab', true));
    expect([for (final t in texts()) t.text], ['"Face us if you dare!"', 'OBJECTIVE:', 'Fulfil the mission and\ndefeat the enemy', 'DEFEAT:', 'Death of Raven'], reason: 'the briefing');
  });

  window('who gets another cell by his form is in hand while it is chosen', (tester) async {
    newMap();
    await show(tester, here());
    mission().show(sel('own_heroes', 0));
    await tester.pumpAndSettle();
    expect(mission().inHand, isNull);
    await tester.tap(find.byTooltip('Choose on the map'));
    await tester.pumpAndSettle();
    expect(mission().inHand, 'hero:Raven');
    mission().escape();
    expect(mission().inHand, isNull);
    mission().place('chest');
    expect(mission().inHand, 'chest');
  });

  window('an event replaces an army where it stands', (tester) async {
    newMap();
    p.edit(() {
      final m = p.mission!;
      m['army'] = <dynamic>[<String, dynamic>{'name': 'Troll', 'faction': 2}];
      m['reserve'] = <String, dynamic>{'geist': <String, dynamic>{'name': 'Geist', 'faction': 2}};
      m['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'x': 3, 'y': 3}];
      m['events'] = <dynamic>[
        <String, dynamic>{
          'id': 'a', 'name': 'Tausch', 'at': 'round', //
          'do': <dynamic>[<String, dynamic>{'type': 'appear', 'slot': 0, 'army': 'geist', 'x': 5, 'y': 5, 'compact': true}],
        },
      ];
    }, rebuild: true);
    await show(tester, here());
    mission().show(sel('events', 0, 'do/0'));
    await tester.pumpAndSettle();
    expect(p.arrivalsOf(p.mission!), hasLength(1));
    await tester.tap(find.text('Replace the army where it stands'));
    await tester.pumpAndSettle();
    final action = p.actionsOf(p.mission!).single;
    expect(action, {'type': 'appear', 'slot': 0, 'army': 'geist', 'here': true});
    expect(find.text('Units stand'), findsNothing);
    expect(describeAction(p, action), 'Geist in place of Troll, where that army stands');
    expect(p.arrivalsOf(p.mission!), isEmpty);
    List<String> found() => [for (final f in Checker.run(p, w.assets.font)) if (f.spot.area == Area.events) f.text];
    expect(found(), isEmpty);
    p.edit(() => action['cells'] = <dynamic>[<dynamic>[1, 1]]);
    expect(found().single, contains('no cells of its own'));
    p.edit(() {
      action.remove('cells');
      p.mission!['initial_enemies'] = <dynamic>[];
    });
    expect(found(), contains(contains('never appears')));
  });

  test('the first hero of a campaign is called by his own name, whichever way a target names him', () {
    final p = openProject();
    p.edit(() {
      final armies = p.doc.putIfAbsent('tables', () => <String, dynamic>{}) as Json;
      armies['start_armies'] = {'leaders': [<String, dynamic>{'name': 'Bertram'}]};
    });
    for (final now in ['raven', 'hero:Raven']) {
      expect(targetOptions(p, now: now).where((o) => o.$1 == now).single.$2, 'Bertram');
      expect(describeAction(p, {'type': 'target', 'who': <dynamic>[], 'target': now}), contains('Bertram'));
    }
    expect(p.newPage()['name'], 'Bertram');
  });

  test('records of a table are chosen by their place, whether or not they have a number', () {
    final p = openProject();
    p.edit(() => (p.doc.putIfAbsent('tables', () => <String, dynamic>{}) as Json)
      ..['items'] = <dynamic>[for (final name in ['Nichts', 'Hammer', 'Schirm']) <String, dynamic>{'name': name}]
      ..['recruit_units'] = <dynamic>[for (final name in ['Dachdecker', 'Wächter']) <String, dynamic>{'name': name, 'gold_cost': 5}]);
    expect(itemOptions(p), [(1, 'Hammer'), (2, 'Schirm')]);
    expect(unitOptions(p), [(0, 'Dachdecker (5 gold)'), (1, 'Wächter (5 gold)')]);
    expect(p.usesOf(PictureId.item(2)).single.spot.index, 2);
  });
}
