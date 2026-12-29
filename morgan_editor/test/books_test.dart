import 'package:flutter/material.dart';
import 'package:morgan_editor/graphics/raster.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/manuscript.dart';
import 'package:morgan_editor/ui/books/book_files.dart' show illustration;
import 'package:morgan_editor/ui/books/book_state.dart';
import 'package:morgan_editor/ui/books/translation_dialog.dart';
import 'package:morgan_editor/models/picture_edits.dart' show Look, PictureEdits;
import 'window.dart';

final BitmapFont _font = BitmapFont(mapOf(mapOf(readAsset('dos/font/gothic1.json'))['glyphs']));

void main() {
  setUpWindow();

  test('pages are laid out as in the game', () {
    for (final sample in listOf(mapOf(readData('../tests/data/book_pages.json'))['chapters']).cast<Json>()) {
      final chapter = mapOf(sample['chapter']);
      final pages = BookPages.of(chapter, _font);
      final now = [
        for (final page in pages)
          page.picture != null
              ? {'picture': page.picture, 'caption': page.caption}
              : {
                  'lines': [for (final (y, text) in page.lines) [y, text]],
                  if (page.title.isNotEmpty) 'title': page.title,
                },
      ];
      expect(sameJson(now, sample['pages']), isTrue, reason: '${sample['what']}: $now');
      // Every page starts at a place of its own, and is found by it.
      for (final (i, page) in pages.indexed) {
        expect(BookPages.pageAt(pages, page.part, page.offset), i, reason: '${sample['what']}, page ${i + 1}');
      }
    }
  });

  test('a page is shown in English where there is a text, else in German', () {
    final chapter = <String, dynamic>{
      'title': 'Krieg',
      'title_en': 'War',
      'parts': [
        {'text': 'Eins', 'text_en': 'One'},
        {'picture': 'rab', 'caption': 'Bild', 'text': 'Zwei'},
      ],
    };
    final pages = BookPages.of(chapter, _font, english: true);
    expect(pages.map((p) => p.title), ['War', '', '']);
    expect(pages.map((p) => p.picture), [null, 'rab', null]);
    expect(pages.map((p) => p.lines.map((l) => l.$2).join()), ['One', '', 'Zwei']);
    expect(pages[1].caption, 'Bild');
  });

  group('text files', () {
    final book = <String, dynamic>{
      'title': 'Chronik',
      'chapters': [
        {
          'title': 'Der Anfang',
          'title_en': 'The Beginning',
          'parts': [
            {'text': 'Erster Absatz.\n\nEin Lied\nin zwei Zeilen\n\n# kein Titel', 'text_en': 'First.'},
            {'picture': 'rab', 'caption': 'Ein Bild'},
            {'text': 'Nach dem Bild.'},
          ],
        },
        {
          'parts': [
            {'text': 'Ohne Titel.'},
          ],
        },
      ],
    };

    test('a book comes back as it was written', () {
      final text = Manuscript.of(book);
      final marks = RegExp(r'<!-- (\w+ [\d.]+) \w+ -->\n');
      expect(marks.allMatches(text).map((m) => m[1]), ['chapter 1', 'text 1.1', 'picture 1.2', 'text 1.3', 'chapter 2', 'text 2.1']);
      expect(text.replaceAll(marks, ''), startsWith('# Der Anfang\n\nErster Absatz.\n\nEin Lied  \nin zwei Zeilen\n\n\\# kein Titel\n\n![Ein Bild](rab)\n'));
      final again = Manuscript.chapters(text.replaceAll('\n', '\r\n'));
      expect(again.first['title'], 'Der Anfang');
      expect(listOf(again.first['parts']).map((p) => p['text'] ?? p['picture']), ['Erster Absatz.\n\nEin Lied\nin zwei Zeilen\n\n# kein Titel', 'rab', 'Nach dem Bild.']);
      expect(again.last, {
        'parts': [
          {'text': 'Ohne Titel.'},
        ],
      });
    });

    test('the lines of a paragraph belong together; a text without headings is one chapter', () {
      final chapters = Manuscript.chapters('\uFEFFEine Zeile\nund noch eine.\n\n\nNeuer Absatz.');
      expect(chapters, [
        {
          'parts': [
            {'text': 'Eine Zeile und noch eine.\n\nNeuer Absatz.'},
          ],
        },
      ]);
    });

    test('an English text without marks is matched by its order, and says so', () {
      final copy = deepCopy(book) as Json;
      final plan = Manuscript.translation(copy, '# The Beginning\n\nOne.\n\n![A picture](rab)\n\nAfter it.\n\n#\n\nNo title.');
      expect((plan.byOrder, plan.unmatched.length, plan.missing.length), (true, 0, 0));
      expect(plan.matches.map((m) => m.before).where((b) => b.isNotEmpty), ['First.'], reason: 'what is replaced is told');
      BookTranslation.apply(copy, plan.matches);
      final parts = listOf(copy['chapters'].first['parts']);
      expect([parts[0]['text_en'], parts[1]['caption_en'], parts[2]['text_en']], ['One.', 'A picture', 'After it.']);
      expect(copy['chapters'].last['parts'].first['text_en'], 'No title.');
      final short = Manuscript.translation(copy, '# Only one\n\nText.\n\nMore\n\n![x](rab)\n\nEnd\n\nEnd 2\n\n![y](rab)\n\nFour');
      expect(short.unmatched, ['Four', 'y']);
    });

    test('marks lead an English text to its places, also when the book has changed meanwhile', () {
      final copy = deepCopy(book) as Json;
      final text = Manuscript.of(copy, english: true).replaceFirst('Nach dem Bild.', 'After the picture.').replaceFirst('Ohne Titel.', 'Untitled.');
      // The chapters are in another order now, and one German text is not the one that was translated.
      copy['chapters'] = [copy['chapters'][1], copy['chapters'][0]];
      (copy['chapters'][1]['parts'][2] as Json)['text'] = 'Ein neuer Text.';
      final plan = Manuscript.translation(copy, text);
      expect(plan.byOrder, isFalse);
      expect(plan.matches.map((m) => (m.label, m.now, m.kind)), [('Chapter 1, part 1', 'Untitled.', MatchKind.exact)], reason: 'the other chapter is not where it was');
      expect(plan.unmatched, ['After the picture.']);
      copy['chapters'] = [copy['chapters'][1], copy['chapters'][0]];
      final back = Manuscript.translation(copy, text);
      expect(back.matches.map((m) => (m.label, m.now, m.kind)), [('Chapter 1, part 3', 'After the picture.', MatchKind.position), ('Chapter 2, part 1', 'Untitled.', MatchKind.exact)]);
      expect(back.missing, ['Chapter 1, part 2, caption'], reason: 'what is still German is no translation');
    });
  });

  Json refrain(List<String> titles) => {
        'chapters': [
          for (final t in titles) <String, dynamic>{'title': t, 'parts': <dynamic>[<String, dynamic>{'text': 'Stille.'}]},
        ],
      };
  String sung(Json book, List<String> english) {
    var text = Manuscript.of(book, english: true);
    for (final e in english) {
      text = text.replaceFirst('\nStille.\n', '\n$e\n');
    }
    return text;
  }

  test('a German text that is there several times is certain at its place only', () {
    final text = sung(refrain(['Eins', 'Zwei', 'Drei']), ['One.', 'Two.', 'Three.']);
    List<(String, String, MatchKind)> found(Json book) => [for (final m in Manuscript.translation(book, text).matches) (m.label, m.now, m.kind)];
    expect(found(refrain(['Eins', 'Zwei', 'Drei'])).map((m) => m.$3).toSet(), {MatchKind.exact});
    final shorter = Manuscript.translation(refrain(['Eins', 'Zwei']), text);
    expect([for (final m in shorter.matches) (m.now, m.kind)], [('One.', MatchKind.ambiguous), ('Two.', MatchKind.ambiguous)]);
    expect(shorter.unmatched, contains('Three.'));
    final moved = refrain(['Null', 'Eins', 'Zwei', 'Drei']);
    ((moved['chapters'] as List).first as Json)['parts'] = <dynamic>[];
    final plan = Manuscript.translation(moved, text).matches;
    expect(plan.map((m) => m.kind).toSet(), {MatchKind.ambiguous});
    expect(plan.first.candidates.map((c) => c.label), ['Chapter 2, part 1', 'Chapter 3, part 1', 'Chapter 4, part 1']);
    final once = refrain(['Eins']);
    final twice = refrain(['Eins', 'Zwei']);
    expect([for (final m in Manuscript.translation(once, sung(once, ['One.'])).matches) m.kind], [MatchKind.exact]);
    expect([for (final m in Manuscript.translation(twice, sung(once, ['One.'])).matches) m.kind], [MatchKind.ambiguous], reason: 'which of the two is it?');
    // Where all are the same in English, it does not matter which is which.
    expect(Manuscript.translation(moved, sung(refrain(['Eins', 'Zwei', 'Drei']), ['Silence.', 'Silence.', 'Silence.'])).matches.map((m) => m.kind).toSet(), {MatchKind.exact});
  });

  String add(StudioProject p, {int chapters = 3}) => p.addBook('Die Chronik', chapters: [
        for (var i = 1; i <= chapters; i++)
          {
            'title': 'K$i',
            'parts': <dynamic>[
              <String, dynamic>{'text': 'A$i\n\nB$i\n\nC$i', 'text_en': 'a$i\n\nb$i\n\nc$i'},
            ],
          },
      ]);

  test('an illustration goes behind the paragraph of the cursor, in both languages', () {
    final p = openProject();
    final key = add(p);
    expect(key, 'die-chronik');
    final at = p.insertPart(key, 0, {'picture': 'rab'}, part: 0, offset: 5);
    expect(at, 1);
    expect(p.chaptersOf(key).first['parts'], [
      {'text': 'A1\n\nB1', 'text_en': 'a1\n\nb1'},
      {'picture': 'rab'},
      {'text': 'C1', 'text_en': 'c1'},
    ]);
    p.undo();
    expect(listOf(p.chaptersOf(key).first['parts']), hasLength(1));
    expect(p.insertPart(key, 0, {'picture': 'rab'}, part: 0, offset: 10), 1, reason: 'at the end nothing is split');
    expect(listOf(p.chaptersOf(key).first['parts']), hasLength(2));
  });

  test('events follow a chapter that moves', () {
    final p = openProject();
    p.addMission(title: 'M', width: 10, height: 10, tileSet: 1, ground: 0);
    final key = add(p);
    p.edit(() => p.mission!['events'] = <dynamic>[
          <String, dynamic>{
            'id': 'e', 'at': 'round', //
            'do': <dynamic>[
              for (final n in [null, 2, 3]) <String, dynamic>{'type': 'book', 'book': key, 'chapter': ?n},
            ],
          },
        ]);
    List<String> opened() => [for (final a in p.actionsOf(p.mission!)) '${p.chaptersOf(key)[intOf(a['chapter'], 1) - 1]['title']}'];
    expect(opened(), ['K1', 'K2', 'K3']);
    p.moveChapter(key, 0, 2);
    expect(p.chaptersOf(key).map((c) => c['title']), ['K2', 'K3', 'K1']);
    expect(opened(), ['K1', 'K2', 'K3']);
    p.addChapter(key, 0);
    expect(opened(), ['K1', 'K2', 'K3']);
    p.moveChapter(key, 3, 0);
    expect(opened(), ['K1', 'K2', 'K3']);
    expect(p.usesOfBook(key), hasLength(3));
  });

  test('the check names what the game would not show', () {
    final p = openProject();
    p.addMission(title: 'M', width: 10, height: 10, tileSet: 1, ground: 0);
    List<Finding> found() => Checker.run(p, _font).where((f) => f.spot.area == Area.books).toList();
    final key = add(p);
    expect(found(), isEmpty);
    p.edit(() {
      p.book(key)['cover'] = 'nichts';
      p.chaptersOf(key)[0]['from'] = 99;
      p.chaptersOf(key)[1]['parts'] = <dynamic>[];
      (p.chaptersOf(key)[2]['parts'] as List).add(<String, dynamic>{'picture': 'weg', 'caption': 'Ein Smiley ☺'});
      p.mission!['events'] = <dynamic>[
        <String, dynamic>{
          'id': 'e', 'at': 'round', //
          'do': <dynamic>[
            <String, dynamic>{'type': 'book', 'book': key, 'chapter': 4},
            <String, dynamic>{'type': 'book', 'book': 'anderes'},
          ],
        },
      ];
    });
    final texts = {for (final f in found()) f.text: f};
    expect(texts.keys.where((t) => t.contains('no picture "nichts"')), hasLength(1));
    expect(texts.entries.firstWhere((e) => e.key.contains('does not exist')).value.spot.index, 0);
    expect(texts.entries.firstWhere((e) => e.key.contains('is empty')).value.spot.index, 1);
    expect(texts.entries.where((e) => e.value.spot.index == 2).map((e) => e.key).join(), allOf(contains('weg'), contains('☺')));
    final events = Checker.run(p, _font).where((f) => f.spot.area == Area.events).map((f) => f.text).join('\n');
    expect(events, allOf(contains('has only 3 chapters'), contains('no book "anderes"')));
  });

  test('a mission brings the books its events open, with their pictures', () {
    final p = openProject();
    p.addMission(title: 'M', width: 10, height: 10, tileSet: 1, ground: 0);
    final key = add(p);
    final picture = PictureId.screen('burg');
    p.edit(() {
      p.putRaster(picture, Look.pixel, Raster(320, 240));
      p.book(key)['cover'] = 'burg';
      p.chaptersOf(key)[1]['from'] = 1;
      p.mission!['events'] = <dynamic>[
        <String, dynamic>{
          'id': 'e', 'at': 'round', //
          'do': <dynamic>[<String, dynamic>{'type': 'book', 'book': key}],
        },
      ];
    });
    final (from, mission) = (p.file, p.mission!);
    p.addCampaign('Andere');
    add(p, chapters: 1);
    final done = p.copyMission(from, mission);
    final opened = '${p.actionsOf(p.mission!).single['book']}';
    expect(opened, 'die-chronik-2', reason: 'the other one keeps its key');
    expect(p.chaptersOf(opened), hasLength(3));
    expect(p.chaptersOf(opened)[1]['from'], p.level, reason: 'the mission that opens it came along');
    expect(done.needsReview, isFalse);
    expect(p.hasPicture(picture), isTrue);
    expect(p.usesOf(picture).single.text, 'Cover of Die Chronik');
  });

  test('a chapter that opens after the campaign keeps doing so in another campaign', () {
    final p = openProject();
    p.addMission(title: 'M', width: 10, height: 10, tileSet: 1, ground: 0);
    final key = add(p);
    p.edit(() {
      p.chaptersOf(key)[2]['from'] = kAfterVictory;
      p.mission!['events'] = <dynamic>[
        <String, dynamic>{'id': 'e', 'at': 'round', 'do': <dynamic>[<String, dynamic>{'type': 'book', 'book': key}]},
      ];
    });
    expect(Checker.run(p, _font).where((f) => f.spot.area == Area.books), isEmpty);
    final (from, mission) = (p.file, p.mission!);
    p.addCampaign('Andere');
    final done = p.copyMission(from, mission);
    expect(p.chaptersOf('${p.actionsOf(p.mission!).single['book']}')[2]['from'], kAfterVictory);
    expect(done.needsReview, isFalse);
  });

  test('an illustration fills the page, or lies on black', () {
    final wide = Raster(800, 200);
    wide.pixels.fillRange(0, wide.pixels.length, rgba(255, 0, 0));
    final filled = illustration(wide, Look.pixel, whole: false);
    expect([filled.width, filled.height, filled.pixels.toSet()], [320, 240, {rgba(255, 0, 0)}]);
    final whole = illustration(wide, Look.modern, whole: true);
    expect([whole.width, whole.height], [1280, 960]);
    expect([whole.pixels.first, whole.pixels[480 * 1280 + 640]], [rgba(0, 0, 0), rgba(255, 0, 0)]);
  });

  group('the window', () {
    Finder prose(String hint) => find.byWidgetPredicate((x) => x is TextField && x.decoration?.hintText == hint);

    window('what is not certain is not ticked, and can be sent to another place', (tester) async {
      await show(tester);
      BookMatch at(int chapter, String now, [List<BookMatch> candidates = const []]) =>
          BookMatch(chapter, 0, 'text', label: 'Chapter ${chapter + 1}', german: 'Stille.', before: '', now: now, kind: MatchKind.ambiguous, candidates: candidates);
      final plan = Translation<BookMatch>()
        ..matches.addAll([
          const BookMatch(4, 0, 'text', label: 'Chapter 5', german: 'Lärm.', before: '', now: 'Noise.', kind: MatchKind.exact),
          at(0, 'One.', [at(0, 'One.'), at(1, 'One.')]),
          at(1, 'Two.', [at(0, 'Two.'), at(1, 'Two.')]),
        ]);
      final answer = reviewTranslation(tester.element(find.byType(Scaffold).first), 'x.md', plan);
      await tester.pumpAndSettle();
      expect(find.text('Take over 1'), findsOneWidget);
      await tester.tap(find.text('Chapter 1'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(MenuItemButton, 'Chapter 2').last);
      await tester.pumpAndSettle();
      expect(find.text('Take over 2'), findsOneWidget);
      await tester.tap(find.byType(Checkbox).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Take over 3'));
      await tester.pumpAndSettle();
      expect([for (final m in (await answer)!) (m.chapter, m.now)], [(4, 'Noise.'), (1, 'One.'), (0, 'Two.')]);
    });

    window('a chapter is written in both languages, with its pages beside it', (tester) async {
      w.assets.font = _font;
      final key = p.addBook('Die Chronik');
      await show(tester, DocRef.book(key));
      await tester.enterText(prose('Title of the chapter'), 'Der Anfang');
      await tester.enterText(prose('Write here. An empty line starts a new paragraph.'), 'Es war einmal. ' * 60);
      await tester.pump();
      await tester.pump();
      await tester.enterText(prose('English, as in German while it is empty'), 'Once upon a time.');
      await tester.pump();
      expect(p.chaptersOf(key).single['title'], 'Der Anfang');
      expect('${p.chaptersOf(key).single['parts'].single['text_en']}', 'Once upon a time.');
      await tester.pump();
      expect(w.english, isTrue, reason: 'the preview shows the language that is written');
      final state = w.stateOf(w.active) as BookState;
      expect(state.pages, hasLength(1));
      w.update(() => w.english = false);
      await tester.pump();
      expect(state.pages.length, greaterThan(2));
      state.turnTo(1);
      await tester.pump();
      expect(find.text('2 / ${state.pages.length}'), findsWidgets);
      p.undo();
      await tester.pump();
      expect(p.chaptersOf(key).single['parts'].single.containsKey('text_en'), isFalse);
    });

    window('all pages are shown, and a double click writes on there', (tester) async {
      w.assets.font = _font;
      final key = add(p);
      p.edit(() => p.chaptersOf(key)[1]['parts'].first['text'] = 'Wort ' * 200);
      await show(tester, DocRef.book(key));
      final state = w.stateOf(w.active) as BookState;
      state.update(() => state.view = BookView.pages);
      await tester.pump();
      expect(find.byTooltip('Double click: write here'), findsWidgets);
      state.writeAt(1, state.pagesOf(1)[1]);
      await tester.pump();
      await tester.pump();
      await tester.pump();
      expect([state.view, state.chapter, state.page], [BookView.write, 1, 1]);
      final field = tester.widget<TextField>(prose('Write here. An empty line starts a new paragraph.'));
      expect(field.focusNode!.hasFocus, isTrue);
      expect(field.controller!.selection.baseOffset, state.pagesOf(1)[1].offset);
    });

    window('an event opens a chapter', (tester) async {
      newMap();
      final key = add(p);
      p.edit(() => p.mission!['events'] = <dynamic>[
            <String, dynamic>{
              'id': 'e', 'at': 'round', 'if': <String, dynamic>{'type': 'round', 'n': 1}, //
              'do': <dynamic>[<String, dynamic>{'type': 'book', 'book': key, 'chapter': 2}],
            },
          ]);
      await show(tester, here());
      mission().show(sel('events', 0, 'do/0'));
      await tester.pump();
      expect(find.text('2  K2'), findsOneWidget);
      await tester.tap(find.byTooltip('Open this book'));
      await tester.pump();
      expect(w.active, DocRef.book(key));
      expect((w.stateOf(w.active) as BookState).chapter, 1);
      p.removeBook(key);
      await tester.pump();
      expect(w.active.kind, isNot(DocKind.book), reason: 'a deleted book closes');
    });

    window('a small window and a locked campaign show a book', (tester) async {
      final key = add(p);
      p.insertPart(key, 0, {'picture': 'rab', 'caption': 'Bild'}, part: 0);
      for (final view in BookView.values) {
        for (final text in BookText.values) {
          await show(tester, DocRef.book(key), const Size(1024, 700));
          final state = w.stateOf(w.active) as BookState;
          state.update(() => state
            ..view = view
            ..shown = text);
          await tester.pump();
          expect(tester.takeException(), isNull, reason: '$view $text');
        }
      }
    });
  });

}
