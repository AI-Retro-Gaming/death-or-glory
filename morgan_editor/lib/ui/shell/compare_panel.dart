import 'package:flutter/material.dart';
import '../../models/campaign_diff.dart';
import '../../models/word_diff.dart';
import '../../services/kept_versions.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import '../popup.dart';
import '../rows.dart';
import '../theme.dart';

/// Keeps the open campaign as it is now, with a name, to compare it with later or to go back to it.
Future<void> keepVersion(BuildContext context) async {
  final w = context.workspace;
  w.flush();
  final name = await askText(context, 'Keep this version', action: 'Keep', help: 'For example what is finished, or what you are about to change');
  if (name == null || name.isEmpty) return;
  try {
    final v = await w.versions.keep(name);
    if (context.mounted) say(context, 'Kept: ${v.label}');
  } on Object catch (e) {
    if (context.mounted) say(context, 'The version could not be kept: $e');
  }
}

/// What differs between the open campaign and an earlier version of it, or another campaign; a click leads there.
class ComparePanel extends StatefulWidget {
  const ComparePanel({super.key});

  @override
  State<ComparePanel> createState() => _ComparePanelState();
}

class _ComparePanelState extends State<ComparePanel> {
  /// The kept version that is shown, for what can be done with it.
  KeptVersion? _version;
  Comparison? _shown;

  Future<void> _choose(BuildContext face) async {
    final w = context.workspace;
    final p = w.project;
    w.flush();
    final id = p.file.id;
    List<KeptVersion> kept;
    try {
      kept = p.locked ? const [] : await w.versions.of(id);
    } on Object {
      // A browser without a database has none.
      kept = const [];
    }
    if (!face.mounted) return;
    final others = [for (final f in p.files) if (!identical(f, p.file)) f];
    final first = p.undoSteps.length < StudioProject.maxUndo ? 'As it was opened' : '${StudioProject.maxUndo} steps ago';
    final options = <(Object?, String)>[
      if (p.canUndo) (#opened, first),
      if (kept.isNotEmpty) (kGroup, 'Kept versions'),
      for (final v in kept) (v, v.label),
      if (others.isNotEmpty) (kGroup, 'Other campaigns'),
      for (final f in others) (f, f.name),
      (kGroup, 'Elsewhere'),
      (#file, 'A campaign file...'),
    ];
    final i = await pickFrom(face, options, hint: 'Search a version');
    if (i == null || !mounted) return;
    try {
      switch (options[i].$1) {
        case final KeptVersion v:
          final doc = await w.versions.read(id, v);
          _version = v;
          w.compareWith(v.label, doc);
          _shown = w.comparison;
        case final CampaignFile f:
          w.compareWith(f.name, f.doc);
        case #file:
          final chosen = await StudioStorage.choose(what: 'Campaign', endings: const [CampaignCodec.ending, 'json', 'zip']);
          if (chosen.isNotEmpty) w.compareWith(chosen.first.name, KeptVersions.parse(p, chosen.first.bytes));
        default:
          w.compareWith(first, p.earlier(-1));
      }
    } on FormatException catch (e) {
      if (mounted) say(context, 'This version cannot be read: ${e.message}');
    }
  }

  Future<void> _goBack(Comparison c) async {
    final p = context.project;
    if (!await confirm(context, 'Go back to "${c.title.trim()}"? Every later change is taken back in one step, which can be undone.', action: 'Go back') || !mounted) return;
    p.replace(p.file, {...deepCopy(c.doc) as Json, 'id': p.file.id}, 'Back to an earlier version');
  }

  Future<void> _forget(KeptVersion v) async {
    final w = context.workspace;
    if (!await confirm(context, 'Forget the kept version "${v.label}"?', action: 'Forget')) return;
    await w.versions.forget(w.project.file.id, v);
    if (mounted) setState(() => _version = null);
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(listenable: context.workspace, builder: (context, _) => _panel(context));

  Widget _panel(BuildContext context) {
    final w = context.workspace;
    final p = context.project;
    final c = w.comparison;
    final version = identical(c, _shown) ? _version : null;
    final n = c?.found.length ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      ToolRow(height: 32, [
        const Text('Compared with', style: Type.label),
        const SizedBox(width: 4),
        SizedBox(width: 340, child: Builder(builder: (face) => ChoiceFace(c?.title ?? 'Choose a version', onPressed: _choose))),
        if (c != null) Padding(padding: const EdgeInsets.only(left: 8), child: Text(n == 0 ? 'No difference' : '$n ${n == 1 ? 'difference' : 'differences'}', style: Type.label)),
        const Spacer(),
        if (c != null)
          MenuButton('This version', entries: () => MenuEntry.widgets([
                MenuEntry('Open as a campaign of its own', icon: Icons.copy, run: () => p.addCampaign('${p.file.name} (${c.title.split(RegExp('[,.]')).first})', from: CampaignFile(c.doc))),
                if (!p.locked && n > 0) MenuEntry('Go back to it...', icon: Icons.settings_backup_restore, run: () => _goBack(c)),
                if (version != null) MenuEntry('Forget it...', icon: Icons.delete_outline, run: () => _forget(version)),
              ])),
        if (!p.locked) TextButton.icon(onPressed: () => keepVersion(context), icon: const Icon(Icons.bookmark_add_outlined, size: 15), label: const Text('Keep this version...')),
      ]),
      Expanded(child: c == null ? const Nothing(_what) : (n == 0 ? const Nothing('The campaign is the same') : _Differences(c))),
    ]);
  }

  static const String _what = 'Lists what has changed since an earlier version. The editor keeps one for every hour of work; "Keep this version" keeps one with a name.';
}

/// Takes a difference back, or all of its document. What would no longer work then is said before.
Future<void> _restore(BuildContext context, Difference d, {bool document = false}) async {
  final w = context.workspace;
  final what = document ? d.group : d.label;
  w.flush();
  final stamp = w.project.file.stamp;
  final plan = w.planRestore(d, document: document);
  if (plan.left.isNotEmpty) {
    return tell(context, '"$what" cannot be taken back alone', 'Nothing was changed. This would still differ:\n${plan.left.take(8).map((x) => '- ${x.group}: ${x.label}').join('\n')}');
  }
  if (plan.stay.isNotEmpty) {
    final more = plan.stay.length > 8 ? '\n- and ${plan.stay.length - 8} more' : '';
    final said = 'Records that were added or deleted stay as they are, because others name them by their number:\n\n'
        '${plan.stay.take(8).map((x) => '- ${x.label}: ${x.kind == DiffKind.added ? 'added' : 'deleted'}').join('\n')}$more';
    if (plan.stay.length == w.comparison!.found.where((x) => x.document == d.document).length) return tell(context, '"$what" cannot be taken back here', said);
    if (!await confirm(context, said, action: 'Take the rest back')) return;
    if (!context.mounted) return;
  }
  if (plan.broken.isNotEmpty) {
    final errors = [for (final f in plan.broken.take(6)) '- ${f.text}', if (plan.broken.length > 6) '- and ${plan.broken.length - 6} more'].join('\n');
    if (!await confirm(context, '"$what" needs something that is not there now, or something else needs what goes with it:\n\n$errors', action: 'Take it back anyway')) return;
  }
  if (!context.mounted || w.project.file.stamp != stamp) return;
  w.restore(plan, what);
  say(context, plan.stay.isEmpty ? '$what is as it was' : '$what is as it was, except for ${plan.stay.length} ${plan.stay.length == 1 ? 'record' : 'records'}');
}

class _Differences extends StatefulWidget {
  final Comparison c;
  const _Differences(this.c);

  @override
  State<_Differences> createState() => _DifferencesState();
}

class _DifferencesState extends State<_Differences> {
  Comparison get c => widget.c;

  /// The texts that are shown as a whole, by the ids of their differences.
  final Set<String> _open = {};

  static (IconData, Color, String) _look(DiffKind kind) => switch (kind) {
        DiffKind.added => (Icons.add, Tone.leaf, 'New'),
        DiffKind.removed => (Icons.remove, Tone.bad, 'Gone'),
        DiffKind.changed => (Icons.edit_outlined, Tone.sky, 'Changed'),
        DiffKind.moved => (Icons.swap_vert, Tone.sky, 'Moved'),
      };

  @override
  Widget build(BuildContext context) {
    // A title for each document, in the order they were found.
    final groups = <String, List<Difference>>{};
    for (final d in c.found) {
      (groups[d.document] ??= []).add(d);
    }
    final rows = <Object>[for (final g in groups.entries) ...[g.value, ...g.value]];
    final locked = context.project.locked;
    return ListView.builder(
      itemCount: rows.length,
      itemBuilder: (context, i) => switch (rows[i]) {
        final List<Difference> all => Container(
            height: 24,
            padding: const EdgeInsets.only(left: 10, right: 8),
            color: Tone.card,
            child: Row(children: [
              Expanded(child: Text.rich(TextSpan(children: [TextSpan(text: all.first.group, style: Type.body.copyWith(fontWeight: FontWeight.w500)), TextSpan(text: '   ${all.length}', style: Type.small)]), overflow: TextOverflow.ellipsis)),
              if (!locked && all.first.document.isNotEmpty && all.any((d) => d.restore != null))
                IconAction(Icons.settings_backup_restore, 'Make all of "${all.first.group}" as it was', () => _restore(context, all.first, document: true), size: 14),
            ]),
          ),
        final Difference d => _Row(
            d,
            selected: identical(d, c.shown),
            open: _open.contains(d.id),
            onOpen: () => setState(() => _open.remove(d.id) || _open.add(d.id)),
            onRestore: locked || d.restore == null ? null : () => _restore(context, d),
          ),
        _ => const SizedBox(),
      },
    );
  }
}

class _Row extends StatelessWidget {
  final Difference d;
  final bool selected;

  /// The whole texts stand below each other, with the words marked that differ.
  final bool open;
  final VoidCallback onOpen;
  final VoidCallback? onRestore;
  const _Row(this.d, {required this.selected, required this.open, required this.onOpen, required this.onRestore});

  static String _line(String text) => text.replaceAll(RegExp(r'\s+'), ' ');

  Widget _whole() {
    final (before, now) = wordDiff(d.before, d.now);
    Widget text(String label, List<WordPiece> pieces, Color mark) => Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          SizedBox(width: 60, child: Text(label, style: Type.small)),
          Expanded(
            child: SelectableText.rich(TextSpan(style: Type.body, children: [
              for (final piece in pieces) TextSpan(text: piece.text, style: piece.differs ? TextStyle(backgroundColor: mark.withAlpha(70)) : null),
            ])),
          ),
        ]);
    return Padding(
      padding: const EdgeInsets.fromLTRB(34, 2, 10, 8),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 4, children: [text('Before', before, Tone.bad), text('Now', now, Tone.leaf)]),
    );
  }

  @override
  Widget build(BuildContext context) {
    final (icon, color, word) = _DifferencesState._look(d.kind);
    final values = d.before.isNotEmpty || d.now.isNotEmpty;
    final long = d.kind == DiffKind.changed && (d.before.length > 60 || d.now.length > 60);
    Widget value(String text, Color color) => Flexible(child: Text(text.isEmpty ? '-' : _line(text), maxLines: 1, style: Type.body.copyWith(color: color), overflow: TextOverflow.ellipsis));
    return InkWell(
      canRequestFocus: false,
      onTap: () => context.workspace.showDifference(d),
      child: Container(
        color: selected ? Tone.chosen : null,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_head(icon, color, word, values, long, value), if (open && long) _whole()]),
      ),
    );
  }

  Widget _head(IconData icon, Color color, String word, bool values, bool long, Widget Function(String text, Color color) value) => Container(
        height: 24,
        padding: const EdgeInsets.only(left: 12, right: 8),
        child: Row(children: [
          Tooltip(message: word, child: Icon(icon, size: 14, color: color)),
          const SizedBox(width: 8),
          Expanded(flex: 2, child: Text(d.label, style: Type.body, overflow: TextOverflow.ellipsis)),
          const SizedBox(width: 12),
          Expanded(
            flex: 5,
            child: values
                ? Row(children: [
                    if (d.before.isNotEmpty) ...[
                      value(d.before, Tone.quiet),
                      const Padding(padding: EdgeInsets.symmetric(horizontal: 8), child: Icon(Icons.arrow_forward, size: 12, color: Tone.faint)),
                    ],
                    value(d.now, Tone.ink),
                  ])
                : Text(word, style: Type.label),
          ),
          if (long) IconAction(open ? Icons.unfold_less : Icons.unfold_more, open ? 'Close the text' : 'The whole text, with the words that differ', onOpen, size: 14),
          SizedBox(width: 26, child: onRestore == null ? null : IconAction(Icons.settings_backup_restore, 'Make it as it was', onRestore!, size: 14)),
        ]),
      );
}
