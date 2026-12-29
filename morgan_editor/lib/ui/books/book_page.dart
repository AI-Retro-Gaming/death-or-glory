import 'package:flutter/material.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'book_files.dart';
import 'book_preview.dart';
import 'book_state.dart';

export 'book_preview.dart' show BookInspector;
export 'book_state.dart' show BookState, BookText, BookView;

List<Widget> bookToolbar(BuildContext context, BookState state) {
  final (words, pages) = (BookEdits.wordsIn(state.current, english: state.workspace.english), state.pages.length);
  return [
    Segments(options: [for (final v in BookView.values) (v, v.label)], value: state.view, onChanged: (v) => state.update(() => state.view = v! as BookView)),
    if (state.view == BookView.write) ...[
      const SizedBox(width: 4),
      Segments(
          options: [for (final t in BookText.values) (t, t.label)],
          value: state.shown,
          onChanged: (v) => state.update(() {
                state.shown = v! as BookText;
                final w = state.workspace;
                if (state.shown != BookText.both) w.update(() => w.english = state.shown == BookText.english);
              })),
    ],
    const ToolGap(),
    AddButton('Chapter', icon: Icons.post_add, onPressed: state.addChapter),
    if (state.view == BookView.write) ...[
      AddButton('Text', icon: Icons.notes, onPressed: state.addText),
      MenuButton('Illustration', icon: Icons.image_outlined, tip: 'After the paragraph with the cursor', entries: () => [
            MenuItemButton(onPressed: () => chooseIllustration(context, state), child: const Text('A picture of the campaign or the game...')),
            MenuItemButton(onPressed: () => importIllustration(context, state), child: const Text('A PNG file...')),
          ]),
    ],
    const Spacer(),
    Text('$words ${words == 1 ? 'word' : 'words'}, $pages ${pages == 1 ? 'page' : 'pages'} in this chapter', style: Type.small),
    const SizedBox(width: 6),
  ];
}

/// The chapters. They can be dragged into another order.
class BookOutline extends StatelessWidget {
  final BookState state;
  const BookOutline(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final chapters = state.chapters;
    return ReorderableListView.builder(
      buildDefaultDragHandles: false,
      itemCount: chapters.length,
      onReorderItem: state.moveChapter,
      itemBuilder: (context, i) => ReorderableDragStartListener(key: ValueKey(i), index: i, child: _row(context, chapters, i)),
    );
  }

  Widget _row(BuildContext context, List<Json> chapters, int i) {
    final p = state.p;
    final from = chapters[i]['from'];
    final mission = from is num ? p.missionOf(from.toInt()) : null;
    final opens = switch (from) {
      null => '',
      kAfterVictory => ', opens after the campaign',
      _ => ', opens with mission ${mission == null ? '?' : p.numberOf(mission)}',
    };
    final pages = state.pagesOf(i).length;
    return ListRow(
      BookEdits.chapterLabel(chapters[i], i),
      detail: '$pages ${pages == 1 ? 'page' : 'pages'}$opens',
      lines: 2,
      height: 38,
      selected: i == state.chapter,
      onTap: () => state.show(i),
      menu: () => [
        MenuEntry('Move up', icon: Icons.arrow_upward, run: i == 0 ? null : () => state.moveChapter(i, i - 1)),
        MenuEntry('Move down', icon: Icons.arrow_downward, run: i == chapters.length - 1 ? null : () => state.moveChapter(i, i + 1)),
        null,
        MenuEntry('New chapter below', icon: Icons.post_add, run: state.addChapter),
        MenuEntry('Delete', icon: Icons.delete_outline, run: chapters.length == 1 ? null : () => _delete(context, i)),
      ],
    );
  }

  Future<void> _delete(BuildContext context, int i) async {
    final words = BookEdits.wordsIn(state.chapters[i]);
    if (words > 0 && !await confirm(context, 'Delete chapter ${BookEdits.chapterLabel(state.chapters[i], i)} with its $words words?')) return;
    state.p.removeChapter(state.key, i);
    state.show(i.clamp(0, state.chapters.length - 1));
  }
}

class BookBody extends StatelessWidget {
  final BookState state;
  const BookBody(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    if (state.chapters.isEmpty) return Nothing('The book has no chapter.', action: AddButton('Chapter', onPressed: state.addChapter));
    return state.view == BookView.pages ? BookPagesGrid(state) : _Manuscript(state);
  }
}

/// The open chapter to write in: its title, and below it texts and illustrations in their order.
class _Manuscript extends StatelessWidget {
  final BookState state;
  const _Manuscript(this.state);

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final rec = state.chapterRec;
    final languages = state.shown.languages;
    final parts = state.parts;
    void toTheEnd() {
      state.part = parts.length - 1;
      state.offset = 0;
    }

    return ListView(
      key: PageStorageKey('book/${state.key}/${state.chapter}'),
      padding: const EdgeInsets.fromLTRB(24, 18, 24, 60),
      children: [
        Center(
          child: ConstrainedBox(
            constraints: BoxConstraints(maxWidth: languages.length > 1 ? 1180 : 760),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(padding: const EdgeInsets.only(left: 10, bottom: 4), child: Text('Chapter ${state.chapter + 1}', style: Type.small)),
              Padding(
                padding: const EdgeInsets.only(right: 26),
                child: _Beside([
                  for (final english in languages)
                    _Prose(
                      key: ValueKey('${p.revision}/${rec.path}/title/$english'),
                      id: '${rec.path}/${english ? 'title_en' : 'title'}',
                      text: '${rec[english ? 'title_en' : 'title'] ?? ''}',
                      hint: english ? 'Title, as in German' : 'Title of the chapter',
                      english: english,
                      lone: languages.length == 1,
                      style: const TextStyle(fontSize: 19, color: Tone.ink, fontWeight: FontWeight.w500, height: 1.3),
                      onChanged: (v) => _write(rec, english ? 'title_en' : 'title', v),
                      onCursor: (_) => state.cursorAt(0, 0, english),
                    ),
                ]),
              ),
              const SizedBox(height: 14),
              for (final (i, part) in parts.indexed) _PartBlock(state, i, part, key: ValueKey('${rec.path}/$i')),
              Row(children: [
                  AddButton('Text', icon: Icons.notes, onPressed: () {
                    toTheEnd();
                    state.addText();
                  }),
                  AddButton('Illustration', icon: Icons.image_outlined, onPressed: () {
                    toTheEnd();
                    chooseIllustration(context, state);
                  }),
                ]),
            ]),
          ),
        ),
      ],
    );
  }
}

/// A part of a chapter stays a text while nothing is in it.
void _write(Rec rec, String field, String v) =>
    rec.change((r) => v.isEmpty && field != 'text' ? r.remove(field) : r[field] = v, merge: '${rec.path}/$field', name: 'Write');

/// The languages side by side, or below each other where there is no room.
class _Beside extends StatelessWidget {
  final List<Widget> children;
  const _Beside(this.children);

  @override
  Widget build(BuildContext context) => LayoutBuilder(
        builder: (context, room) => children.length == 1 || room.maxWidth < 560
            ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: children)
            : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 18, children: [for (final c in children) Expanded(child: c)]),
      );
}

/// A text or an illustration of a chapter. What can be done with it shows up below the pointer.
class _PartBlock extends StatefulWidget {
  final BookState state;
  final int index;
  final Json part;
  const _PartBlock(this.state, this.index, this.part, {super.key});

  @override
  State<_PartBlock> createState() => _PartBlockState();
}

class _PartBlockState extends State<_PartBlock> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final _PartBlock(:state, index: i, :part) = widget;
    final rec = state.chapterRec.at('parts', i);
    final chosen = state.part == i;
    final last = state.parts.length - 1;
    void move(int to) {
      state.chapterRec.move('parts', i, to);
      state.show(state.chapter, part: to);
    }

    return MouseRegion(
      onEnter: (_) => setState(() => _over = true),
      onExit: (_) => setState(() => _over = false),
      child: Container(
        margin: const EdgeInsets.only(bottom: 8),
        // The buttons need no room of their own below a short text.
        constraints: const BoxConstraints(minHeight: 74),
        decoration: BoxDecoration(border: Border(left: BorderSide(color: chosen ? Tone.sky : Colors.transparent, width: 2))),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (part.containsKey('picture')) _picture(context, rec),
              if (!part.containsKey('picture') || part.containsKey('text')) _text(p, rec),
            ]),
          ),
          SizedBox(
            width: 26,
            child: (_over || chosen)
                ? Column(children: [
                    IconAction(Icons.arrow_upward, 'Move up', i == 0 ? null : () => move(i - 1), size: 14),
                    IconAction(Icons.arrow_downward, 'Move down', i == last ? null : () => move(i + 1), size: 14),
                    IconAction(Icons.close, 'Delete', () {
                      state.chapterRec.removeAt('parts', i, name: part.containsKey('picture') ? 'Delete illustration' : 'Delete text');
                      state.show(state.chapter, part: i.clamp(0, last == 0 ? 0 : last - 1));
                    }, size: 14),
                  ])
                : null,
          ),
        ]),
      ),
    );
  }

  Widget _text(StudioProject p, Rec rec) {
    final _PartBlock(:state, index: i) = widget;
    final awaited = state.takesKeyboard(i);
    return _Beside([
      for (final (n, english) in state.shown.languages.indexed)
        _Prose(
          key: ValueKey('${p.revision}/${rec.path}/$english'),
          id: '${rec.path}/${english ? 'text_en' : 'text'}',
          text: '${rec[english ? 'text_en' : 'text'] ?? ''}',
          hint: english ? 'English, as in German while it is empty' : 'Write here. An empty line starts a new paragraph.',
          english: english,
          lone: state.shown.languages.length == 1,
          lines: 3,
          cursor: awaited && n == 0 ? state.offset : null,
          onChanged: (v) => _write(rec, english ? 'text_en' : 'text', v),
          onCursor: (at) => state.cursorAt(i, at, english),
        ),
    ]);
  }

  Widget _picture(BuildContext context, Rec rec) {
    final p = context.project;
    final state = widget.state;
    final screen = '${rec['picture']}';
    final id = PictureId.screen(screen);
    void look(bool english) => state.cursorAt(widget.index, -1, english);
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 4, 0, 4),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [
        Listener(
          onPointerDown: (_) => look(context.workspace.english),
          child: p.pictureExists(id)
              ? CutView(context.assets.screen(screen), scale: 0.75)
              : Container(
                  width: 240,
                  height: 180,
                  color: Tone.field,
                  alignment: Alignment.center,
                  child: Text('There is no picture "$screen"', style: Type.small.copyWith(color: Tone.bad), textAlign: TextAlign.center),
                ),
        ),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 5, children: [
            for (final english in state.shown.languages)
              Focus(
                canRequestFocus: false,
                skipTraversal: true,
                onFocusChange: (has) => has ? look(english) : null,
                child: TextBox(rec, english ? 'caption_en' : 'caption', 'Caption', lines: 2, tag: english ? 'EN' : 'DE', hint: english ? 'As in German' : 'Caption, none while it is empty'),
              ),
            Wrap(spacing: 4, children: [
                AddButton('Another picture', icon: Icons.image_search, onPressed: () async {
                  final chosen = await pickPicture(context, 'Illustration', context.screenChoices, now: screen, cell: 180);
                  if (chosen != null) rec.set('picture', chosen.value);
                }),
                if (p.pictureExists(id)) AddButton('Edit the picture', icon: Icons.edit_outlined, onPressed: () => context.workspace.open(DocRef.picture('$id'))),
              ]),
          ]),
        ),
      ]),
    );
  }
}

/// A text to write in: as long as it is, without a frame until it has the keyboard.
class _Prose extends StatefulWidget {
  /// The place of the text in the campaign, for the spotlight.
  final String id;
  final String text;
  final String hint;
  final bool english;

  /// It stands alone: the language need not be said.
  final bool lone;
  final int lines;
  final TextStyle style;
  final ValueChanged<String> onChanged;

  /// Hears the place of the cursor.
  final ValueChanged<int> onCursor;

  /// With a place it takes the keyboard at once, with the cursor there.
  final int? cursor;

  const _Prose({
    super.key,
    required this.id,
    required this.text,
    required this.hint,
    required this.english,
    required this.lone,
    required this.onChanged,
    required this.onCursor,
    this.lines = 1,
    this.style = const TextStyle(fontSize: 14, color: Tone.ink, height: 1.55),
    this.cursor,
  });

  @override
  State<_Prose> createState() => _ProseState();
}

class _ProseState extends State<_Prose> {
  late final _text = TextEditingController(text: widget.text);
  final _focus = FocusNode();
  int _at = -1;

  @override
  void initState() {
    super.initState();
    if (widget.cursor case final cursor?) {
      _text.selection = TextSelection.collapsed(offset: cursor.clamp(0, widget.text.length));
      WidgetsBinding.instance.addPostFrameCallback((_) => mounted ? _focus.requestFocus() : null);
    }
    _text.addListener(_moved);
    _focus.addListener(_moved);
  }

  @override
  void dispose() {
    _focus.dispose();
    _text.dispose();
    super.dispose();
  }

  void _moved() {
    final at = _focus.hasFocus ? _text.selection.extentOffset : -1;
    if (at == _at) return;
    _at = at;
    if (at < 0) return;
    // The campaign gets a typed letter a moment after the cursor has moved.
    WidgetsBinding.instance
      ..addPostFrameCallback((_) => mounted && _at == at ? widget.onCursor(at) : null)
      ..scheduleFrame();
  }

  @override
  Widget build(BuildContext context) {
    final problem = textProblem(context, _text.text);
    return Spotted(id: widget.id, child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (!widget.lone && widget.lines > 1) Padding(padding: const EdgeInsets.only(left: 10, bottom: 2), child: Text(widget.english ? 'EN' : 'DE', style: Type.small)),
      TextField(
        controller: _text,
        focusNode: _focus,
        minLines: widget.lines,
        maxLines: null,
        style: widget.style,
        onChanged: widget.onChanged,
        decoration: InputDecoration(
          hintText: widget.hint,
          hintStyle: widget.style.copyWith(color: Tone.quiet, fontWeight: FontWeight.w400),
          fillColor: Tone.card,
          contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        ),
      ),
      if (problem.isNotEmpty) Problem(problem, indent: 10),
    ]));
  }
}
