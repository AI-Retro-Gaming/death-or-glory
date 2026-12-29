import 'contract.dart';

/// Widths and line breaks of the game's font (DosFont.gd), in the 320 x 240 pixels of the original.
class BitmapFont {
  static const double lineHeight = 10;
  static const double _space = 8;
  static const Map<int, int> _codes = {
    0xFC: 129, 0xE9: 130, 0xE4: 132, 0xF6: 148, 0xC4: 222, 0xD6: 224, 0xDC: 221, 0xDF: 225, //
    0x2013: 45, 0x2014: 45, 0x3B: 44, 0x201E: 34, 0x201C: 34, 0x201D: 34,
  };

  final Json glyphs;
  const BitmapFont(this.glyphs);

  /// Widths of the characters by font, null for one it does not have. Texts are measured character by character, a whole book at a time.
  static final _widths = Expando<Map<int, double?>>();

  double? _width(int rune) => (_widths[glyphs] ??= {}).putIfAbsent(rune, () {
    final g = glyph(rune);
    return g == null ? null : ((g['w'] as num?) ?? 0).toDouble();
  });

  /// The glyph {x, y, w, h} of a character in the font's picture, null if it has none.
  Json? glyph(int rune) {
    final g = glyphs['${_codes[rune] ?? rune}'];
    return g is Json ? g : null;
  }

  /// The apostrophe is a raised comma.
  double advance(int rune) {
    if (rune == 32) return _space;
    if (rune == 39) return advance(44);
    return _width(rune) ?? 0;
  }

  double width(String text) => text.runes.fold(0, (w, r) => w + advance(r));

  List<String> wrap(String text, double maxWidth) {
    final out = <String>[];
    for (final paragraph in text.split('\n')) {
      var line = '';
      for (final word in paragraph.split(' ')) {
        final longer = line.isEmpty ? word : '$line $word';
        if (line.isNotEmpty && width(longer) > maxWidth) {
          out.add(line);
          line = word;
        } else {
          line = longer;
        }
      }
      out.add(line);
    }
    return out;
  }

  /// Characters of a text the font cannot show.
  String missing(String text) {
    if (glyphs.isEmpty) return '';
    return {
      for (final r in text.runes)
        if (r != 10 && r != 32 && r != 39 && _width(r) == null) String.fromCharCode(r),
    }.join(' ');
  }
}

/// Room for a text in a window: width in pixels and number of lines.
enum TextRoom {
  dialogue(190, 20),
  story(290, 20),
  intro(264, 14),
  taunt(190, 8),

  /// Of the goal, and of what loses the mission; both together have ten lines (WindowLayout).
  goal(260, 9),
  defeat(300, 4),
  title(270, 3);

  final double width;
  final int lines;
  const TextRoom(this.width, this.lines);
}
