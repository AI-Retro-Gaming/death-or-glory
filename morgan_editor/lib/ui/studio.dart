import 'package:flutter/material.dart';
import '../models/studio_project.dart';
import '../services/assets.dart';
import 'workspace.dart';

export '../models/bitmap_font.dart' show TextRoom;
export '../models/checker.dart' show Area, Finding, Spot;
export '../models/scene.dart';
export '../models/studio_project.dart';
export '../services/assets.dart';
export 'workspace.dart';

/// The open project, the pictures of the game and the window for all documents, which are built anew with every change
/// of the campaign or of a picture.
class Studio extends InheritedNotifier<Listenable> {
  final Workspace workspace;

  Studio({super.key, required this.workspace, required super.child}) : super(notifier: Listenable.merge([workspace.project, workspace.assets]));

  StudioProject get project => workspace.project;
  GameAssets get assets => workspace.assets;

  static Studio of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Studio>()!;

  /// For dialogs, which stand outside the window's tree.
  Widget around(Widget child) => Studio(workspace: workspace, child: child);
}

extension StudioContext on BuildContext {
  StudioProject get project => Studio.of(this).project;
  GameAssets get assets => Studio.of(this).assets;

  /// The window; its own changes (tabs, panels) do not build the caller anew.
  Workspace get workspace => Studio.of(this).workspace;
}

/// A record of the campaign that fields read and change. It is looked up at every use, so it stays right after an
/// undo; [_writable] can make the campaign's own copy of it first.
class Rec {
  final StudioProject project;

  /// Its place in the campaign: changes of the same field in a row are one step of undo.
  final String path;
  final Json Function() _read;
  final Json Function() _writable;

  /// Removes it from its parent once it is empty.
  final VoidCallback? _prune;

  Rec(this.project, this.path, this._read, {Json Function()? writable, this._prune})
      : _writable = writable ?? _read;

  /// The open campaign.
  factory Rec.campaign(StudioProject p) => Rec(p, 'campaign', () => p.doc);

  /// The open mission.
  factory Rec.mission(StudioProject p) => Rec.ofMission(p, p.level);

  /// The mission or second map with the number [level].
  factory Rec.ofMission(StudioProject p, int level) => Rec(p, 'mission$level', () => p.missionOf(level)!);

  /// The mission whose army fights on the open map.
  factory Rec.armyMission(StudioProject p) => Rec(p, 'army${p.level}', () => p.armyMission!);

  /// Record [index] of a table, [inner] is the key of the list if the table has several.
  factory Rec.table(StudioProject p, String table, int index, {String? inner}) {
    List<dynamic> list(dynamic t) => (inner == null ? t : (t as Json)[inner]) as List;
    return Rec(p, '$table/$index', () => list(p.table(table))[index] as Json,
        writable: () => list(p.ownTable(table))[index] as Json);
  }

  Json get json => _read();
  Object? operator [](String key) => json[key];
  bool has(String key) => json.containsKey(key);

  /// Changes one value, null removes it. Typing sets [typing].
  void set(String key, Object? value, {bool typing = false, bool rebuild = false}) {
    change((rec) => value == null ? rec.remove(key) : rec[key] = value,
        merge: typing ? '$path/$key' : null, rebuild: rebuild, name: 'Change ${_words(key)}');
  }

  static String _words(String key) => key.replaceAll('_', ' ');

  /// [name] is what the history calls the step.
  void change(void Function(Json rec) f, {String? merge, bool rebuild = false, String? name}) {
    project.edit(() {
      final rec = _writable();
      f(rec);
      if (rec.isEmpty) _prune?.call();
    }, merge: merge, rebuild: rebuild, name: name ?? 'Change ${_words(merge?.split('/').last ?? path.split('/').first)}');
  }

  /// A record inside this one; it need not exist yet. With [prune] it goes when it has no value left.
  Rec child(String key, {bool prune = true}) => Rec(
        project,
        '$path/$key',
        () => mapOf(json[key]),
        writable: () {
          final rec = _writable();
          if (rec[key] is! Json) rec[key] = <String, dynamic>{};
          return rec[key] as Json;
        },
        prune: prune ? () => _writable().remove(key) : null,
      );

  List<dynamic> list(String key) => listOf(json[key]);

  /// The part a path like "do/2" or "if/all/0/not" leads to.
  Rec part(String path) {
    var at = this;
    final steps = path.split('/');
    for (var i = 0; i < steps.length; i++) {
      final index = i + 1 < steps.length ? int.tryParse(steps[i + 1]) : null;
      if (index == null) {
        at = at.child(steps[i], prune: false);
      } else {
        at = at.at(steps[i++], index);
      }
    }
    return at;
  }

  /// Record [index] of a list inside this one.
  Rec at(String key, int index) => Rec(project, '$path/$key/$index', () => list(key)[index] as Json,
      writable: () => (_writable()[key] as List)[index] as Json);

  void add(String key, Object? value, {bool rebuild = true, String? name}) =>
      change((rec) => (rec.putIfAbsent(key, () => <dynamic>[]) as List).add(value), rebuild: rebuild, name: name ?? 'Add to ${_words(key)}');

  void removeAt(String key, int index, {String? name}) =>
      change((rec) => (rec[key] as List).removeAt(index), rebuild: true, name: name ?? 'Remove from ${_words(key)}');

  /// Moves an entry of a list; [to] is its place after the move.
  void move(String key, int from, int to) => change((rec) {
        final list = rec[key] as List;
        if (to >= 0 && to < list.length) list.insert(to, list.removeAt(from));
      }, rebuild: true, name: 'Reorder ${_words(key)}');
}
