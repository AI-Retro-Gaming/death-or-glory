import 'dart:math' as math;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../fields.dart';
import '../pictures.dart';
import '../theme.dart';
import 'database_page.dart';

/// The records of a table below each other. A click on a heading sorts them, one on a number edits it; Tab, Enter and
/// the arrows go from cell to cell, and a block of a spreadsheet can be pasted. Number, picture and name stay in sight
/// when the columns are moved. Green values differ from the original.
class DatabaseGrid extends StatelessWidget {
  final DbState state;
  const DatabaseGrid(this.state, {super.key});

  static const double row = 30;
  static const double _number = 40;
  static const double _picture = 36;
  static const double _name = 150;

  /// Width of the columns that stay.
  static const double frozen = _number + _picture + _name;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final t = state.table;
    final records = recordsOf(t.key, p.table(t.key));
    final rows = state.shown;
    final width = frozen + t.columns.fold(0.0, (w, c) => w + c.width) + 12;
    return LayoutBuilder(
      builder: (context, room) => Scrollbar(
        controller: state.across,
        child: SingleChildScrollView(
          controller: state.across,
          scrollDirection: Axis.horizontal,
          child: SizedBox(
            width: math.max(width, room.maxWidth),
            height: room.maxHeight,
            child: Column(children: [
              Container(
                height: 28,
                decoration: const BoxDecoration(color: Tone.bar, border: Border(bottom: BorderSide(color: Tone.line))),
                child: _split(
                  Tone.bar,
                  [_head('No.', -2, _number), const SizedBox(width: _picture), _head('Name', -1, _name)],
                  [for (final (i, c) in t.columns.indexed) _head(c.label, i, c.width, help: c.help, middle: c.words == null)],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  controller: state.scroll,
                  itemExtent: row,
                  itemCount: rows.length,
                  itemBuilder: (context, k) => _line(context, rows[k], records),
                ),
              ),
            ]),
          ),
        ),
      ),
    );
  }

  /// A row whose first cells do not move with the others.
  Widget _split(Color color, List<Widget> stay, List<Widget> move) => Stack(fit: StackFit.expand, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [const SizedBox(width: frozen), ...move]),
        ListenableBuilder(
          listenable: state.across,
          builder: (context, cells) {
            final by = state.across.hasClients ? math.max(0.0, state.across.offset) : 0.0;
            return Positioned(
              left: by,
              top: 0,
              bottom: 0,
              width: frozen,
              child: DecoratedBox(
                decoration: BoxDecoration(color: color, border: Border(right: BorderSide(color: by > 0 ? Tone.faint : Colors.transparent))),
                child: cells,
              ),
            );
          },
          child: Row(children: stay),
        ),
      ]);

  Widget _head(String label, int column, double width, {String? help, bool middle = false}) => Tooltip(
        message: help ?? '',
        child: InkWell(
          canRequestFocus: false,
          onTap: () => state.sortBy(column),
          child: Container(
            width: width,
            color: column >= 0 && column == state.column ? Tone.chosen : null,
            padding: const EdgeInsets.only(left: 6),
            child: Row(mainAxisAlignment: middle ? MainAxisAlignment.center : MainAxisAlignment.start, children: [
              Flexible(child: Text(label, style: Type.small.copyWith(fontWeight: FontWeight.w500), overflow: TextOverflow.ellipsis)),
              if (state.sort == column) Icon(state.down ? Icons.arrow_drop_down : Icons.arrow_drop_up, size: 14, color: Tone.sky),
            ]),
          ),
        ),
      );

  Widget _line(BuildContext context, int i, List<dynamic> records) {
    final p = context.project;
    final t = state.table;
    final r = records[i] as Json;
    final original = p.originalRecord(t.key, i);
    final own = p.isOwnRecord(t.key, i);
    final chosen = i == state.selected;
    return GestureDetector(
      onTapDown: (_) => state.select(i),
      child: Container(
        decoration: BoxDecoration(color: chosen ? Tone.chosen : null, border: const Border(bottom: BorderSide(color: Color(0xFF222527)))),
        child: _split(
          chosen ? Tone.chosen : Tone.page,
          [
            SizedBox(width: _number, child: Padding(padding: const EdgeInsets.only(left: 6), child: Text('$i', style: Type.small))),
            SizedBox(width: _picture, child: t.picture == null ? null : Center(child: CutBox(t.picture!(context.assets, r, i), size: 24))),
            SizedBox(
              width: _name,
              child: Padding(
                padding: const EdgeInsets.only(left: 6, right: 6),
                child: Row(children: [
                  Flexible(child: CutText(t.nameOf(p, i), style: Type.body.copyWith(fontWeight: FontWeight.w500))),
                  if (own)
                    Padding(
                      padding: const EdgeInsets.only(left: 6),
                      child: Tooltip(message: original == null ? 'Added record' : 'Changed', child: Icon(original == null ? Icons.add_circle : Icons.circle, size: 7, color: Tone.leafText)),
                    ),
                ]),
              ),
            ),
          ],
          [for (final (k, c) in t.columns.indexed) _cell(context, i, k, c, r, original, chosen)],
        ),
      ),
    );
  }

  Widget _cell(BuildContext context, int i, int k, DbColumn c, Json r, Object? original, bool chosen) {
    final p = context.project;
    final value = c.of(p, r);
    final before = c.of(p, original);
    final differs = original != null && '$before' != '$value';
    final number = c.words == null;
    if (number && chosen && state.column == k) {
      final (rec, field) = state.cell(i, k);
      return Container(
        width: c.width,
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 1),
        alignment: Alignment.center,
        child: NumberBox(rec, field, c.label,
            key: ValueKey((i, k)), help: differs ? 'Original: $before' : '', min: c.min, max: c.max, bare: true, autofocus: true, onWrong: (now) => state.wrong = now, onKey: (e) => _key(context, e)),
      );
    }
    final text = Text('${value ?? ''}', style: Type.body.copyWith(color: differs || number ? Tone.ink : Tone.quiet), overflow: TextOverflow.ellipsis);
    final marked = state.inBlock(i, k);
    final box = number
          ? Container(
              margin: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
              alignment: Alignment.center,
              decoration: BoxDecoration(color: marked ? Tone.sky.withValues(alpha: 0.28) : (chosen ? Tone.field : null), borderRadius: BorderRadius.circular(3)),
              child: text,
            )
          : Container(padding: const EdgeInsets.symmetric(horizontal: 6), alignment: Alignment.centerLeft, child: text);
    final shown = Tooltip(
      message: differs ? 'Original: $before' : ('$value'.length > c.width / 7 ? '$value' : ''),
      child: differs ? CustomPaint(foregroundPainter: const _ChangedCorner(), child: box) : box,
    );
    if (!number) return SizedBox(width: c.width, child: shown);
    return SizedBox(
      width: c.width,
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => state.edit(i, k, extend: HardwareKeyboard.instance.isShiftPressed),
        child: MouseRegion(cursor: SystemMouseCursors.text, child: shown),
      ),
    );
  }

  /// The keys of the cell that is edited; the others are those of its text.
  KeyEventResult _key(BuildContext context, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    final keys = HardwareKeyboard.instance;
    final shift = keys.isShiftPressed;
    if (keys.isControlPressed) {
      if (e.logicalKey == LogicalKeyboardKey.keyV) {
        _paste(context);
        return KeyEventResult.handled;
      }
      if (e.logicalKey == LogicalKeyboardKey.keyC && state.corner != null) {
        Clipboard.setData(ClipboardData(text: state.copied()));
        return KeyEventResult.handled;
      }
      return KeyEventResult.ignored;
    }
    switch (e.logicalKey) {
      case LogicalKeyboardKey.tab:
        state.step(shift ? -1 : 1, 0);
      case LogicalKeyboardKey.enter || LogicalKeyboardKey.numpadEnter:
        state.step(0, shift ? -1 : 1);
      case LogicalKeyboardKey.arrowDown || LogicalKeyboardKey.arrowUp when shift:
        final rows = state.shown;
        final (record, col) = state.corner ?? (state.selected, state.column!);
        final to = rows.indexOf(record) + (e.logicalKey == LogicalKeyboardKey.arrowDown ? 1 : -1);
        if (to >= 0 && to < rows.length) state.edit(rows[to], col, extend: true);
      case LogicalKeyboardKey.arrowDown:
        state.step(0, 1);
      case LogicalKeyboardKey.arrowUp:
        state.step(0, -1);
      case LogicalKeyboardKey.escape:
        state.leaveCell();
      case _:
        return KeyEventResult.ignored;
    }
    return KeyEventResult.handled;
  }

  Future<void> _paste(BuildContext context) async {
    String? text;
    try {
      text = (await Clipboard.getData(Clipboard.kTextPlain))?.text;
    } on Object {
      // The browser asks the user, who can say no.
    }
    if (!context.mounted) return;
    if (text == null || text.trim().isEmpty) return say(context, 'There is no text to paste');
    final wrong = state.pasteNumbers(text);
    if (wrong.isEmpty) return;
    await tell(context, 'Nothing was pasted', [...wrong.take(10), if (wrong.length > 10) 'and ${wrong.length - 10} more'].join('\n'));
  }
}

/// The green corner of a value that is not the original one.
class _ChangedCorner extends CustomPainter {
  const _ChangedCorner();

  @override
  void paint(Canvas canvas, Size size) => canvas.drawPath(
      Path()
        ..addPolygon([Offset(size.width - 7, 3), Offset(size.width - 2, 3), Offset(size.width - 2, 8)], true),
      Paint()..color = Tone.leaf);

  @override
  bool shouldRepaint(_ChangedCorner old) => false;
}
