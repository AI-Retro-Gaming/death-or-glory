import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/scene.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/event_words.dart';
import 'package:morgan_editor/models/loot.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/models/window_layout.dart';
import 'package:morgan_editor/ui/database/spell_form.dart';
import 'package:morgan_editor/ui/studio.dart' show Rec;
import 'game_data.dart';


void main() {
  late StudioProject p;
  setUp(() => p = openProject());
  final original = readOriginals().campaign;

  void addMission() => p.addMission(title: 'Probe', width: 20, height: 24, tileSet: 3, ground: p.usualGround(3));

  group('windows of the game', () {
    final font = readFont();
    const long = 'Haltet die Brücke, bis die Glocke zum dritten Mal schlägt';

    test('the second heading of a briefing moves down with the goal, and a picture is dark under its texts', () {
      WindowLayout of(String picture, String goal) => WindowLayout.briefing(font, picture, taunt: 'Ha!', goal: goal, defeat: 'Tod von Raven');
      expect([for (final t in of('rab', 'Sieg').texts) t.y], [30, 110, 120, 145, 155]);
      expect([for (final t in of('rab', 'a\nb\nc\nd').texts) t.y], [30, 110, 120, 165, 175]);
      expect(of('rab', 'Sieg').shades, isEmpty);
      final lower = of('eigenes', 'a\nb\nc\nd').shades.last;
      expect((lower.y, lower.height), (105, 84));
    });

    test('the text before the first mission grows upwards', () {
      expect(WindowLayout.intro(font, 'Titel', 'Kurz').texts.last.y, 185);
      expect(WindowLayout.intro(font, 'Titel', 'a\nb\nc\nd\ne\nf').texts.last.y, 165);
    });

    test('the apostrophe is a raised comma, in both languages', () {
      expect(font.missing("Geht's?"), isEmpty);
      expect(font.width("'"), font.width(','));
      expect(font.missing('€'), '€');
    });

    test('without a text of its own a briefing names those who must survive as the campaign calls them', () {
      p.addCampaign('Namen');
      addMission();
      p.edit(() {
        p.hero('Raven')['name'] = 'Rabe';
        p.doc['translations'] = <String, dynamic>{'Rabe': 'The Raven', 'Wache': 'Guard'};
        p.mission!
          ..['army'] = <dynamic>[null, CampaignEdits.newLeader()..['name'] = 'Wache']
          ..['must_survive'] = <dynamic>['Raven', 'Armitas', 'EN[1]', 'EN[7]'];
      });
      String text(bool english) => WindowLayout.briefingText(p, p.mission!, 'defeat', english: english);
      expect(text(false), 'Tod von Rabe, Armitas oder Wache');
      expect(text(true), 'Death of The Raven, Armitas or Guard');
    });

    test('goal and defeat are reported when they are too long for their window together', () {
      p.addCampaign('Fenster');
      addMission();
      final briefing = <String, dynamic>{'goal': List.filled(4, long).join('\n'), 'defeat': 'Tod von Raven'};
      p.edit(() => p.mission!['briefing'] = briefing);
      Iterable<String> told() => [for (final f in Checker.run(p, font)) if (f.text.contains('together')) f.spot.field];
      final goal = font.wrap('${briefing['goal']}', TextRoom.goal.width).length;
      expect(goal, lessThanOrEqualTo(TextRoom.goal.lines));
      expect(told(), isEmpty);
      p.edit(() => briefing['defeat'] = List.filled(WindowLayout.briefingLines + 1 - goal, 'Tod').join('\n'));
      expect(told(), ['briefing/goal']);
    });
  });

  group('campaigns', () {
    test('the first change to the original makes an own version, the original stays', () {
      p.select(0);
      final before = jsonEncode(p.doc);
      final made = <String>[];
      p.onOwnVersion = (f) => made.add(f.name);
      // What a form holds belongs to the own version.
      final held = p.missionOf(1)!;
      p.edit(() => held['title'] = 'Anders');
      expect(p.locked, isFalse);
      expect(made, [p.file.name]);
      expect(p.file.name, '${p.originals.campaign['name']} 2');
      expect(p.missionOf(1)!['title'], 'Anders');
      expect(p.file.dirty, isTrue);
      expect(jsonEncode(p.files.first.doc), before);
      expect(identical(p.originals.campaign, p.files.first.doc), isTrue);
      p.undo();
      expect(p.missionOf(1)!['title'], isNot('Anders'));
      expect(p.locked, isFalse);

      p.select(0);
      p.removeMission(1);
      expect(p.file.name, '${p.originals.campaign['name']} 3');
      expect(p.missionOf(1), isNull);
      expect(jsonEncode(p.files.first.doc), before);
    });

    test('a new map starts with the usual ground of its tile set', () {
      p.select(0);
      for (var set = 1; set <= kTileSets; set++) {
        final ground = p.usualGround(set);
        final user = p.file.missions.where((m) => m['tile_set'] == set).firstOrNull;
        expect(user == null, kUnusedTileSets.contains(set));
        if (user != null) expect(p.moveCost(user, ground, 0), lessThan(kImpassable), reason: 'set $set');
      }
      expect(p.usualGround(17), 0);
    });

    test('keys are made of the name and stay apart', () {
      p.addCampaign('Über die Brücke!');
      expect(p.file.id, 'ueber-die-bruecke');
      p.addCampaign('Über die Brücke');
      expect(p.file.id, 'ueber-die-bruecke-2');
    });

    test('a copy of the original one is an own campaign with all missions', () {
      p.addCampaign('Kopie', from: p.files.first);
      expect(p.locked, isFalse);
      expect(p.file.missions.length, (original['missions'] as List).length);
      expect(p.doc['format'], kFormat);
      expect(p.doc['id'], 'kopie');
    });

    test('only campaign files are taken', () {
      expect(p.importCampaign({'a': 1}), isNotEmpty);
      expect(p.importCampaign(deepCopy(p.files.first.doc)), contains('original'));
      final doc = deepCopy(original) as Json..['id'] = '../x';
      expect(p.importCampaign(doc), isNotEmpty);
      expect(p.importCampaign(doc..['id'] = 'Fremd'), isNotEmpty);
      expect(p.importCampaign(doc..['id'] = 'fremd'), '');
      expect(p.file.id, 'fremd');
      (doc['missions'] as List).first['map'] = 'AAAA';
      expect(p.importCampaign(doc), contains('map'));
    });

    test('a file has one line per mission and reads back the same', () {
      final text = encodeCampaign(original);
      expect(jsonDecode(text), original);
      expect(text.split('\n').where((l) => l.startsWith('  {')).length, (original['missions'] as List).length);
    });
  });

  group('format', () {
    final schema = readOriginals().schema;

    test('the original campaign is one, with and without its tables', () {
      final doc = deepCopy(original) as Json..['id'] = 'kopie';
      expect(schema.faults(doc), isEmpty);
      // A letter can be one or two UTF-16 units.
      for (final (letter, count, isRight) in const [('a', 60, true), ('a', 61, false), ('\u{1D504}', 60, true), ('\u{1D504}', 61, false), ('', 0, false)]) {
        expect(schema.faults(letter * count, type: const {'text': 60, 'min': 1}).isEmpty, isRight, reason: '$count of "$letter"');
      }
      doc['tables'] = {for (final t in kCampaignTables) t: p.originals.tables[t]};
      expect(schema.faults(doc), isEmpty);
    });

    test('a draft may lack parts, but not hold others', () {
      addMission();
      final doc = deepCopy(p.doc) as Json;
      final m = doc['missions'][0] as Json;
      m['army'] = [{'rank': 5000000}];
      m['victory'] = [{'if': {'type': 'dead', 'who': <dynamic>[]}}];
      m['fog'] = {'open': [3]};
      m['own_heroes'] = [{'hero': 'Raven'}];
      expect(schema.faults(doc, draft: true), isEmpty);
      expect(schema.faults(doc), [
        'missions 1 / own_heroes 1 / x',
        'missions 1 / own_heroes 1 / y',
        'missions 1 / army 1 / rank',
        'missions 1 / fog / open',
        'missions 1 / victory 1 / if / who',
      ]);
      for (final bad in <Json>[{'army': {}}, {'own_heroes': [{'hero': 'Niemand'}]}, {'title': 3}, {'victory': [{'if': {'type': 'x'}}]}, {'fog': null}]) {
        expect(campaignProblem({...doc, 'missions': [{...m, ...bad}]}, p.originals), isNotEmpty, reason: '$bad');
      }
      expect(campaignProblem({...doc, 'missions': [{...m, 'second_map_of': 7}]}, p.originals), contains('second map'));
    });
  });

  group('undo', () {
    test('typing is one step, another field the next', () {
      final c = Rec.campaign(p);
      for (final name in ['A', 'AB', 'ABC']) {
        c.set('name', name, typing: true);
      }
      c.set('author', 'X', typing: true);
      p.undo();
      expect(p.doc['author'], isNull);
      expect(p.doc['name'], 'ABC');
      p.undo();
      expect(p.doc['name'], 'Probe');
      p.redo();
      expect(p.doc['name'], 'ABC');
    });

    test('a map stroke is one step and the grid follows', () {
      addMission();
      p.editGrid(1, (g) => g.stamp(const CellRect(5, 5, 5, 5), TileStamp.one(9)), merge: 's');
      p.editGrid(1, (g) => g.stamp(const CellRect(5, 4, 7, 6), TileStamp.one(9)), merge: 's');
      expect(p.grid(1).tile(7, 6), 9);
      p.undo();
      expect(p.grid(1).tile(5, 5), p.usualGround(3));
    });
  });

  group('records', () {
    test('a table becomes the campaign\'s own at the first change', () {
      expect(p.hasOwnTable('items'), isFalse);
      Rec.table(p, 'items', 1).set('name', 'Dolch');
      expect(p.items[1]['name'], 'Dolch');
      expect((p.originals.tables['items'] as List)[1]['name'], 'Messer');
      p.select(0);
      expect(p.items[1]['name'], 'Messer');
      p.selectId('probe');
      p.dropTable('items');
      expect(p.items[1]['name'], 'Messer');
      expect(p.doc.containsKey('tables'), isFalse);
    });

    test('a record inside another comes with its first value and goes with the last', () {
      final special = Rec.table(p, 'items', 1).child('special');
      expect(special.json, isEmpty);
      special.set('round_mp', 2);
      expect(p.items[1]['special'], {'round_mp': 2});
      special.set('round_mp', null);
      expect(p.items[1].containsKey('special'), isFalse);
    });
  });

  group('missions', () {
    test('a new one can be checked at once', () {
      addMission();
      expect(Checker.run(p, readFont()).where((f) => f.error), isEmpty);
    });

    test('a copied one brings its second map, and the links follow', () {
      addMission();
      final twelve = (original['missions'] as List).firstWhere((m) => m['level'] == 12) as Json;
      p.copyMission(p.files.first, twelve);
      expect(p.level, 2);
      expect(p.missionOf(3)!['second_map_of'], 2);
      expect(p.actionsOf(p.mission!).where((a) => a['type'] == 'map').single['map'], 3);
      expect(p.file.listed.length, 2);
      p.selectLevel(3);
      expect(p.armyMission!['level'], 2);
      expect(p.missionLabel(p.mission!), startsWith('2b'));
      p.removeMission(2);
      expect(p.file.missions.length, 1);
    });

    test('dialogues and texts come along under free keys', () {
      p.addDialogue();
      addMission();
      final record = CampaignEdits.newLeader();
      p.edit(() => record['info_text'] = p.addText({'info': 'Alt'}));
      p.setLeader(0, record);
      p.edit(() {
        p.mission!['start_dialogues'] = ['dialogue'];
        p.doc['dialogues']['dialogue']['pages'][0]['text'] = 'Halt!';
      });
      final from = p.file;
      p.addCampaign('Zweite');
      p.addDialogue();
      p.edit(() => p.addText({'info': 'Neu'}));
      p.copyMission(from, from.missions.single);
      expect(p.mission!['start_dialogues'], ['dialogue-2']);
      expect(p.leader(0)!['info_text'], 1001);
      expect(p.doc['texts']['1001'], {'info': 'Alt'});
    });

    test('English names come along with what they name', () {
      p.edit(() => p.doc['translations'] = <String, dynamic>{'Murg': 'Morg', 'Knechte': 'Farmhands', 'Unbenannt': 'Nothing'});
      addMission();
      p.setLeader(0, CampaignEdits.newLeader()..['name'] = 'Murg'..['squad'] = <String, dynamic>{'name': 'Knechte'});
      final from = p.file;
      p.addCampaign('Zweite');
      p.edit(() => p.doc['translations'] = <String, dynamic>{'Knechte': 'Lads'});
      p.copyMission(from, from.missions.single);
      expect(p.doc['translations'], {'Knechte': 'Lads', 'Murg': 'Morg'});
    });

    test('what was deleted does not come back under its key', () {
      addMission();
      final record = CampaignEdits.newLeader();
      p.edit(() => record['death_text'] = p.addText({'last_words': 'Alt'}));
      p.setLeader(0, record);
      final dialogue = p.addDialogue();
      p.edit(() {
        (p.doc['texts'] as Json).remove('1000');
        (p.doc['dialogues'] as Json).remove(dialogue);
        p.mission!['start_dialogues'] = [dialogue];
      });
      p.edit(() => expect(p.addText({'last_words': 'Neu'}), 1001));
      expect(p.addDialogue(), isNot(dialogue));
      expect(Checker.run(p, readFont()).where((f) => f.error).map((f) => f.text), [contains('the text 1000'), contains('"$dialogue" does not exist')]);
    });

    test('events have keys of their own on all maps of a mission', () {
      addMission();
      p.addMission(title: 'Keller', width: 10, height: 10, tileSet: 1, ground: p.usualGround(1), secondOf: 1);
      p.addMission(title: 'Tiefer', width: 10, height: 10, tileSet: 1, ground: p.usualGround(1), secondOf: 2);
      expect(p.file.missions.length, 2, reason: 'a second map has none of its own');
      final first = p.freeEventId(p.mission!);
      Rec.mission(p).add('events', <String, dynamic>{'id': first, 'at': 'round', 'do': <dynamic>[]});
      p.selectLevel(1);
      expect(p.freeEventId(p.mission!), isNot(first));
      Rec.mission(p).add('events', <String, dynamic>{'id': first, 'at': 'round', 'do': <dynamic>[]});
      expect(Checker.run(p, readFont()).where((f) => f.error).map((f) => f.level), [1, 2]);
    });

    test('an army of the reserve keeps its place and its links under another key', () {
      addMission();
      for (var i = 0; i < 3; i++) {
        p.addReserve(CampaignEdits.newLeader());
      }
      final keys = (p.mission!['reserve'] as Json).keys.toList();
      Rec.mission(p).add('events', <String, dynamic>{
        'id': 'a',
        'at': 'round',
        'do': [{'type': 'appear', 'slot': 0, 'army': keys[1], 'x': 5, 'y': 5}],
      });
      expect(p.renameReserve(keys[1], keys[0]), isFalse);
      expect(p.renameReserve(keys[1], 'wölfe'), isTrue);
      expect((p.mission!['reserve'] as Json).keys, [keys[0], 'wölfe', keys[2]]);
      expect(p.actionsOf(p.mission!).single['army'], 'wölfe');
    });

    test('they keep their order, second maps stand behind', () {
      for (var i = 0; i < 3; i++) {
        addMission();
      }
      p.addMission(title: 'Keller', width: 10, height: 10, tileSet: 1, ground: p.usualGround(1), secondOf: 1);
      p.moveMission(0, 2);
      expect(p.file.missions.map((m) => m['level']), [2, 3, 1, 4]);
      expect(p.mission!.containsKey('army'), isFalse);
      expect(Checker.run(p, readFont()).where((f) => f.error), isEmpty);
    });

    test('of several places one that can be walked to is enough', () {
      p.addMission(title: 'Probe', width: 20, height: 24, tileSet: 3, ground: p.usualGround(3));
      final m = p.mission!;
      final wall = [for (var t = 0; t < 256; t++) t].firstWhere((t) => [for (var move = 0; move < 8; move++) p.moveCost(m, t, move)].every((c) => c >= kImpassable));
      final grid = TileGrid.ofMission(m);
      for (final at in const CellRect(9, 9, 11, 11).cells) {
        if (at != (10, 10)) grid.setTile(at.$1, at.$2, wall);
      }
      Json at(int x, int y) => {'type': 'at', 'who': ['hero:Raven'], 'cells': [[x, y]]};
      final event = <String, dynamic>{'id': 'a', 'at': 'round', 'do': [{'type': 'end', 'result': 'victory'}]};
      p.edit(() {
        m['map'] = grid.encode();
        m['own_heroes'] = <dynamic>[<String, dynamic>{'hero': 'Raven', 'x': 3, 'y': 3}];
        m['events'] = <dynamic>[event];
      });
      int told(Json condition) {
        p.edit(() => event['if'] = condition);
        return Checker.run(p, readFont()).where((f) => f.text.contains('cannot get to the chosen cells')).length;
      }

      expect(told({'any': [at(10, 10), at(5, 5)]}), 0);
      expect(told({'any': [at(10, 10), {'all': [at(10, 10)]}]}), 2);
      expect(told({'all': [at(10, 10), at(5, 5)]}), 1);
    });

    test('an emptied slot leaves the map', () {
      addMission();
      p.setLeader(1, CampaignEdits.newLeader());
      expect(p.leader(0), isNull);
      Rec.mission(p).add('initial_enemies', <String, dynamic>{'slot': 1, 'x': 9, 'y': 9});
      p.setLeader(1, null);
      expect(p.mission!['army'], isEmpty);
      expect(p.mission!['initial_enemies'], isEmpty);
    });
  });

  group('original material', () {
    test('a dialogue becomes an own one with its speakers', () {
      final key = p.addDialogue(copyOf: 'stseq1');
      final pages = p.doc['dialogues'][key]['pages'] as List;
      expect(pages.length, 6);
      expect(pages.first['speaker'], 'hero:Armitas');
      expect(pages.first['name'], 'Armitas');
      expect(pages[1]['speaker'], 'slot:1');
      expect(pages.first['text'], isNot(contains('"')));
      expect(pages.first['text_en'], isNotEmpty);
      expect(pages.first.containsKey('portrait'), isFalse);
    });

    test('every dialogue can be copied, each speaker is known', () {
      for (final key in p.originals.dialogueKeys) {
        for (final page in p.dialoguePages(key)) {
          expect(page['text'], isNotEmpty, reason: key);
        }
      }
    });

    test('spell masks keep every spell and strength', () {
      var mask = 0;
      for (var id = 0; id < kSpellCount; id++) {
        mask = maskOf(withSpell(mask, id, spellStLimit(id)));
      }
      // The original's 18 spells fill 32 bits, each added one has two more.
      expect(mask, 0xFFFFFFFFFFFFF);
      mask = maskOf(withSpell(mask, 0, 0));
      expect(firstSpell(mask), (1, 3));
      expect(firstSpell(0), (-1, 0));
    });

    test('the area of a spell is a diamond', () {
      final tables = mapOf(mapOf(p.table('spells'))['aoe_tables']);
      expect(areaOf(tables, 1, [5]), {(0, 0): 5});
      final area = areaOf(tables, 2, [5, 3]);
      expect(area[(1, 0)], 3);
      expect(area[(0, -1)], 3);
      expect(area.keys.every((c) => c.$1.abs() + c.$2.abs() <= 2), isTrue);
    });
  });

  group('check', () {
    test('the original missions have nothing to repair', () {
      p.addCampaign('Kopie', from: p.files.first);
      final found = Checker.run(p, readFont());
      expect(found.where((f) => f.error).map((f) => '${f.level} ${f.text}'), isEmpty);
    });

    test('mistakes are found', () {
      addMission();
      final m = Rec.mission(p);
      m
        ..set('title', 'Der [große] Kampf')
        ..set('victory', <dynamic>[])
        ..set('must_survive', <dynamic>['EN[2]'])
        ..set('start_dialogues', <dynamic>['fehlt'])
        ..add('initial_enemies', <String, dynamic>{'slot': 5, 'x': 9, 'y': 9})
        ..add('own_heroes', <String, dynamic>{'hero': 'Cerano', 'x': 30, 'y': 3, 'faction': 1})
        ..set('reward_item', 99)
        ..set('fog', <String, dynamic>{'open': <dynamic>[3]})
        ..set('terrain', <String, dynamic>{'3': 5000})
        ..add('events', <String, dynamic>{
          'id': 'a',
          'at': 'round',
          'if': {'type': 'event', 'event': 'nie'},
          'do': [
            {'type': 'map', 'map': 9},
            {'type': 'flood', 'flood': 'x'},
            {'type': 'leave', 'who': <dynamic>[]},
            {'type': 'spell', 'spell': 14, 'st': 3, 'x': 1, 'y': 1},
          ],
        });
      p.edit(() => p.doc.remove('name'));
      expect(p.file.name, 'probe');
      final texts = Checker.run(p, readFont()).map((f) => f.text).join('\n');
      for (final part in [
        'the font has no [ ]',
        'cannot be won',
        'Slot 3 must survive but is empty',
        'The dialogue "fehlt" does not exist',
        'Slot 6 is on the map but empty',
        'Cerano starts outside the map',
        'there is no item 99',
        'both tiles without fog',
        'a terrain that does not exist',
        'nobody is chosen',
        'the spell does not exist at ST 3',
        'The campaign has no name',
        'The game refuses the campaign for: name',
        'The game refuses the campaign for: events 1 / do 3 / who',
        'waits for the event "nie"',
        'no second map of this mission',
        'starts the flood "x"',
      ]) {
        expect(texts, contains(part));
      }
    });
  });

  test('a map goes on behind its last cells, where the game still draws a column and a row', () {
    final p = openProject();
    p.addMission(title: 'Der Turm', width: 20, height: 20, tileSet: 1, ground: 5);
    expect(p.grid(p.level).tile(20, 20), 5);
    expect(p.grid(p.level).emptyEdge, (right: false, bottom: false));
    // A map from elsewhere with nothing outside its cells.
    p.editGrid(p.level, (g) {
      for (var i = 0; i < kMapBytes; i++) {
        final (x, y) = (i % kMapStride, i ~/ kMapStride);
        g.raw[i] = x < 20 && y < 20 ? (x == 19 ? 7 : 5) : 0;
      }
    });
    expect(p.grid(p.level).emptyEdge, (right: true, bottom: true));
    p.resize(p.level, 20, 20);
    expect(p.grid(p.level).emptyEdge, (right: false, bottom: false));
    expect([p.grid(p.level).tile(20, 4), p.grid(p.level).tile(3, 20), p.grid(p.level).tile(20, 20)], [7, 5, 7]);
    p.resize(p.level, 24, 22);
    final grid = p.grid(p.level);
    expect([grid.width, grid.tile(24, 4), grid.tile(3, 22), grid.tile(3, 3)], [24, 7, 5, 5]);
  });

  test('the room of a leader who is put on the map: what is taken, closed or outside is no place for a unit', () {
    final p = StudioProject()..open(readOriginals(), []);
    p.addCampaign('Raum');
    p.addMission(title: 'Probe', width: 20, height: 20, tileSet: 1, ground: 0);
    p.edit(() => p.mission!
      ..['army'] = <dynamic>[CampaignEdits.newLeader(), CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 1, 'x': 10, 'y': 10, 'squad_count': 0}]
      ..['closed_cells'] = <dynamic>[<dynamic>[8, 8]]
      ..remove('make_room'));
    final m = p.mission!;
    expect(p.roomAt(m, 'slot:0', 9, 9)!.blocked, {(8, 8), (10, 10)});
    expect(p.roomAt(m, 'slot:0', 9, 9)!.cells, hasLength(7), reason: 'he and his six units');
    expect(p.roomAt(m, 'slot:1', 10, 10)!.blocked, isEmpty, reason: 'his own cell is free for him');
    expect(p.roomAt(m, 'hero:Raven', 1, 15)!.blocked, {(-1, 15)});
    expect(p.roomAt(m, 'chest', 3, 3), isNull);
    expect(p.roomOf(m, sel('initial_enemies', 0))!.cells, [(10, 10)]);
  });

  test('of the cells named for his units a leader fills as many as he has units', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    p.edit(() => m
      ..['army'] = <dynamic>[CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[
        <String, dynamic>{'slot': 0, 'x': 12, 'y': 8, 'units': <dynamic>[<dynamic>[14, 8], <dynamic>[15, 8], <dynamic>[16, 8]]},
      ]);
    List<(int, int)> cells() => p.troopsOf(m).last.cells;
    for (final room in [true, false]) {
      p.edit(() => m['make_room'] = room);
      p.edit(() => (m['initial_enemies'][0] as Json).remove('squad_count'));
      expect(cells(), [(12, 8), (14, 8), (15, 8), (16, 8)]);
      p.edit(() => m['initial_enemies'][0]['squad_count'] = 1);
      expect(cells(), [(12, 8), (14, 8)]);
    }
    expect(p.lootOf(m).first.heads, 1);
  });

  test('without room for everybody a leader whose cell is taken goes to another one with all his units, as in the game', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    p.edit(() => m
      ..remove('make_room')
      ..['own_heroes'] = <dynamic>[
        for (final key in const ['Raven', 'Armitas']) <String, dynamic>{'hero': key, 'x': 5, 'y': 6, 'squad_count': 1, 'recruits': false},
      ]);
    final starts = p.musterOf(m).starts.values.toList();
    final room = p.roomOf(m, sel('own_heroes', 1))!;
    expect(starts[1].first, isNot((5, 6)));
    expect((room.units, room.left), (1, 0));
    expect(room.cells, starts[1]);
    expect(room.blocked, {(5, 6)}, reason: 'the cell he was put on is crossed out');
    final texts = [for (final f in Checker.run(p, readFont())) if (f.needsRoom) f.text];
    expect(texts.single, allOf(contains('starts on the cell of ${p.whoName('hero:Raven')} (5, 6)'), contains('(${starts[1].first!.$1}, ${starts[1].first!.$2})')));
  });

  test('the figure on the map, the chosen formation and what a click finds are in one place, for full squads', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    final wall = [for (var i = 0; i < 256; i++) i].firstWhere((i) => [0, 1, 2, 3].every((move) => p.moveCost(m, i, move) >= kImpassable));
    p.edit(() => m
      ..remove('make_room')
      ..['own_heroes'] = <dynamic>[
        for (final (key, at) in const [('Raven', 5), ('Armitas', 6)]) <String, dynamic>{'hero': key, 'x': at, 'y': at},
      ]);
    // A unit of the first can be bought, and then stands where the second should.
    final second = p.troopsOf(m)[1];
    final room = p.roomOf(m, second.sel)!;
    expect(second.cells, [room.cells.first], reason: 'he brings no units');
    expect(second.cells.single, isNot((6, 6)));
    expect((room.whenFull, room.left, room.bad), (true, 0, 0));
    expect(p.thingsAt(m, second.cells.single.$1, second.cells.single.$2).first, second.sel);
    expect(p.musterBefore(m).starts[second.sel]!.first, (6, 6));
    expect([for (final f in Checker.run(p, readFont())) if (f.needsRoom) f.text].single, endsWith('once the squads are full'));
    final (x, y) = room.cells[1];
    p.editGrid(p.level, (g) => g.raw[y * kMapStride + x] = wall);
    expect([for (final f in Checker.run(p, readFont())) if (f.text.contains('cannot walk')) f], isEmpty, reason: 'which units he buys is open');
    p.edit(() => m['own_heroes'][1]['squad_count'] = 8);
    expect([for (final f in Checker.run(p, readFont())) if (f.text.contains('cannot walk')) f.text].single, contains('($x, $y)'));
    final walled = p.roomOf(m, second.sel)!;
    expect((walled.units, walled.left, walled.bad), (8, 0, 1), reason: 'the game puts him into the wall');
    expect(walled.blocked, contains((x, y)));
    final flies = [for (final (move, _) in kMoveTypes) intOf(move)].firstWhere((move) => moveClassOf(move) == 'flier');
    p.edit(() => m
      ..['make_room'] = true
      ..['army'] = <dynamic>[CampaignEdits.newLeader()..addAll({'leader_move_type': flies, 'squad_count': 2})]
      ..['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'cells': <dynamic>[[x, y + 5], [x + 1, y + 5], [x + 2, y + 5]]}]);
    final water = [for (var i = 0; i < 256; i++) i].firstWhere((i) => p.moveCost(m, i, flies) < kImpassable && p.moveCost(m, i, 0) >= kImpassable);
    p.editGrid(p.level, (g) => g.raw[(y + 5) * kMapStride + x + 1] = water);
    final area = p.roomOf(m, sel('initial_enemies', 0))!;
    expect((area.units, area.left, area.bad), (2, 0, 1), reason: 'the units of an area are put where their leader could stand');
    expect(area.blocked, {(x + 1, y + 5)});
  });

  test('a field the format does not know is named: an import leaves it out and says so, what is open already has a hint', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    p.edit(() => p.mission!
      ..['army'] = <dynamic>[CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'x': 9, 'y': 9, 'drop': null}]);
    List<Finding> strays() => [for (final f in Checker.run(p, readFont())) if (f.text.contains('no field')) f];
    expect((strays().single.text, strays().single.error), ('The format has no field "drop", and the game passes over it: initial_enemies 1 / drop', false));
    expect((strays().single.level, strays().single.spot.list, strays().single.spot.index), (1, 'initial_enemies', 0));
    final leftOut = <String>[];
    expect(p.importCampaign(deepCopy(p.doc)..['id'] = 'fremd', leftOut: leftOut), '');
    expect(leftOut, ['missions 1 / initial_enemies 1 / drop']);
    expect(p.mission!['initial_enemies'], [{'slot': 0, 'x': 9, 'y': 9}]);
    expect(strays(), isEmpty);
    expect(p.originals.schema.strays(p.originals.campaign), isEmpty, reason: 'what the original data has is known');
  });

  test('the title of a chapter may be as long as the game can write it smaller', () {
    final p = openProject();
    final font = readFont();
    void name(double width) {
      var title = '';
      while (font.width('1.  ${title}n') <= width) {
        title += 'n';
      }
      p.edit(() => p.doc['books'] = <String, dynamic>{'b': <String, dynamic>{'title': 'B', 'chapters': <dynamic>[<String, dynamic>{'title': title, 'parts': <dynamic>[]}]}});
    }

    bool isCut() => Checker.run(p, font).any((f) => f.text.contains('list of chapters'));
    name(226 / 0.75);
    expect(isCut(), isFalse);
    name(226 / 0.75 + 12);
    expect(isCut(), isTrue);
  });

  test('a condition becomes no group where the file has no room for one', () {
    const c = {'type': 'round', 'n': 1};
    const deep = 'if/all/0/any/0/all/0/any/0';
    expect([for (final t in const ['all', 'any', 'not', 'at']) canBecome(c, t, 'if')], everyElement(isTrue));
    expect([canBecome(c, 'all', deep), canBecome({'any': [c]}, 'all', deep), canBecome({'any': [c]}, 'round', deep), canBecome(c, 'dead', deep)], [false, true, true, true]);
    expect((hasRoomForCells(c, deep), hasRoomForCells(c, '$deep/not')), (true, false));
    expect(conditionAs(c, 'any'), {'any': [c]});
    expect(conditionAs({'all': [c]}, 'not'), {'not': c});
    expect(conditionAs(const {}, 'not'), {'not': <String, dynamic>{}});
  });

  test('without room for everybody an area is filled in its order: its spare cells are nobody\'s', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    p.edit(() => m
      ..remove('make_room')
      ..['army'] = <dynamic>[CampaignEdits.newLeader(), CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[
        <String, dynamic>{'slot': 0, 'cells': <dynamic>[for (var x = 8; x < 16; x++) <dynamic>[x, 8]], 'squad_count': 2},
        <String, dynamic>{'slot': 1, 'x': 14, 'y': 8, 'squad_count': 0},
      ]);
    final room = p.roomOf(m, sel('initial_enemies', 0))!;
    expect(room.cells, [(8, 8), (9, 8), (10, 8)]);
    expect((room.spare.length, room.units, room.left), (5, 2, 0));
    expect(room.blocked, isEmpty);
    expect(p.roomOf(m, sel('initial_enemies', 1))!.blocked, isEmpty);
    expect([for (final f in Checker.run(p, readFont())) if (f.needsRoom) f.text], isEmpty);
    p.edit(() => m['initial_enemies'][0]['squad_count'] = 8);
    final full = p.roomOf(m, sel('initial_enemies', 0))!;
    expect((full.cells.length, full.units, full.left), (8, 8, 1));
    expect([for (final f in Checker.run(p, readFont())) if (f.needsRoom) f.text], [contains('room for 8 of 9'), contains('starts on the cell of')]);
  });

  test('an area: cells closed to the leader are passed over and named, and when all are taken he comes as near as he can', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    final wall = [for (var i = 0; i < 256; i++) i].firstWhere((i) => [0, 1, 2, 3].every((move) => p.moveCost(m, i, move) >= kImpassable));
    p.editGrid(p.level, (g) => g.raw[8 * kMapStride + 12] = wall);
    p.edit(() => m
      ..['army'] = <dynamic>[CampaignEdits.newLeader(), CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[
        for (final slot in const [0, 1]) <String, dynamic>{'slot': slot, 'cells': <dynamic>[<dynamic>[12, 8], <dynamic>[13, 8]], 'squad_count': 0},
      ]);
    final at = [for (final t in p.troopsOf(m).skip(1)) t.cells.single];
    expect(at.first, (13, 8));
    expect(at.last, isNot(anyOf((12, 8), (13, 8))));
    List<Finding> named() => [for (final f in Checker.run(p, readFont())) if (f.level == 1 && f.text.contains('(12, 8)')) f];
    expect(named(), hasLength(2));
    p.edit(() => (m['initial_enemies'] as List).clear());
    expect(named(), isEmpty);
    p.edit(() => m['events'] = <dynamic>[
          <String, dynamic>{'id': 'come', 'at': 'computer', 'if': <String, dynamic>{}, 'do': <dynamic>[<String, dynamic>{'type': 'appear', 'slot': 0, 'cells': <dynamic>[<dynamic>[12, 8], <dynamic>[13, 8]]}]},
        ]);
    expect(named().single.spot.area, Area.events);
    p.edit(() => m['events'][0]['do'].insert(0, <String, dynamic>{'type': 'tiles', 'tiles': <dynamic>[<dynamic>[12, 8, p.usualGround(1)]]}));
    expect(named(), isEmpty, reason: 'an event can have opened it');
  });

  test('in a mission that makes room everybody stands on a free cell he can walk to, as in the game (test_own_missions.gd, _test_room)', () {
    final p = openProject();
    p.addMission(title: 'Probe', width: 24, height: 20, tileSet: 1, ground: p.usualGround(1));
    final m = p.mission!;
    expect(m['make_room'], isTrue, reason: 'a new mission does');
    final wall = [for (var i = 0; i < 256; i++) i].firstWhere((i) => [0, 1, 2, 3].every((move) => p.moveCost(m, i, move) >= kImpassable));
    p.editGrid(p.level, (g) {
      for (var y = 0; y < 21; y++) {
        g.raw[y * kMapStride + 6] = wall;
      }
    });
    p.edit(() => m
      ..['own_heroes'] = <dynamic>[
        for (final (key, at) in const [('Raven', 4), ('Armitas', 5)]) <String, dynamic>{'hero': key, 'x': at, 'y': at, 'squad_count': 8, 'recruits': false},
      ]
      ..['army'] = <dynamic>[CampaignEdits.newLeader()]
      ..['initial_enemies'] = <dynamic>[<String, dynamic>{'slot': 0, 'cells': <dynamic>[<dynamic>[12, 8], <dynamic>[13, 8]], 'squad_count': 5}]);
    List<Finding> found() => [for (final f in Checker.run(p, readFont())) if (f.level == 1 && (f.needsRoom || f.text.contains('left out'))) f];
    List<List<(int, int)>> cells() => [for (final t in p.troopsOf(m)) t.cells];

    expect(found(), isEmpty);
    expect(cells().map((c) => c.length), [9, 9, 6]);
    expect(cells().map((c) => c.first), [(4, 4), (5, 5), (12, 8)]);
    final heroes = [...cells()[0], ...cells()[1]];
    expect(heroes.toSet(), hasLength(18), reason: 'nobody stands on another');
    expect(heroes.where((c) => c.$1 >= 6 || c.$2 < 0), isEmpty, reason: 'or in the wall, or behind it');
    expect(p.roomAt(m, 'hero:Raven', 6, 9)!.cells.first, (5, 9), reason: 'a leader who is put into the wall goes beside it');
    expect(p.roomAt(m, 'hero:Raven', 6, 9)!.blocked, isEmpty);

    p.edit(() => m.remove('make_room'));
    expect(cells().last, hasLength(2), reason: 'who finds no cell of the area is left out');
    expect(cells()[0].where((c) => c.$1 == 6), isNotEmpty, reason: 'the game puts units into the wall then');
    expect({for (final f in found()) f.needsRoom}, {true});
    p.makeRoom({1});
    expect(found(), isEmpty);

    p.edit(() => (m['own_heroes'] as List)..clear()..add(<String, dynamic>{'hero': 'Raven', 'x': 20, 'y': 2, 'squad_count': 8, 'recruits': false}));
    p.editGrid(p.level, (g) {
      for (var i = 0; i < kMapBytes; i++) {
        g.raw[i] = i == 2 * kMapStride + 20 || i == 2 * kMapStride + 21 ? g.raw[i] : wall;
      }
    });
    List<String> texts() => [for (final f in Checker.run(p, readFont())) if (f.level == 1 && f.spot.list == 'initial_enemies' || f.spot.list == 'own_heroes') f.text];
    expect(texts(), [
      contains('7 of the 8 units of ${p.whoName('hero:Raven')}'),
      contains('no free cell in reach of (12, 8)'),
    ]);
    p.editGrid(p.level, (g) => g.raw[8 * kMapStride + 13] = p.usualGround(1));
    expect(texts().skip(1), [contains('a cell he cannot stand on: (12, 8)'), contains('5 of the 5 units of')]);
    expect(cells().last, [(13, 8)], reason: 'a cell closed to the leader is passed over');
    p.editGrid(p.level, (g) => g.raw[8 * kMapStride + 13] = wall);
    p.edit(() => listOf(m['initial_enemies']).single..remove('cells')..addAll({'x': 12, 'y': 8}));
    expect(texts().last, contains('no free cell in reach of (12, 8)'));
  });
}
