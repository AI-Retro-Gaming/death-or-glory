import 'package:flutter/material.dart';
import '../fields.dart';
import '../theme.dart';
import 'documents.dart';
import 'explorer.dart';
import 'splitter.dart';

/// The campaign above, what the open document consists of below. Each half can be folded away, and the line between them
/// moved; every kind of document remembers it. The campaign has its title also when nothing is below, so its rows stay in place
/// from one document to the next.
class LeftPanel extends StatelessWidget {
  final DocParts parts;
  const LeftPanel(this.parts, {super.key});

  static const double _least = 110;

  /// Keeps what is folded and scrolled in the campaign while documents with and without a lower half take turns.
  static final _explorer = GlobalKey();

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    final outline = parts.outline;
    final kind = w.active.kind;
    final split = w.splitOf(kind);
    return ColoredBox(
      color: Tone.card,
      child: outline == null
          ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              const _Fold('Project', true, null),
              // ignore: prefer_const_constructors, a const one would not follow the open document
              Expanded(child: Explorer(key: _explorer)),
            ])
          : LayoutBuilder(builder: (context, room) {
              final both = split.project && split.outline;
              final below = (room.maxHeight * split.share).clamp(_least, (room.maxHeight - _least).clamp(_least, double.infinity)).toDouble();
              final lower = KeyedSubtree(key: ValueKey((identityHashCode(context.project.file), w.active)), child: outline);
              return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                _Fold('Project', split.project, () => w.split(kind, (s) {
                      s.project = !s.project;
                      if (!s.project) s.outline = true;
                    })),
                // ignore: prefer_const_constructors, as above
                if (split.project) Expanded(child: Explorer(key: _explorer)),
                if (both)
                  Splitter(upright: false, onMove: (d) => w.split(kind, (s) => s.share = ((below - d) / room.maxHeight).clamp(0.1, 0.9)))
                else
                  const Divider(height: 1),
                if (both)
                  SizedBox(height: below, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [_outlineFold(w, kind, split), Expanded(child: lower)]))
                else ...[
                  _outlineFold(w, kind, split),
                  if (split.outline) Expanded(child: lower),
                ],
              ]);
            }),
    );
  }

  Widget _outlineFold(Workspace w, DocKind kind, PanelSplit split) => _Fold(parts.outlineTitle, split.outline, () => w.split(kind, (s) {
        s.outline = !s.outline;
        if (!s.outline) s.project = true;
      }));
}

/// The title of a half; a click folds it away or shows it again. Without [onToggle] it is only a title.
class _Fold extends StatelessWidget {
  final String title;
  final bool open;
  final VoidCallback? onToggle;
  const _Fold(this.title, this.open, this.onToggle);

  @override
  Widget build(BuildContext context) => Tooltip(
        message: onToggle == null ? '' : (open ? 'Fold away' : 'Show'),
        waitDuration: const Duration(milliseconds: 800),
        child: InkWell(
          canRequestFocus: false,
          onTap: onToggle,
          child: SizedBox(
            height: 26,
            child: Row(children: [
              const SizedBox(width: 4),
              if (onToggle == null) const SizedBox(width: 15) else Icon(open ? Icons.expand_more : Icons.chevron_right, size: 15, color: Tone.quiet),
              const SizedBox(width: 3),
              Expanded(child: Text(title, style: Type.small.copyWith(fontWeight: FontWeight.w500, color: Tone.quiet), overflow: TextOverflow.ellipsis)),
            ]),
          ),
        ),
      );
}
