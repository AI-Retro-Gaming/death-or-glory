import 'dart:convert';
import 'package:morgan_editor/models/view_land.dart';
import 'package:morgan_editor/ui/mission/light_section.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'package:morgan_editor/ui/view3d/gallery_frame.dart';
import 'package:morgan_editor/ui/view3d/models_page.dart';
import 'window.dart';

void main() {
  setUpWindow();

  test('a mission as the 3D gallery takes it', () {
    p.select(0);
    final m = p.missionOf(3)!;
    final land = p.viewLand(m);
    expect(land['set'], m['tile_set']);
    expect((land['width'], land['height']), (m['width'], m['height']));
    expect(land['tiles'], m['map']);
    final figures = (land['figures'] as List).cast<Json>();
    expect(figures.first, {'id': 1, 'look': 'ol0', 'side': 'own', 'cell': [m['own_heroes'][0]['x'], m['own_heroes'][0]['y']], 'isLeader': true});
    expect({for (final f in figures) f['side']}, containsAll(['own', 'enemy']));
    expect({for (final f in figures) f['id']}.length, figures.length);
    expect(() => jsonEncode(land), returnsNormally);
    expect(land.containsKey('at'), isFalse, reason: 'nothing is chosen');
    expect(p.viewLand(m, sel('own_heroes', 0))['at'], figures.first['cell']);
  });

  test('every change gives the land another name, so that it is shown again', () {
    newMap();
    final before = p.viewLand(p.mission!);
    p.editGrid(p.mission!['level'] as int, (grid) => grid.setTile(2, 2, 7));
    final after = p.viewLand(p.mission!);
    expect(after['id'], isNot(before['id']));
    expect(after['tiles'], isNot(before['tiles']));
  });

  test('the choices for light and weather are those of the format', () {
    List<Object?> words(String field) => (p.originals.schema.fieldType('light', field)! as Json)['one'] as List;
    for (final (field, options) in [('time', kTimesOfDay), ('weather', kWeathers), ('mood', kMoods), ('sun', kSunSides)]) {
      expect([for (final (word, _) in options) word], words(field), reason: field);
    }
  });

  window('light and weather are changed beside the 3D view, which hears of it at once', (tester) async {
    newMap();
    await show(tester, here());
    mission().turnTo(MissionView.view3d);
    await tester.pump();
    Json land() => tester.widget<GalleryFrame>(find.byType(GalleryFrame)).land!;
    expect(find.byType(LightSection), findsOneWidget);
    expect(land().containsKey('light'), isFalse, reason: 'as usual for the land');
    expect(find.text('Strength'), findsNothing);
    final before = land()['id'];

    Future<void> choose(String label, String option) async {
      await tester.tap(find.descendant(of: find.byWidgetPredicate((x) => x is ChoiceBox && x.label == label), matching: find.byType(ChoiceFace)));
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
      await tester.pumpAndSettle();
    }

    await choose('Time of day', 'Evening, the sun at the horizon');
    await choose('Weather', 'Thunderstorm');
    await choose('Strength', 'Heavy');
    await type(tester, 'Haze', '35');
    expect(land()['light'], {'time': 'evening', 'weather': 'storm', 'strength': 3, 'haze': 35});
    expect(land()['id'], isNot(before));
    expect(p.originals.schema.faults(p.doc), isEmpty);

    mission().turnTo(MissionView.settings);
    await tester.pump();
    expect(find.byType(LightSection), findsOneWidget);
    await choose('Time of day', 'As usual');
    expect(p.mission!['light'], {'weather': 'storm', 'strength': 3, 'haze': 35});
  });

  test('pictures of the original have a 3D form, added ones have none', () {
    expect(In3D.figure(PictureId.figure('ol', 3)).address, 'figure/ol3');
    expect(In3D.figure(PictureId.figure('ol', 200)).address, isNull);
    expect(const In3D.spell(4).address, 'spell/4');
  });

  window('a hero leads to his 3D form, the map of a mission has a view of its own', (tester) async {
    await show(tester, const DocRef.table('start_armies'));
    await tester.tap(find.byTooltip('Show in 3D'));
    await tester.pump();
    expect(w.active, DocRef.models);
    expect(tester.widget<GalleryFrame>(find.byType(GalleryFrame)).address, 'figure/ol0');
    expect(find.text('Open in the browser'), findsOneWidget);

    newMap();
    w.open(here());
    mission().turnTo(MissionView.view3d);
    await tester.pump();
    final land = tester.widget<GalleryFrame>(find.byType(GalleryFrame)).land!;
    expect(land['width'], p.mission!['width']);
    expect(land['figures'], isNotEmpty);
  });
}
