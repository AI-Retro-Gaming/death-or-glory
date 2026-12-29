/// The part of a campaign something belongs to; the editor API names it, too.
enum Area { campaign, map, mission, army, events, dialogues, books, tables, pictures, audio }

/// An exact place in a campaign that the editor can show.
class Spot {
  final Area area;

  /// Number of the mission, null for what belongs to the whole campaign.
  final int? level;

  /// The list of the mission ("events", "victory", "own_heroes", ...) or the table, and the place in it.
  final String list;
  final int? index;

  /// The action of an event.
  final int? action;

  /// The condition of a rule, as "if/all/0".
  final String condition;

  /// The field in that place, with the way to it: "briefing/goal_en", "pages/2/text". Empty for the place as a whole.
  final String field;

  /// Key of a dialogue, book, text, picture, recording or army of the reserve; the [index] of a book is its chapter.
  final String? key;
  final (int, int)? cell;

  const Spot(this.area, {this.level, this.list = '', this.index, this.action, this.condition = '', this.field = '', this.key, this.cell});
}

/// What a finding is about: how the game plays, pictures and sounds, or words.
enum FindingKind { gameplay, assets, text }

/// What the check found.
class Finding {
  final String text;
  final bool error;
  final Spot spot;
  final FindingKind kind;

  /// What it has in common with others that are repaired in the same way: "The font has no >". Empty when it stands alone.
  final String cause;

  /// The recording that is missing, "sound/volley"; empty for everything else.
  final String audio;

  /// It is gone when the mission makes room for everybody.
  final bool needsRoom;
  const Finding(this.text, this.spot, {this.error = false, this.kind = FindingKind.gameplay, this.cause = '', this.audio = '', this.needsRoom = false});

  int? get level => spot.level;

  /// The same finding of a later check.
  bool isSame(Finding other) => text == other.text && level == other.level && spot.index == other.spot.index && spot.field == other.spot.field;
}
