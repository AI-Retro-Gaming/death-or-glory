import 'package:flutter/foundation.dart';
import '../models/studio_project.dart';
import 'campaign_shelf.dart';
import 'editor_memory.dart';
import 'studio_storage_web.dart' if (dart.library.io) 'studio_storage_io.dart' as impl;

/// Settings of the editor, kept per user; MORGAN_DATA_ROOT and GODOT_BIN in the environment stand in for empty ones.
class StudioSettings {
  /// The game's data folder (morgan_godot/data), '' = look for it near the editor.
  final String dataRoot;

  /// The Godot program for the test play, '' = `godot` on the PATH.
  final String godotPath;

  /// Start the local editor API (debug builds always do).
  final bool apiEnabled;

  const StudioSettings({this.dataRoot = '', this.godotPath = '', this.apiEnabled = false});

  factory StudioSettings.fromJson(Json j) =>
      StudioSettings(dataRoot: '${j['data_root'] ?? ''}', godotPath: '${j['godot_path'] ?? ''}', apiEnabled: j['api_enabled'] == true);

  Json toJson() => {'data_root': dataRoot, 'godot_path': godotPath, 'api_enabled': apiEnabled};
}

/// A file the user has chosen.
typedef ChosenFile = ({String name, Uint8List bytes});

/// Files of the game, campaigns and settings. Desktop builds work in the game's folder: its data, data/campaigns and
/// its Godot. The browser build reads the game's data from the server (game/ next to the page) and keeps campaigns by
/// itself in the browser's database, which the web game reads as well; files are opened and written when the user
/// asks for it (see README.md, "In the browser").
abstract class StudioStorage {
  /// The game's data can be opened.
  static bool get available => impl.available;

  /// The browser build: every change is kept by the browser, without saving.
  static bool get inBrowser => impl.inBrowser;

  static Future<StudioSettings> loadSettings() => impl.loadSettings();

  /// Returns why they could not be stored, or null.
  static Future<String?> saveSettings(StudioSettings s) => impl.saveSettings(s);

  /// What the editor remembers by itself (editor_memory.dart): in a file beside the settings, or in the browser's
  /// database.
  static Future<EditorMemory> loadMemory() async => EditorMemory(await impl.loadMemory(), impl.remember);

  /// The data folder: from the settings, MORGAN_DATA_ROOT, or above the working folder or the program; null if
  /// none is found.
  static String? findDataRoot(StudioSettings s) => impl.findDataRoot(s);

  /// Opens the original data and the campaigns; returns which campaign files were left closed, and why.
  static Future<List<String>> load(StudioProject project, String dataRoot) => impl.load(project, dataRoot);

  /// Desktop: writes every changed campaign to data/campaigns; a file that something else has changed in the meantime
  /// is kept in the backup folder. Browser: keeps what the last moment has changed. Returns what there is to say.
  static Future<String> save(StudioProject project) => impl.save(project);

  /// Desktop: deletes the file of a campaign; its last saved state and its versions stay in the backup folder. Browser:
  /// forgets the versions; the campaign itself goes once it is closed (its file stays where it is).
  static Future<void> deleteFile(StudioProject project, CampaignFile file) => impl.deleteFile(project, file);

  /// Earlier versions of a campaign (kept_versions.dart), by a key each that a file can have as its name: on the desktop
  /// files in data/campaigns/.backup/versions, else in the browser's database.
  static Future<List<String>> versionKeys(StudioProject project, String id) => impl.versionKeys(project, id);
  static Future<Uint8List?> version(StudioProject project, String id, String key) => impl.version(project, id, key);

  /// The compact file of a campaign as it is now. The browser compresses it beside the window.
  static Future<Uint8List> packed(StudioProject project, Json doc) => impl.packed(project, doc);

  /// Stores one, or forgets it when [bytes] is null.
  static Future<void> putVersion(StudioProject project, String id, String key, Uint8List? bytes) => impl.putVersion(project, id, key, bytes);

  /// Lets the user choose files with one of the [endings]; empty when none was chosen. [what] names their kind.
  static Future<List<ChosenFile>> choose({required String what, required List<String> endings, bool many = false}) => impl.choose(what, endings, many);

  /// Writes a file to a place the user chooses, by default as [name]; returns its name, null when none was chosen.
  static Future<String?> put(String name, Uint8List bytes, {required String what}) => impl.put(name, bytes, what);

  /// Opens campaign files the user chooses; returns what there is to say about them.
  static Future<List<String>> openCampaigns(StudioProject project) => impl.openCampaigns(project);

  /// Desktop: writes a copy of the open campaign to pass on, compact or, if the user names it .json, as text. Browser:
  /// writes the open campaign to its file, or to one the user chooses ([other], or when it has none yet). A browser that
  /// only downloads does not say how that ended: [arrived] asks the user. Returns what happened.
  static Future<String> toFile(StudioProject project, {required Future<bool> Function(String name) arrived, bool other = false}) =>
      impl.toFile(project, arrived, other);

  /// Writes the open campaign as separate files (campaign_parts.dart): on the desktop as a folder in one the user
  /// chooses, in the browser as a ZIP. Returns what happened. [openCampaigns] reads both.
  static Future<String> toParts(StudioProject project) => impl.toParts(project);

  /// Browser: keeps the open campaigns from now on, and warns before the page is left while something is not kept yet.
  /// Nothing on desktop.
  static void watch(StudioProject project) => impl.watch(project);

  /// Browser: how far it is with keeping the changes. On desktop always the same.
  static ValueListenable<Keeping> get keeping => impl.keeping;

  /// Browser: which state of a campaign counts when two tabs of the editor have changed it, as an answer to [asked].
  static Future<void> resolve(String id, OtherState asked, WhichState which) => impl.resolve(id, asked, which);

  /// Browser: tries again to keep what it could not.
  static Future<void> retry() => impl.retry();

  /// Bytes of a file in the game's assets folder, null if there is none.
  static Future<List<int>?> asset(StudioProject project, String path) => impl.asset(project, path);

  /// Plays a recording once, or until [stopSound]; [volume] is 0 to 1.
  static Future<void> playSound(Uint8List bytes, String format, {double volume = 1, double seconds = 10}) => impl.playSound(bytes, format, volume, seconds);
  static void stopSound() => impl.stopSound();

  /// Starts the game with a party on a mission of the campaign ({"level", "gold", "bag", "heroes", "run"}, see Main.gd). While it
  /// runs, [hear] gets the lines it says about the events (EventTrace.gd); only the last game that was started is heard.
  /// Returns what happened.
  static Future<String> testPlay(StudioProject project, StudioSettings settings, Json party, void Function(String line) hear) =>
      impl.testPlay(project, settings, party, hear);
  static void endTestPlay() => impl.endTestPlay();
}
