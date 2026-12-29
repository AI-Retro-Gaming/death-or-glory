import 'package:flutter/material.dart';
import 'package:morgan_editor/ui/books/book_state.dart';
import 'package:morgan_editor/ui/campaign/campaign_page.dart';
import 'package:morgan_editor/ui/database/database_page.dart';
import 'package:morgan_editor/ui/dialogue/dialogues_page.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'window.dart';

/// Every document of the window, with everything that can be chosen in it.
void main() {
  setUpWindow();

  List<Sel> everythingIn(Json m) => [
        for (var i = 0; i < kEnemySlots; i++) sel('slot', i),
        if (m['waypoint'] != null) sel('waypoint'),
        for (final list in ['own_heroes', 'initial_enemies', 'chests', ...kRuleLists])
          for (var i = 0; i < listOf(m[list]).length; i++) sel(list, i),
        for (final list in ['reserve', 'speakers', 'floods'])
          for (final key in mapOf(m[list]).keys) sel(list, 0, key),
        for (final (i, e) in listOf(m['events']).indexed) ...[
          sel('events', i, 'if'),
          for (var k = 0; k < listOf(e['do']).length; k++) sel('events', i, 'do/$k'),
        ],
      ];

  final documents = [DocRef.campaign, DocRef.loot, DocRef.audio, DocRef.dialogues, DocRef.pictures, for (final t in kTables) DocRef.table(t.key)];

  /// What a thing consists of: those of the same form have the same fields.
  String formOf(Json m, Sel s) {
    String form(Object? v) => switch (v) {
          Json() => '{${([for (final e in v.entries) '${e.key}${e.key == 'type' || e.key == 'at' ? e.value : form(e.value)}']..sort()).join(' ')}}',
          List() => '[${{for (final x in v) form(x)}.join()}]',
          _ => '',
        };
    final e = switch (s.kind) { 'slot' => p.leader(s.index), 'waypoint' => m['waypoint'], _ => m[s.kind] is List ? (m[s.kind] as List)[s.index] : mapOf(m[s.kind])[s.key] };
    if (s.key.startsWith('do/')) return 'do ${form((e['do'] as List)[int.parse(s.key.substring(3))])}';
    return '${s.kind} ${s.key == 'if' ? 'if' : ''} ${form(e)}';
  }

  final seen = <String>{};

  Future<void> everySide(WidgetTester tester, List<int> levels) async {
    seen.clear();
    void sound(String what) => expect(tester.takeException(), isNull, reason: what);
    for (final ref in documents) {
      await show(tester, ref);
      sound('${ref.kind} ${ref.key}');
    }
    for (final v in CampaignView.values) {
      w.campaign.update(() => w.campaign.view = v);
      await show(tester, DocRef.campaign);
      sound('$v');
    }
    for (final k in TextKind.values) {
      w.dialogues.open(k, '');
      await show(tester, DocRef.dialogues);
      sound('$k');
    }
    for (final level in levels) {
      await show(tester, DocRef.mission(level));
      for (final v in MissionView.values) {
        w.missionAt(level).turnTo(v);
        await tester.pump();
        sound('$v of mission $level');
      }
      // Everything that can be chosen has its properties.
      for (final s in everythingIn(p.missionOf(level)!)) {
        if (!seen.add(formOf(p.missionOf(level)!, s))) continue;
        w.missionAt(level).show(s);
        await tester.pump();
        sound('$s of mission $level');
      }
    }
  }

  window('the original campaign shows every document and everything in its missions', (tester) async {
    p.select(0);
    await everySide(tester, const [5, 12, 13]);
    expect(p.locked, isTrue, reason: 'looking changes nothing');
  });

  window('a copy of it shows them as well, and can be changed', (tester) async {
    p.addCampaign('Kopie', from: p.files.first);
    await everySide(tester, [for (final m in p.file.missions) intOf(m['level'])]);
  });

  window('an empty campaign shows every document', (tester) => everySide(tester, const []));

  window('a small window has room for every document', (tester) async {
    p.addCampaign('Kopie', from: p.files.first);
    final book = DocRef.book(p.addBook('Die Chronik', chapters: [
      {
        'title': 'Das Erbe von Morgan',
        'parts': [
          {'picture': 'parchment', 'caption': 'Der Weg nach Norden', 'text': 'Es war einmal. ' * 60},
        ],
      },
    ]));
    for (final v in BookView.values) {
      w.bookAt(book.key).update(() => w.bookAt(book.key).view = v);
      await show(tester, book, const Size(1024, 700));
      expect(tester.takeException(), isNull, reason: 'book, $v');
    }
    for (final ref in [...documents, const DocRef.mission(1), const DocRef.picture('tile/1/2'), const DocRef.picture('figure/oa/2')]) {
      await show(tester, ref, const Size(1024, 700));
      expect(tester.takeException(), isNull, reason: '${ref.kind} ${ref.key}');
    }
    for (final v in MissionView.values) {
      w.missionAt(1).turnTo(v);
      await show(tester, const DocRef.mission(1), const Size(1024, 700));
      expect(tester.takeException(), isNull, reason: '$v');
    }
    // Also with both sides drawn as wide as they go.
    w.update(() {
      w.leftWidth = 420;
      w.rightWidth = 520;
    });
    for (final ref in [...documents, book, const DocRef.mission(1)]) {
      await show(tester, ref, const Size(1024, 700));
      expect(tester.takeException(), isNull, reason: 'wide sides, ${ref.kind} ${ref.key}');
    }
  });
}
