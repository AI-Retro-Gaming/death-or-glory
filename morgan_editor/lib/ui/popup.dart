import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'theme.dart';

/// Options of a choice: value and label. With [kGroup] as its value an entry is the title of those that follow.
typedef Options = List<(Object?, String)>;

const Object kGroup = #group;

/// Lists with more entries than this can be searched.
const int _searchFrom = 14;

/// Opens a list below the widget of [anchor]; returns the place of the chosen entry in [options], null if none was
/// chosen. Typing filters a long list; the arrow keys and Enter choose.
Future<int?> pickFrom(BuildContext anchor, Options options, {int? now, String hint = 'Search'}) {
  final box = anchor.findRenderObject()! as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: Navigator.of(anchor).context.findRenderObject()) & box.size;
  return showGeneralDialog<int>(
    context: anchor,
    barrierDismissible: true,
    barrierLabel: 'Close the list',
    barrierColor: Colors.transparent,
    transitionDuration: Duration.zero,
    pageBuilder: (context, _, _) => CustomSingleChildLayout(
      delegate: _Below(rect),
      child: _PopupList(options: options, now: now, hint: hint, width: rect.width),
    ),
  );
}

class _Below extends SingleChildLayoutDelegate {
  final Rect anchor;
  const _Below(this.anchor);

  @override
  BoxConstraints getConstraintsForChild(BoxConstraints c) => BoxConstraints.loose(Size(c.maxWidth - 16, (c.maxHeight - 16).clamp(0, 440)));

  @override
  Offset getPositionForChild(Size size, Size child) {
    final below = anchor.bottom + 2 + child.height <= size.height - 8;
    final above = anchor.top - 2 - child.height;
    return Offset(
      anchor.left.clamp(8, (size.width - child.width - 8).clamp(8, double.infinity)),
      below || above < 8 ? (anchor.bottom + 2).clamp(8, (size.height - child.height - 8).clamp(8, double.infinity)) : above,
    );
  }

  @override
  bool shouldRelayout(_Below old) => old.anchor != anchor;
}

class _PopupList extends StatefulWidget {
  final Options options;
  final int? now;
  final String hint;
  final double width;
  const _PopupList({required this.options, required this.now, required this.hint, required this.width});

  @override
  State<_PopupList> createState() => _PopupListState();
}

class _PopupListState extends State<_PopupList> {
  static const double _height = 26;
  late final ScrollController _scroll;
  late List<int> _shown = [for (var i = 0; i < widget.options.length; i++) i];
  late int _marked = widget.now ?? -1;

  @override
  void initState() {
    super.initState();
    _scroll = ScrollController(initialScrollOffset: ((_marked - 5) * _height).clamp(0, double.infinity));
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  bool _isGroup(int i) => widget.options[i].$1 == kGroup;

  void _filter(String text) => setState(() {
        final words = text.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
        _shown = [
          for (final (i, o) in widget.options.indexed)
            if (words.isEmpty || (!_isGroup(i) && words.every(o.$2.toLowerCase().contains))) i,
        ];
        _marked = _shown.where((i) => !_isGroup(i)).firstOrNull ?? -1;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });

  void _step(int by) {
    final at = _shown.indexOf(_marked);
    for (var k = at + by; k >= 0 && k < _shown.length; k += by) {
      if (_isGroup(_shown[k])) continue;
      setState(() => _marked = _shown[k]);
      final (top, view) = (k * _height, _scroll.position.viewportDimension);
      if (top < _scroll.offset) _scroll.jumpTo(top);
      if (top + _height > _scroll.offset + view) _scroll.jumpTo(top + _height - view);
      return;
    }
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    switch (e.logicalKey) {
      case LogicalKeyboardKey.arrowDown:
        _step(1);
      case LogicalKeyboardKey.arrowUp:
        _step(-1);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        if (_marked >= 0) Navigator.pop(context, _marked);
      default:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final search = widget.options.length > _searchFrom;
    final longest = widget.options.fold(0, (n, o) => o.$2.length > n ? o.$2.length : n);
    return Material(
      color: Tone.bar,
      elevation: 8,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5), side: const BorderSide(color: Tone.line)),
      clipBehavior: Clip.antiAlias,
      child: SizedBox(
        width: (longest * 7.0 + 44).clamp(widget.width.clamp(120, 560), 560),
        child: Focus(
          onKeyEvent: _key,
          autofocus: !search,
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (search)
              Padding(
                padding: const EdgeInsets.all(5),
                child: TextField(
                  autofocus: true,
                  style: Type.body,
                  decoration: InputDecoration(prefixIcon: const Icon(Icons.search, size: 15), hintText: widget.hint),
                  onChanged: _filter,
                ),
              ),
            Flexible(
              child: ListView.builder(
                controller: _scroll,
                shrinkWrap: true,
                padding: const EdgeInsets.symmetric(vertical: 3),
                itemExtent: _height,
                itemCount: _shown.length,
                itemBuilder: (context, k) => _row(_shown[k]),
              ),
            ),
          ]),
        ),
      ),
    );
  }

  Widget _row(int i) {
    final label = widget.options[i].$2;
    if (_isGroup(i)) {
      return Container(alignment: Alignment.bottomLeft, padding: const EdgeInsets.fromLTRB(10, 0, 10, 3), child: Text(label, style: Type.small));
    }
    return InkWell(
      onTap: () => Navigator.pop(context, i),
      child: Container(
        color: i == _marked ? Tone.chosen : null,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(children: [
          Expanded(child: Text(label, style: Type.body, overflow: TextOverflow.ellipsis)),
          if (i == widget.now) const Icon(Icons.check, size: 14, color: Tone.leafText),
        ]),
      ),
    );
  }
}

/// An entry of a menu that opens with the right button; null is a line between entries. One with [more] opens those beside it.
class MenuEntry {
  final String label;
  final IconData? icon;

  /// Stands in place of the icon.
  final Widget? picture;

  /// A quiet word at the right.
  final String detail;
  final VoidCallback? run;
  final List<MenuEntry> more;
  const MenuEntry(this.label, {this.icon, this.picture, this.detail = '', this.run, this.more = const []});

  static List<Widget> widgets(List<MenuEntry?> entries) => [
        for (final e in entries)
          if (e == null) const Divider(height: 7) else e._widget(),
      ];

  Widget _widget() {
    final leading = SizedBox(width: 20, child: picture ?? (icon == null ? null : Icon(icon, size: 16, color: more.isEmpty && run == null ? Tone.faint : Tone.quiet)));
    if (more.isNotEmpty) return SubmenuButton(leadingIcon: leading, menuChildren: widgets(more), child: Text(label));
    return MenuItemButton(
      leadingIcon: leading,
      trailingIcon: detail.isEmpty ? null : Padding(padding: const EdgeInsets.only(left: 20), child: Text(detail, style: Type.small)),
      onPressed: run,
      child: Text(label),
    );
  }
}

/// Opens a menu at a place of the window, for a click with the right button.
Future<void> menuAt(BuildContext context, Offset at, List<MenuEntry?> entries) => showGeneralDialog<void>(
      context: context,
      barrierColor: Colors.transparent,
      transitionDuration: Duration.zero,
      pageBuilder: (_, _, _) => _PointerMenu(at, entries),
    );

class _PointerMenu extends StatefulWidget {
  final Offset at;
  final List<MenuEntry?> entries;
  const _PointerMenu(this.at, this.entries);

  @override
  State<_PointerMenu> createState() => _PointerMenuState();
}

class _PointerMenuState extends State<_PointerMenu> {
  final _menu = MenuController();
  final _here = GlobalKey();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _menu.open(position: (_here.currentContext!.findRenderObject()! as RenderBox).globalToLocal(widget.at));
    });
  }

  void _leave() {
    if (mounted && (ModalRoute.of(context)?.isCurrent ?? false)) Navigator.pop(context);
  }

  @override
  Widget build(BuildContext context) => CallbackShortcuts(
        bindings: {const SingleActivator(LogicalKeyboardKey.escape): _menu.close},
        child: MenuAnchor(
          controller: _menu,
          onClose: _leave,
          menuChildren: MenuEntry.widgets(widget.entries),
          child: Focus(
            autofocus: true,
            // A click beside the menu only closes it.
            child: Listener(key: _here, behavior: HitTestBehavior.opaque, onPointerDown: (_) => _menu.close(), child: const SizedBox.expand()),
          ),
        ),
      );
}
