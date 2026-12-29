import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../dialogue/dialogues_page.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'book_state.dart';

/// A page of a book as the game shows it (BookWindow.gd).
class BookPageView extends StatelessWidget {
  final BookPage page;
  final String number;
  final double scale;
  const BookPageView(this.page, {super.key, this.number = '', this.scale = 1});

  @override
  Widget build(BuildContext context) => CustomPaint(size: Size(320 * scale, 240 * scale), painter: _PagePainter(this, context.assets));
}

class _PagePainter extends CustomPainter {
  final BookPageView view;
  final GameAssets assets;
  _PagePainter(this.view, this.assets);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    canvas.scale(size.width / 320, size.height / 240);
    final page = view.page;
    final smooth = size.width < 320;
    paintCut(canvas, assets.screen(page.picture ?? 'parchment'), const Rect.fromLTWH(0, 0, 320, 240), smooth: smooth);
    void centred(String text, double y, String ink) => paintLine(canvas, assets, text, 160, y, centred: true, ink: ink, smooth: smooth);
    if (page.picture != null) {
      if (page.caption.isEmpty) return;
      final lines = assets.font.wrap(page.caption, BookPages.captionWidth);
      final top = 234 - BookPages.line * lines.length;
      canvas.drawRect(Rect.fromLTRB(0, top - 4, 320, 240), Paint()..color = const Color(0xB8000000));
      for (final (i, line) in lines.indexed) {
        centred(line, top + BookPages.line * i, 'blue');
      }
      return;
    }
    if (page.title.isNotEmpty) centred(page.title, BookPages.top - 2, 'red');
    for (final (y, line) in page.lines) {
      paintLine(canvas, assets, line, BookPages.left, y, ink: 'ink', smooth: smooth);
    }
    centred(view.number, BookPages.bottom + 2, 'ink');
  }

  @override
  bool shouldRepaint(_PagePainter old) => true;
}

/// All pages of the book, chapter by chapter; a double click writes on at that place.
class BookPagesGrid extends StatefulWidget {
  final BookState state;
  const BookPagesGrid(this.state, {super.key});

  @override
  State<BookPagesGrid> createState() => _BookPagesGridState();
}

class _BookPagesGridState extends State<BookPagesGrid> {
  BookState get state => widget.state;

  /// The title of the open chapter, and the chapter the pages were last scrolled to.
  final GlobalKey _title = GlobalKey();
  int? _shown = 0;

  /// The pages follow a chapter that is chosen elsewhere.
  void _follow() {
    if (_shown == state.chapter) return;
    _shown = state.chapter;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (_title.currentContext case final title?) Scrollable.ensureVisible(title);
    });
  }

  @override
  Widget build(BuildContext context) {
    _follow();
    final cover = state.rec['cover'];
    return CustomScrollView(slivers: [
      if (cover != null)
        SliverPadding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 0),
          sliver: SliverToBoxAdapter(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
              const Text('Cover', style: Type.strong),
              CutView(context.assets.screen('$cover'), scale: previewScale(context, 320, 320, most: 1)),
            ]),
          ),
        ),
      for (final (i, c) in state.chapters.indexed) ...[
        SliverToBoxAdapter(child: Padding(key: i == state.chapter ? _title : null, padding: const EdgeInsets.fromLTRB(14, 14, 14, 6), child: Text(BookEdits.chapterLabel(c, i), style: Type.strong))),
        SliverPadding(
          padding: const EdgeInsets.symmetric(horizontal: 14),
          sliver: SliverLayoutBuilder(builder: (context, room) {
            final pages = state.pagesOf(i);
            const gap = 10.0;
            final scale = previewScale(context, room.crossAxisExtent, 320, most: 1);
            final width = 320 * scale;
            final count = ((room.crossAxisExtent + gap) / (width + gap)).floor().clamp(1, 12);
            return SliverPadding(
              padding: EdgeInsets.only(right: math.max(0, room.crossAxisExtent - count * (width + gap) + gap)),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(crossAxisCount: count, mainAxisExtent: 240 * scale, mainAxisSpacing: gap, crossAxisSpacing: gap),
                itemCount: pages.length,
                itemBuilder: (context, k) => _tile(i, k, pages, scale),
              ),
            );
          }),
        ),
      ],
      const SliverToBoxAdapter(child: SizedBox(height: 20)),
    ]);
  }

  Widget _tile(int chapter, int k, List<BookPage> pages, double scale) {
    final chosen = chapter == state.chapter && k == state.page;
    return Tooltip(
      message: 'Double click: write here',
      child: GestureDetector(
        onDoubleTap: () => state.writeAt(chapter, pages[k]),
        child: InkWell(
          canRequestFocus: false,
          onTap: () {
            _shown = chapter;
            if (chapter != state.chapter) state.show(chapter);
            state.turnTo(k);
          },
          child: Container(
            foregroundDecoration: BoxDecoration(border: Border.all(color: chosen ? Tone.sky : Tone.line, width: chosen ? 2 : 1)),
            child: BookPageView(pages[k], number: '${k + 1} / ${pages.length}', scale: scale),
          ),
        ),
      ),
    );
  }
}

/// The page the cursor is on, and what belongs to the chapter and the book.
class BookInspector extends StatelessWidget {
  final BookState state;
  const BookInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final w = context.workspace;
    final rec = state.rec;
    return InspectorBody(children: [
      if (state.chapters.isNotEmpty) ...[
        Section('In the game', children: [
          LayoutBuilder(builder: (context, room) {
            final pages = state.pages;
            final number = '${state.page + 1} / ${pages.length}';
            return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 5, children: [
              Row(children: [
                Segments(options: const [(false, 'German'), (true, 'English')], value: w.english, onChanged: (v) => w.update(() => w.english = v! as bool)),
                const Spacer(),
                IconAction(Icons.chevron_left, 'Previous page (Ctrl+PgUp)', state.canTurnBack ? () => state.turnTo(state.page - 1) : null),
                Text(number, style: Type.small),
                IconAction(Icons.chevron_right, 'Next page (Ctrl+PgDn)', state.canTurnOn ? () => state.turnTo(state.page + 1) : null),
              ]),
              BookPageView(pages[state.page], number: number, scale: previewScale(context, room.maxWidth, 320)),
            ]);
          }),
        ]),
        Section('Chapter ${state.chapter + 1}', children: [
          ChoiceBox(
            state.chapterRec, 'from', 'Opens', //
            [for (final m in p.file.listed) (intOf(m['level']), 'With mission ${p.missionLabel(m)}'), (kAfterVictory, 'When the campaign has been won')],
            none: 'At the start', help: 'Until then the player cannot read the chapter',
          ),
        ]),
      ],
      Section('Book', children: [
        TextPair(rec, 'title', 'Title'),
        TextBox(rec, 'author', 'Author'),
        PictureBox(id: '${rec.path}/cover', label: 'Cover', value: rec['cover'], none: 'None', cell: 180, choices: () => context.screenChoices, onChanged: (v) => rec.set('cover', v)),
      ]),
      UseList(p.usesOfBook(state.key)),
      const Padding(
        padding: EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: Note('The player reads the books on the title screen and from the menu of the game. An event can open a chapter during a mission.'),
      ),
    ]);
  }
}
