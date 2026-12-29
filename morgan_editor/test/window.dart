import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/services/studio_storage.dart';
import 'package:morgan_editor/ui/fields.dart';
import 'package:morgan_editor/ui/mission/mission_state.dart';
import 'package:morgan_editor/ui/shell/documents.dart';
import 'package:morgan_editor/ui/shell/file_actions.dart';
import 'package:morgan_editor/ui/shell/shell.dart';
import 'package:morgan_editor/ui/theme.dart';
import 'game_data.dart';

export 'package:flutter_test/flutter_test.dart';
export 'package:morgan_editor/ui/fields.dart';
export 'package:morgan_editor/ui/shell/documents.dart';
export 'game_data.dart';

/// The window with a project, without the files behind it: a new one for every test.
late StudioProject p;
late Workspace w;

/// Before all tests of the window.
void setUpWindow() {
  setUpAll(_loadLetters);
  setUp(() {
    p = openProject();
    w = Workspace(p, GameAssets());
  });
}

/// The letters of the window: those of a test are wide squares, which take more room than there is.
Future<void> _loadLetters() async {
  TestWidgetsFlutterBinding.ensureInitialized();
  final loader = FontLoader('Roboto');
  for (final weight in ['Regular', 'Medium', 'Bold']) {
    loader.addFont(rootBundle.load('assets/fonts/Roboto-$weight.ttf'));
  }
  await loader.load();
}

/// A test that must end without an error in the window.
void window(String name, Future<void> Function(WidgetTester tester) body) => testWidgets(name, (tester) async {
      await body(tester);
      expect(tester.takeException(), isNull);
      // The timer of the check must not outlive the test.
      await tester.pumpWidget(const SizedBox());
      w.dispose();
    });

Future<void> show(WidgetTester tester, [DocRef? ref, Size size = const Size(1600, 1000)]) async {
  tester.view
    ..physicalSize = size
    ..devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  if (ref != null) w.open(ref);
  await tester.pumpWidget(MaterialApp(
    theme: studioTheme(),
    home: Studio(workspace: w, child: StudioShell(files: FileActions(w, () => const StudioSettings()), api: '')),
  ));
  await tester.pump(const Duration(milliseconds: 600));
}

/// The field with a label.
Finder field(String label) => find
    .descendant(
        of: find.byWidgetPredicate((x) => (x is BoundText && x.label == label) || (x is NumberBox && x.label == label)), matching: find.byType(TextFormField))
    .first;

Future<void> type(WidgetTester tester, String label, String text) async {
  await tester.enterText(field(label), text);
  await tester.pump();
}

MissionState mission() => w.missionAt(p.level);

DocRef here() => DocRef.mission(p.level);

void newMap() => p.addMission(title: 'Probe', width: 20, height: 20, tileSet: 1, ground: 0);

/// Opens the parties of the test play.
Future<void> openParties(WidgetTester tester) async {
  await tester.sendKeyDownEvent(LogicalKeyboardKey.shift);
  await tester.sendKeyEvent(LogicalKeyboardKey.f5);
  await tester.sendKeyUpEvent(LogicalKeyboardKey.shift);
  await tester.pumpAndSettle();
}
