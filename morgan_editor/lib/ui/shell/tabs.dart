import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart' show ScrollCacheExtent;
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'documents.dart';

/// The open documents. They can be dragged into another order; the middle button closes one. The active one is always in
/// sight, and the list at the right names them all.
class DocTabs extends StatefulWidget {
  const DocTabs({super.key});

  static const double height = 30;

  @override
  State<DocTabs> createState() => _DocTabsState();
}

class _DocTabsState extends State<DocTabs> {
  final ScrollController _scroll = ScrollController();
  final Map<DocRef, GlobalKey> _keys = {};
  (DocRef, int, double)? _shown;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Moves the active tab into sight, when another one became active or the room has changed.
  void _reveal(DocRef active, int count, double room) {
    if (_shown == (active, count, room)) return;
    _shown = (active, count, room);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final tab = _keys[active]?.currentContext;
      if (tab == null || !tab.mounted) return;
      for (final edge in const [ScrollPositionAlignmentPolicy.keepVisibleAtEnd, ScrollPositionAlignmentPolicy.keepVisibleAtStart]) {
        Scrollable.ensureVisible(tab, alignmentPolicy: edge);
      }
      if (mounted) setState(() {});
    });
  }

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    _keys.removeWhere((ref, _) => !w.tabs.contains(ref));
    return Container(
      height: DocTabs.height,
      color: Tone.page,
      child: Row(children: [
        _further(-1),
        Expanded(
          child: LayoutBuilder(builder: (context, room) {
            _reveal(w.active, w.tabs.length, room.maxWidth);
            return NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? setState(() {}) : null);
                return false;
              },
              child: Listener(
                // The wheel moves the row of tabs.
                onPointerSignal: (e) {
                  if (e is PointerScrollEvent && _scroll.hasClients) {
                    _scroll.jumpTo((_scroll.offset + e.scrollDelta.dy + e.scrollDelta.dx).clamp(0, _scroll.position.maxScrollExtent));
                  }
                },
                child: ReorderableListView.builder(
                  scrollController: _scroll,
                  scrollDirection: Axis.horizontal,
                  // All of them are there, for the active one to be found.
                  scrollCacheExtent: const ScrollCacheExtent.pixels(20000),
                  buildDefaultDragHandles: false,
                  itemCount: w.tabs.length,
                  onReorderItem: w.moveTab,
                  itemBuilder: (context, i) => _tab(context, w, i),
                ),
              ),
            );
          }),
        ),
        _further(1),
        _All(w),
      ]),
    );
  }

  /// A step to the tabs that have no room.
  Widget _further(int step) => ListenableBuilder(
        listenable: _scroll,
        builder: (context, _) {
          if (!_scroll.hasClients || !_scroll.position.hasContentDimensions || _scroll.position.maxScrollExtent <= 0) return const SizedBox();
          final at = _scroll.position;
          final more = step < 0 ? at.pixels > 0 : at.pixels < at.maxScrollExtent;
          return IconAction(
            step < 0 ? Icons.chevron_left : Icons.chevron_right,
            step < 0 ? 'Tabs further left' : 'Tabs further right',
            more
                ? () => _scroll.animateTo((at.pixels + step * at.viewportDimension * 0.7).clamp(0, at.maxScrollExtent), duration: const Duration(milliseconds: 160), curve: Curves.easeOut)
                : null,
            size: 15,
          );
        },
      );

  Widget _tab(BuildContext context, Workspace w, int i) {
    final ref = w.tabs[i];
    final chosen = ref == w.active;
    return ReorderableDragStartListener(
      key: ValueKey(ref),
      index: i,
      child: Listener(
        key: _keys[ref] ??= GlobalKey(),
        onPointerDown: (e) => e.buttons == kMiddleMouseButton ? w.close(ref) : null,
        child: GestureDetector(
          onSecondaryTapUp: (e) => menuAt(context, e.globalPosition, [
            MenuEntry('Close', icon: Icons.close, run: () => w.close(ref)),
            MenuEntry('Close the others', run: w.tabs.length > 1 ? () => w.closeOthers(ref) : null),
          ]),
          child: InkWell(
            canRequestFocus: false,
            onTap: () => w.open(ref),
            child: Container(
              constraints: const BoxConstraints(maxWidth: 220),
              decoration: BoxDecoration(
                color: chosen ? Tone.card : null,
                border: Border(top: BorderSide(color: chosen ? Tone.leaf : Colors.transparent, width: 2), right: const BorderSide(color: Tone.line)),
              ),
              padding: const EdgeInsets.only(left: 10, right: 4),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Documents.iconOf(ref), size: 14, color: chosen ? Tone.sky : Tone.faint),
                const SizedBox(width: 6),
                Flexible(child: Text(w.titleOf(ref), style: Type.body.copyWith(color: chosen ? Tone.ink : Tone.quiet), overflow: TextOverflow.ellipsis)),
                IconAction(Icons.close, 'Close (Alt+W)', () => w.close(ref), size: 12),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

/// The list of all open documents.
class _All extends StatelessWidget {
  final Workspace w;
  const _All(this.w);

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: [
          for (final ref in w.tabs)
            MenuItemButton(
              leadingIcon: Icon(Documents.iconOf(ref), size: 16, color: ref == w.active ? Tone.sky : Tone.quiet),
              onPressed: () => w.open(ref),
              child: Text(w.titleOf(ref), style: TextStyle(color: ref == w.active ? Tone.sky : null)),
            ),
          const Divider(height: 7),
          MenuItemButton(onPressed: w.tabs.length > 1 ? () => w.closeOthers(w.active) : null, child: const Text('Close the others')),
        ],
        builder: (context, menu, _) => SizedBox(
          width: 28,
          child: IconAction(Icons.expand_more, 'Open documents', () => menu.isOpen ? menu.close() : menu.open(), size: 16),
        ),
      );
}
