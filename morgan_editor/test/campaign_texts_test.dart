import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/campaign_texts.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/models/manuscript.dart';
import 'package:morgan_editor/models/text_table.dart';
import 'game_data.dart';

void main() {
  late StudioProject p;
  setUp(() {
    p = openProject();
    p.addMission(title: 'Der Turm', width: 20, height: 20, tileSet: 1, ground: 0);
    p.edit(() {
      p.mission!
        ..['briefing'] = <String, dynamic>{'taunt': 'Der Turm fällt!', 'goal': 'Geht zum Turm', 'goal_en': 'Go to the tower'}
        ..['story'] = <String, dynamic>{
          'pages': <dynamic>['Eins', 'Zwei am Turm'],
          'pages_en': <dynamic>['One'],
        };
      p.doc['dialogues'] = <String, dynamic>{
        'hallo': <String, dynamic>{
          'pages': <dynamic>[<String, dynamic>{'name': 'Turmwart', 'text': 'Halt!', 'text_en': 'Stop!'}],
        },
      };
      p.doc['books'] = <String, dynamic>{
        'b': <String, dynamic>{
          'title': 'Buch',
          'chapters': <dynamic>[
            <String, dynamic>{'title': 'Erstes', 'parts': <dynamic>[<String, dynamic>{'text': 'Vom Turm.'}, <String, dynamic>{'picture': 'rab', 'caption': 'Turmbild'}]},
          ],
        },
      };
    });
  });
  CampaignText at(String label) => p.allTexts.firstWhere((t) => '${t.group}: ${t.label}'.contains(label));

  test('every text is found, with the field it stands in', () {
    expect(p.allTexts.map((t) => t.label), containsAll(['Title', 'Briefing, taunt', 'Briefing, goal', 'Story, page 2', 'Page 1, name', 'Chapter 1, title', 'Chapter 1, part 2, caption']));
    final page = at('Story, page 2');
    expect((page.german, page.english, page.isTranslated, page.spot.field, page.spot.level), ('Zwei am Turm', '', false, 'pages/1', p.level));
  });

  test('a text is changed where it stands, in either language', () {
    p.changeText(at('Story, page 2'), english: true, to: 'Two at the tower');
    p.changeText(at('Briefing, taunt'), english: false, to: 'Neu');
    p.changeText(at('Briefing, goal'), english: true, to: '');
    p.changeText(at('part 2, caption'), english: true, to: 'A tower');
    expect(p.mission!['story']['pages_en'], ['One', 'Two at the tower']);
    expect(p.mission!['briefing'], {'taunt': 'Neu', 'goal': 'Geht zum Turm'});
    expect(p.doc['books']['b']['chapters'][0]['parts'][1]['caption_en'], 'A tower');
    p.undo();
    expect(p.doc['books']['b']['chapters'][0]['parts'][1].containsKey('caption_en'), isFalse);
  });

  test('a sentence that is the same in both languages still waits for its translation', () {
    final p = openProject();
    p.addMission(title: 'M', width: 10, height: 10, tileSet: 1, ground: 0);
    p.edit(() => p.mission!['briefing'] = <String, dynamic>{'goal': 'Alle Anführer müssen besiegt werden', 'goal_en': 'Alle Anführer müssen besiegt werden', 'taunt': 'Ha!', 'taunt_en': 'Ha!'});
    CampaignText of(String field) => p.allTexts.firstWhere((t) => t.field == field);
    expect((of('goal').isTranslated, of('taunt').isTranslated), (false, true));
  });

  test('words are found and replaced as they are asked for', () {
    expect(TextSearch('turm').find('Turmwart am Turm'), hasLength(2));
    expect(TextSearch('turm', matchCase: true).find('Turmwart am Turm'), isEmpty);
    expect(TextSearch('Turm', wholeWord: true).find('Turmwart am Turm, Türmturm'), [(start: 12, end: 16)]);
    expect(TextSearch('ä', wholeWord: true).find('Bär ä'), hasLength(1));
    expect(TextSearch(r'$1 (a)').replace(r'x $1 (a) y', r'$2'), r'x $2 y');
    expect(TextSearch('tuch').replace('Heerestuch, Tuch', 'stoff'), 'Heeresstoff, Stoff');
    expect(TextSearch('Tuch', matchCase: true).replace('Heerestuch, Tuch', 'stoff'), 'Heerestuch, stoff');
  });

  test('the text an event ends the mission with is one of them, and is checked', () {
    final long = List.filled(40, 'verloren').join(' ');
    p.edit(() => p.mission!['events'] = <dynamic>[
          <String, dynamic>{'id': 'e', 'name': 'Ende', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'view', 'x': 1, 'y': 1}, <String, dynamic>{'type': 'lose', 'text': 'Verloren', 'text_en': long}]},
        ]);
    final text = p.allTexts.firstWhere((t) => t.german == 'Verloren');
    expect((text.english, text.spot.index, text.spot.action), (long, 0, 1));
    expect(Checker.run(p, BitmapFont(mapOf(mapOf(readAsset('dos/font/gothic1.json'))['glyphs']))).where((f) => f.spot.action == 1 && f.spot.field == 'text_en'), hasLength(1));
    p.changeText(text, english: true, to: "It's lost");
    expect(p.mission!['events'][0]['do'][1]['text_en'], "It's lost");
  });

  test('a renamed leader keeps his English name', () {
    p.edit(() {
      p.mission!['army'] = <dynamic>[<String, dynamic>{'name': 'Wächter', 'title': ''}];
      p.doc['translations'] = <String, dynamic>{'Wächter': 'Guard'};
    });
    final name = p.allTexts.firstWhere((t) => t.isName && t.german == 'Wächter');
    expect(name.english, 'Guard');
    p.changeText(name, english: false, to: 'Hüter');
    expect(p.mission!['army'][0]['name'], 'Hüter');
    expect(p.doc['translations'], {'Hüter': 'Guard'});
  });

  test('an English text is outdated once its German one has changed, wherever it moves', () {
    final watch = TranslationWatch(null);
    expect(watch.follow(p.allTexts), isTrue);
    expect(watch.follow(p.allTexts), isFalse);
    expect(p.allTexts.where(watch.isOutdated), isEmpty);
    p.changeText(at('Briefing, goal'), english: false, to: 'Bleibt weg vom Turm');
    p.edit(() => listOf(p.doc['dialogues']['hallo']['pages']).insert(0, <String, dynamic>{'text': 'Neu'}));
    watch.follow(p.allTexts);
    expect(p.allTexts.where(watch.isOutdated).map((t) => t.label), ['Briefing, goal']);
    watch.confirm(at('Briefing, goal'));
    expect(p.allTexts.where(watch.isOutdated), isEmpty);
    p.changeText(at('Briefing, goal'), english: false, to: 'Noch anders');
    p.changeText(at('Briefing, goal'), english: true, to: 'Something else');
    watch.follow(p.allTexts);
    expect(p.allTexts.where(watch.isOutdated), isEmpty, reason: 'it was translated anew');
  });

  test('a place of a repeated text is not given to one whose German text has gone', () {
    p.edit(() => p.mission!['story'] = <String, dynamic>{'pages': <dynamic>['Lärm', 'Stille', 'Stille'], 'pages_en': <dynamic>['Noise', 'Hush', 'Quiet']});
    final sent = TextTable.of(p.allTexts);
    p.edit(() => p.mission!['story'] = <String, dynamic>{'pages': <dynamic>['Stille', 'Neu', 'Stille']});
    final plan = TextTable.read(sent, p.allTexts)!;
    expect([for (final m in plan.matches) (m.now, m.kind)], unorderedEquals([('Hush', MatchKind.ambiguous), ('Quiet', MatchKind.ambiguous)]));
    for (final m in plan.matches) {
      expect(m.candidates.map((c) => c.place), containsAll([for (final x in plan.matches) x.place]), reason: 'each can go where the other one does');
    }
    expect(plan.unmatched, ['Noise']);
  });

  test('a table goes to a translator and comes back, also when the campaign has changed meanwhile', () {
    p.edit(() => p.mission!['briefing']['taunt'] = 'Der "Turm" fällt,\nihr Narren; lauft!');
    final sent = TextTable.of(p.allTexts);
    expect(TextTable.read(sent, p.allTexts)!.matches, isEmpty, reason: 'nothing was translated yet');
    // A German spreadsheet writes semicolons.
    final back = sent
        .replaceAll('","', '";"')
        .replaceFirst('"Der ""Turm"" fällt,\nihr Narren; lauft!";""', '"Der ""Turm"" fällt,\nihr Narren; lauft!";"The ""tower"" falls,\nyou fools; run!"')
        .replaceFirst('"Halt!";"Stop!"', '"Halt!";"Freeze!"')
        .replaceFirst('"Vom Turm.";""', '"Vom Turm.";"Of the tower."')
        .replaceFirst('"Zwei am Turm";""', '"Zwei am Turm";"Two at the tower"');
    p.edit(() {
      // One text has moved, one has other German words, and one is gone.
      (p.doc['books']['b']['chapters'] as List).insert(0, <String, dynamic>{'title': 'Neu', 'parts': <dynamic>[]});
      p.mission!['story']['pages'][1] = 'Zwei am Fluss';
      p.doc.remove('dialogues');
    });
    final plan = TextTable.read(back, p.allTexts)!;
    expect(plan.matches.map((m) => (m.now, m.kind)), containsAll([('The "tower" falls,\nyou fools; run!', MatchKind.exact), ('Two at the tower', MatchKind.position), ('Of the tower.', MatchKind.exact)]));
    expect(plan.matches.length, 3);
    expect(plan.unmatched, ['Freeze!']);
    final steps = p.undoSteps.length;
    p.takeTranslations(plan.matches);
    expect(p.undoSteps.length, steps + 1);
    expect(p.mission!['briefing']['taunt_en'], 'The "tower" falls,\nyou fools; run!');
    expect(p.mission!['story']['pages_en'], ['One', 'Two at the tower']);
    expect(p.doc['books']['b']['chapters'][1]['parts'][0]['text_en'], 'Of the tower.');
    expect(TextTable.read('Name,Text\r\na,b', p.allTexts), isNull);
  });
}
