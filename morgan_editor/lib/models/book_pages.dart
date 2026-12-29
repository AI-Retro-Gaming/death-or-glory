import 'dart:ui' show Rect;
import 'bitmap_font.dart';
import 'contract.dart';

/// The German text of a record, or the English one where there is one.
String ownText(Json from, String key, bool english) {
  final text = english ? '${from['${key}_en'] ?? ''}' : '';
  return text.isEmpty ? '${from[key] ?? ''}' : text;
}

/// A page of a chapter: a picture with its caption, or lines of text, the first one below the title of the chapter.
class BookPage {
  final String? picture;
  final String caption;
  final String title;
  final List<(double y, String text)> lines = [];

  /// Where in the chapter it starts: the part, and the place in the text of it; -1 for the picture of a part.
  final int part;
  final int offset;
  double _y;

  BookPage._(this.part, this.offset, {this.picture, this.caption = '', this.title = ''})
      : _y = title.isEmpty ? BookPages.top : BookPages.top + BookPages.titleRows * BookPages.line;
}

/// Lays a chapter of a book out as the game does (BookPages.gd), in the 320 x 240 pixels of the original.
abstract class BookPages {
  static const double left = 34;
  static const double top = 30;
  static const double bottom = 184;
  static const double line = 10;
  static const double width = 250;

  /// Beside the seal the lines are shorter.
  static const Rect seal = Rect.fromLTWH(254, 162, 48, 76);
  static const double widthBesideSeal = 214;

  /// Rows the title of a chapter takes.
  static const int titleRows = 2;

  /// The lists of books and chapters write longer names smaller, down to three quarters, and cut off what is longer still
  /// (BookWindow.gd, _draw_list).
  static const double widthInList = 226 / 0.75;

  /// A caption is wrapped to this width below its picture.
  static const double captionWidth = 290;

  static double _widthAt(double y) => y + line > seal.top ? widthBesideSeal : width;

  static List<BookPage> of(Json chapter, BitmapFont font, {bool english = false}) {
    final title = ownText(chapter, 'title', english);
    final pages = <BookPage>[];
    BookPage? page;

    BookPage start(int part, int offset, {bool first = true}) {
      final titled = first && title.isNotEmpty && !pages.any((p) => p.picture == null);
      final made = BookPage._(part, offset, title: titled ? title : '');
      pages.add(made);
      return made;
    }

    BookPage nextRow(BookPage p, int part, int offset) {
      p._y += line;
      return p._y + line <= bottom ? p : start(part, offset, first: false);
    }

    for (final (i, part) in listOf(chapter['parts']).map(mapOf).indexed) {
      final picture = '${part['picture'] ?? ''}';
      if (picture.isNotEmpty) {
        pages.add(BookPage._(i, -1, picture: picture, caption: ownText(part, 'caption', english)));
        page = null;
      }
      final text = ownText(part, 'text', english);
      final (from, to) = _trimmed(text, 0, text.length);
      if (from == to) continue;
      // Two texts in a row are two paragraphs.
      if (page != null && page.lines.isNotEmpty) page = nextRow(page, i, from);
      for (var at = from; at <= to;) {
        final end = text.indexOf('\n', at);
        final next = end < 0 || end > to ? to : end;
        final (first, last) = _trimmed(text, at, next);
        var words = '';
        for (final word in RegExp('[^ ]+').allMatches(text.substring(first, last))) {
          page ??= start(i, first + word.start);
          final longer = words.isEmpty ? word[0]! : '$words ${word[0]}';
          if (words.isNotEmpty && font.width(longer) > _widthAt(page._y)) {
            page.lines.add((page._y, words));
            page = nextRow(page, i, first + word.start);
            words = word[0]!;
          } else {
            words = longer;
          }
        }
        page ??= start(i, first);
        if (words.isNotEmpty) page.lines.add((page._y, words));
        if (words.isNotEmpty || page.lines.isNotEmpty) page = nextRow(page, i, next + 1);
        at = next + 1;
      }
    }
    pages.removeWhere((p) => p.picture == null && p.lines.isEmpty && p.title.isEmpty);
    if (pages.isEmpty) start(0, 0);
    return pages;
  }

  /// The page on which a place of a chapter is.
  static int pageAt(List<BookPage> pages, int part, int offset) {
    final after = pages.indexWhere((p) => p.part > part || (p.part == part && p.offset > offset));
    return after < 0 ? pages.length - 1 : (after - 1).clamp(0, pages.length - 1);
  }

  /// A part of a text without the blanks around it, as the game cuts it.
  static (int, int) _trimmed(String text, int from, int to) {
    while (from < to && text.codeUnitAt(from) <= 32) {
      from++;
    }
    while (to > from && text.codeUnitAt(to - 1) <= 32) {
      to--;
    }
    return (from, to);
  }
}
