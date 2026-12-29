import 'package:flutter/foundation.dart';
import '../models/studio_project.dart';
import 'assets.dart';
import 'editor_api_web.dart' if (dart.library.io) 'editor_api_io.dart' as impl;
import 'studio_storage.dart';

/// Requests of the editor API, newest first; apart from the project, so that a request does not rebuild the editor.
class ApiLog extends ChangeNotifier {
  final List<String> lines = [];

  void add(String line) {
    lines.insert(0, '${DateTime.now().toIso8601String().substring(11, 19)}  $line');
    if (lines.length > 120) lines.removeLast();
    notifyListeners();
  }
}

/// Local HTTP API of the editor, for scripts on the same machine.
abstract class EditorApi {
  static final ApiLog log = ApiLog();

  /// Returns the address of the API, or why it did not start.
  static Future<String> start(StudioProject project, GameAssets assets, StudioSettings Function() settings, {int port = kEditorApiPort}) =>
      impl.start(project, assets, settings, log, port);

  static Future<void> stop() => impl.stop();
}
