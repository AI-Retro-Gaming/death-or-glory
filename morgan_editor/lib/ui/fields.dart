import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'popup.dart';
import 'spotlight.dart';
import 'studio.dart';
import 'theme.dart';

export 'dialog_boxes.dart';
export 'popup.dart' show Options, kGroup, pickFrom;
export 'spotlight.dart' show Spotted;
export 'studio.dart';

/// What the game's font makes of a text, '' when it fits.
String textProblem(BuildContext context, String text, {TextRoom? room}) {
  final font = context.assets.font;
  final missing = font.missing(text);
  if (missing.isNotEmpty) return 'The font has no  $missing';
  if (room == null || font.glyphs.isEmpty) return '';
  final lines = font.wrap(text, room.width).length;
  return lines > room.lines ? '$lines lines, the window has room for ${room.lines}' : '';
}

// ------------------------------------------------------------------ layout

/// Width of the labels of a form; an inspector has narrow ones, a page wide ones.
class FormScope extends InheritedWidget {
  final double labelWidth;
  const FormScope({super.key, required this.labelWidth, required super.child});

  static double of(BuildContext context) => context.dependOnInheritedWidgetOfExactType<FormScope>()?.labelWidth ?? 104;

  @override
  bool updateShouldNotify(FormScope old) => old.labelWidth != labelWidth;
}

/// One property: its label at the left, its control beside it.
class PropRow extends StatelessWidget {
  final String label;
  final Widget child;
  final String? help;
  final String problem;

  /// The place of the value in the campaign, for the [Spotlight].
  final String? id;
  const PropRow(this.label, {super.key, required this.child, this.help, this.problem = '', this.id});

  @override
  Widget build(BuildContext context) {
    final name = Row(children: [
      Flexible(child: Text(label, style: Type.label)),
      if ((help ?? '').isNotEmpty) const Padding(padding: EdgeInsets.only(left: 4), child: Icon(Icons.info_outline, size: 11, color: Tone.faint)),
    ]);
    final row = Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: FormScope.of(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: Dense.row),
            alignment: Alignment.centerLeft,
            padding: const EdgeInsets.only(right: 8),
            child: (help ?? '').isEmpty ? name : Tooltip(message: help, child: name),
          ),
        ),
        Expanded(child: child),
      ]),
      if (problem.isNotEmpty) Problem(problem, indent: FormScope.of(context)),
    ]);
    return id == null ? row : Spotted(id: id!, child: row);
  }
}

/// What is wrong with a value, below it.
class Problem extends StatelessWidget {
  final String text;
  final double indent;
  const Problem(this.text, {super.key, this.indent = 0});

  @override
  Widget build(BuildContext context) => Padding(
        padding: EdgeInsets.only(left: indent, top: 2),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 1, right: 4), child: Icon(Icons.warning_amber, size: 12, color: Tone.warn)),
          Expanded(child: Text(text, style: Type.small.copyWith(color: Tone.warn))),
        ]),
      );
}

/// A titled group of properties that can be folded away; it stays as it was left while the window is open.
class Section extends StatefulWidget {
  final String title;
  final String? help;
  final List<Widget> children;
  final Widget? action;

  /// Folded away until somebody opens it; the title can carry a [summary] of what is inside.
  final bool closed;
  final String summary;

  const Section(this.title, {super.key, this.help, this.action, this.closed = false, this.summary = '', required this.children});

  @override
  State<Section> createState() => _SectionState();
}

class _SectionState extends State<Section> implements Foldable {
  bool? _open;
  Spotlight? _spotlight;
  String get _id => 'section/${widget.title}';

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _spotlight ??= context.workspace.spotlight..addFold(this);
  }

  @override
  void dispose() {
    _spotlight?.removeFold(this);
    super.dispose();
  }

  @override
  bool get isOpen => _open ?? !widget.closed;

  @override
  void unfold(bool open) => setState(() => _open = open);

  @override
  bool holds(BuildContext context) {
    var inside = false;
    context.visitAncestorElements((e) => !(inside = identical(e, this.context)));
    return inside;
  }

  @override
  Widget build(BuildContext context) {
    final w = widget;
    final open = _open ??= PageStorage.maybeOf(context)?.readState(context, identifier: _id) as bool? ?? !w.closed;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InkWell(
        onTap: () => setState(() {
          _open = !open;
          PageStorage.maybeOf(context)?.writeState(context, !open, identifier: _id);
        }),
        child: SizedBox(
          height: Dense.header,
          child: Row(children: [
            const SizedBox(width: 4),
            Icon(open ? Icons.expand_more : Icons.chevron_right, size: 16, color: Tone.quiet),
            const SizedBox(width: 2),
            Text(w.title, style: Type.strong),
            const SizedBox(width: 8),
            Expanded(child: Text(open ? '' : w.summary, style: Type.small, overflow: TextOverflow.ellipsis)),
            if (w.help != null) Tooltip(message: w.help, child: const Icon(Icons.info_outline, size: 13, color: Tone.faint)),
            if (open) ?w.action,
            const SizedBox(width: 6),
          ]),
        ),
      ),
      if (open) Padding(padding: const EdgeInsets.fromLTRB(12, 2, 12, 12), child: Rows(w.children)),
      const Divider(),
    ]);
  }
}

/// Properties below each other.
class Rows extends StatelessWidget {
  final List<Widget> children;
  const Rows(this.children, {super.key});

  @override
  Widget build(BuildContext context) =>
      Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Dense.gap, children: children);
}

/// The sections of a page: one column that is no wider than can be read well.
class PageBody extends StatelessWidget {
  final List<Widget> children;
  final double width;
  final double labelWidth;
  const PageBody({super.key, required this.children, this.width = 860, this.labelWidth = 190});

  @override
  Widget build(BuildContext context) => FormScope(
        labelWidth: labelWidth,
        // All of it is there, for a field to be found.
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            for (final child in children)
              Align(
                alignment: Alignment.topLeft,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  child: ConstrainedBox(constraints: BoxConstraints(maxWidth: width), child: child),
                ),
              ),
          ]),
        ),
      );
}

/// Words about something in a form.
class Note extends StatelessWidget {
  final String text;
  final Color color;
  const Note(this.text, {super.key, this.color = Tone.quiet});

  @override
  Widget build(BuildContext context) =>
      Padding(padding: const EdgeInsets.symmetric(vertical: 2), child: Text(text, style: Type.small.copyWith(color: color)));
}

/// A small button with a picture.
class IconAction extends StatelessWidget {
  final IconData icon;
  final String tip;
  final VoidCallback? onPressed;
  final bool active;
  final double size;
  const IconAction(this.icon, this.tip, this.onPressed, {super.key, this.active = false, this.size = 16});

  @override
  Widget build(BuildContext context) => Tooltip(
        message: tip,
        child: InkWell(
          borderRadius: BorderRadius.circular(4),
          onTap: onPressed,
          child: Container(
            width: size + 10,
            height: size + 10,
            decoration: BoxDecoration(color: active ? Tone.chosen : null, borderRadius: BorderRadius.circular(4)),
            child: Icon(icon, size: size, color: onPressed == null ? Tone.faint.withAlpha(110) : (active ? Tone.sky : Tone.ink)),
          ),
        ),
      );
}

/// Entry of a list in a form, with buttons to move, copy and remove it.
class EntryCard extends StatelessWidget {
  final String title;
  final List<Widget> children;
  final VoidCallback? onUp;
  final VoidCallback? onDown;
  final VoidCallback? onCopy;
  final VoidCallback? onRemove;

  const EntryCard({super.key, required this.title, required this.children, this.onUp, this.onDown, this.onCopy, this.onRemove});

  /// Entry [index] of the list [field] of a record.
  factory EntryCard.of(Rec rec, String field, int index, {Key? key, required String title, required List<Widget> children, bool sortable = true}) {
    final last = rec.list(field).length - 1;
    return EntryCard(
      key: key,
      title: title,
      onUp: sortable && index > 0 ? () => rec.move(field, index, index - 1) : null,
      onDown: sortable && index < last ? () => rec.move(field, index, index + 1) : null,
      onRemove: () => rec.removeAt(field, index),
      children: children,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.only(left: 10),
      decoration: const BoxDecoration(border: Border(left: BorderSide(color: Tone.line, width: 2))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(title, style: Type.strong)),
          if (onUp != null) IconAction(Icons.arrow_upward, 'Move up', onUp, size: 14),
          if (onDown != null) IconAction(Icons.arrow_downward, 'Move down', onDown, size: 14),
          if (onCopy != null) IconAction(Icons.copy, 'Duplicate', onCopy, size: 14),
          if (onRemove != null) IconAction(Icons.close, 'Remove', onRemove, size: 14),
        ]),
        if (children.isNotEmpty) Rows(children),
      ]),
    );
  }
}

// ------------------------------------------------------------------- texts

/// A text bound to a value; the building block of the other text fields.
class BoundText extends StatelessWidget {
  final String id;
  final String label;
  final String value;
  final ValueChanged<String> onChanged;
  final int lines;
  final String? help;
  final String problem;
  final bool enabled;
  final List<TextInputFormatter> formatters;

  /// Stands in the field while it is empty.
  final String? hint;

  /// Only the field, with this small word in front of it ("DE", "EN"), for a row that has the label already.
  final String? tag;

  /// For what counts only once Enter is pressed.
  final ValueChanged<String>? onSubmitted;

  const BoundText({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.lines = 1,
    this.help,
    this.problem = '',
    this.enabled = true,
    this.formatters = const [],
    this.hint,
    this.tag,
    this.onSubmitted,
  });

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final field = TextFormField(
      // A new key starts the field anew with what an undo or another selection brings.
      key: ValueKey('${p.revision}/$id'),
      initialValue: value,
      readOnly: !enabled,
      minLines: lines,
      maxLines: lines == 1 ? 1 : lines + 6,
      inputFormatters: formatters,
      style: Type.body,
      onChanged: onChanged,
      onFieldSubmitted: onSubmitted,
      decoration: InputDecoration(
        hintText: hint,
        prefixIcon: tag == null || lines > 1 ? null : Center(widthFactor: 1, heightFactor: 1, child: Text('  $tag ', style: Type.small)),
      ),
    );
    if (tag == null) return PropRow(label, id: id, help: help, problem: problem, child: field);
    return Spotted(
      id: id,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        if (lines > 1) Text(tag!, style: Type.small),
        field,
        if (problem.isNotEmpty) Problem(problem),
      ]),
    );
  }
}

/// A text of a record.
class TextBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final int lines;
  final String? help;
  final String? hint;
  final TextRoom? room;

  /// False for texts the player never sees: any character will do.
  final bool shown;

  /// Another value that belongs to the old text only and goes with it.
  final String? drops;
  final String? tag;

  const TextBox(this.rec, this.field, this.label,
      {super.key, this.lines = 1, this.help, this.hint, this.room, this.shown = true, this.drops, this.tag});

  @override
  Widget build(BuildContext context) {
    final text = '${rec[field] ?? ''}';
    return BoundText(
      id: '${rec.path}/$field',
      label: label,
      value: text,
      lines: lines,
      help: help,
      hint: hint,
      tag: tag,
      problem: shown ? textProblem(context, text, room: room) : '',
      onChanged: (v) => rec.change((r) {
        v.isEmpty ? r.remove(field) : r[field] = v;
        r.remove(drops);
      }, merge: '${rec.path}/$field'),
    );
  }
}

/// The German and the English form of something: side by side where there is room, else below each other.
class BothLanguages extends StatelessWidget {
  final String label;
  final String? help;
  final Widget german;
  final Widget english;

  /// Hears which language is typed, for a preview that shows it.
  final ValueChanged<bool>? onFocus;
  const BothLanguages(this.label, {super.key, required this.german, required this.english, this.help, this.onFocus});

  Widget _heard(Widget field, bool english) => onFocus == null
      ? field
      : Focus(canRequestFocus: false, skipTraversal: true, onFocusChange: (has) => has ? onFocus!(english) : null, child: field);

  @override
  Widget build(BuildContext context) => PropRow(
        label,
        help: help,
        child: LayoutBuilder(
          builder: (context, room) => room.maxWidth >= 420
              ? Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [Expanded(child: _heard(german, false)), Expanded(child: _heard(english, true))])
              : Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 3, children: [_heard(german, false), _heard(english, true)]),
        ),
      );
}

/// A German text and, under the same name with "_en", the English one.
class TextPair extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final int lines;
  final TextRoom? room;
  final String? help;
  final String? drops;
  final ValueChanged<bool>? onFocus;

  const TextPair(this.rec, this.field, this.label, {super.key, this.lines = 1, this.room, this.help, this.drops, this.onFocus});

  @override
  Widget build(BuildContext context) => BothLanguages(
        label,
        help: help,
        onFocus: onFocus,
        german: TextBox(rec, field, label, lines: lines, room: room, drops: drops, tag: 'DE'),
        english: TextBox(rec, '${field}_en', '$label, English', lines: lines, room: room, tag: 'EN', hint: 'As in German'),
      );
}

/// A name of a table or leader; its English form is kept in the campaign's list of translations.
class NamePair extends StatefulWidget {
  final Rec rec;
  final String field;
  final String label;

  const NamePair(this.rec, this.field, this.label, {super.key});

  @override
  State<NamePair> createState() => _NamePairState();
}

class _NamePairState extends State<NamePair> {
  /// The name and its own English one before the typing, what is typed so far, and the name that has the English
  /// one for now.
  String _start = '';
  String _english = '';
  String? _typed;
  String? _carrier;
  int _revision = -1;

  /// A renamed thing keeps its English name. Names passed on the way, and those that others have, keep theirs.
  void _rename(String v) => widget.rec.change((r) {
        final p = widget.rec.project;
        final name = '${r[widget.field] ?? ''}';
        if (_typed != name || _revision != p.revision) {
          _revision = p.revision;
          _start = name;
          _english = '${mapOf(p.doc['translations'])[name] ?? ''}';
          _carrier = null;
        }
        _typed = r[widget.field] = v;
        if (_english.isEmpty) return;
        final own = p.doc.putIfAbsent('translations', () => <String, dynamic>{}) as Json;
        own.remove(_carrier);
        _carrier = null;
        v == _start || p.isNamed(_start) ? own[_start] = _english : own.remove(_start);
        if (v.isNotEmpty && p.english(v).isEmpty) {
          own[v] = _english;
          _carrier = v;
        }
        if (own.isEmpty) p.doc.remove('translations');
      }, merge: '${widget.rec.path}/${widget.field}');

  @override
  Widget build(BuildContext context) {
    final NamePair(:rec, :field, :label) = widget;
    final p = rec.project;
    final name = '${rec[field] ?? ''}';
    return BothLanguages(
      label,
      german: BoundText(
        id: '${rec.path}/$field',
        label: label,
        tag: 'DE',
        value: name,
        problem: textProblem(context, name),
        onChanged: _rename,
      ),
      english: BoundText(
        id: '${rec.path}/$field/en',
        label: '$label, English',
        tag: 'EN',
        value: p.english(name),
        enabled: name.isNotEmpty,
        hint: name.isEmpty ? null : 'As in German',
        problem: textProblem(context, p.english(name)),
        onChanged: (v) => p.edit(() {
          _typed = null;
          final own = p.doc.putIfAbsent('translations', () => <String, dynamic>{}) as Json;
          v.isEmpty ? own.remove(name) : own[name] = v;
          if (own.isEmpty) p.doc.remove('translations');
        }, merge: '${rec.path}/$field/en'),
      ),
    );
  }
}

// ----------------------------------------------------------------- numbers

/// Whole numbers beside each other, each with its label above it.
class Numbers extends InheritedWidget {
  Numbers({super.key, required List<Widget> children}) : super(child: Wrap(spacing: 6, runSpacing: 6, children: children));

  static bool _inside(BuildContext context) => context.dependOnInheritedWidgetOfExactType<Numbers>() != null;

  @override
  bool updateShouldNotify(Numbers old) => false;
}

/// A whole number. What is no number or out of range is not taken over; the up and down keys count.
class NumberBox extends StatefulWidget {
  final String id;
  final String label;
  final int? value;
  final int min;
  final int max;
  final ValueChanged<int?> onChanged;
  final String? help;

  /// The field can be left empty; [empty] says what that means.
  final String? empty;

  /// Only the field, for a row or table that has the label already; the pointer shows [help], or else the label.
  final bool bare;

  /// Hears whether something is in the field that was not taken over, for a dialog that must not go on with it.
  final ValueChanged<bool>? onWrong;

  /// Takes the keyboard at once, with the whole number selected.
  final bool autofocus;

  /// Sees every key first: in a table some go from cell to cell.
  final KeyEventResult Function(KeyEvent e)? onKey;

  const NumberBox.of({
    super.key,
    required this.id,
    required this.label,
    required this.value,
    required this.onChanged,
    this.min = 0,
    this.max = 999,
    this.help,
    this.empty,
    this.bare = false,
    this.onWrong,
    this.autofocus = false,
    this.onKey,
  });

  /// A number of a record; [fallback] is the game's value when there is none.
  NumberBox(Rec rec, String field, String label, {Key? key, int min = 0, int max = 999, int? fallback = 0, String? help, String? empty, bool bare = false,
      ValueChanged<bool>? onWrong, bool autofocus = false, KeyEventResult Function(KeyEvent e)? onKey})
      : this.of(
          key: key,
          id: '${rec.path}/$field',
          label: label,
          value: rec.has(field) ? intOf(rec[field]) : (empty == null ? fallback : null),
          min: min,
          max: max,
          help: help,
          empty: empty,
          bare: bare,
          onWrong: onWrong,
          autofocus: autofocus,
          onKey: onKey,
          onChanged: (v) => rec.set(field, v, typing: true),
        );

  @override
  State<NumberBox> createState() => _NumberBoxState();
}

class _NumberBoxState extends State<NumberBox> {
  final _text = TextEditingController();
  final _focus = FocusNode();
  Object? _shown;
  bool _wrong = false;

  @override
  void initState() {
    super.initState();
    _text.text = '${widget.value ?? ''}';
    if (!widget.autofocus) return;
    _focus.requestFocus();
    _text.selection = TextSelection(baseOffset: 0, extentOffset: _text.text.length);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _take(String text) {
    final w = widget;
    final v = int.tryParse(text);
    final ok = text.isEmpty ? w.empty != null : v != null && v >= w.min && v <= w.max;
    if (_wrong == ok) w.onWrong?.call(!ok);
    setState(() => _wrong = !ok);
    if (ok) w.onChanged(v);
  }

  KeyEventResult _count(FocusNode _, KeyEvent e) {
    final seen = widget.onKey?.call(e) ?? KeyEventResult.ignored;
    if (seen != KeyEventResult.ignored) return seen;
    final by = switch (e.logicalKey) { LogicalKeyboardKey.arrowUp => 1, LogicalKeyboardKey.arrowDown => -1, _ => 0 };
    if (by == 0) return KeyEventResult.ignored;
    if (e is! KeyUpEvent) {
      final v = '${((int.tryParse(_text.text) ?? widget.value ?? 0) + by).clamp(widget.min, widget.max)}';
      _text.value = TextEditingValue(text: v, selection: TextSelection.collapsed(offset: v.length));
      _take(v);
    }
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final w = widget;
    final key = '${p.revision}/${w.id}';
    // The value can also change elsewhere, by dragging something on the map.
    if (_shown != key || (!_focus.hasFocus && !_wrong && _text.text != '${w.value ?? ''}')) {
      _shown = key;
      _wrong = false;
      if (_text.text != '${w.value ?? ''}') _text.text = '${w.value ?? ''}';
    }
    final small = Numbers._inside(context) || w.bare;
    final field = Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _count,
      child: TextFormField(
        controller: _text,
        focusNode: _focus,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.allow(RegExp('[-0-9]'))],
        style: Type.body,
        textAlign: small ? TextAlign.center : TextAlign.start,
        onChanged: _take,
        decoration: InputDecoration(
          hintText: w.empty,
          fillColor: _wrong ? const Color(0xFF4A2521) : null,
          contentPadding: EdgeInsets.symmetric(horizontal: small ? 3 : 8, vertical: 7),
        ),
      ),
    );
    final range = _wrong ? '${w.min} to ${w.max}' : '';
    if (w.bare) return Spotted(id: w.id, child: Tooltip(message: _wrong ? range : w.help ?? w.label, child: field));
    if (small) {
      final column = SizedBox(
        width: 62,
        child: Column(children: [
          Text(w.label, style: Type.small, overflow: TextOverflow.ellipsis),
          const SizedBox(height: 2),
          field,
          if (_wrong) Text(range, style: Type.small.copyWith(color: Tone.warn)),
        ]),
      );
      return Spotted(id: w.id, child: Tooltip(message: [w.label, ?w.help].join('\n'), child: column));
    }
    return PropRow(w.label, id: w.id, help: w.help, problem: range, child: Align(alignment: Alignment.centerLeft, child: SizedBox(width: 110, child: field)));
  }
}

// ----------------------------------------------------------------- choices

/// A line that is cut off where the room ends; only then the pointer shows all of it.
class CutText extends StatelessWidget {
  final String text;
  final TextStyle style;
  const CutText(this.text, {super.key, this.style = Type.body});

  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, room) {
        final line = TextPainter(text: TextSpan(text: text, style: DefaultTextStyle.of(context).style.merge(style)), textDirection: TextDirection.ltr, maxLines: 1)
          ..layout(maxWidth: room.maxWidth);
        final cut = line.didExceedMaxLines;
        line.dispose();
        return Tooltip(message: cut ? text : '', child: Text(text, style: style, maxLines: 1, overflow: TextOverflow.ellipsis));
      });
}

/// The face of a choice: its value and an arrow; [onPressed] gets the context the list opens at.
class ChoiceFace extends StatelessWidget {
  final String text;
  final Widget? leading;
  final void Function(BuildContext context)? onPressed;
  const ChoiceFace(this.text, {super.key, this.leading, required this.onPressed});

  @override
  Widget build(BuildContext context) => Material(
        color: Tone.field,
        borderRadius: BorderRadius.circular(4),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed == null ? null : () => onPressed!(context),
          child: Container(
            constraints: const BoxConstraints(minHeight: Dense.row),
            padding: const EdgeInsets.only(left: 8, right: 4),
            child: Row(children: [
              if (leading != null) Padding(padding: const EdgeInsets.only(right: 8, top: 3, bottom: 3), child: leading),
              Expanded(child: CutText(text)),
              if (onPressed != null) const Icon(Icons.expand_more, size: 15, color: Tone.quiet),
            ]),
          ),
        ),
      );
}

/// One of several values.
class ChoiceBox extends StatelessWidget {
  final String label;
  final Object? value;
  final Options options;
  final ValueChanged<Object?> onChanged;
  final String? help;
  final Widget? trailing;

  /// The place of the value in the campaign, for the [Spotlight].
  final String? id;

  const ChoiceBox.of({super.key, this.id, required this.label, required this.value, required this.options, required this.onChanged, this.help, this.trailing});

  /// A value of a record. [none] adds a choice that leaves the value out; otherwise a missing one is shown as
  /// [fallback].
  ChoiceBox(Rec rec, String field, String label, Options options,
      {Key? key, Object? fallback, String? none, String? help, bool rebuild = false, Widget? trailing})
      : this.of(
          key: key,
          id: '${rec.path}/$field',
          label: label,
          value: rec[field] ?? fallback,
          options: [if (none != null) (null, none), ...options],
          help: help,
          trailing: trailing,
          onChanged: (v) => rec.set(field, v, rebuild: rebuild),
        );

  @override
  Widget build(BuildContext context) {
    // A value the list does not have stays visible.
    final now = options.indexWhere((o) => o.$1 == value);
    final face = ChoiceFace(
      now >= 0 ? options[now].$2 : (value == null ? '' : '$value (missing)'),
      onPressed: (face) async {
        final i = await pickFrom(face, options, now: now < 0 ? null : now);
        if (i != null && i != now) onChanged(options[i].$1);
      },
    );
    return PropRow(label, id: id, help: help, child: trailing == null ? face : Row(children: [Expanded(child: face), trailing!]));
  }
}

/// Yes or no. The value [byDefault] is left out of the file.
class SwitchBox extends StatelessWidget {
  final String label;
  final bool value;
  final ValueChanged<bool> onChanged;
  final String? help;

  const SwitchBox.of({super.key, required this.label, required this.value, required this.onChanged, this.help});

  SwitchBox(Rec rec, String field, String label, {Key? key, bool byDefault = false, String? help, bool keep = false})
      : this.of(
          key: key,
          label: label,
          value: (rec[field] ?? byDefault) == true,
          help: help,
          onChanged: (v) => rec.set(field, v == byDefault && !keep ? null : v),
        );

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: help ?? '',
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: () => onChanged(!value),
        child: Container(
          constraints: const BoxConstraints(minHeight: Dense.row),
          child: Row(children: [
            Checkbox(value: value, onChanged: (v) => onChanged(v!)),
            const SizedBox(width: 6),
            Expanded(child: Text(label, style: Type.body, maxLines: 2, overflow: TextOverflow.ellipsis)),
          ]),
        ),
      ),
    );
  }
}

/// A button that adds something to a form.
class AddButton extends StatelessWidget {
  final String label;
  final VoidCallback? onPressed;
  final IconData icon;
  const AddButton(this.label, {super.key, required this.onPressed, this.icon = Icons.add});

  @override
  Widget build(BuildContext context) => QuietButton(label, icon, onPressed == null ? null : (_) => onPressed!());
}

/// A button without a frame, for what belongs to the things beside it.
class QuietButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final void Function(BuildContext context)? onPressed;
  const QuietButton(this.label, this.icon, this.onPressed, {super.key});

  @override
  Widget build(BuildContext context) {
    final colour = onPressed == null ? Tone.faint : Tone.leafText;
    return Align(
      alignment: Alignment.centerLeft,
      widthFactor: 1,
      heightFactor: 1,
      child: InkWell(
        borderRadius: BorderRadius.circular(4),
        onTap: onPressed == null ? null : () => onPressed!(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 14, color: colour),
            const SizedBox(width: 5),
            Flexible(child: Text(label, style: Type.body.copyWith(color: colour), overflow: TextOverflow.ellipsis)),
          ]),
        ),
      ),
    );
  }
}

/// A button that opens a list of things to add.
class AddMenu extends StatelessWidget {
  final String label;
  final Options options;
  final ValueChanged<Object?> onSelected;
  const AddMenu(this.label, {super.key, required this.options, required this.onSelected});

  @override
  Widget build(BuildContext context) => QuietButton(
        label,
        Icons.add,
        options.isEmpty
            ? null
            : (button) async {
                final i = await pickFrom(button, options);
                if (i != null) onSelected(options[i].$1);
              },
      );
}

/// Several values out of a list, as chips that can be removed.
class ManyBox extends StatelessWidget {
  final String label;
  final List<Object?> values;
  final Options options;
  final ValueChanged<List<Object?>> onChanged;

  /// Says how the values are called when they are not in the options.
  final String Function(Object? value)? nameOf;
  final String? help;
  final int max;

  /// The place of the values in the campaign, for the [Spotlight].
  final String? id;

  const ManyBox({
    super.key,
    this.id,
    required this.label,
    required this.values,
    required this.options,
    required this.onChanged,
    this.nameOf,
    this.help,
    this.max = 99,
  });

  @override
  Widget build(BuildContext context) {
    String name(Object? v) => nameOf?.call(v) ?? options.where((o) => o.$1 == v).firstOrNull?.$2 ?? '$v';
    return PropRow(
      label,
      id: id,
      help: help,
      child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final (i, v) in values.indexed) Tag(name(v), onRemove: () => onChanged([...values]..removeAt(i))),
        if (values.length < max)
          AddMenu('Add', options: options.where((o) => !values.contains(o.$1)).toList(), onSelected: (v) => onChanged([...values, v])),
      ]),
    );
  }
}

/// A small label for one of several values.
class Tag extends StatelessWidget {
  final String text;
  final VoidCallback? onRemove;
  final VoidCallback? onTap;
  final Widget? leading;
  const Tag(this.text, {super.key, this.onRemove, this.onTap, this.leading});

  @override
  Widget build(BuildContext context) => Material(
        color: Tone.field,
        borderRadius: BorderRadius.circular(4),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(4),
          child: Container(
            constraints: const BoxConstraints(minHeight: Dense.row, maxWidth: 260),
            padding: EdgeInsets.only(left: 7, right: onRemove == null ? 7 : 2),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              if (leading != null) Padding(padding: const EdgeInsets.only(right: 5), child: leading),
              Flexible(child: Text(text, style: Type.body, overflow: TextOverflow.ellipsis)),
              if (onRemove != null)
                Tooltip(
                  message: 'Remove',
                  child: InkWell(onTap: onRemove, child: const Padding(padding: EdgeInsets.all(3), child: Icon(Icons.close, size: 13, color: Tone.quiet))),
                ),
            ]),
          ),
        ),
      );
}

/// A few values beside each other of which one is chosen.
class Segments extends StatelessWidget {
  final Options options;
  final Object? value;
  final ValueChanged<Object?> onChanged;
  const Segments({super.key, required this.options, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(color: Tone.field, borderRadius: BorderRadius.circular(4)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          for (final (v, label) in options)
            InkWell(
              borderRadius: BorderRadius.circular(4),
              onTap: () => onChanged(v),
              child: Container(
                height: Dense.row,
                padding: const EdgeInsets.symmetric(horizontal: 10),
                alignment: Alignment.center,
                decoration: BoxDecoration(color: v == value ? Tone.chosen : null, borderRadius: BorderRadius.circular(4)),
                child: Text(label, style: Type.body.copyWith(color: v == value ? Tone.sky : Tone.quiet)),
              ),
            ),
        ]),
      );
}
