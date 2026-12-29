import 'dart:math' as math;
import 'bitmap_font.dart';
import 'book_pages.dart';
import 'studio_project.dart';

/// A text in a window of the game: where it starts (x is its middle when [centred]) and how wide it may be.
typedef WindowText = ({String text, double x, double y, double width, bool centred});

/// A dark field under a text, 0 to 1 dark.
typedef WindowShade = ({double x, double y, double width, double height, double dark});

/// Where the texts of a window stand, in the 320 x 240 pixels of the original, as StoryWindows.gd draws them.
class WindowLayout {
  final List<WindowText> texts;
  final List<WindowShade> shades;
  const WindowLayout(this.texts, {this.shades = const []});

  /// The two grounds of the original that are made for text; every other picture is darkened under it.
  static const Set<String> _plain = {'rab', 'skelett'};
  static const double _line = BitmapFont.lineHeight;

  /// The lines a goal and what loses the mission can have together.
  static const int briefingLines = 10;

  factory WindowLayout.briefing(BitmapFont font, String background, {required String taunt, required String goal, required String defeat, bool english = false}) {
    double high(String text, TextRoom room) => font.wrap(text, room.width).length * _line;
    final said = '"$taunt"';
    final lost = math.max(125 + high(goal, TextRoom.goal), 145.0);
    return WindowLayout([
      (text: said, x: 110, y: 30, width: TextRoom.taunt.width, centred: false),
      (text: english ? 'OBJECTIVE:' : 'AUFGABE:', x: 30, y: 110, width: 200, centred: false),
      (text: goal, x: 40, y: 120, width: TextRoom.goal.width, centred: false),
      (text: english ? 'DEFEAT:' : 'VERLOREN:', x: 30, y: lost, width: 200, centred: false),
      (text: defeat, x: 40, y: lost + _line, width: TextRoom.goal.width, centred: false),
    ], shades: [
      if (!_plain.contains(background)) ...[
        (x: 26, y: 25, width: 284, height: math.max(75, high(said, TextRoom.taunt) + 10), dark: 0.72),
        (x: 26, y: 105, width: 284, height: lost + high(defeat, TextRoom.goal) + 14 - 105, dark: 0.72),
      ],
    ]);
  }

  /// A page of the story after a victory.
  factory WindowLayout.story(BitmapFont font, String background, String text) => WindowLayout([
        (text: text, x: 160, y: 30, width: TextRoom.story.width, centred: true),
      ], shades: [
        if (!_plain.contains(background)) (x: 5, y: 24, width: 310, height: font.wrap(text, TextRoom.story.width).length * _line + 10, dark: 0.72),
      ]);

  /// The text before the first mission: its field grows upwards.
  factory WindowLayout.intro(BitmapFont font, String title, String text) {
    int lines(String text) => font.wrap(text, TextRoom.intro.width).length;
    final more = math.max(0, lines(text) - 4) * _line;
    return WindowLayout([
      (text: title, x: 30, y: 16, width: TextRoom.intro.width, centred: false),
      (text: text, x: 28, y: 185 - more, width: TextRoom.intro.width, centred: false),
    ], shades: [
      (x: 20, y: 26 / 3, width: 280, height: 40 / 3 + _line * lines(title), dark: 0.72),
      (x: 20, y: 180 - more, width: 280, height: 50 + more, dark: 0.78),
    ]);
  }

  /// What a briefing says where the author of the mission [m] has left something out (StoryText.gd).
  static String briefingText(StudioProject p, Json m, String field, {bool english = false}) {
    final briefing = mapOf(m['briefing']);
    final own = ownText(briefing, field, english);
    if (own.isNotEmpty) return own;
    return switch (field) {
      'taunt' => english ? 'Face us if you dare!' : 'Stellt Euch dem Kampf!',
      'goal' => english ? 'Fulfil the mission and\ndefeat the enemy' : 'Erfüllt das Missionsziel\nund bezwingt die Feinde',
      _ => _loss([for (final who in listOf(m['must_survive'])) ?_survivor(p, m, who, english)], english),
    };
  }

  /// The campaign's name of a hero or of the leader in an enemy's slot, null for a slot without one.
  static String? _survivor(StudioProject p, Json m, Object? who, bool english) {
    final key = '$who';
    final slot = who is num ? who.toInt() : int.tryParse(key.startsWith('EN[') ? key.substring(3, key.length - 1) : key);
    final name = '${(slot == null ? p.hero(key) : mapOf(listOf(m['army']).elementAtOrNull(slot)))['name'] ?? ''}';
    if (name.isEmpty) return slot == null ? key : null;
    return english && p.english(name).isNotEmpty ? p.english(name) : name;
  }

  static String _loss(List<String> names, bool english) {
    if (names.isEmpty) return english ? 'The mission fails' : 'Der Auftrag scheitert';
    final either = names.length == 1 ? names.single : '${names.take(names.length - 1).join(', ')} ${english ? 'or' : 'oder'} ${names.last}';
    return '${english ? 'Death of' : 'Tod von'} $either';
  }
}
