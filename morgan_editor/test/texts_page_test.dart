import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:morgan_editor/models/campaign_texts.dart';
import 'package:morgan_editor/ui/texts/texts_page.dart';
import 'window.dart';

/// The list of all texts: search, reviewed replacement, translation.
void main() {
  setUpWindow();

  Future<void> open(WidgetTester tester) async {
    newMap();
    p.edit(() => p.mission!['briefing'] = <String, dynamic>{'taunt': 'Der Turm fällt!', 'goal': 'Geht zum Turm', 'goal_en': 'Go to the Turm'});
    await show(tester, DocRef.texts);
  }

  window('words are replaced where the list says so, in one step', (tester) async {
    await open(tester);
    await tester.enterText(find.widgetWithText(TextFormField, 'Find in all texts'), 'turm');
    await tester.pump();
    expect(w.texts.shown.map((t) => t.label), ['Briefing, taunt', 'Briefing, goal']);
    await tester.tap(find.byIcon(Icons.find_replace));
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextFormField, 'Replace with'), 'Wald');
    await tester.pump();
    expect(find.text('Replace in 2 texts'), findsOneWidget);
    await tester.tap(find.byType(Checkbox).first);
    await tester.pump();
    final steps = p.undoSteps.length;
    await tester.tap(find.text('Replace in 1 text'));
    await tester.pumpAndSettle();
    expect(p.mission!['briefing'], {'taunt': 'Der Turm fällt!', 'goal': 'Geht zum Wald', 'goal_en': 'Go to the Wald'});
    expect(p.undoSteps.length, steps + 1);
  });

  window('texts without English are translated one after the other', (tester) async {
    await open(tester);
    w.texts.filter = TextFilter.german;
    await tester.pump();
    final open_ = w.texts.shown.map((t) => t.id).toList();
    expect(w.texts.shown.map((t) => t.label), containsAll(['Title', 'Briefing, taunt']));
    final taunt = w.texts.shown.firstWhere((t) => t.label == 'Title');
    w.texts.update(() => w.texts.editing = (taunt.id, true));
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('Test');
    await tester.pumpAndSettle();
    expect(p.mission!['title_en'], 'Test');
    expect(w.texts.shown.map((t) => t.id), open_, reason: 'what is being translated stays in the list');
    await tester.sendKeyEvent(LogicalKeyboardKey.tab);
    await tester.pumpAndSettle();
    tester.testTextInput.enterText('The tower falls!');
    await tester.pumpAndSettle();
    expect(p.mission!['briefing']['taunt_en'], 'The tower falls!');
    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pump();
    expect(w.texts.editing, isNull);

    // A German text that changes makes its translation outdated, until it is confirmed.
    w.check();
    p.changeText(p.allTexts.firstWhere((t) => t.label == 'Briefing, taunt'), english: false, to: 'Die Brücke fällt!');
    w.texts.filter = TextFilter.outdated;
    await tester.pumpAndSettle();
    await tester.tap(find.text('Still right'));
    await tester.pumpAndSettle();
    expect(w.texts.shown, isEmpty);
  });

  window('the arrow leads to the field of a text', (tester) async {
    await open(tester);
    await tester.tap(find.byIcon(Icons.arrow_forward).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(w.active, here());
    expect(FocusManager.instance.primaryFocus?.context?.findAncestorWidgetOfExactType<BoundText>()?.id, 'mission${p.level}/briefing/goal');
  });

  window('a name that is the same in English is settled everywhere at once', (tester) async {
    newMap();
    p.edit(() => p.doc['opening'] = <dynamic>[
          for (final text in ['Guten Morgen', 'Bis morgen']) <String, dynamic>{'name': 'Anna Weber', 'text': text, 'text_en': 'x'},
        ]);
    await show(tester, DocRef.texts);
    w.texts.filter = TextFilter.german;
    await tester.pump();
    final steps = p.undoSteps.length;
    await tester.tap(find.byTooltip('The same in English, in all 2 places').at(1));
    await tester.pumpAndSettle();
    expect([for (final page in p.doc['opening'] as List) page['name_en']], ['Anna Weber', 'Anna Weber']);
    expect(p.undoSteps.length, steps + 1);
    expect(p.allTexts.where((t) => t.german == 'Anna Weber').every((t) => t.isTranslated), isTrue);
  });
}
