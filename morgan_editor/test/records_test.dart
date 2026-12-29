import 'package:flutter/material.dart' show FilledButton, Row, TextFormField;
import 'package:flutter/services.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/loot.dart';
import 'package:morgan_editor/models/table_records.dart';
import 'package:morgan_editor/ui/database/database_grid.dart';
import 'package:morgan_editor/ui/database/database_page.dart';
import 'package:morgan_editor/ui/loot/loot_page.dart';
import 'window.dart';

/// Records of the tables that a campaign adds, removes and uses, and what the player can win.
void main() {
  setUpWindow();

  Json slotLeader(Map<String, dynamic> more) => {...CampaignEdits.newLeader(), ...more};

  group('records', () {
    test('every table takes new records and copies, and the format allows them', () {
      newMap();
      for (final t in kTables) {
        final before = p.recordNumbers(t.key).length;
        final fresh = p.addRecord(t.key);
        final copy = p.addRecord(t.key, like: 1);
        expect(p.recordNumbers(t.key).length, before + 2, reason: t.key);
        expect(p.isAdded(t.key, fresh), isTrue);
        expect(t.nameOf(p, fresh), isNotEmpty);
        expect(t.nameOf(p, copy), startsWith(t.nameOf(p, 1)));
        expect(t.nameOf(p, copy), isNot(t.nameOf(p, 1)));
      }
      expect(p.originals.schema.faults(p.doc), isEmpty);
      final slim = p.slim(p.doc);
      expect(slim.containsKey('tables'), isFalse, reason: 'only the added records are written');
      expect(p.originals.schema.faults(slim), isEmpty);
      expect(campaignProblem(deepCopy(slim), p.originals), '');
    });

    test('heroes: the first free place, at most 22, a deleted one leaves the place empty', () {
      expect(p.heroKeys.length, 8);
      final at = p.addRecord('start_armies', name: 'Ilse');
      expect(kHeroKeys[at], 'Hero9');
      expect(p.whoName('hero:Hero9'), 'Ilse');
      while (p.canAddRecord('start_armies')) {
        p.addRecord('start_armies', like: 0);
      }
      expect(p.heroKeys.length, 22);
      p.removeRecord('start_armies', at);
      expect(p.heroKeys, isNot(contains('Hero9')));
      expect(p.heroKeys.length, 21);
      expect(p.addRecord('start_armies', name: 'Neu'), at);
      p.removeRecord('start_armies', 0);
      expect(p.heroKeys, contains('Raven'), reason: 'those of the original stay');
    });

    test('a removed record takes its number with it, what names later ones follows', () {
      newMap();
      final first = p.addRecord('items', name: 'Erster');
      final second = p.addRecord('items', name: 'Zweiter');
      final spellA = p.addRecord('spells', name: 'Alpha');
      final spellB = p.addRecord('spells', name: 'Beta');
      p.edit(() {
        p.mission!['chests'] = <dynamic>[<String, dynamic>{'x': 4, 'y': 4, 'item_id': second}];
        p.mission!['reward_item'] = second;
        (p.mission!['army'] as List).add(slotLeader({'drop_item': second, 'spell_mask_hex': withSpell(0, spellB, 2)}));
        p.hero('Raven');
        (recordsOf('start_armies', p.ownTable('start_armies'))[0] as Json)['equip_slots'] = <dynamic>[1, second, 0];
      });
      expect(p.usesOfRecord('items', first), isEmpty);
      expect(p.usesOfRecord('items', second).length, 4);
      expect(p.usesOfRecord('spells', spellB).single.text, contains('Anführer'));
      p.removeRecord('items', first);
      expect(p.items[first]['name'], 'Zweiter');
      expect(p.items[first]['id'], first);
      expect(p.mission!['chests'][0]['item_id'], first);
      expect(p.mission!['reward_item'], first);
      expect(p.leader(0)!['drop_item'], first);
      expect(p.hero('Raven')['equip_slots'], [1, first, 0]);
      p.removeRecord('spells', spellA);
      expect(spellSt(maskOf(p.leader(0)!['spell_mask_hex']), spellA), 2);
      expect(spellSt(maskOf(p.leader(0)!['spell_mask_hex']), spellB), 0);
      p.undo();
      p.undo();
      expect(p.items[first]['name'], 'Erster');
      expect(p.mission!['reward_item'], second);
    });

    test('equipment, units, classes and terrain know where they are used', () {
      newMap();
      final piece = p.addRecord('enemy_equipment_names', name: 'Hellebarde');
      final unit = p.addRecord('recruit_units', name: 'Pikeniere');
      final rank = p.addRecord('classes', name: 'Hauptmann');
      final marsh = p.addRecord('tile_table', name: 'Moor');
      p.edit(() {
        (p.mission!['army'] as List).add(slotLeader({'equip_slots': <dynamic>[piece, 0, 0]}));
        p.mission!['terrain'] = <String, dynamic>{'3': marsh};
        final raven = recordsOf('start_armies', p.ownTable('start_armies'))[0] as Json;
        raven['recruit_types'] = <dynamic>[unit];
        raven['next_classes'] = <dynamic>[rank];
        (p.ownTable('classes') as List)[1]['recruit_types'] = <dynamic>[<String, dynamic>{'unit_id': unit}];
      });
      expect(p.usesOfRecord('enemy_equipment_names', piece).length, 1);
      expect(p.usesOfRecord('recruit_units', unit).length, 2);
      expect(p.usesOfRecord('classes', rank).single.text, 'Promotion of Raven');
      expect(p.usesOfRecord('tile_table', marsh).single.text, contains('Tile 3'));
      expect(p.usesOfRecord('start_armies', 0), isNotEmpty, reason: 'he starts in the mission');
    });

    test('the original says where its items are', () {
      p.select(0);
      expect(p.usesOfRecord('items', 1), isNotEmpty);
      expect(p.itemCounts.keys, isNotEmpty);
      expect(p.locked, isTrue);
    });
  });

  window('what the filter hides is neither shown nor deleted', (tester) async {
    await show(tester, const DocRef.table('items'));
    final s = w.tableAt('items');
    s.add();
    final (added, count) = (s.selected, p.items.length);
    await tester.pumpAndSettle();
    expect(s.canDelete, isTrue);
    await tester.enterText(find.widgetWithText(TextFormField, 'Filter'), p.items[1]['name'] as String);
    await tester.pumpAndSettle();
    expect((s.chosen, s.canDelete), (null, false));
    expect(find.textContaining('The filter hides the item'), findsOneWidget);
    await tester.tap(find.text('Delete'));
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pumpAndSettle();
    expect(p.items.length, count);
    s.search('');
    expect(s.chosen, added);
  });

  window('the database adds, copies and deletes records with its buttons', (tester) async {
    await show(tester, const DocRef.table('spells'));
    final before = p.spells.length;
    await tester.tap(find.text('New spell'));
    await tester.pumpAndSettle();
    expect(p.spells.length, before + 1);
    expect(w.tableAt('spells').selected, before);
    await tester.tap(find.text('Duplicate'));
    await tester.pumpAndSettle();
    expect(p.spells.length, before + 2);
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(p.spells.length, before + 1);
    w.tableAt('spells').select(1);
    await tester.pump();
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();
    expect(find.text('This spell cannot be deleted'), findsOneWidget);
    await tester.tap(find.text('OK'));
    await tester.pumpAndSettle();
    expect(p.spells.length, before + 1);
  });

  test('a table goes back to the original only when nothing names what was added', () {
    newMap();
    final added = p.addRecord('items', name: 'Amulett');
    p.edit(() => (p.ownTable('items') as List)[1]['ap_bonus'] = 9);
    expect(p.usedAdded('items'), isEmpty);
    p.edit(() => p.mission!['reward_item'] = added);
    expect(p.usedAdded('items')[added]!.single.text, contains('reward'));
    p.resetRecords('items');
    expect(p.isOwnRecord('items', 1), isFalse);
    expect(p.items[added]['name'], 'Amulett');
    p.edit(() => p.mission!.remove('reward_item'));
    p.dropTable('items');
    expect(p.hasOwnTable('items'), isFalse);
  });

  window('Reset table names what is still used and does not remove it', (tester) async {
    newMap();
    final added = p.addRecord('items', name: 'Amulett');
    p.edit(() {
      (p.ownTable('items') as List)[1]['ap_bonus'] = 9;
      p.mission!['reward_item'] = added;
    });
    await show(tester, const DocRef.table('items'));
    await tester.tap(find.text('Reset table'));
    await tester.pumpAndSettle();
    expect(find.textContaining('1 of the added are still used'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Reset and remove the added')).onPressed, isNull);
    await tester.tap(find.text('Reset changed records only'));
    await tester.pumpAndSettle();
    expect((p.isOwnRecord('items', 1), p.items[added]['name']), (false, 'Amulett'));
  });

  group('cells of a table', () {
    window('one click edits, Tab and Enter go on, a wrong number stays', (tester) async {
      await show(tester, const DocRef.table('recruit_units'));
      final s = w.tableAt('recruit_units');
      final price = find.descendant(of: find.byType(DatabaseGrid), matching: find.text('${p.units[2]['gold_cost']}')).first;
      await tester.tap(price);
      await tester.pump();
      expect(s.column, 0);
      final row = s.selected;
      Future<void> put(String text, LogicalKeyboardKey key) async {
        tester.testTextInput.enterText(text);
        await tester.pump();
        await tester.sendKeyEvent(key);
        await tester.pump();
      }

      await put('77', LogicalKeyboardKey.tab);
      expect((p.units[row]['gold_cost'], s.selected, s.column), (77, row, 1));
      await put('13', LogicalKeyboardKey.enter);
      expect((p.units[row]['ap'], s.selected, s.column), (13, row + 1, 1));
      await put('9999', LogicalKeyboardKey.enter);
      expect((s.selected, s.wrong), (row + 1, true));
      expect(p.units[row + 1]['ap'], isNot(9999));
      await tester.sendKeyEvent(LogicalKeyboardKey.escape);
      await tester.pump();
      expect(s.column, isNull);

      s.edit(row, 1);
      await tester.pump();
      await put('55', LogicalKeyboardKey.escape);
      expect((p.units[row]['ap'], s.column), (13, null), reason: 'Escape drops what is typed');
      s
        ..edit(row, 1)
        ..leaveCell();
      expect((p.units[row]['ap'], p.units[row]['gold_cost']), (13, 77), reason: 'and nothing else');
    });

    window('a block of a spreadsheet is pasted in one step, or not at all', (tester) async {
      await show(tester, const DocRef.table('recruit_units'));
      final s = w.tableAt('recruit_units')..edit(1, 0);
      final before = deepCopy(p.table('recruit_units'));
      expect(s.pasteNumbers('10\t11\t12\n20\t21\t500').single, contains('"500" is not between 0 and 99'));
      expect(s.pasteNumbers('1\t2\t3\t4\t5\t6').single, contains('columns are too many'));
      expect(sameJson(p.table('recruit_units'), before), isTrue);
      expect(s.pasteNumbers('10\t11\t12\r\n20\t\t22\r\n'), isEmpty);
      expect([for (final f in ['gold_cost', 'ap', 'vp']) p.units[1][f]], [10, 11, 12]);
      expect([for (final f in ['gold_cost', 'ap', 'vp']) p.units[2][f]], [20, (before as List)[2]['ap'], 22]);
      expect(s.copied().split('\n').first, '10\t11\t12');
      p.undo();
      expect(sameJson(p.table('recruit_units'), before), isTrue);
    });
  });

  window('a hero can be added to the original: an own version is made', (tester) async {
    p.select(0);
    await show(tester, const DocRef.table('start_armies'));
    await tester.tap(find.text('New hero'));
    await tester.pumpAndSettle();
    expect(p.locked, isFalse);
    expect(p.heroKeys.length, 9);
    await type(tester, 'Initials', 'IL');
    expect(p.hero('Hero9')['initials'], 'IL');
    expect(find.text('Neuer Held'), findsWidgets);
  });

  window('enemy equipment shows what it is worth and who carries it', (tester) async {
    p.select(0);
    await show(tester, const DocRef.table('enemy_equipment_names'));
    expect(find.text('Carried by'), findsWidgets);
    final shield = p.equipment.indexWhere((e) => intOf(e['vp']) > 0);
    w.tableAt('enemy_equipment_names').reveal(shield);
    await tester.pumpAndSettle();
    await tester.enterText(field('VP'), '9');
    await tester.pump();
    expect(p.equipment[shield]['vp'], 9);
  });

  test('a leader who stands elsewhere than he was put is dragged from where he is seen', () {
    newMap();
    final state = mission();
    for (final makesRoom in [true, false]) {
      p.edit(() => p.mission!
        ..['make_room'] = makesRoom
        ..['own_heroes'] = <dynamic>[
          for (final key in const ['Raven', 'Armitas']) <String, dynamic>{'hero': key, 'x': 5, 'y': 6},
        ]);
      final me = sel('own_heroes', 1);
      final (x, y) = p.cellOf(p.mission!, me)!;
      expect((x, y), isNot((5, 6)));
      state
        ..select(me)
        ..press(x, y)
        ..drag(x + 4, y + 3)
        ..drag(0, -9)
        ..drag(12, 13);
      expect(p.mission!['own_heroes'][1], containsPair('x', 12));
      expect(p.mission!['own_heroes'][1], containsPair('y', 13));
      state
        ..release()
        ..press(12, 13)
        ..drag(13, 13)
        ..release();
      expect(p.cellOf(p.mission!, me), (13, 13));
      p.undo();
      p.undo();
      expect(p.mission!['own_heroes'][1], containsPair('x', 5));
    }
  });

  window('items and loot: everything the player can win, changed in its line', (tester) async {
    newMap();
    p.edit(() {
      p.mission!['chests'] = <dynamic>[<String, dynamic>{'x': 4, 'y': 4, 'gold': 70}];
      (p.mission!['army'] as List).add(slotLeader({'squad_count': 4}));
      p.mission!['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'x': 9, 'y': 9}];
    });
    await show(tester, DocRef.loot);
    await tester.tap(find.text('Everything'));
    await tester.pump();
    final chest = p.lootOf(p.mission!).firstWhere((l) => l.kind == LootKind.chest);
    expect(chest.gold, 70);
    expect(chest.items, isEmpty);
    final fall = p.lootOf(p.mission!).firstWhere((l) => l.kind == LootKind.fall);
    expect(fall.allGold, 50 + 4 * 5);
    expect(find.text('Chest at 4, 4, 1 Probe'), findsNothing);
    expect(find.textContaining('Potential loot: 140 gold'), findsOneWidget, reason: 'chest and leader together');
    // Another item of the chest, by its list.
    final line = find.ancestor(of: find.textContaining('Chest at 4, 4'), matching: find.byType(Row)).first;
    await tester.tap(find.descendant(of: line, matching: find.text('Nothing')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('${p.items[3]['name']}').last);
    await tester.pumpAndSettle();
    expect(p.mission!['chests'][0]['item_id'], 3);
    w.loot.update(() => w.loot.item = 3);
    await tester.pump();
    expect(find.descendant(of: find.byType(LootBody), matching: find.textContaining('Chest at 4, 4')), findsOneWidget);
    expect(find.descendant(of: find.byType(LootBody), matching: find.text('After the victory')), findsNothing);
    w.loot.update(() => w.loot.item = null);
    await tester.pump();
    await tester.tap(find.widgetWithText(AddButton, 'Chest').last);
    await tester.pumpAndSettle();
    expect(w.active, here());
    expect(mission().placing, 'chest');
  });

  test('the economy adds up what can be won and what an army costs', () {
    p.edit(() => p.doc['starting_gold'] = 100);
    newMap();
    p.edit(() {
      final m = p.mission!;
      m['own_heroes'] = <dynamic>[<String, dynamic>{'hero': 'Raven', 'x': 3, 'y': 3}, <String, dynamic>{'hero': 'Cerano', 'x': 5, 'y': 3, 'faction': 1}];
      final enemy = {'rewards': <String, dynamic>{'leader_gold': 50, 'unit_gold': 5, 'leader_xp': 10, 'unit_xp': 1}, 'squad_count': 4};
      m['army'] = <dynamic>[for (var i = 0; i < 3; i++) slotLeader(deepCopy(enemy) as Map<String, dynamic>)];
      m['reserve'] = <String, dynamic>{'boss': slotLeader(deepCopy(enemy) as Map<String, dynamic>)};
      m['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'x': 9, 'y': 9, 'squad_count': 2}];
      m['chests'] = <dynamic>[<String, dynamic>{'x': 4, 'y': 4, 'gold': 30, 'item_id': 2}];
      m['events'] = <dynamic>[
        <String, dynamic>{'id': 'a', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'appear', 'slot': 1, 'x': 7, 'y': 7}, <String, dynamic>{'type': 'treasure', 'xp': 20}]},
      ];
    });
    final groups = {for (final l in p.lootOf(p.mission!)) if (l.kind == LootKind.fall) l.group: l.allGold};
    expect(groups, {LootGroup.starting: 60, LootGroup.later: 70, LootGroup.never: 70});
    p.addMission(title: 'Danach', width: 20, height: 20, tileSet: 1, ground: 0);
    final [first, second] = p.economy;
    expect(first.here, (gold: 60 + 70 + 30, points: 12 + 14 + 20, items: 1, more: false), reason: 'who never comes does not count');
    expect((first.heroes, first.units, first.enemies, first.enemyUnits), (1, 8, 2, 6));
    final prices = [for (final u in listOf(p.hero('Raven')['recruit_types'])) intOf(p.units[intOf(u)]['gold_cost'])]..sort();
    expect(first.cheapest, prices.first * 8);
    expect(first.dearest, greaterThanOrEqualTo(prices.last * 8));
    expect(first.balance, 100 - first.cheapest);
    expect(second.before.gold, 260);
    expect(second.balance, 260 - first.cheapest - second.cheapest);

    final m = first.mission;
    Worth sure() => p.economyAs(LootScenario.sure).first.here;
    p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': <String, dynamic>{'type': 'dead', 'who': <dynamic>['slot:0']}}]);
    expect(sure(), (gold: 0, points: 0, items: 0, more: false), reason: 'the game pays only when the side of the player has beaten him');
    p.edit(() => m['victory'] = <dynamic>[
          <String, dynamic>{'if': <String, dynamic>{'all': <dynamic>[<String, dynamic>{'type': 'event', 'event': 'a'}, <String, dynamic>{'type': 'round', 'n': 5}]}},
          <String, dynamic>{'if': <String, dynamic>{'type': 'event', 'event': 'a'}},
        ]);
    expect(sure(), (gold: 0, points: 20, items: 0, more: false), reason: 'both ways to win wait for the event');
    p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': <String, dynamic>{'type': 'enemies_gone'}}]);
    expect(sure(), (gold: 0, points: 0, items: 0, more: false), reason: 'the enemies can also leave the map');
    final event = listOf(m['events']).firstWhere((e) => e['id'] == 'a') as Json;
    final before = event['do'];
    p.edit(() {
      event['do'] = <dynamic>[...before, <String, dynamic>{'type': 'win'}, <String, dynamic>{'type': 'treasure', 'gold': 500}];
      m['victory'] = <dynamic>[];
    });
    expect((sure().points, sure().gold, p.economy.first.here.gold), (20, 0, 60 + 30), reason: 'nothing comes after the end of the mission, and who comes right before it is not beaten');
    p.edit(() => event['do'] = before);
    p.edit(() => event['do'] = <dynamic>[...before, <String, dynamic>{'type': 'appear', 'slot': 0, 'army': 'boss', 'here': true}]);
    expect((p.economy.first.enemies, p.economy.first.here.gold), (2, 60 + 70 + 30), reason: 'the boss takes the place of the first one, with the two units that one had');
    Json fall(String name) => p.lootOf(m).firstWhere((l) => l.spot.key == name || '${l.spot.index}' == name && l.kind == LootKind.fall).record;
    final had = p.itemCounts;
    p.edit(() {
      fall('0')['drop_item'] = 3;
      fall('boss')['drop_item'] = 4;
      fall('1')['drop_item'] = 5;
      m['reward_item'] = 5;
    });
    expect([for (final n in [3, 4]) (p.itemCounts[n]?.count ?? 0) - (had[n]?.count ?? 0)], [1, 1], reason: 'either of the two can be the one who is beaten');
    expect(p.economy.first.here.items, 3, reason: 'the chest, one of the two, and the item of the victory once');
    p.edit(() {
      event['do'] = <dynamic>[<String, dynamic>{'type': 'lose'}, ...before];
      for (final n in ['0', '1', 'boss']) {
        fall(n).remove('drop_item');
      }
      m.remove('reward_item');
    });
    expect(p.economy.first.here, (gold: 60 + 30, points: 12, items: 1, more: false), reason: 'nobody comes after the end of the mission');
    Worth often(int times, {Json? when}) {
      p.edit(() => event..['do'] = before..['times'] = times..['if'] = when ?? <String, dynamic>{});
      return p.economy.first.here;
    }

    expect(often(3), (gold: 60 + 3 * 70 + 30, points: 12 + 3 * 14 + 3 * 20, items: 1, more: false), reason: 'an enemy who is brought again pays again');
    expect(often(0), (gold: 60 + 70 + 30, points: 12 + 14 + 20, items: 1, more: true));
    expect(often(0, when: {'type': 'round', 'n': 4}).more, isFalse, reason: 'the round comes once');
    expect(often(0, when: {'all': [{'type': 'round', 'n': 4, 'from': true}, {'not': {'type': 'event', 'event': 'a'}}]}).more, isFalse);
    p.edit(() => event..remove('times')..remove('if'));
    final played = p.economyAs(LootScenario.played, played: (x) => identical(x, m) ? null : {'gold': 90, 'bag': [1], 'heroes': {'Raven': {'xp': 7, 'items': [3, 0, 0]}}});
    expect((played.last.before, played.last.balance, played.last.isKnown), ((gold: 90, points: 7, items: 2, more: false), 90 - second.cheapest, true));
  });

  group('what excludes each other counts once:', () {
    late Json m;
    Map<String, dynamic> event(String id, Map<String, dynamic> when, List<Map<String, dynamic>> what) => {'id': id, 'at': 'computer', 'if': when, 'do': what};
    Map<String, dynamic> after(String id) => {'type': 'event', 'event': id};
    Map<String, dynamic> not(String id) => {'not': after(id)};
    Map<String, dynamic> all(List<Map<String, dynamic>> c) => {'all': c};
    Map<String, dynamic> treasure(int gold) => {'type': 'treasure', 'gold': gold};
    Json paid(int gold) => slotLeader({'rewards': <String, dynamic>{'leader_gold': gold}});
    void events(List<Map<String, dynamic>> list) => p.edit(() => m['events'] = list);
    int gold() => p.economy.first.here.gold;
    setUp(() {
      newMap();
      m = p.mission!;
      p.edit(() => m
        ..['army'] = <dynamic>[paid(40), paid(200)]
        ..['reserve'] = <String, dynamic>{'landed': paid(150)}
        ..['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'x': 9, 'y': 9}]);
    });

    test('a boat that lands, or the rescue of who was in it', () {
      const there = {'type': 'at', 'who': ['squad:1'], 'cells': [[5, 5]]};
      events([
        event('boat', {'type': 'round', 'n': 6}, [{'type': 'appear', 'slot': 1, 'x': 12, 'y': 12}]),
        event('land', all([after('boat'), there]), [{'type': 'appear', 'slot': 1, 'army': 'landed', 'x': 5, 'y': 5}]),
        event('rescue', all([after('boat'), not('land'), {'type': 'le', 'who': 'slot:1', 'below': 5}]), [{'type': 'leave', 'who': ['slot:1']}, treasure(100)]),
      ]);
      expect(gold(), 40 + 200 + 100, reason: 'the boat is beaten or lands, and who lands is not rescued');
      expect([for (final l in p.lootOf(m)) if (l.isReachable && !l.counts) l.spot.key], ['landed']);
      p.edit(() => m['reserve']['landed']['rewards']['leader_gold'] = 500);
      expect(gold(), 40 + 500);
      expect(p.economy.first.enemies, 2);
    });

    test('the same when an event lies between the boat and its rescue; whom the rescue takes away alive is not beaten', () {
      const there = {'type': 'at', 'who': ['slot:1'], 'cells': [[5, 5]]};
      const beside = {'type': 'at', 'who': ['hero:Raven', 'slot:1'], 'every': true, 'rect': [1, 1, 4, 9]};
      p.edit(() => m['army'][1]['rewards'].addAll(<String, dynamic>{'unit_gold': 3}));
      final units = 3 * p.lootOf(m).where((l) => l.spot.index == 1 && l.spot.list == 'army').single.heads;
      expect(units, greaterThan(0));
      void put(int gold) => events([
            event('boat', {'type': 'round', 'n': 6}, [{'type': 'appear', 'slot': 1, 'x': 12, 'y': 12}]),
            event('land', all([after('boat'), there]), [{'type': 'appear', 'slot': 1, 'army': 'landed', 'x': 5, 'y': 5}]),
            event('pipe', all([after('boat'), not('land'), {'not': {'type': 'dead', 'who': ['slot:1']}}]), []),
            event('rescue', all([after('pipe'), not('land'), {'any': [beside, {...beside, 'rect': [2, 1, 5, 9]}]}]), [{'type': 'leave', 'who': ['slot:1']}, treasure(gold)]),
          ]);
      put(100);
      expect(gold(), 40 + 200 + units, reason: 'the leader is worth more than his rescue');
      put(300);
      expect(gold(), 40 + units + 300, reason: 'his units can be beaten before');
      final leader = p.lootOf(m).firstWhere((l) => l.isSaved);
      p.edit(() => m['army'][1]['drop_item'] = 40);
      expect((p.itemCounts[40]?.count, p.economy.first.here.items), (1, 0), reason: 'the item is there for who beats him');
      expect((leader.spot.index, p.economy.first.enemies), (1, 1));
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': after('rescue')}]);
      put(100);
      expect(gold(), 40 + units + 100, reason: 'nobody wins without the rescue');
    });

    test('the points of an event are for the heroes who can be there by then', () {
      Map<String, dynamic> round(int n, {bool from = false}) => {'type': 'round', 'n': n, if (from) 'from': true};
      const points = {'type': 'treasure', 'xp': 100};
      Map<String, dynamic> hero(String key, [bool guest = false]) => {'type': 'appear', 'hero': key, 'x': 7, 'y': 7, if (guest) 'guest': true};
      p.edit(() => m['own_heroes'] = <dynamic>[
            for (final key in const ['Raven', 'Cerano']) <String, dynamic>{'hero': key, 'x': 3, 'y': 3},
          ]);
      int heroes() => p.lootOf(m).firstWhere((l) => l.points == 100).heads;
      events([event('early', round(1), [points]), event('third', round(5), [hero('Armitas')])]);
      expect(heroes(), 2, reason: 'he comes in round five');
      events([event('late', round(6), [points]), event('third', round(5), [hero('Armitas')])]);
      expect(heroes(), 3);
      events([event('same', round(5), [points]), event('third', round(5), [hero('Armitas')])]);
      expect(heroes(), 2, reason: 'events of a moment happen in their order');
      events([event('third', round(5), [points, hero('Armitas')])]);
      expect(heroes(), 2);
      events([event('third', round(5), [hero('Armitas'), points])]);
      expect(heroes(), 3);
      events([event('at will', {'type': 'le', 'who': 'hero:Raven', 'below': 5}, [points]), event('third', round(5), [hero('Armitas')])]);
      expect(heroes(), 3, reason: 'the player can wait');
      events([event('gone', round(2), [{'type': 'leave', 'who': ['hero:Cerano']}]), event('late', round(3), [points])]);
      expect(heroes(), 1);
      events([event('gone', round(2), [{'type': 'side', 'who': ['hero:Cerano'], 'side': 2}]), event('late', round(4), [points]), event('back', round(3), [{'type': 'side', 'who': ['hero:Cerano'], 'side': 0}])]);
      expect(heroes(), 2);
      events([event('waits', after('third'), [points]), event('third', round(5), [hero('Armitas', true)])]);
      expect(heroes(), 2, reason: 'a guest gets none');
      events([event('waits', after('third'), [points])..['at'] = 'round', event('third', round(5), [hero('Armitas')]), event('fourth', round(6), [hero('Nyana')])..['at'] = 'round']);
      expect(heroes(), 3, reason: 'what follows an event of a later moment comes a round later, but before what stands behind it');

      Map<String, dynamic> each(int times) => event('each', {}, [points])..['times'] = times;
      int paid() => p.lootOf(m).firstWhere((l) => l.points == 100).allPoints;
      events([each(5), event('third', round(8), [hero('Armitas'), hero('Nyana')])]);
      expect(paid(), 5 * 2 * 100, reason: 'all is paid before the others come');
      events([each(5), event('third', round(4), [hero('Armitas')])]);
      expect(paid(), (4 * 2 + 3) * 100, reason: 'he comes behind the payment of round four');
      p.edit(() => m['defeat'] = <dynamic>[<String, dynamic>{'if': round(3)}]);
      expect(paid(), 2 * 2 * 100, reason: 'the defeat of round three comes before the events of its moment');
      Map<String, dynamic> endless(Map<String, dynamic> when) => event('each', when, [points])..['times'] = 0;
      events([endless({})]);
      expect((paid(), p.lootOf(m).firstWhere((l) => l.points == 100).isEndless), (2 * 2 * 100, false), reason: 'nothing goes on without an end then');
      events([endless(round(3, from: true))]);
      expect(p.lootOf(m).firstWhere((l) => l.points == 100).isReachable, isFalse);
      events([event('late', round(4), [points, {'type': 'appear', 'slot': 1, 'x': 9, 'y': 9}])]);
      expect([for (final l in p.lootOf(m)) if (!l.isReachable) l.spot.index], containsAll([0, 1]), reason: 'who comes after the end is never beaten');
      events([endless({})..['at'] = 'round']);
      expect(paid(), 3 * 2 * 100, reason: 'this moment is before the defeat');
      events([endless({}), event('end', round(2), [])]);
      p.edit(() => m['defeat'] = <dynamic>[<String, dynamic>{'if': after('end')}]);
      expect(paid(), 2 * 2 * 100, reason: 'a defeat that waits for an event comes behind those of its moment');
    });

    test('what repeats goes on until the battle is certainly over, or until its condition ends', () {
      Map<String, dynamic> round(int n) => {'type': 'round', 'n': n};
      Map<String, dynamic> back(String id, int rounds) => {...after(id), 'rounds': rounds};
      p.edit(() {
        m['army'][1] = paid(100);
        m['victory'] = <dynamic>[<String, dynamic>{'if': round(3)}];
      });
      final before = gold();
      const comes = {'type': 'appear', 'slot': 1, 'x': 9, 'y': 9};
      Loot enemy() => p.lootOf(m).firstWhere((l) => l.kind == LootKind.fall && l.spot.index == 1);
      for (final times in [5, 0]) {
        events([event('each', {}, [comes, treasure(10)])..['times'] = times]);
        expect((enemy().runs, gold() - before), (2, 2 * 110), reason: 'he comes in rounds one and two');
      }
      events([event('each', {}, [comes, treasure(10)])..addAll({'times': 0, 'at': 'round'})]);
      expect((enemy().runs, gold() - before), (3, 3 * 110));
      events([event('last', round(2), [comes]), event('end', round(2), [{'type': 'win'}])]);
      expect(enemy().isReachable, isFalse, reason: 'the battle ends before the player has another turn');

      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': back('each', 2)}]);
      events([event('each', {}, [treasure(100)])..['times'] = 3, event('long after', round(4), [treasure(7)])]);
      expect(gold() - before, 307, reason: 'the rounds count from the last time');
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': back('each', 1)}]);
      expect(gold() - before, 100, reason: 'in the second round the victory is looked at before the event happens again');

      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': round(9)}]);
      events([event('fall', {}, [{'type': 'lose'}])..['at'] = 'fall', event('each', {}, [treasure(100)])..['times'] = 3]);
      expect(gold() - before, 300, reason: 'nobody has to fall');
      events([event('each', not('stop'), [treasure(100)])..['times'] = 8, event('stop', round(4), [])]);
      expect(gold() - before, 400);
      events([event('stop', round(4), []), event('each', not('stop'), [treasure(100)])..['times'] = 8]);
      expect(gold() - before, 300);
      events([event('stop', round(4), []), event('too late', all([round(5), not('stop')]), [treasure(100)])]);
      expect(gold() - before, 0);
    });

    test('a certain end counts wherever the rules hide it', () {
      Map<String, dynamic> round(int n, {bool from = false}) => {'type': 'round', 'n': n, if (from) 'from': true};
      const gone = {'type': 'enemies_gone'};
      final each = event('each', {}, [treasure(100)])..['times'] = 0;
      void ends(Map<String, dynamic> when) => p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': when}]);
      events([each]);
      expect(p.economy.first.here.more, isTrue);
      for (final when in [
        {'any': [gone, round(3)]},
        {'any': [gone, round(3, from: true)]},
        {'not': {'all': [{'not': gone}, {'not': round(3, from: true)}]}},
        {'all': [{'any': [gone, round(2, from: true)]}, {'any': [round(3), gone]}]},
      ]) {
        ends(when);
        expect((gold(), p.economy.first.here.more), (40 + 200, false), reason: '$when');
      }
      events([each, event('by three', {'any': [gone, round(3, from: true)]}, [])]);
      ends({...after('by three'), 'rounds': 2});
      expect(gold(), 40 + 400, reason: 'the event has happened in round three at the latest');
      ends(gone);
      events([event('each', {'not': round(3, from: true)}, [treasure(100)])..['times'] = 0]);
      expect((gold(), p.economy.first.here.more), (40 + 200, false));
      events([event('each', {'any': [round(2), round(5), round(7)]}, [treasure(100)])..['times'] = 0]);
      expect(gold(), 40 + 300);
      events([event('fourth', {'type': 'round', 'n': 4000}, [treasure(100)])]);
      expect(gold(), 40, reason: 'nobody plays that long');
    });

    test('the side an army comes on decides whether it can be beaten', () {
      const there = {'slot': 1, 'x': 9, 'y': 9};
      final before = gold();
      String beaten() => [for (final l in p.lootOf(m)) if (l.kind == LootKind.fall && l.isReachable) l.spot.index].join(' ');
      events([event('help', {}, [{'type': 'appear', ...there, 'side': 1}])]);
      expect((gold(), beaten()), (before, '0'));
      expect([for (final l in p.lootOf(m)) if (!l.isReachable) l.spot.index], isNot(contains(1)), reason: 'a friend is no enemy who never comes');
      events([event('help', {}, [{'type': 'appear', ...there, 'side': 1}]), event('treason', {'type': 'round', 'n': 4}, [{'type': 'side', 'who': ['slot:1'], 'side': 2}])]);
      expect((gold(), beaten()), (before + 200, '0 1'));
      p.edit(() => m['army'][1]['faction'] = 1);
      events([event('friend', {}, [{'type': 'appear', ...there}])]);
      expect(gold(), before);
      events([event('foe', {}, [{'type': 'appear', ...there, 'side': 2}])]);
      expect(gold(), before + 200);
      p.edit(() => m['army'][0]['faction'] = 1);
      expect(gold(), before + 200 - 40);
      events([
        event('treason', {'type': 'round', 'n': 2}, [{'type': 'side', 'who': ['slot:1'], 'side': 2}]),
        event('late help', {'type': 'round', 'n': 5}, [{'type': 'appear', ...there, 'side': 1}]),
      ]);
      expect(gold(), before - 40, reason: 'he comes only after the others have changed sides');
      const turns = {'type': 'side', 'who': ['slot:1'], 'side': 2};
      events([event('trap', {}, [{'type': 'appear', ...there, 'side': 1}, turns])]);
      expect(gold(), before + 200 - 40);
      events([event('trap', {}, [turns, {'type': 'appear', ...there, 'side': 1}])]);
      expect(gold(), before - 40);
    });

    test('an enemy who has fallen can come again by another event', () {
      Map<String, dynamic> round(int n) => {'type': 'round', 'n': n};
      const comes = {'type': 'appear', 'slot': 1, 'x': 9, 'y': 9};
      final before = p.economy.first.enemyUnits;
      events([event('one', round(2), [comes]), event('two', round(5), [comes])]);
      expect(gold(), 40 + 2 * 200);
      final alive = all([round(5), {'not': {'type': 'dead', 'who': ['slot:1']}}]);
      for (final list in [[event('one', round(2), [comes]), event('two', alive, [comes])], [event('two', alive, [comes]), event('one', round(2), [comes])]]) {
        events(list);
        expect(gold(), 40 + 200, reason: 'he must live for the second time');
      }
      p.edit(() => m['army'][1] = slotLeader({'rewards': <String, dynamic>{'leader_gold': 100, 'unit_gold': 10}}));
      events([event('one', round(2), [{...comes, 'squad_count': 2}]), event('two', round(5), [{...comes, 'squad_count': 8}])]);
      expect((gold(), p.economy.first.enemyUnits), (40 + 2 * 100 + 10 * 10, before + 10));
      events([event('one', round(2), [{...comes, 'squad_count': 8}]), event('two', round(2), [{...comes, 'squad_count': 2}])]);
      expect((gold(), p.economy.first.enemyUnits), (40 + 100 + 2 * 10, before + 2), reason: 'the second takes the place of the first');
      events([event('one', round(2), [{...comes, 'squad_count': 8}, {...comes, 'squad_count': 2}])]);
      expect(p.economy.first.enemyUnits, before + 2);
      p.edit(() => m['army'][1] = paid(200));
      events([event('one', {'any': [round(2), round(5)]}, [comes])..['times'] = 2]);
      expect(gold(), 40 + 2 * 200, reason: 'the same in one event');
      events([event('one', round(2), [comes]), event('two', round(2), [comes])]);
      expect(gold(), 40 + 200, reason: 'there is no fight between the two');
      events([event('one', round(2), [comes]), event('flees', all([round(4), {'not': {'type': 'dead', 'who': ['slot:1']}}]), [{'type': 'leave', 'who': ['slot:1']}]), event('two', all([round(5), after('flees')]), [comes])]);
      expect(gold(), 40 + 200, reason: 'only who has not fallen comes back');
    });

    test('a countdown the player starts leaves its rounds and no more', () {
      const gone = {'type': 'enemies_gone'};
      Map<String, dynamic> back(int rounds) => {...after('wheel'), 'rounds': rounds};
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': back(4)}]);
      for (final times in [10, 0]) {
        events([event('wheel', gone, []), event('pay', after('wheel'), [treasure(100)])..['times'] = times]);
        expect((gold(), p.economy.first.here.more), (40 + 400, false));
      }
      events([event('wheel', gone, []), event('pay', all([after('wheel'), {'type': 'round', 'n': 6, 'from': true}]), [treasure(100)])..['times'] = 0]);
      expect(gold(), 40 + 400, reason: 'the player can wait with it');
      events([event('wheel', gone, []), event('pay', back(5), [treasure(100)])]);
      expect(gold(), 40);
      events([event('wheel', gone, []), event('pay', {}, [treasure(100)])..['times'] = 10]);
      expect(gold(), 40 + 1000, reason: 'this one does not wait for it');
    });

    test('the battle ends on a condition before an event of the moment that waits for the same', () {
      const gone = {'type': 'enemies_gone'};
      bool isWarned() => Checker.run(p, readFont()).any((f) => f.text.contains('never happens'));
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': {'any': [{'type': 'round', 'n': 30}, gone]}}]);
      events([event('pay', gone, [treasure(100)])]);
      expect((gold(), isWarned()), (40, true));
      events([event('pay', all([gone, {'type': 'round', 'n': 3, 'from': true}]), [treasure(100)])]);
      expect((gold(), isWarned()), (40, true));
      for (final at in ['round', 'move']) {
        events([event('pay', gone, [treasure(100)])..['at'] = at]);
        expect((gold(), isWarned()), (140, false));
      }
      events([event('talk', {}, [treasure(1)]), event('pay', gone, [treasure(100)])]);
      expect(gold(), 41);
      void still(bool isStill) => p.edit(() => isStill ? m['initial_enemies'][0]['active'] = false : mapOf(m['initial_enemies'][0]).remove('active'));
      events([event('spell', {}, [{'type': 'leave', 'who': ['slot:0']}]), event('pay', gone, [treasure(100)])]);
      expect((gold(), isWarned()), (40, true), reason: 'he has moved in the turn of the computer: no enemy is gone before the next one, and the end comes first');
      still(true);
      expect((gold(), isWarned()), (140, false), reason: 'one who stands still can be taken away before it');
      still(false);
      const there = {'type': 'at', 'who': ['hero:Raven', 'hero:Cerano'], 'every': true, 'cells': [[1, 1]]};
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': there}]);
      final pay = [event('pay', there, [treasure(100)]), event('thanks', after('pay'), [treasure(300)])];
      events([event('spring', {}, [{'type': 'tiles', 'tiles': [[1, 1, 5]]}, {'type': 'leave', 'who': ['slot:0']}]), ...pay]);
      expect((gold(), isWarned()), (40, true), reason: 'neither the ground nor somebody else brings them there');
      events([event('carried', {}, [{'type': 'appear', 'hero': 'Raven', 'x': 1, 'y': 1}]), ...pay]);
      expect((gold(), isWarned()), (440, false));
      events([event('storm', {}, [{'type': 'spell', 'spell': 1, 'st': 1, 'x': 1, 'y': 1}]), event('dusk', {'type': 'round', 'n': 30}, [{'type': 'lose'}]), ...pay]);
      expect(gold(), 40, reason: 'nobody comes to a place by a spell or an end');

      void same(Map<String, dynamic> end, Map<String, dynamic> when, {bool isSame = true}) {
        p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': end}]);
        events([event('start', {'type': 'le', 'who': 'hero:Raven', 'below': 3}, []), event('pay', when, [treasure(100)])..['at'] = 'round']);
        p.edit(() => m['victory'][0]['at'] = 'round');
        expect((gold(), isWarned()), (isSame ? 40 : 140, isSame), reason: '$end, $when');
      }

      Map<String, dynamic> at(List<String> who, {bool every = false, Object? cells, Object? rect}) =>
          {'type': 'at', 'who': who, if (every) 'every': true, 'cells': ?cells, 'rect': ?rect};
      const two = [[1, 1], [2, 1]];
      const turned = [[2, 1], [1, 1]];
      same(at(['hero:Raven', 'hero:Cerano'], every: true, cells: two), at(['hero:Cerano', 'hero:Raven'], every: true, cells: turned));
      same(at(['hero:Raven'], cells: two), at(['hero:Raven'], every: true, rect: [1, 1, 2, 1]));
      same(at(['hero:Raven', 'hero:Cerano'], cells: two), at(['hero:Raven'], cells: [[1, 1]]));
      same(at(['hero:Raven'], cells: [[1, 1]]), at(['hero:Raven', 'hero:Cerano'], cells: two), isSame: false);
      same(at(['hero:Raven', 'hero:Cerano'], every: true, cells: two), at(['hero:Raven'], cells: two), isSame: false);
      final each = all([at(['hero:Cerano'], rect: [1, 1, 2, 1]), at(['hero:Raven'], cells: two)]);
      final both = at(['hero:Raven', 'hero:Cerano'], every: true, cells: two);
      same(both, each);
      same(each, both);
      same(each, at(['hero:Raven'], cells: two), isSame: false);
      same(at(['hero:Raven', 'hero:Cerano'], cells: two), {'any': [at(['hero:Cerano'], cells: two), at(['hero:Raven'], cells: two)]});
      same({'not': both}, {'not': each});
      same({...after('start'), 'rounds': 0}, after('start'));
      same({...after('start'), 'rounds': 2}, after('start'), isSame: false);
      same({'any': [gone, after('start')]}, {'any': [after('start'), gone]});
      same(all([gone, not('start')]), all([not('start'), gone]));
      same({'type': 'dead', 'who': ['slot:0', 'slot:1'], 'one': true}, {'type': 'dead', 'who': ['slot:1', 'slot:0']});
      same({'type': 'dead', 'who': ['slot:0', 'slot:1']}, {'type': 'dead', 'who': ['slot:1', 'slot:0'], 'one': true}, isSame: false);
    });

    test('two ends that differ in what is met in one and not in the other are one end', () {
      const gone = {'type': 'enemies_gone'};
      final trick = event('trick', {'type': 'le', 'who': 'hero:Raven', 'below': 3}, [])..['at'] = 'round';
      final rest = event('rest', {'type': 'le', 'who': 'hero:Raven', 'below': 5}, [])..['at'] = 'round';
      void ends(List<Map<String, dynamic>> conditions) => p.edit(() => m['victory'] = <dynamic>[for (final c in conditions) <String, dynamic>{'if': c}]);
      (int, bool) pays(Map<String, dynamic> when) {
        events([trick, rest, event('pay', when, [treasure(100)])]);
        return (gold(), Checker.run(p, readFont()).any((f) => f.text.contains('never happens')));
      }

      ends([all([gone, after('trick')]), all([gone, not('trick')])]);
      expect(pays(gone), (40, true));
      expect(pays({'type': 'le', 'who': 'hero:Raven', 'below': 2}), (140, false));
      ends([all([gone, after('trick')]), all([gone, not('rest')])]);
      expect(pays(gone), (140, false), reason: 'with the rest and without the trick it goes on');
      ends([all([gone, after('trick'), after('rest')]), all([gone, not('trick')]), all([gone, not('rest')])]);
      expect(pays(gone), (40, true));
      ends([all([gone, {'not': {'any': [after('trick'), after('rest')]}}]), all([gone, after('trick')]), all([gone, after('rest')])]);
      expect(pays(gone), (40, true));
      ends([all([gone, after('trick')]), {'not': gone}]);
      expect(pays(gone), (140, false));

      const late = {'type': 'round', 'n': 6};
      ends([all([late, after('trick')]), all([late, not('trick')])]);
      expect(pays({'type': 'round', 'n': 7}), (40, true), reason: 'the battle never comes to round 7');
      ends([all([late, after('trick')]), all([late, not('rest')])]);
      expect(pays({'type': 'round', 'n': 7}), (140, false));
    });

    test('what cannot bring it about before the event of a moment does not count', () {
      bool isWarned() => Checker.run(p, readFont()).any((f) => f.text.contains('never happens'));
      Map<String, dynamic> dead(String who) => {'type': 'dead', 'who': [who]};
      void pays(Map<String, dynamic> end, List<Map<String, dynamic>> before, bool isPaid) {
        p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': end}]);
        events([...before, event('pay', end, [treasure(100)])]);
        expect((gold(), isWarned()), (isPaid ? 140 : 40, !isPaid), reason: '$end, $before');
      }

      final orcs = event('orcs', {'type': 'le', 'who': 'hero:Raven', 'below': 5}, []);
      pays({...after('orcs'), 'rounds': 1}, [orcs], false);
      pays(after('orcs'), [orcs], true);
      final fall = event('fall', dead('slot:1'), [])..['at'] = 'fall';
      Map<String, dynamic> turn(Map<String, dynamic> action) => event('turn', {}, [action]);
      for (final action in [{'type': 'side', 'who': ['slot:0'], 'side': 1}, {'type': 'leave', 'who': ['slot:0']}]) {
        pays(all([after('fall'), dead('slot:0')]), [fall, turn(action)], false);
      }
      pays(all([after('fall'), dead('slot:0')]), [fall, turn({'type': 'spell', 'spell': 1, 'st': 1, 'x': 1, 'y': 1})], true);
      pays(dead('squad:0'), [turn({'type': 'leave', 'who': ['slot:0']})], true);
      const gone = {'type': 'enemies_gone'};
      final spell = turn({'type': 'spell', 'spell': 1, 'st': 1, 'x': 1, 'y': 1});
      pays(gone, [turn({'type': 'leave', 'who': ['slot:0']})], false);
      pays(gone, [spell], false);
      // Who stands still is not moved by the computer: taking him away counts in the same turn.
      p.edit(() => m['initial_enemies'][0]['active'] = false);
      pays(gone, [spell], true);
      pays(gone, [turn({'type': 'appear', 'slot': 3, 'army': 'ambush', 'x': 5, 'y': 5})], false);
      pays(gone, [turn({'type': 'side', 'who': ['slot:0'], 'side': 2})], false);
      pays(gone, [turn({'type': 'side', 'who': ['slot:0'], 'side': 1})], true);
      pays(gone, [turn({'type': 'leave', 'who': ['hero:Raven']})], false);
      pays(gone, [turn({'type': 'leave', 'who': ['slot:0']})], true);
    });

    test('a countdown can be started so late that there is time for what waits longer', () {
      bool isWarned() => Checker.run(p, readFont()).any((f) => f.text.contains('never happens'));
      Map<String, dynamic> back(String id, int rounds) => {...after(id), 'rounds': rounds};
      final levers = [
        for (final id in ['first', 'second']) event(id, {'type': 'le', 'who': 'hero:Raven', 'below': 5}, [])..['at'] = 'move',
      ];
      p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': back('second', 16)}]);
      events([...levers, event('pay', all([back('first', 16), after('second')]), [treasure(100)])]);
      expect((gold(), isWarned()), (140, false));
      events([...levers, event('pay', back('second', 17), [treasure(100)])]);
      expect((gold(), isWarned()), (40, true));
    });

    test('a leader falls in the turn of the player or in that of the computer', () {
      bool isWarned() => Checker.run(p, readFont()).any((f) => f.text.contains('never happens'));
      final fall = event('fall', {'type': 'dead', 'who': ['slot:0']}, [])..['at'] = 'fall';
      for (final (end, pay, isPaid) in [('round', 'computer', true), ('computer', 'round', true), ('round', 'round', false), ('computer', 'computer', false)]) {
        p.edit(() => m['victory'] = <dynamic>[<String, dynamic>{'if': after('fall'), 'at': end}]);
        events([fall, event('pay', after('fall'), [treasure(100)])..['at'] = pay]);
        expect((gold(), isWarned()), (isPaid ? 140 : 40, !isPaid), reason: 'the end at $end, the payment at $pay');
      }
    });

    test('two ways to go on, and what follows from them', () {
      events([
        event('left', all([{'type': 'le', 'who': 'hero:Raven', 'below': 5}, not('right')]), [treasure(10)]),
        event('right', all([{'type': 'le', 'who': 'hero:Raven', 'below': 5}, not('left')]), [treasure(30)]),
        event('far left', after('left'), [treasure(50)]),
        event('both', all([after('far left'), after('right')]), [treasure(1000)]),
      ]);
      expect(gold(), 40 + 10 + 50);
      p.edit(() => m['events'][1]['do'][0]['gold'] = 70);
      expect(gold(), 40 + 70);
      events([event('left', not('right'), [treasure(10)]), event('right', not('left'), [treasure(30)])]);
      expect(gold(), 40 + 10, reason: 'the first in the list happens at once');
    });

    test('of two ends one, but an event that comes before an end counts with it', () {
      Map<String, dynamic> fallen(int slot) => {'type': 'dead', 'who': ['slot:$slot']};
      events([
        event('good', fallen(0), [treasure(20), {'type': 'win'}]),
        event('better', fallen(1), [treasure(25), {'type': 'win'}]),
        event('early', not('good'), [treasure(5)]),
      ]);
      expect(gold(), 40 + 25 + 5);
    });

    test('guests neither buy units nor get the points of an event, who comes later gets them', () {
      p.edit(() => m['own_heroes'] = <dynamic>[
            for (final (key, guest) in const [('Raven', false), ('Cerano', false), ('Nyana', true)]) <String, dynamic>{'hero': key, 'x': 3, 'y': 3, if (guest) 'guest': true},
          ]);
      events([
        event('a', {}, [{'type': 'appear', 'hero': 'Armitas', 'x': 7, 'y': 7}, {'type': 'treasure', 'xp': 10}]),
      ]);
      expect((p.economy.first.heroes, p.economy.first.here.points), (2, 30));
    });
  });

  window('the summary leads to the list of a mission', (tester) async {
    p.addCampaign('Kopie', from: p.files.first);
    await show(tester, DocRef.loot);
    expect(find.text('Gold before'), findsOneWidget);
    await tester.tap(find.text('Last test plays'));
    await tester.pump();
    expect(find.textContaining('No test play has gone on'), findsOneWidget);
    await tester.tap(find.text('Guaranteed'));
    await tester.pump();
    final sixth = p.file.listed[5];
    await tester.tap(find.descendant(of: find.byType(LootSummary), matching: find.text(p.missionLabel(sixth))));
    await tester.pumpAndSettle();
    expect(find.byType(LootSummary), findsNothing);
    final title = find.descendant(of: find.byType(LootBody), matching: find.textContaining('${p.missionLabel(sixth)}   Potential loot', findRichText: true));
    final top = tester.getTopLeft(title).dy;
    expect(top, lessThan(160));
    w.loot.scroll.jumpTo(w.loot.scroll.offset + 100);
    await tester.pump();
    expect(tester.getTopLeft(title).dy, top, reason: 'the mission stays named above its lines');
  });

  test('in the original mission 3 nothing is paid after the computer for no enemy left when they are carried off', () {
    p.addCampaign('Kopie', from: p.files.first);
    final m = p.file.listed[2];
    int gold() => totalOf(p.lootOf(m)).gold;
    final before = gold();
    p.edit(() => m['events'] = <dynamic>[
          ...listOf(m['events']),
          <String, dynamic>{'id': 'pay', 'at': 'computer', 'if': {'type': 'enemies_gone'}, 'do': [<String, dynamic>{'type': 'treasure', 'gold': 300}]},
        ]);
    expect(gold(), before, reason: 'Rangor has moved before the abduction takes him, and the victory comes first a round later');
    expect(Checker.run(p, readFont()).any((f) => f.text.contains('never happens')), isTrue);
  });

  test('new records are no trouble for the check', () {
    newMap();
    for (final t in kTables) {
      p.addRecord(t.key);
    }
    expect(Checker.run(p, w.assets.font).where((f) => f.error).map((f) => f.text), isEmpty);
  });
}
