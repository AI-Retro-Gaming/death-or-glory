import 'dart:async';
import 'package:flutter/material.dart';
import 'studio.dart';
import 'theme.dart';

/// Leads to one field of the open document: it opens the section the field is in, scrolls to it, gives it the keyboard
/// and marks it for a moment.
class Spotlight {
  static const int _frames = 5;

  final Set<_SpottedState> _fields = {};
  final Set<Foldable> _folds = {};

  /// Counts the calls, so a newer one ends the search of an older one.
  int _call = 0;

  void addFold(Foldable fold) => _folds.add(fold);
  void removeFold(Foldable fold) => _folds.remove(fold);

  /// Shows the field whose id ends with [field]; what a path like "who/2" cannot find is looked for as "who". [reveal]
  /// is called once if the document does not show it, to open what may hide it.
  void show(String field, {VoidCallback? reveal}) {
    final call = ++_call;
    if (field.isEmpty) return;
    final opened = <Foldable>{};
    var left = _frames;
    void seek() {
      if (call != _call) return;
      final found = _find(field);
      if (found == null && left-- > 0) {
        // It can stand in a section that is folded away.
        for (final fold in [..._folds]) {
          if (!fold.isOpen && opened.add(fold)) fold.unfold(true);
        }
        if (left == _frames - 3) reveal?.call();
        return _afterFrame(seek);
      }
      for (final fold in opened) {
        if (_folds.contains(fold) && (found == null || !fold.holds(found.context))) fold.unfold(false);
      }
      if (found != null) _afterFrame(() => found.light());
    }

    _afterFrame(seek);
  }

  static void _afterFrame(VoidCallback run) => WidgetsBinding.instance
    ..addPostFrameCallback((_) => run())
    ..ensureVisualUpdate();

  _SpottedState? _find(String field) {
    final steps = field.split('/');
    for (var n = steps.length; n > 0; n--) {
      final end = steps.take(n).join('/');
      // Several can have the name; the one that stands first in the document is meant.
      final found = _fields.where((f) => f.mounted && (f.widget.id == end || f.widget.id.endsWith('/$end'))).toList();
      if (found.isNotEmpty) return found.first;
    }
    return null;
  }
}

/// Something that can be folded away.
abstract interface class Foldable {
  bool get isOpen;

  /// Opens or closes it without remembering it.
  void unfold(bool open);
  bool holds(BuildContext context);
}

/// A field the [Spotlight] can lead to, by its [id].
class Spotted extends StatefulWidget {
  final String id;
  final Widget child;
  const Spotted({super.key, required this.id, required this.child});

  @override
  State<Spotted> createState() => _SpottedState();
}

class _SpottedState extends State<Spotted> {
  static const Duration _time = Duration(milliseconds: 1500);

  final FocusNode _node = FocusNode(canRequestFocus: false, skipTraversal: true, debugLabel: 'spotted');
  Spotlight? _spotlight;
  Timer? _timer;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final now = context.workspace.spotlight;
    if (identical(now, _spotlight)) return;
    _spotlight?._fields.remove(this);
    _spotlight = now.._fields.add(this);
  }

  @override
  void dispose() {
    _spotlight?._fields.remove(this);
    _timer?.cancel();
    _node.dispose();
    super.dispose();
  }

  void light() {
    if (!mounted) return;
    Scrollable.ensureVisible(context, alignment: 0.3, duration: const Duration(milliseconds: 180));
    _node.traversalDescendants.firstOrNull?.requestFocus();
    _timer?.cancel();
    setState(() => _timer = Timer(_time, () => mounted ? setState(() => _timer = null) : null));
  }

  @override
  Widget build(BuildContext context) => Focus(
        focusNode: _node,
        child: AnimatedContainer(
          duration: Duration(milliseconds: _timer == null ? 400 : 60),
          foregroundDecoration: BoxDecoration(
            color: _timer == null ? Tone.sky.withAlpha(0) : Tone.sky.withAlpha(28),
            border: Border.all(color: _timer == null ? Tone.sky.withAlpha(0) : Tone.sky, width: 1.5),
            borderRadius: BorderRadius.circular(4),
          ),
          child: widget.child,
        ),
      );
}
