import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/book_edits.dart';
import '../../models/book_pages.dart';
import '../fields.dart';
import 'book_files.dart';

export '../../models/book_edits.dart';
export '../../models/book_pages.dart';

enum BookView {
  write('Write'),
  pages('Pages');

  final String label;
  const BookView(this.label);
}

/// The languages beside each other on the page for writing.
enum BookText {
  german('German', [false]),
  english('English', [true]),
  both('Both', [false, true]);

  final String label;
  final List<bool> languages;
  const BookText(this.label, this.languages);
}

/// A book as it is open: the chapter, the place that is written at, and the page that is shown.
class BookState extends DocState {
  final Workspace workspace;
  final String key;
  BookView view = BookView.write;
  BookText shown = BookText.both;
  int _chapter = 0;

  /// The part of the chapter that is worked on, and the place of the cursor in it.
  int part = 0;
  int offset = 0;

  /// The page that was turned to; null shows the one of the cursor.
  int? _page;

  /// The text that takes the keyboard once it is there: a part that was just added.
  int? _awaited;
  final Map<int, ({List<Object?> of, bool english, List<BookPage> pages})> _laid = {};

  BookState(this.workspace, this.key);

  StudioProject get p => workspace.project;
  Rec get rec => Rec.campaign(p).child('books').child(key, prune: false);
  List<Json> get chapters => p.chaptersOf(key);
  int get chapter => _chapter.clamp(0, chapters.isEmpty ? 0 : chapters.length - 1);
  Json get current => chapters.elementAtOrNull(chapter) ?? <String, dynamic>{};
  Rec get chapterRec => rec.at('chapters', chapter);
  List<Json> get parts => listOf(current['parts']).cast<Json>();

  void update(VoidCallback change) {
    change();
    refresh();
  }

  void show(int chapter, {int part = 0}) => update(() {
        _chapter = chapter;
        this.part = part;
        offset = 0;
        _page = null;
      });

  /// The pages of a chapter in the language of the previews. They are laid out anew only when its texts have changed.
  List<BookPage> pagesOf(int chapter) {
    final c = chapters[chapter];
    final now = <Object?>[c['title'], c['title_en'], for (final x in listOf(c['parts'])) ...[x['text'], x['text_en'], x['picture'], x['caption'], x['caption_en']]];
    final last = _laid[chapter];
    if (last != null && last.english == workspace.english && listEquals(last.of, now)) return last.pages;
    final pages = BookPages.of(c, workspace.assets.font, english: workspace.english);
    _laid[chapter] = (of: now, english: workspace.english, pages: pages);
    return pages;
  }

  List<BookPage> get pages => chapters.isEmpty ? const [] : pagesOf(chapter);
  int get page => (_page ?? BookPages.pageAt(pages, part, offset)).clamp(0, pages.isEmpty ? 0 : pages.length - 1);

  /// Turns to a page, beyond the last one to the next chapter.
  void turnTo(int page) {
    if (page < 0 && chapter > 0) {
      show(chapter - 1);
      return update(() => _page = pages.length - 1);
    }
    if (page >= pages.length && chapter + 1 < chapters.length) return show(chapter + 1);
    update(() => _page = page.clamp(0, pages.length - 1));
  }

  bool get canTurnBack => page > 0 || chapter > 0;
  bool get canTurnOn => page + 1 < pages.length || chapter + 1 < chapters.length;

  /// Writing goes on at the place a page starts with.
  void writeAt(int chapter, BookPage page) {
    show(chapter, part: page.part);
    update(() {
      offset = page.offset < 0 ? 0 : page.offset;
      _awaited = page.part;
      view = BookView.write;
    });
  }

  /// The cursor is at a place: the preview shows its page.
  void cursorAt(int part, int offset, bool english) {
    if (this.part == part && this.offset == offset && _page == null && workspace.english == english) return;
    this.part = part;
    this.offset = offset;
    _page = null;
    if (workspace.english != english) workspace.update(() => workspace.english = english);
    refresh();
  }

  /// True once, for the text that is to get the keyboard.
  bool takesKeyboard(int part) {
    if (_awaited != part) return false;
    _awaited = null;
    return true;
  }

  bool get _hasText => part < parts.length && !parts[part].containsKey('picture');

  void addText() {
    final at = p.insertPart(key, chapter, <String, dynamic>{'text': ''}, part: parts.isEmpty ? null : part);
    _awaited = at;
    show(chapter, part: at);
  }

  /// Puts an illustration at the end of the paragraph the cursor is in.
  void addPicture(String screen) {
    final at = p.insertPart(key, chapter, <String, dynamic>{'picture': screen},
        part: parts.isEmpty ? null : part, offset: _hasText && offset > 0 ? offset : null, english: workspace.english);
    show(chapter, part: at);
  }

  void addChapter() {
    final at = chapters.isEmpty ? 0 : chapter + 1;
    p.addChapter(key, at);
    show(at);
  }

  void moveChapter(int from, int to) {
    p.moveChapter(key, from, to);
    show(to.clamp(0, chapters.length - 1));
  }

  @override
  List<Command> commands(BuildContext context) {
    SingleActivator ctrl(LogicalKeyboardKey k, {bool shift = false}) => SingleActivator(k, control: true, shift: shift);
    return [
      Command('Book', 'New chapter', addChapter, icon: Icons.post_add, key: ctrl(LogicalKeyboardKey.enter, shift: true)),
      Command('Book', 'Text', addText, icon: Icons.notes, key: ctrl(LogicalKeyboardKey.enter)),
      Command('Book', 'Illustration...', () => chooseIllustration(context, this), icon: Icons.image_outlined, key: ctrl(LogicalKeyboardKey.keyI, shift: true)),
      Command('Book', 'Illustration from a PNG...', () => importIllustration(context, this), icon: Icons.add_photo_alternate_outlined),
      Command('Book', 'Next page', canTurnOn ? () => turnTo(page + 1) : null, icon: Icons.chevron_right, key: ctrl(LogicalKeyboardKey.pageDown), group: 1),
      Command('Book', 'Previous page', canTurnBack ? () => turnTo(page - 1) : null, icon: Icons.chevron_left, key: ctrl(LogicalKeyboardKey.pageUp), group: 1),
      Command('Book', view == BookView.write ? 'Show all pages' : 'Write', () => update(() => view = view == BookView.write ? BookView.pages : BookView.write),
          icon: Icons.grid_view, key: ctrl(LogicalKeyboardKey.keyE), group: 1),
      Command('Book', 'Add chapters from a text file...', () => chaptersFromFile(context, this), icon: Icons.file_open_outlined, group: 2),
      Command('Book', 'English text from a file...', () => englishFromFile(context, this), icon: Icons.translate, group: 2),
      Command('Book', 'German text as a file...', () => bookToFile(context, p.book(key), key, english: false), icon: Icons.save_alt, group: 2),
      Command('Book', 'English text as a file...', () => bookToFile(context, p.book(key), key, english: true), group: 2),
      Command('Book', 'Duplicate', () => workspace.open(DocRef.book(p.copyBook(key))), icon: Icons.control_point_duplicate, group: 3),
      Command('Book', 'Delete book...', () => deleteBook(context, key), icon: Icons.delete_outline, group: 3),
    ];
  }
}
