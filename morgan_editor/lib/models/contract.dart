/// Names and limits of the game data that the editor shares with the game (data/campaign_schema.json).
library;

typedef Json = Map<String, dynamic>;

/// Keys of the heroes in the order of START.DAT (DogEntities.HERO_SLOTS): those of the original, and places for more.
/// Which of them a campaign has, StudioProject.heroKeys says.
const List<String> kHeroKeys = [
  'Raven', 'Cerano', 'Armitas', 'Berettar', 'Nyana', 'Xhor', 'Tscharkas', 'Werthas', //
  'Hero9', 'Hero10', 'Hero11', 'Hero12', 'Hero13', 'Hero14', 'Hero15', 'Hero16', 'Hero17', 'Hero18', 'Hero19', 'Hero20', 'Hero21', 'Hero22',
];
const int kOriginalHeroes = 8;

/// His figure and those of his units come from the sheets of the heroes ("ol", "oa"), not from those of the others.
bool hasHeroFigure(String hero) => hero != 'Tscharkas' && hero != 'Werthas';

/// Their numbers in the original dialogues.
const List<int> kHeroFigures = [9, 10, 20, 30, 40, 50, 60, 70];

/// A map has 64 columns and 65 rows, one byte per cell. Figures stand on 0..width-1 and 0..height-1, the game
/// shows 1..width and 1..height; so the last column and row of the bytes must stay free.
const int kMapStride = 64;
const int kMapRows = 65;
const int kMapBytes = kMapStride * kMapRows;
const int kMaxWidth = kMapStride - 1;
const int kMaxHeight = kMapRows - 1;
const int kMinSize = 8;

const int kEnemySlots = 8;
const int kMaxSquad = 8;
const int kTileSets = 20;

/// Pictures of a tile set. A map can name 256 tiles: 100 to 255 look like the ones a hundred below, unless the campaign
/// has pictures of its own for them.
const int kTilesPerSet = 100;
const int kTileNumbers = 256;
const int kGroundPictures = 61;
const int kEditorApiPort = 7790;

/// Letters of a campaign's key after the first one.
const int kMaxKeyTail = 59;

/// Own texts about leaders are numbered from here; the original ones lie below.
const int kFirstOwnText = 1000;

/// Tile sets no original mission uses.
const List<int> kUnusedTileSets = [17, 18, 19];

const List<(Object?, String)> kSides = [
  (0, 'Player'),
  (1, 'Ally (computer)'),
  (2, 'Enemy'),
  (3, 'Third party, fights everybody'),
];

const List<(Object?, String)> kAiModes = [
  (0, '0 Reckless: attacks with everybody, hardly rests'),
  (1, '1 Careful: only LE 5 or more, from the best terrain'),
  (2, '2 Calculating: pursues the enemy on the worst ground'),
  (3, '3 Guard: never pursues, strikes from good terrain'),
  (4, '4 Calculating: attacks only with an advantage'),
];

const List<(Object?, String)> kTactics = [(0, 'Wait'), (1, 'Follow the leader'), (2, 'Follow and attack')];

/// Light and weather of a mission ("light" in its file).
const List<(Object?, String)> kTimesOfDay = [
  ('dawn', 'Dawn'),
  ('morning', 'Morning'),
  ('noon', 'Noon'),
  ('afternoon', 'Afternoon'),
  ('evening', 'Evening, the sun at the horizon'),
  ('night', 'Night with the three moons'),
];
const List<(Object?, String)> kWeathers = [
  ('clear', 'Clear'),
  ('cloudy', 'Cloudy'),
  ('fog', 'Fog'),
  ('rain', 'Rain'),
  ('storm', 'Thunderstorm'),
  ('snow', 'Snow'),
  ('ash', 'Falling ash'),
  ('sand', 'Sandstorm'),
];
const List<(Object?, String)> kStrengths = [(1, 'Light'), (2, 'Medium'), (3, 'Heavy')];
const List<(Object?, String)> kMoods = [
  ('plain', 'Plain'),
  ('gloomy', 'Gloomy'),
  ('warm', 'Warm'),
  ('cold', 'Cold'),
  ('eerie', 'Eerie'),
];
const List<(Object?, String)> kSunSides = [
  ('n', 'North'),
  ('ne', 'Northeast'),
  ('e', 'East'),
  ('se', 'Southeast'),
  ('s', 'South'),
  ('sw', 'Southwest'),
  ('w', 'West'),
  ('nw', 'Northwest'),
];

const List<(Object?, String)> kMusic = [
  (0, 'Piece 0 (title)'),
  (1, 'Piece 1'),
  (2, 'Piece 2'),
  (3, 'Piece 3 (sounds like 2)'),
  (4, 'Piece 4'),
  (5, 'Piece 5 (unused)'),
];

/// Pieces a campaign can have in all, the original's among them.
const int kMostPieces = 64;

/// How loud the game plays music and added sounds, in decibels.
const double kMusicVolume = -10;
const double kOwnSoundVolume = -6;

/// Most bytes of a recording.
const int kMostAudio = 16 << 20;

/// Sounds of the game (AudioFX.SFX), their files and how loud they are.
const Map<String, (String, String, double)> kSounds = {
  'arrow': ('Shot', 'dos/audio/voc_0.wav', -4),
  'sword': ('Clash of weapons', 'dos/audio/voc_1.wav', -4),
  'death': ('Cry', 'dos/audio/voc_2.wav', -4),
  'click': ('Click', 'audio/click.wav', -12),
  'page': ('Page', 'audio/page.wav', -10),
  'recruit': ('Coins', 'audio/recruit.wav', -8),
};

/// Sheets of figures and the number of pictures in each: "ol" heroes, "el" other leaders, "oa" units of heroes,
/// "ea" other units. A leader's portrait_id is 100 + his row; combat_archetype is the row of his units.
const Map<String, int> kFigureCounts = {'ol': 36, 'el': 53, 'oa': 45, 'ea': 47};

const List<(Object?, String)> kBackgrounds = [
  ('isle_map', 'Island map'),
  ('rab', 'Parchment'),
  ('skelett', 'Skeleton'),
  ('uehg', 'Parchment, dark'),
  ('titelbox', 'Title picture'),
  ('3blitz', 'Lightning'),
  ('parchment', 'Page of a book'),
];

/// The windows of the game that are whole screens. A campaign that brings them has a look of its own.
const Map<String, String> kWindowScreens = {
  'f1f2': 'Title menu',
  'rab': 'Parchment: dialogue, briefing, spells',
  'ark': 'Recruiting',
  'asr': 'Equipment',
  'extrscr': 'Load and save',
  'uehg': 'Dark parchment: chapter card',
  'gameover': 'Defeat',
  'the_end': 'The end',
  'txt1': 'Intro, page 1',
  'txt2': 'Intro, page 2',
  'txt3': 'Intro, page 3',
  'txt4': 'Intro, page 4',
  'txt5': 'Intro, page 5',
};

/// The parts of windows a campaign can replace (OwnPictures.WINDOWS): the size of one picture, how many stand side by
/// side in the file, and what they are.
const Map<String, ({int width, int height, int frames, String label})> kWindowParts = {
  'menue_hud': (width: 320, height: 48, frames: 1, label: 'Status bar'),
  'menu_scroll': (width: 210, height: 97, frames: 1, label: 'Menu'),
  'menu_bullet': (width: 9, height: 9, frames: 1, label: 'Point of the menu'),
  'menu_cursor': (width: 22, height: 20, frames: 1, label: 'Pointer of the menu'),
  'door_icon': (width: 16, height: 16, frames: 1, label: 'Door'),
  'lmap_frame': (width: 148, height: 160, frames: 1, label: 'Level map'),
  'lisymb': (width: 90, height: 18, frames: 1, label: 'Small digits and signs'),
  'befoer': (width: 64, height: 64, frames: 1, label: 'Promotion'),
  'schatz': (width: 64, height: 64, frames: 1, label: 'Treasure'),
  'savloa0': (width: 64, height: 63, frames: 1, label: 'Load and save 1'),
  'savloa1': (width: 64, height: 63, frames: 1, label: 'Load and save 2'),
  'savloa2': (width: 64, height: 63, frames: 1, label: 'Load and save 3'),
  'savloa3': (width: 64, height: 63, frames: 1, label: 'Load and save 4'),
  'ending_sword': (width: 18, height: 88, frames: 1, label: 'Ending, sword'),
  'ending_stone': (width: 71, height: 37, frames: 1, label: 'Ending, stone'),
  'ending_sparks': (width: 64, height: 100, frames: 20, label: 'Ending, sparks'),
  'battle_frame': (width: 320, height: 200, frames: 1, label: 'Battle, frame'),
  'battle_digits': (width: 168, height: 15, frames: 1, label: 'Battle, digits'),
};

/// The file of the original with a part of a window, below assets.
String windowFile(String name) => name.startsWith('battle_') ? 'dos/battle/${name.substring(7)}.png' : 'dos/ui/$name.png';

// ---------------------------------------------------------------- movement

/// From this cost on nobody can enter a terrain.
const int kImpassable = 3000;

/// Columns of the tile table, one per way of moving.
const List<String> kMoveClasses = ['foot', 'mounted', 'hover', 'flier', 'aquatic'];

/// Movement types with a way of moving of their own (DogData.MOVE_CLASS_COL); the others walk.
const List<(Object?, String)> kMoveTypes = [
  (0, 'On foot'),
  (1, 'Mounted'),
  (2, 'Aquatic'),
  (5, 'Flying'),
  (7, 'Hovering'),
  (3, 'On foot (3)'),
  (4, 'On foot (4)'),
  (6, 'On foot (6)'),
  (8, 'Hovering (8)'),
  (9, 'On foot (9)'),
  (10, 'Flying (10)'),
];

/// Column of the tile table a movement type uses.
String moveClassOf(int moveType) => switch (moveType) {
      1 => 'mounted',
      2 => 'aquatic',
      5 || 10 => 'flier',
      7 || 8 => 'hover',
      _ => 'foot',
    };

// ------------------------------------------------------------------ spells

/// The original's 18 and those a campaign can add (DogData.MAX_SPELLS).
const int kSpellCount = 28;

const List<(Object?, String)> kEffects = [
  (0, 'Heals LE (own side)'),
  (1, 'Damage (everybody)'),
  (2, 'Blinds, freezes, paralyses (everybody)'),
  (4, 'Can act again (own side)'),
  (5, 'Shield, only shown (own side)'),
  (6, 'Takes MP from leaders'),
  (7, 'Heals every friend on the map'),
];

/// Spells that do nothing for a computer player: their effect is for the player's side only.
const List<int> kOwnSideEffects = [0, 4, 5, 7];

const List<(Object?, String)> kTargetModes = [
  (0, 'No target, at the caster'),
  (1, 'Any cell'),
  (2, 'Cell of a leader'),
  (3, 'Cell of a figure'),
];

/// Highest ST a spell can have in a spell mask: two bits for spells 0..13, one for 14..17, two for the added ones.
int spellStLimit(int id) => id < 14 || id >= 18 ? 3 : 1;

/// The value of the lowest bit of a spell. A mask has up to 52 bits; bit operators would cut it at 32 in a browser.
int _unit(int id) {
  final place = id < 14 ? id * 2 : (id < 18 ? 14 + id : 32 + (id - 18) * 2);
  var unit = 1;
  for (var i = 0; i < place; i++) {
    unit *= 2;
  }
  return unit;
}

int maskOf(Object? hex) => int.tryParse('$hex'.toLowerCase().replaceFirst('0x', ''), radix: 16) ?? 0;

int spellSt(int mask, int id) => mask ~/ _unit(id) % (spellStLimit(id) + 1);

String withSpell(int mask, int id, int st) {
  final m = mask + (st - spellSt(mask, id)) * _unit(id);
  return '0x${m.toRadixString(16).toUpperCase().padLeft(8, '0')}';
}

/// The spell a computer player uses: the first one he has, at its highest ST; (-1, 0) without one.
(int, int) firstSpell(int mask) {
  for (var id = 0; id < kSpellCount; id++) {
    final st = spellSt(mask, id);
    if (st > 0) return (id, st);
  }
  return (-1, 0);
}

// ------------------------------------------------------------------ helpers

int intOf(Object? v, [int fallback = 0]) => v is num ? v.toInt() : fallback;

Json mapOf(Object? v) => v is Json ? v : <String, dynamic>{};

List<dynamic> listOf(Object? v) => v is List ? v : const [];

/// [x, y] cells of a list.
List<(int, int)> cellsOf(Object? v) => [
      for (final c in listOf(v))
        if (c is List && c.length >= 2) (intOf(c[0]), intOf(c[1])),
    ];
