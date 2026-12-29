import 'package:flutter/material.dart';
import 'fields.dart';
import 'popup.dart';
import 'theme.dart';

export 'popup.dart' show MenuEntry, menuAt;

/// One line of a tree or list: picture, name, a quiet word behind it, and marks at the right.
class ListRow extends StatefulWidget {
  final String title;
  final String detail;
  final Widget? leading;
  final IconData? icon;

  /// Stands at the right all the time.
  final Widget? trailing;

  /// Buttons that show up below the pointer.
  final List<Widget> actions;
  final bool selected;
  final bool faint;
  final double indent;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;
  final List<MenuEntry?> Function()? menu;

  /// For a line that has others below it: whether they are shown.
  final bool? open;
  final VoidCallback? onToggle;
  final double height;

  /// More than one: the detail stands below the title, or without a detail the title takes them all.
  final int lines;

  const ListRow(
    this.title, {
    super.key,
    this.detail = '',
    this.leading,
    this.icon,
    this.trailing,
    this.actions = const [],
    this.selected = false,
    this.faint = false,
    this.indent = 0,
    this.onTap,
    this.onDoubleTap,
    this.menu,
    this.open,
    this.onToggle,
    this.height = 25,
    this.lines = 1,
  });

  @override
  State<ListRow> createState() => _ListRowState();
}

class _ListRowState extends State<ListRow> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final colour = w.faint ? Tone.quiet : Tone.ink;
    // Quiet words must stay readable on the blue of a selection.
    final small = Type.small.copyWith(color: w.selected ? Tone.sky : null);
    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onDoubleTap: w.onDoubleTap,
        onSecondaryTapUp: w.menu == null
            ? null
            : (e) {
                w.onTap?.call();
                menuAt(context, e.globalPosition, w.menu!());
              },
        child: InkWell(
          onTap: w.onTap,
          canRequestFocus: false,
          child: Container(
            height: w.height,
            color: w.selected ? Tone.chosen : null,
            padding: EdgeInsets.only(left: 6 + w.indent, right: 4),
            child: Row(children: [
              if (w.open != null)
                GestureDetector(
                  onTap: w.onToggle,
                  child: Icon(w.open! ? Icons.expand_more : Icons.chevron_right, size: 15, color: Tone.quiet),
                ),
              if (w.icon != null) Padding(padding: const EdgeInsets.only(right: 6, left: 2), child: Icon(w.icon, size: 14, color: w.selected ? Tone.sky : Tone.quiet)),
              if (w.leading != null) Padding(padding: const EdgeInsets.only(right: 7), child: w.leading),
              Expanded(
                child: w.lines > 1 && w.detail.isNotEmpty
                    ? Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(w.title, style: Type.body.copyWith(color: colour), overflow: TextOverflow.ellipsis),
                        Text(w.detail, style: small, maxLines: w.lines - 1, overflow: TextOverflow.ellipsis),
                      ])
                    : Text.rich(
                        TextSpan(text: w.title, children: [if (w.detail.isNotEmpty) TextSpan(text: '  ${w.detail}', style: small)]),
                        style: Type.body.copyWith(color: colour),
                        maxLines: w.lines,
                        overflow: TextOverflow.ellipsis,
                      ),
              ),
              if (_over) ...w.actions,
              ?w.trailing,
            ]),
          ),
        ),
      ),
    );
  }
}

/// The title of a group of lines, with a button that adds one.
class GroupTitle extends StatelessWidget {
  final String title;
  final int? count;
  final List<Widget> actions;
  final String? help;
  const GroupTitle(this.title, {super.key, this.count, this.actions = const [], this.help});

  @override
  Widget build(BuildContext context) => Container(
        height: Dense.header,
        padding: const EdgeInsets.only(left: 10, right: 4),
        child: Row(children: [
          Expanded(
            child: Tooltip(
              message: help ?? '',
              child: Text.rich(
                TextSpan(text: title, children: [if (count != null) TextSpan(text: '  $count', style: Type.small)]),
                style: Type.small.copyWith(fontWeight: FontWeight.w500, color: Tone.quiet),
              ),
            ),
          ),
          ...actions,
        ]),
      );
}

/// The bar above a document or panel.
class ToolRow extends StatelessWidget {
  final List<Widget> children;
  final double height;
  final Color color;
  const ToolRow(this.children, {super.key, this.height = 36, this.color = Tone.card});

  @override
  Widget build(BuildContext context) => Container(
        height: height,
        decoration: BoxDecoration(color: color, border: const Border(bottom: BorderSide(color: Tone.line))),
        padding: const EdgeInsets.symmetric(horizontal: 8),
        // In a narrow window it can be moved sideways.
        child: LayoutBuilder(
          builder: (context, room) => SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: ConstrainedBox(
              constraints: BoxConstraints(minWidth: room.maxWidth),
              child: IntrinsicWidth(child: Row(spacing: 4, children: children)),
            ),
          ),
        ),
      );
}

/// A short line between groups of buttons.
class ToolGap extends StatelessWidget {
  const ToolGap({super.key});

  @override
  Widget build(BuildContext context) => Container(width: 1, height: 16, margin: const EdgeInsets.symmetric(horizontal: 4), color: Tone.line);
}

/// A button with a word that opens a menu below it; entries with a [Command.checked] stay open when chosen.
class MenuButton extends StatelessWidget {
  final String label;
  final IconData? icon;
  final List<Widget> Function() entries;
  final String? tip;
  final bool active;
  const MenuButton(this.label, {super.key, this.icon, required this.entries, this.tip, this.active = false});

  @override
  Widget build(BuildContext context) => MenuAnchor(
        menuChildren: entries(),
        builder: (context, menu, _) => Tooltip(
          message: tip ?? '',
          child: InkWell(
            canRequestFocus: false,
            borderRadius: BorderRadius.circular(4),
            onTap: () => menu.isOpen ? menu.close() : menu.open(),
            child: Container(
              height: Dense.row,
              padding: const EdgeInsets.symmetric(horizontal: 6),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                if (icon != null) Padding(padding: const EdgeInsets.only(right: 5), child: Icon(icon, size: 15, color: active ? Tone.sky : Tone.quiet)),
                Flexible(child: Text(label, style: Type.body.copyWith(color: active ? Tone.sky : null), overflow: TextOverflow.ellipsis)),
                const Icon(Icons.expand_more, size: 14, color: Tone.quiet),
              ]),
            ),
          ),
        ),
      );
}

/// What stands in an empty place: words, and what can be done about it.
class Nothing extends StatelessWidget {
  final String text;
  final Widget? action;
  const Nothing(this.text, {super.key, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: [Text(text, style: Type.label, textAlign: TextAlign.center), ?action]),
        ),
      );
}

/// The head of an inspector: what is chosen, and what can be done with it.
class InspectorHead extends StatelessWidget {
  final String title;
  final String detail;
  final Widget? leading;
  final List<Widget> actions;
  const InspectorHead(this.title, {super.key, this.detail = '', this.leading, this.actions = const []});

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.fromLTRB(12, 9, 6, 9),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Tone.line))),
        child: Row(children: [
          if (leading != null) Padding(padding: const EdgeInsets.only(right: 10), child: leading),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: Type.title.copyWith(fontSize: 13.5), maxLines: 2, overflow: TextOverflow.ellipsis),
              if (detail.isNotEmpty) Text(detail, style: Type.small, maxLines: 2, overflow: TextOverflow.ellipsis),
            ]),
          ),
          ...actions,
        ]),
      );
}

/// The sections of an inspector.
class InspectorBody extends StatelessWidget {
  final List<Widget> children;
  final double labelWidth;
  const InspectorBody({super.key, required this.children, this.labelWidth = 98});

  @override
  Widget build(BuildContext context) => FormScope(labelWidth: labelWidth, child: SingleChildScrollView(
          padding: const EdgeInsets.only(bottom: 24), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)));
}

/// "340 KB", "2.1 MB"
String sizeOf(int bytes) => bytes < 1 << 20 ? '${(bytes / 1024).ceil()} KB' : '${(bytes / (1 << 20)).toStringAsFixed(1)} MB';
