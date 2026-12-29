import 'package:flutter/material.dart';
import '../../services/editor_api.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import '../../models/audio.dart';
import '../../models/spot.dart';
import '../audio/audio_page.dart';
import 'compare_panel.dart';
import 'documents.dart';
import 'test_events_panel.dart';

/// Below the document: what the check found, the steps that can be undone, what differs from an earlier version, what the
/// events did in the test play, and the requests of scripts.
class BottomPanel extends StatelessWidget {
  /// The address of the editor API, or why it is off.
  final String api;
  const BottomPanel({super.key, required this.api});

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ToolRow(height: 30, [
        for (final (tab, label) in [
          (BottomTab.problems, 'Problems'),
          (BottomTab.history, 'History'),
          (BottomTab.compare, 'Compare'),
          (BottomTab.events, 'Test events'),
          if (!StudioStorage.inBrowser) (BottomTab.log, 'Script log'),
        ])
          InkWell(
            canRequestFocus: false,
            onTap: () => w.update(() => w.bottomTab = tab),
            child: Container(
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(border: Border(bottom: BorderSide(color: w.bottomTab == tab ? Tone.sky : Colors.transparent, width: 2))),
              child: Text(label, style: Type.body.copyWith(color: w.bottomTab == tab ? Tone.ink : Tone.quiet)),
            ),
          ),
        const Spacer(),
        IconAction(Icons.close, 'Close the panel', () => w.update(() => w.showBottom = false), size: 14),
      ]),
      Expanded(
        child: switch (w.bottomTab) {
          BottomTab.problems => const ProblemList(),
          BottomTab.history => const _History(),
          BottomTab.compare => const ComparePanel(),
          BottomTab.events => const TestEventsPanel(),
          BottomTab.log => _Log(api),
        },
      ),
    ]);
  }
}

/// Findings with the same cause below a line that can be opened.
typedef _Group = ({String cause, List<Finding> all, bool faint});
typedef _Single = ({Finding finding, bool faint, bool inGroup});

/// The findings of the check, errors first; a click goes to the place, and F4 through the list. Many with the same cause
/// are one line.
class ProblemList extends StatefulWidget {
  const ProblemList({super.key});

  @override
  State<ProblemList> createState() => _ProblemListState();
}

class _ProblemListState extends State<ProblemList> {
  static const double _row = 24;

  /// From so many on findings with the same cause are one line.
  static const int _many = 3;
  final ScrollController _scroll = ScrollController();
  final Set<String> _open = {};
  Finding? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Keeps the finding that was gone to in sight.
  void _reveal(int at) {
    if (at < 0) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!_scroll.hasClients) return;
      final room = _scroll.position;
      if (at * _row < room.pixels) _scroll.jumpTo(at * _row);
      if ((at + 1) * _row > room.pixels + room.viewportDimension) _scroll.jumpTo((at + 1) * _row - room.viewportDimension);
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: context.workspace, builder: (context, _) => _list(context));

  Widget _list(BuildContext context) {
    final p = context.project;
    final w = context.workspace;
    final (:fresh, :original) = w.sortedProblems;
    final shown = w.shownProblems;
    final now = w.finding;
    final isNew = !identical(now, _shown);
    _shown = now;
    final here = now == null ? null : shown.where(now.isSame).firstOrNull;
    if (isNew && here != null) _open.add(here.cause);
    final rows = <Object>[];
    for (var i = 0; i < shown.length;) {
      final (f, faint) = (shown[i], i >= fresh.length);
      var end = i + 1;
      while (f.cause.isNotEmpty && end < shown.length && shown[end].cause == f.cause && shown[end].error == f.error && end >= fresh.length == faint) {
        end++;
      }
      final all = shown.sublist(i, end);
      final many = all.length >= _many;
      if (many) rows.add((cause: f.cause, all: all, faint: faint));
      if (!many || _open.contains(f.cause)) rows.addAll([for (final x in all) (finding: x, faint: faint, inGroup: many)]);
      i = end;
    }
    if (isNew && here != null) _reveal(rows.indexWhere((r) => r is _Single && identical(r.finding, here)));
    int count(bool Function(Finding f) test) => w.problems.where((f) => test(f) && (f.error || !w.isOriginals(f))).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (w.problems.isNotEmpty)
        Padding(
          padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
          child: Row(children: [
            Segments(
              options: [
                (null, 'All'),
                for (final (kind, label) in const [(FindingKind.gameplay, 'Gameplay'), (FindingKind.assets, 'Pictures & sounds'), (FindingKind.text, 'Texts')]) (kind, '$label ${count((f) => f.kind == kind)}'),
              ],
              value: w.problemKind,
              onChanged: (v) => w.update(() => w.problemKind = v as FindingKind?),
            ),
            const SizedBox(width: 12),
            SizedBox(width: 120, child: SwitchBox.of(label: 'Only errors', value: w.errorsOnly, onChanged: (v) => w.update(() => w.errorsOnly = v))),
            if (w.active.kind == DocKind.mission)
              SizedBox(
                  width: 170, child: SwitchBox.of(label: 'Only this mission', value: w.problemsHere, onChanged: (v) => w.update(() => w.problemsHere = v))),
            if (original.isNotEmpty)
              Expanded(
                child: SwitchBox.of(
                  label: 'Also ${original.length} that the original game has as well',
                  help: 'They came with the original data and are meant so there',
                  value: w.problemsOfOriginal,
                  onChanged: (v) => w.update(() => w.problemsOfOriginal = v),
                ),
              ),
          ]),
        ),
      Expanded(
        child: shown.isEmpty
            ? Nothing(w.problems.every(w.isOriginals) ? 'Nothing to repair. The campaign can be played.' : 'Nothing of this kind')
            : ListView.builder(
                controller: _scroll,
                itemCount: rows.length,
                itemExtent: _row,
                itemBuilder: (context, i) {
                  if (rows[i] case final _Group g) return _groupRow(context, g);
                  final (finding: f, :faint, :inGroup) = rows[i] as _Single;
                  final m = f.level == null ? null : p.missionOf(f.level!);
                  return ListRow(
                    f.text,
                    height: _row,
                    indent: inGroup ? 24 : 0,
                    leading: _sign(f, faint),
                    trailing: Row(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                      if (!inGroup) ?_makeRoom(context, [f]),
                      Text(m == null ? _place(f.spot.area) : p.missionLabel(m), style: Type.small),
                    ]),
                    faint: faint,
                    selected: identical(f, here),
                    actions: [if (f.audio.isNotEmpty && !inGroup) _import(context, f.audio)],
                    onTap: () => w.showProblem(f),
                  );
                },
              ),
      ),
    ]);
  }

  static Widget _sign(Finding f, bool faint) =>
      Icon(f.error ? Icons.error : Icons.warning_amber, size: 14, color: f.error ? Tone.bad : (faint ? Tone.faint : Tone.warn));

  static Widget _import(BuildContext context, String audio) =>
      IconAction(Icons.file_open_outlined, 'Import it from a file...', () => bringAudio(context, context.workspace.audio, CampaignAudio.kindOf(audio), id: audio), size: 14);

  /// Lets the game look for free cells in the missions of [all], null when this is no answer to them.
  static Widget? _makeRoom(BuildContext context, List<Finding> all) {
    final levels = {for (final f in all) if (f.needsRoom) f.level!};
    if (levels.isEmpty || context.project.locked) return null;
    return Tooltip(
      message: '"Everybody gets a place" in ${levels.length == 1 ? 'this mission' : 'these ${levels.length} missions'}: the game puts them on the nearest free cell',
      child: AddButton('Make room', icon: Icons.group_add_outlined, onPressed: () => context.project.makeRoom(levels)),
    );
  }

  Widget _groupRow(BuildContext context, _Group g) {
    void turn() => setState(() => _open.contains(g.cause) ? _open.remove(g.cause) : _open.add(g.cause));
    final f = g.all.first;
    return ListRow(
      g.cause,
      detail: '${g.all.length} places',
      height: _row,
      leading: _sign(f, g.faint),
      faint: g.faint,
      open: _open.contains(g.cause),
      onToggle: turn,
      trailing: _makeRoom(context, g.all),
      actions: [if (f.audio.isNotEmpty) _import(context, f.audio)],
      onTap: turn,
    );
  }

  static String _place(Area a) => switch (a) {
        Area.tables => 'Database',
        Area.dialogues => 'Dialogues & texts',
        Area.books => 'Books',
        Area.pictures => 'Pictures',
        Area.audio => 'Sounds & music',
        _ => 'Campaign',
      };
}

/// The steps of the open campaign: a click goes back or forward to one.
class _History extends StatelessWidget {
  const _History();

  static void _times(int n, VoidCallback step) {
    for (var i = 0; i < n; i++) {
      step();
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final w = context.workspace;
    final undo = p.undoSteps.toList();
    final redo = p.redoSteps.toList();
    if (undo.isEmpty && redo.isEmpty) return const Nothing('No changes since the campaign was opened');
    return ListView(children: [
      for (final (i, name) in redo.indexed.toList().reversed)
        ListRow(name, icon: Icons.redo, faint: true, detail: 'undone', onTap: () => _times(i + 1, p.redo)),
      for (final (i, name) in undo.indexed) 
        ListRow(
          name,
          icon: i == 0 ? Icons.arrow_right : Icons.undo,
          selected: i == 0,
          onTap: () => _times(i, p.undo),
          actions: [IconAction(Icons.difference_outlined, 'Compare with the campaign before this step', () => w.compareWith('Before "$name"', p.earlier(i + 1)), size: 14)],
        ),
      ListRow('As it was opened', icon: Icons.flag_outlined, selected: undo.isEmpty, onTap: () => _times(undo.length, p.undo)),
    ]);
  }
}

class _Log extends StatelessWidget {
  final String api;
  const _Log(this.api);

  @override
  Widget build(BuildContext context) => ListenableBuilder(
        listenable: EditorApi.log,
        builder: (context, _) => ListView(padding: const EdgeInsets.all(10), children: [
          SelectableText('Editor API: $api', style: Type.body),
          const Note('Scripts on this computer can read and change the open campaign. GET /api/schema describes the calls.'),
          SelectableText(EditorApi.log.lines.isEmpty ? 'No requests yet' : EditorApi.log.lines.join('\n'),
              style: const TextStyle(fontFamily: 'Consolas', fontFamilyFallback: ['monospace'], fontSize: 12, color: Tone.quiet)),
        ]),
      );
}
