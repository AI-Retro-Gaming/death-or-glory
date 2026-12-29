import 'dart:async';
import 'dart:ui' show AppExitResponse;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'services/editor_api.dart';
import 'services/editor_memory.dart';
import 'services/studio_storage.dart';
import 'ui/fields.dart';
import 'ui/shell/dialogs.dart';
import 'ui/shell/file_actions.dart';
import 'ui/shell/shell.dart';
import 'ui/theme.dart';

void main() => runApp(const MorganStudio());

/// Opens the game's data and shows the window, or why there is none.
class MorganStudio extends StatefulWidget {
  const MorganStudio({super.key});

  @override
  State<MorganStudio> createState() => _MorganStudioState();
}

class _MorganStudioState extends State<MorganStudio> {
  final StudioProject _project = StudioProject();
  final GameAssets _assets = GameAssets();
  final _navigator = GlobalKey<NavigatorState>();
  late final AppLifecycleListener _lifecycle = AppLifecycleListener(onExitRequested: _askBeforeExit);
  Workspace? _workspace;
  EditorMemory _memory = EditorMemory();
  StudioSettings _settings = const StudioSettings();
  String _api = 'Off';

  /// Campaign files that could not be opened, and why.
  List<String> _closed = [];

  /// Why no project is open; null while one is, '' while it is being opened.
  String? _problem = '';

  @override
  void initState() {
    super.initState();
    _lifecycle;
    unawaited(_start());
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    unawaited(EditorApi.stop());
    _workspace?.dispose();
    super.dispose();
  }

  Future<void> _start() async {
    _settings = await StudioStorage.loadSettings();
    _memory = await StudioStorage.loadMemory();
    await _openProject();
  }

  Future<void> _openProject() async {
    final before = _workspace;
    setState(() {
      _problem = '';
      _workspace = null;
    });
    if (before != null) WidgetsBinding.instance.addPostFrameCallback((_) => before.dispose());
    final problem = await _tryOpen();
    final api = problem == null ? await _startApi() : 'Off';
    if (!mounted) return;
    setState(() {
      _problem = problem;
      _api = api;
      if (problem == null) _workspace = Workspace(_project, _assets, memory: _memory);
    });
    if (problem != null) return;
    StudioStorage.watch(_project);
    _workspace?.versions.follow();
    await WidgetsBinding.instance.endOfFrame;
    final context = _navigator.currentContext;
    if (context == null || !context.mounted) return;
    if (_closed.isNotEmpty) await tell(context, 'These campaigns were not opened', _closed.join('\n\n'));
  }

  /// Returns the address of the API, or why there is none.
  Future<String> _startApi() async {
    await EditorApi.stop();
    if (StudioStorage.inBrowser || !(kDebugMode || _settings.apiEnabled)) return 'Off. The settings switch it on.';
    return EditorApi.start(_project, _assets, () => _settings);
  }

  Future<String?> _tryOpen() async {
    if (!StudioStorage.available) return 'Morgan Studio works on the files of the game: use the build for Windows, macOS or Linux.';
    final root = StudioStorage.findDataRoot(_settings);
    if (root == null) {
      return _settings.dataRoot.isEmpty
          ? 'The data of the game (morgan_godot/data) was not found. Name its folder in the settings.'
          : 'This is not the data folder of the game: ${_settings.dataRoot}';
    }
    try {
      _closed = await StudioStorage.load(_project, root);
      await _assets.load(_project);
      return null;
    } on Object catch (e) {
      return 'The data in $root could not be read: $e';
    }
  }

  Future<AppExitResponse> _askBeforeExit() async {
    _workspace?.flush();
    final context = _navigator.currentContext;
    if (!_project.dirty || context == null) return AppExitResponse.exit;
    final leave = await confirm(context, 'There are changes that are not saved. Leave without them?', action: 'Leave');
    return leave ? AppExitResponse.exit : AppExitResponse.cancel;
  }

  Future<void> _changeSettings(BuildContext context) async {
    final changed = await askSettings(context, _settings);
    if (changed == null || !context.mounted) return;
    _workspace?.flush();
    final otherRoot = changed.dataRoot != _settings.dataRoot;
    if (otherRoot && _project.dirty && !await confirm(context, 'Open another folder without saving the changes?', action: 'Open')) return;
    _settings = changed;
    final problem = await StudioStorage.saveSettings(changed);
    if (problem != null && context.mounted) say(context, problem);
    if (otherRoot || _problem != null) return _openProject();
    final api = await _startApi();
    if (mounted) setState(() => _api = api);
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
        title: 'Morgan Studio',
        debugShowCheckedModeBanner: false,
        theme: studioTheme(),
        navigatorKey: _navigator,
        home: Builder(builder: (context) {
          final workspace = _workspace;
          if (workspace == null) return _notOpen(context);
          return Studio(
            workspace: workspace,
            child: StudioShell(
              key: ObjectKey(workspace),
              files: FileActions(workspace, () => _settings),
              api: _api,
              onSettings: StudioStorage.inBrowser ? null : _changeSettings,
            ),
          );
        }),
      );

  Widget _notOpen(BuildContext context) => Scaffold(
        body: Center(
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 16, children: [
            const Text('Morgan Studio', style: Type.title),
            if (_problem ?? '' case final String problem when problem.isNotEmpty) ...[
              SizedBox(width: 520, child: Text(problem, textAlign: TextAlign.center)),
              if (StudioStorage.available && !StudioStorage.inBrowser) FilledButton(onPressed: () => _changeSettings(context), child: const Text('Settings')),
            ] else ...const [
              SizedBox(width: 220, child: LinearProgressIndicator(minHeight: 2)),
              Text('Reading the game', style: Type.label),
            ],
          ]),
        ),
      );
}
