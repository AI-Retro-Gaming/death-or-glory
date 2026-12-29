import 'dart:async';
import 'package:flutter/widgets.dart';
import '../models/campaign_diff.dart';
import '../models/campaign_texts.dart';
import '../models/checker.dart';
import '../models/event_trace.dart';
import '../models/picture_edits.dart';
import '../models/restore_plan.dart';
import '../models/studio_project.dart';
import '../models/test_party.dart';
import '../services/assets.dart';
import '../services/editor_memory.dart';
import '../services/kept_versions.dart';
import '../services/studio_storage.dart';
import 'spotlight.dart';

enum DocKind { campaign, mission, loot, database, dialogues, texts, book, pictures, picture, audio, models }

/// A document of a campaign: a mission by its [level], a table, book or picture by its [key].
@immutable
class DocRef {
  final DocKind kind;
  final int level;
  final String key;
  const DocRef(this.kind, {this.level = 0, this.key = ''});

  static const campaign = DocRef(DocKind.campaign);
  static const loot = DocRef(DocKind.loot);
  static const dialogues = DocRef(DocKind.dialogues);
  static const texts = DocRef(DocKind.texts);
  static const pictures = DocRef(DocKind.pictures);
  static const audio = DocRef(DocKind.audio);
  static const models = DocRef(DocKind.models);
  const DocRef.mission(int level) : this(DocKind.mission, level: level);
  const DocRef.table(String table) : this(DocKind.database, key: table);
  const DocRef.book(String key) : this(DocKind.book, key: key);
  const DocRef.picture(String id) : this(DocKind.picture, key: id);

  @override
  bool operator ==(Object other) => other is DocRef && other.kind == kind && other.level == level && other.key == key;

  @override
  int get hashCode => Object.hash(kind, level, key);
}

/// Something the user can do, for the menus, the keyboard and the list of commands alike.
class Command {
  final String menu;
  final String label;
  final IconData? icon;
  final SingleActivator? key;

  /// Null while it cannot be done.
  final VoidCallback? run;

  /// For what is on or off.
  final bool? checked;

  /// Entries of a menu with another number than the one before stand below a line.
  final int group;

  const Command(this.menu, this.label, this.run, {this.icon, this.key, this.checked, this.group = 0});
}

/// What a document remembers while another one is shown: selection, tool, view of the canvas.
abstract class DocState extends ChangeNotifier {
  /// What can be done in this document, besides the commands of the window.
  List<Command> commands(BuildContext context) => const [];

  void refresh() => notifyListeners();

  /// Undo and redo: those of the campaign, unless a document has steps of its own.
  bool get canUndo => _project?.canUndo ?? false;
  bool get canRedo => _project?.canRedo ?? false;
  void undo() => _project?.undo();
  void redo() => _project?.redo();
  StudioProject? _project;

  /// Puts what the document still holds back into the campaign.
  void flush() {}
}

/// A document in which a mission can be chosen without opening it.
abstract interface class PlayChoice {
  int? get playLevel;
}

/// The open documents of one campaign.
class _Session {
  final List<DocRef> tabs = [DocRef.campaign];
  DocRef active = DocRef.campaign;
  final List<DocRef> back = [];
  final List<DocRef> forward = [];
  final Map<DocRef, DocState> states = {};
  Comparison? comparison;
  EventTrace? trace;
}

/// What the open campaign is compared with in the panel below the document.
class Comparison {
  final String title;
  final Json doc;
  List<Difference> found = const [];

  /// The one that was gone to last.
  Difference? shown;

  /// The map shows the tiles it had then, on the cells that differ.
  bool asBefore = false;
  Comparison(this.title, this.doc);
}

/// The left panel: the campaign above, below it what the open document consists of. Each can be folded away.
class PanelSplit {
  /// The part of the height the lower half has.
  double share;
  bool project;
  bool outline;
  PanelSplit._(this.share, this.project, this.outline);

  factory PanelSplit._from(Json j) => PanelSplit._((j['share'] as num?)?.toDouble() ?? 0.55, j['project'] as bool? ?? true, j['outline'] as bool? ?? true);

  Json get _json => {'share': share, 'project': project, 'outline': outline};
}

enum BottomTab { problems, history, compare, events, log }

/// The window: open documents, their states, the panels around them, and what the check finds.
class Workspace extends ChangeNotifier {
  static const Duration _checkDelay = Duration(milliseconds: 500);
  static const int _maxHistory = 60;

  final StudioProject project;
  final GameAssets assets;
  final Expando<_Session> _sessions = Expando();

  /// Takes the keyboard back from a text field; the keys of the tools work then.
  final FocusScopeNode focus = FocusScopeNode(debugLabel: 'workspace');

  /// Leads to one field of the open document.
  final Spotlight spotlight = Spotlight();

  double leftWidth = 236;

  /// Room for a window of the game with a pixel of the screen for each of its own.
  double rightWidth = 348;
  double bottomHeight = 190;
  bool showLeft = true;
  bool showRight = true;
  bool showBottom = false;
  BottomTab bottomTab = BottomTab.problems;

  /// What outlives this run: the panels, the parties of test plays, own templates.
  final EditorMemory memory;
  final Map<DocKind, PanelSplit> _splits = {};

  /// How the left panel is divided while documents of this kind are open.
  PanelSplit splitOf(DocKind kind) => _splits[kind] ??= PanelSplit._from(mapOf(memory['split/${kind.name}']));

  void split(DocKind kind, void Function(PanelSplit s) change) => update(() {
        final s = splitOf(kind);
        change(s);
        memory['split/${kind.name}'] = s._json;
      });

  /// Changes the panels around the document, and remembers them.
  void arrange(VoidCallback change) => update(() {
        change();
        memory['panels'] = {'left': leftWidth, 'right': rightWidth, 'bottom': bottomHeight, 'show_left': showLeft, 'show_right': showRight};
      });

  void _recallPanels() {
    final kept = mapOf(memory['panels']);
    double size(String key, double usual) => (kept[key] as num?)?.toDouble() ?? usual;
    leftWidth = size('left', leftWidth);
    rightWidth = size('right', rightWidth);
    bottomHeight = size('bottom', bottomHeight);
    showLeft = kept['show_left'] as bool? ?? true;
    showRight = kept['show_right'] as bool? ?? true;
  }

  /// The language of previews, and the size of a window of the game in the large ones; null: what the room allows.
  bool english = false;
  double? previewSize;

  /// What the pointer is on, for the status bar.
  final ValueNotifier<String> pointer = ValueNotifier('');

  List<Finding> problems = [];

  /// What the panel of the findings shows: those of the open mission only, and also those the original has as well.
  bool problemsHere = false;

  /// Only findings of this kind, or with [errorsOnly] only errors.
  FindingKind? problemKind;
  bool errorsOnly = false;
  bool problemsOfOriginal = false;

  /// The finding that was gone to last, and its place in the list.
  Finding? finding;
  int _findingAt = -1;

  /// Marks of the findings the original campaign has as well.
  Set<String>? _ofOriginal;
  int _checkedStamp = -1;
  Timer? _timer;

  /// The mission Play starts: the one chosen among the missions of the campaign while they are shown, else the open
  /// one. A second map is played with its mission.
  Json? get playMission {
    final overview = activeState;
    final chosen = overview is PlayChoice ? project.missionOf((overview as PlayChoice).playLevel ?? -1) : null;
    return chosen ?? project.armyMission;
  }

  String get _partyKey => 'parties/${project.file.id}';

  /// The parties a mission can be played with, and the one Play takes.
  TestParties partiesOf(Json mission) => TestParties(project, mission, mapOf(memory[_partyKey])['${mission['level']}']);

  void keepParties(TestParties parties) => update(() => memory[_partyKey] = {...mapOf(memory[_partyKey]), '${parties.mission['level']}': parties.kept});

  /// What the events did in the last test play of the open campaign; [traced] changes with every line the game says.
  EventTrace? get trace => _session.trace;
  final ValueNotifier<int> traced = ValueNotifier(0);

  /// Begins a new trace; what the game says goes into it. A party that wins a mission is kept for the next one.
  void Function(String line) startTrace() {
    final trace = _session.trace = EventTrace(EventTrace.newRun(), listOf(project.doc['missions']));
    final key = _partyKey;
    traced.value++;
    return (line) {
      if (_disposed) return;
      if (trace.read(line) case (next: final next, party: final party)) {
        final kept = mapOf(memory[key]);
        memory[key] = {...kept, '$next': {...mapOf(kept['$next']), 'played': party}};
      }
      traced.value++;
    };
  }

  late final KeptVersions versions = KeptVersions(project);

  Comparison? get comparison => _session.comparison;

  /// What it means to take one difference of the comparison back, or with [document] all of its document.
  RestorePlan planRestore(Difference d, {bool document = false}) => RestorePlan(project, comparison!.doc, d, assets.font, document: document);

  /// Carries it out as one step.
  void restore(RestorePlan plan, String what) {
    project.replace(project.file, plan.doc, 'Take back: $what');
    check();
  }

  /// Lists what is not as in [doc], another version of the open campaign or another campaign.
  void compareWith(String title, Json doc) => update(() {
        _session.comparison = Comparison(title, doc)..found = CampaignDiff.of(project, doc);
        showBottom = true;
        bottomTab = BottomTab.compare;
      });

  void showDifference(Difference d) {
    comparison
      ?..shown = d
      ..asBefore = false;
    goTo(d.spot);
  }

  /// The mission and campaign the open document was last in step with.
  int _level = -1;
  CampaignFile? _file;

  bool _disposed = false;

  Workspace(this.project, this.assets, {EditorMemory? memory}) : memory = memory ?? EditorMemory() {
    _recallPanels();
    project.addListener(_projectChanged);
    _projectChanged();
  }

  @override
  void dispose() {
    project.removeListener(_projectChanged);
    versions.stop();
    StudioStorage.endTestPlay();
    _disposed = true;
    traced.dispose();
    _timer?.cancel();
    unawaited(memory.flush());
    for (final s in _alive) {
      s.dispose();
    }
    pointer.dispose();
    focus.dispose();
    super.dispose();
  }

  _Session get _session => _sessions[project.file] ??= _Session();

  List<DocRef> get tabs => _session.tabs;
  DocRef get active => _session.active;
  bool get canGoBack => _session.back.isNotEmpty;
  bool get canGoForward => _session.forward.isNotEmpty;

  DocState? get activeState => _session.states[active];

  /// What a document remembers; made at its first use.
  T state<T extends DocState>(DocRef ref, T Function() make) {
    final s = _session.states[ref] ??= make().._project = project;
    _alive.add(s);
    return s as T;
  }

  /// The campaign gets everything that is still being drawn: before it is written, played or left.
  void flush() {
    for (final s in _session.states.values.toList()) {
      s.flush();
    }
  }

  /// Shows a document; with [instead] the active one closes, for going through many pictures.
  void open(DocRef ref, {bool instead = false}) {
    final s = _session;
    if (instead && ref != s.active) {
      final before = s.active;
      _activate(ref);
      return close(before);
    }
    if (s.active != ref) {
      s.back.add(s.active);
      if (s.back.length > _maxHistory) s.back.removeAt(0);
      s.forward.clear();
    }
    _activate(ref);
  }

  void _activate(DocRef ref) {
    final s = _session;
    s.states[s.active]?.flush();
    if (!s.tabs.contains(ref)) s.tabs.insert(s.tabs.indexOf(s.active) + 1, ref);
    s.active = ref;
    pointer.value = '';
    if (ref.kind == DocKind.mission && project.level != ref.level) project.selectLevel(ref.level);
    notifyListeners();
  }

  void back() => _travel(_session.back, _session.forward);
  void forward() => _travel(_session.forward, _session.back);

  void _travel(List<DocRef> from, List<DocRef> to) {
    while (from.isNotEmpty) {
      final ref = from.removeLast();
      if (!_exists(ref)) continue;
      to.add(active);
      return _activate(ref);
    }
  }

  void close(DocRef ref) {
    final s = _session;
    final i = s.tabs.indexOf(ref);
    if (i < 0) return;
    s.tabs.removeAt(i);
    s.back.removeWhere((r) => r == ref);
    s.states[ref]?.flush();
    // The steps of a drawing need much memory; other documents come back as they were left.
    if (ref.kind == DocKind.picture) _forget(s, ref);
    if (s.tabs.isEmpty) s.tabs.add(DocRef.campaign);
    if (s.active == ref) return _activate(s.tabs[i.clamp(0, s.tabs.length - 1)]);
    notifyListeners();
  }

  void closeOthers(DocRef ref) {
    _activate(ref);
    for (final other in [...tabs]) {
      if (other != ref) close(other);
    }
  }

  /// Its last frame may still be on the screen.
  void _forget(_Session s, DocRef ref) {
    final state = s.states.remove(ref);
    if (state == null) return;
    _alive.remove(state);
    WidgetsBinding.instance.addPostFrameCallback((_) => state.dispose());
  }

  final Set<DocState> _alive = {};

  void moveTab(int from, int to) {
    final tabs = _session.tabs;
    tabs.insert(to, tabs.removeAt(from));
    notifyListeners();
  }

  /// The next open document, the one before it with a [step] of -1.
  void nextTab([int step = 1]) => open(tabs[(tabs.indexOf(active) + step) % tabs.length]);

  /// Opens the exact place a finding or a use of a picture is in. The window sets what is done with it.
  void Function(Spot spot) goTo = (_) {};

  bool _exists(DocRef ref) => switch (ref.kind) {
        DocKind.mission => project.missionOf(ref.level) != null,
        DocKind.book => mapOf(project.doc['books']).containsKey(ref.key),
        DocKind.picture => project.pictureExists(PictureId.parse(ref.key)!),
        _ => true,
      };

  void update(VoidCallback change) {
    change();
    notifyListeners();
  }

  void showProblems() => showPanel(BottomTab.problems);

  /// Opens a panel below the document, or closes it when it is the open one.
  void showPanel(BottomTab tab) => update(() {
        showBottom = !(showBottom && bottomTab == tab);
        bottomTab = tab;
      });

  // -------------------------------------------------------------- the check

  void _projectChanged() {
    final s = _session;
    // Missions that are gone, by an undo or because they were deleted, close.
    final gone = s.tabs.where((r) => !_exists(r)).toList();
    if (gone.isNotEmpty) {
      s.tabs.removeWhere(gone.contains);
      gone.where((r) => r.kind == DocKind.picture).forEach((r) => _forget(s, r));
      if (s.tabs.isEmpty) s.tabs.add(DocRef.campaign);
      if (gone.contains(s.active)) s.active = s.tabs.first;
      scheduleMicrotask(notifyListeners);
    }
    _follow(s);
    if (project.file.stamp == _checkedStamp) return;
    _timer?.cancel();
    _timer = Timer(problems.isEmpty && _checkedStamp < 0 ? Duration.zero : _checkDelay, check);
  }

  /// The open mission is the one that is worked on, whoever has chosen it: the document goes with the project (a copied
  /// mission, a script), or the project with the document of another campaign.
  void _follow(_Session s) {
    final sameFile = identical(_file, project.file);
    final before = _level;
    _file = project.file;
    _level = project.level;
    if (!sameFile) scheduleMicrotask(notifyListeners);
    if (s.active.kind != DocKind.mission || s.active.level == project.level) return;
    if (sameFile && before != project.level && project.mission != null) {
      scheduleMicrotask(() => open(DocRef.mission(project.level)));
    } else {
      scheduleMicrotask(() => project.selectLevel(active.kind == DocKind.mission ? active.level : project.level));
    }
  }

  void check() {
    _timer?.cancel();
    if (_checkedStamp == project.file.stamp) return;
    _checkedStamp = project.file.stamp;
    problems = Checker.run(project, assets.font);
    if (comparison case final c?) c.found = CampaignDiff.of(project, c.doc);
    if (!project.locked && _watch.follow(project.allTexts)) memory[_watchKey] = _watch.kept;
    notifyListeners();
  }

  String get _watchKey => 'translations/${project.file.id}';
  final Map<String, TranslationWatch> _watches = {};
  TranslationWatch get _watch => _watches[project.file.id] ??= TranslationWatch(memory[_watchKey]);

  /// The German text has changed since the English one was written.
  bool isOutdated(CampaignText t) => !project.locked && _watch.isOutdated(t);

  void confirmTranslation(CampaignText t) => update(() {
        _watch.confirm(t);
        memory[_watchKey] = _watch.kept;
      });

  /// The original campaign has this finding, too: it is meant so there.
  bool isOriginals(Finding f) => (_ofOriginal ??= Checker.ofOriginal(project.originals, assets.font)).contains(Checker.mark(project, f));

  /// The findings as the panel lists them: errors, warnings, and those of the original.
  ({List<Finding> fresh, List<Finding> original}) get sortedProblems {
    final near = [
      for (final f in problems)
        if ((!problemsHere || active.kind != DocKind.mission || f.level == active.level) && (problemKind == null || f.kind == problemKind) && (f.error || !errorsOnly)) f,
    ];
    final warnings = near.where((f) => !f.error).toList();
    return (fresh: [..._byCause(near.where((f) => f.error)), ..._byCause(warnings.where((f) => !isOriginals(f)))], original: _byCause(warnings.where(isOriginals)));
  }

  /// Those with the same cause stand together, where the first of them was found.
  static List<Finding> _byCause(Iterable<Finding> all) {
    final groups = <Object, List<Finding>>{};
    for (final f in all) {
      (groups[f.cause.isEmpty ? f : f.cause] ??= []).add(f);
    }
    return [for (final g in groups.values) ...g];
  }

  List<Finding> get shownProblems {
    final (:fresh, :original) = sortedProblems;
    return [...fresh, if (problemsOfOriginal) ...original];
  }

  /// Goes to the finding [step] places on in the shown list. When the last one has been repaired, the one that took its
  /// place comes next.
  Finding? stepProblem(int step) {
    final list = shownProblems;
    if (list.isEmpty) return finding = null;
    final before = finding;
    var at = before == null ? -1 : list.indexWhere(before.isSame);
    if (at >= 0) {
      at += step;
    } else {
      at = before == null ? (step > 0 ? 0 : -1) : (step > 0 ? _findingAt : _findingAt - 1);
    }
    final next = list[at % list.length];
    showProblem(next);
    return next;
  }

  void showProblem(Finding f) {
    finding = f;
    _findingAt = shownProblems.indexWhere(f.isSame);
    goTo(f.spot);
  }

  /// How many things there are to repair: what has the same cause counts once.
  int get causes => {for (final f in problems) if (f.error || !isOriginals(f)) f.cause.isEmpty ? f : (f.cause, f.error)}.length;

  int get errors => problems.where((f) => f.error).length;
  int get warnings => problems.where((f) => !f.error && !isOriginals(f)).length;

  /// The worst finding of a mission: 2 an error, 1 a warning, 0 nothing.
  int troubleOf(int level) {
    var worst = 0;
    for (final f in problems.where((f) => f.level == level)) {
      if (f.error) return 2;
      if (!isOriginals(f)) worst = 1;
    }
    return worst;
  }
}
