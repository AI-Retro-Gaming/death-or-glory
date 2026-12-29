import 'dart:math' as math;
import 'contract.dart';

/// Pixels of a modern picture per pixel of the original one.
const int kModernScale = 4;

enum PictureKind {
  tile('Tiles', 24, 24),
  figure('Figures', 16, 16),
  fallen('Fallen figures', 16, 7),
  portrait('Portraits', 64, 63),
  item('Items', 16, 16),
  spell('Spells', 15, 16),
  screen('Screens', 320, 240),
  window('Windows', 64, 64),
  battle('Battle backdrops', 256, 79),
  ground('Battle grounds', 128, 80);

  final String label;

  /// Size of one frame; the parts of windows have their own.
  final int width;
  final int height;
  const PictureKind(this.label, this.width, this.height);

  /// Its pictures have names, the others numbers.
  bool get isNamed => this == portrait || this == screen || this == window;

  /// A picture can have a second one for the English mode of the game.
  bool get hasLanguages => this == screen || this == window;

  /// The modern look of the game shows it as a picture; what belongs to a battle it has in 3D.
  bool get isInModern => switch (this) {
        tile || fallen || spell || battle || ground => false,
        figure || portrait || item || screen || window => true,
      };

  /// Pictures whose names the game gives: a campaign can change them but add none.
  bool get isClosed => this == window;
}

/// Names of the sheets of figures.
const Map<String, String> kSheetNames = {'ol': 'Heroes', 'el': 'Leaders', 'oa': 'Units of heroes', 'ea': 'Other units'};

/// Highest number a picture of a kind can have, own ones included.
const Map<PictureKind, int> kHighestPicture = {
  PictureKind.tile: 255,
  PictureKind.figure: 255,
  PictureKind.fallen: 255,
  PictureKind.item: 255,
  PictureKind.spell: 99,
  PictureKind.battle: 99,
  PictureKind.ground: 255,
};

const int kItemIcons = 15;
const int kSpellAnimations = 15;
const int kSpellFrames = 7;
const int kBattlePictures = 5;

/// The name of a picture in a campaign: "tile/SET/N", "figure/SHEET/ROW", "fallen/SHEET/ROW", "portrait/NAME",
/// "item/N", "spell/N", "screen/NAME", "window/NAME", "battle/N", "ground/N".
class PictureId {
  final PictureKind kind;

  /// The tile set or the sheet of figures, '' for the others.
  final String group;
  final String name;
  const PictureId._(this.kind, this.group, this.name);

  PictureId.tile(int set, int n) : this._(PictureKind.tile, '$set', '$n');
  PictureId.figure(String sheet, int row) : this._(PictureKind.figure, sheet, '$row');
  PictureId.fallen(String sheet, int row) : this._(PictureKind.fallen, sheet, '$row');
  PictureId.portrait(String name) : this._(PictureKind.portrait, '', name);
  PictureId.item(int n) : this._(PictureKind.item, '', '$n');
  PictureId.spell(int n) : this._(PictureKind.spell, '', '$n');
  PictureId.screen(String name) : this._(PictureKind.screen, '', name);
  PictureId.window(String name) : this._(PictureKind.window, '', name);
  PictureId.battle(int n) : this._(PictureKind.battle, '', '$n');
  PictureId.ground(int n) : this._(PictureKind.ground, '', '$n');

  /// Null if [text] names no picture.
  static PictureId? parse(String text) {
    final parts = text.split('/');
    final kind = PictureKind.values.where((k) => k.name == parts.first).firstOrNull;
    if (kind == null) return null;
    final grouped = kind == PictureKind.tile || kind == PictureKind.figure || kind == PictureKind.fallen;
    if (parts.length != (grouped ? 3 : 2)) return null;
    final id = PictureId._(kind, grouped ? parts[1] : '', parts.last);
    if (kind == PictureKind.window) return kWindowParts.containsKey(id.german.name) ? id : null;
    if (kind.isNamed) return RegExp(r'^[a-z0-9_-]{1,40}$').hasMatch(id.name) ? id : null;
    final n = RegExp(r'^\d{1,3}$').hasMatch(id.name) ? id.number : -1;
    if (n < (kind == PictureKind.item ? 1 : 0) || n > kHighestPicture[kind]!) return null;
    if (kind == PictureKind.tile) {
      final set = int.tryParse(id.group) ?? 0;
      return set >= 1 && set <= kTileSets ? id : null;
    }
    return !grouped || kFigureCounts.containsKey(id.group) ? id : null;
  }

  int get number => int.tryParse(name) ?? 0;

  static const String _english = '_en';

  /// It is the picture for the English mode of the game.
  bool get isEnglish => kind.hasLanguages && name.length > _english.length && name.endsWith(_english);
  PictureId get german => isEnglish ? PictureId._(kind, group, name.substring(0, name.length - _english.length)) : this;
  PictureId get english => isEnglish ? this : PictureId._(kind, group, '$name$_english');

  /// Leaders have the four pictures of what they throw behind the two they walk with.
  int get frames => switch (kind) {
        PictureKind.figure => group == 'el' ? 6 : 2,
        PictureKind.spell => kSpellFrames,
        PictureKind.window => kWindowParts[german.name]!.frames,
        _ => 1,
      };

  /// Size of one frame.
  int get frameWidth => kind == PictureKind.window ? kWindowParts[german.name]!.width : kind.width;
  int get height => kind == PictureKind.window ? kWindowParts[german.name]!.height : kind.height;
  int get width => frameWidth * frames;

  /// Where the original has it: the file below assets/ and the place in it; null for a new picture.
  (String, math.Rectangle<int>)? get original {
    final n = number;
    (String, math.Rectangle<int>)? at(String path, int count, int x, int y) => n < count ? (path, math.Rectangle(x, y, width, height)) : null;
    return switch (kind) {
      PictureKind.tile => at('tiles/mappic$group.png', kTilesPerSet, n % 10 * 24, n ~/ 10 * 24),
      PictureKind.figure => at('dos/sprites/${group}_sprites.png', kFigureCounts[group]!, 0, n * 16),
      PictureKind.fallen => at('dos/sprites/${group}_fallen.png', kFigureCounts[group]!, 0, n * 7),
      PictureKind.portrait => ('dos/portraits/$name.png', math.Rectangle(0, 0, width, height)),
      PictureKind.item => at('dos/ui/items_icons.png', kItemIcons + 1, (n - 1) * 16, 0),
      PictureKind.spell => at('dos/ui/spells.png', kSpellAnimations, 0, n * 16),
      PictureKind.screen => isEnglish ? null : ('dos/screens/$name.png', math.Rectangle(0, 0, width, height)),
      PictureKind.window => isEnglish ? null : (windowFile(name), math.Rectangle(0, 0, width, height)),
      PictureKind.battle => at('dos/battle/fgthg$n.png', kBattlePictures, 0, 0),
      PictureKind.ground => at('dos/battle/fgt$n.png', kGroundPictures, 0, 0),
    };
  }

  /// What the game shows with it, with its name behind: "Title menu (f1f2)". Null for a picture the campaign has added.
  String? get known {
    final what = switch (kind) {
      PictureKind.screen => kWindowScreens[german.name] ?? kBackgrounds.where((b) => b.$1 == german.name).firstOrNull?.$2,
      PictureKind.window => kWindowParts[german.name]!.label,
      _ => null,
    };
    return what == null ? null : '$what (${german.name})${isEnglish ? ', English' : ''}';
  }

  /// The game shows it on its own, not only where a campaign names it.
  bool get shownByGame => kind == PictureKind.window || kind == PictureKind.screen && kWindowScreens.containsKey(german.name);

  /// "Tile 12 of set 5", "Leaders 7", ...
  String get label => known ?? switch (kind) {
        PictureKind.tile => 'Tile $name of set $group',
        PictureKind.figure => '${kSheetNames[group]} $name',
        PictureKind.fallen => '${kSheetNames[group]} $name, fallen',
        PictureKind.portrait => 'Portrait $name',
        PictureKind.item => 'Item $name',
        PictureKind.spell => 'Spell animation $name',
        PictureKind.screen => 'Screen ${german.name}${isEnglish ? ', English' : ''}',
        PictureKind.window => 'Window $name',
        PictureKind.battle => 'Battle backdrop $name',
        PictureKind.ground => 'Battle ground $name',
      };

  @override
  String toString() => '${kind.name}/${group.isEmpty ? '' : '$group/'}$name';

  @override
  bool operator ==(Object other) => other is PictureId && other.kind == kind && other.group == group && other.name == name;

  @override
  int get hashCode => Object.hash(kind, group, name);
}
