import 'audio.dart';
import 'campaign_edits.dart';
import 'studio_project.dart';

const List<(Object?, String)> kConditions = [
  (null, 'Always'),
  ('round', 'It is round N'),
  ('at', 'Somebody reaches a place'),
  ('dead', 'Leaders are dead'),
  ('le', 'A leader is wounded'),
  ('enemies_gone', 'No enemy leader is left'),
  ('event', 'Another event has happened'),
  ('all', 'All of these'),
  ('any', 'One of these'),
  ('not', 'Not this'),
];

const List<(Object?, String)> kActions = [
  ('appear', 'Leader appears'),
  ('leave', 'Leaders leave the map'),
  ('dialogue', 'Dialogue'),
  ('book', 'Open a book'),
  ('tiles', 'Change tiles'),
  ('target', 'New target'),
  ('behaviour', 'New behaviour'),
  ('side', 'Change sides'),
  ('treasure', 'Gold, points or an item'),
  ('spell', 'Spell strikes a cell'),
  ('cast', 'Leaders cast on themselves'),
  ('flood', 'Start or change a flood'),
  ('deadly', 'Set the deadly tiles'),
  ('waypoint', 'Move the waypoint'),
  ('must_survive', 'Change who must survive'),
  ('map', 'Go to the second map'),
  ('view', 'View goes to a cell'),
  ('quake', 'Earthquake'),
  ('sound', 'Sound'),
  ('music', 'Change the music'),
  ('background', 'Change the battle background'),
  ('win', 'Mission won'),
  ('lose', 'Mission lost'),
];

/// What a new condition of a type starts with.
Json newCondition(String? type) => switch (type) {
      null => {},
      'all' || 'any' => {type: <dynamic>[]},
      'not' => {'not': <String, dynamic>{}},
      'round' => {'type': type, 'n': 1},
      'at' => {'type': type, 'who': <dynamic>['hero:Raven']},
      'dead' => {'type': type, 'who': <dynamic>[]},
      'le' => {'type': type, 'who': 'hero:Raven', 'below': 5},
      'event' => {'type': type, 'event': ''},
      _ => {'type': type},
    };

const Json _anywhere = {'type': 'at', 'who': <dynamic>[''], 'cells': <dynamic>[<dynamic>[0, 0]]};

/// A campaign file has room for [condition] at [path] of a rule ("if/all/1"): the rule is the fourth level there, behind the
/// missions, the mission and its events.
bool _fits(Json condition, String path) => CompactCodec.tooDeep(condition, 4 + path.split('/').length) == null;

/// There is room for one more condition of any kind beside [condition] at [path], in a group of both.
bool hasRoomFor(Json condition, String path) => _fits({'all': [condition, _anywhere]}, path);

/// There is room for single cells in the condition [c] itself.
bool hasRoomForCells(Json c, String path) => _fits({...c, 'cells': _anywhere['cells']}, path);

/// A condition as one of another type. The parts stay when "all" becomes "one of", and a single condition becomes the first
/// part of a group.
Json conditionAs(Json c, String? type) {
  final parts = c['all'] ?? c['any'] ?? (c['not'] != null ? <dynamic>[c['not']] : (c.isEmpty ? null : <dynamic>[<String, dynamic>{...c}]));
  return {
    ...newCondition(type),
    if (parts != null && (type == 'all' || type == 'any')) type!: parts,
    if (parts != null && type == 'not') 'not': listOf(parts).firstOrNull ?? <String, dynamic>{},
  };
}

/// The file has room for what a condition at [path] becomes, and for one more in a new group.
bool canBecome(Json c, String? type, String path) =>
    ['all', 'any', 'not'].any(c.containsKey) || type != 'all' && type != 'any' ? _fits(conditionAs(c, type), path) : hasRoomFor(c, path);

/// What a new action of a type starts with.
Json newAction(String type, StudioProject p) => switch (type) {
      'appear' => {'type': type, 'slot': 0},
      'leave' || 'cast' || 'behaviour' => {'type': type, 'who': <dynamic>[]},
      'side' => {'type': type, 'who': <dynamic>[], 'side': 2},
      'target' => {'type': type, 'who': <dynamic>[], 'target': 'raven'},
      'tiles' || 'deadly' => {'type': type, 'tiles': <dynamic>[]},
      'dialogue' => {'type': type, 'dialogue': p.dialogueKeys.firstOrNull ?? ''},
      'book' => {'type': type, 'book': mapOf(p.doc['books']).keys.firstOrNull ?? ''},
      'spell' => {'type': type, 'spell': 0, 'st': 1, 'x': 1, 'y': 1},
      'waypoint' || 'view' => {'type': type, 'x': 1, 'y': 1},
      'flood' => {'type': type, 'flood': mapOf(p.mission!['floods']).keys.firstOrNull ?? '', 'per_round': 1},
      'background' => {'type': type, 'background': 0},
      'music' => {'type': type, 'player': 4, 'computer': 3},
      'sound' => {'type': type, 'sound': kSounds.keys.first},
      'map' => {'type': type, 'map': intOf(p.partsOf(p.mission!).where((m) => m.containsKey('second_map_of')).firstOrNull?['level'])},
      _ => {'type': type},
    };

/// A condition in words.
String describe(StudioProject p, Json c) {
  String join(Object? parts, String word) => listOf(parts).map((x) => describe(p, x as Json)).join(word);
  if (c.containsKey('all')) return join(c['all'], ' and ');
  if (c.containsKey('any')) return '(${join(c['any'], ' or ')})';
  if (c.containsKey('not')) return 'not (${describe(p, mapOf(c['not']))})';
  final named = c['who'] is List ? listOf(c['who']) : [c['who']];
  // The fallen are counted together unless one of them is enough; at a place one is enough unless all are wanted.
  final together = named.length > 1 && (c['type'] == 'dead' ? c['one'] != true : c['every'] == true);
  final who = named.isEmpty ? 'nobody' : named.map((w) => p.whoName('$w').replaceFirst(RegExp('^Any '), 'any ')).join(together ? ' and ' : ' or ');
  final are = together ? 'are' : 'is';
  switch (c['type']) {
    case 'round':
      return 'it is round ${c['n']}${c['from'] == true ? ' or later' : ''}';
    case 'at':
      final cells = cellsOf(c['cells']);
      final places = [
        if (cells.length == 1) 'on ${cells.first}' else if (cells.isNotEmpty) 'on ${cells.length} cells',
        if (c['rect'] != null) 'in the rectangle ${listOf(c['rect']).join(', ')}',
        if (c['north_of'] != null) 'north of row ${c['north_of']}',
        if (c['south_of'] != null) 'south of row ${c['south_of']}',
      ];
      return '$who $are ${places.isEmpty ? 'at a place that is not chosen yet' : places.join(' or ')}';
    case 'dead':
      return '$who $are dead';
    case 'le':
      return '$who has less than ${c['below']} LE';
    case 'enemies_gone':
      return 'no enemy leader is left';
    case 'event':
      final rounds = intOf(c['rounds']);
      final event = eventsAround(p).where((e) => e['id'] == c['event']).firstOrNull;
      return '${rounds == 0 ? 'after' : '$rounds ${rounds == 1 ? 'round' : 'rounds'} after'} "${event?['name'] ?? c['event']}"${'${c['event'] ?? ''}'.isEmpty ? ' (not chosen yet)' : ''}';
  }
  return 'always';
}

/// The events of a mission and its second maps: they know of each other.
Iterable<Json> eventsAround(StudioProject p) => p.partsOf(p.mission!).expand((m) => listOf(m['events']).cast<Json>());

/// When the game looks at an event.
const List<(Object?, String)> kMoments = [
  ('move', 'After player move'),
  ('round', 'Before computer turn'),
  ('computer', 'After computer turn'),
  ('fall', 'On leader defeat'),
];

/// What the words of [kMoments] mean, for the tip beside the choice.
const String kMomentsHelp = 'After player move: after every move of the player, also in the middle of his turn.\n'
    'Before computer turn: the player has ended his turn, the computer has not moved yet.\n'
    'After computer turn: the computer has moved, the next round has not begun.\n'
    'On leader defeat: as soon as a leader has fallen in a battle.';

/// The groups of [kActions] in the menu that adds one.
const List<(String, List<String>)> kActionGroups = [
  ('Leaders', ['appear', 'leave', 'side', 'target', 'behaviour', 'cast', 'must_survive']),
  ('Story', ['dialogue', 'book', 'treasure', 'view', 'win', 'lose', 'map']),
  ('Map', ['tiles', 'flood', 'deadly', 'waypoint']),
  ('Effects', ['spell', 'quake', 'sound', 'music', 'background']),
];

String actionLabel(Object? type) => kActions.where((o) => o.$1 == type).firstOrNull?.$2 ?? '$type';

String conditionLabel(Json c) {
  final type = ['all', 'any', 'not'].where(c.containsKey).firstOrNull ?? c['type'];
  return kConditions.where((o) => o.$1 == type).firstOrNull?.$2 ?? '$type';
}

/// An action in words, without its name.
String describeAction(StudioProject p, Json a) {
  final who = listOf(a['who']).map((w) => p.whoName('$w')).join(', ');
  final cell = '(${a['x']}, ${a['y']})';
  String target(Object? t) => switch ('$t') {
        'raven' => p.whoName('hero:Raven'),
        'self' => 'his place',
        'hold' => 'his squad',
        'waypoint' => 'the waypoint',
        _ => p.whoName('$t'),
      };
  switch (a['type']) {
    case 'appear':
      final army = mapOf(mapOf(p.armyMission?['reserve'])['${a['army']}'])['name'];
      final name = a['hero'] != null ? p.whoName('hero:${a['hero']}') : '${army ?? p.leader(intOf(a['slot']))?['name'] ?? 'nobody'}';
      if (a['hero'] == null && a['here'] == true) {
        return a['army'] == null ? '$name, where he stands' : '$name in place of ${p.leader(intOf(a['slot']))?['name'] ?? p.whoName('slot:${intOf(a['slot'])}')}, where that army stands';
      }
      final cells = cellsOf(a['cells']);
      return '$name ${cells.isEmpty ? 'at $cell' : 'in an area of ${cells.length} cells'}';
    case 'leave' || 'cast':
      return who;
    case 'side':
      return '$who: ${kSides.where((s) => s.$1 == a['side']).firstOrNull?.$2 ?? ''}';
    case 'target':
      return '$who: ${target(a['target'])}';
    case 'behaviour':
      return who;
    case 'dialogue':
      return p.dialogueLabel('${a['dialogue']}');
    case 'book':
      final book = mapOf(mapOf(p.doc['books'])['${a['book']}']);
      final chapter = intOf(a['chapter'], 1);
      final title = '${mapOf(listOf(book['chapters']).elementAtOrNull(chapter - 1))['title'] ?? ''}';
      return '${book['title'] ?? a['book']}, chapter $chapter${title.isEmpty ? '' : ' "$title"'}';
    case 'tiles':
      return '${listOf(a['tiles']).length} cells';
    case 'deadly':
      return 'tiles ${listOf(a['tiles']).join(', ')}';
    case 'treasure':
      return [
        if (intOf(a['gold']) != 0) '${a['gold']} gold',
        if (intOf(a['xp']) != 0) '${a['xp']} points',
        if (a['item_id'] != null) '${p.items.elementAtOrNull(intOf(a['item_id']))?['name'] ?? ''}',
      ].join(', ');
    case 'spell':
      return '${p.spells.elementAtOrNull(intOf(a['spell']))?['name'] ?? ''} ST ${a['st']} at $cell';
    case 'waypoint' || 'view':
      return cell;
    case 'flood':
      return '${a['flood']}${a['per_round'] == null ? '' : ', ${a['per_round']} per round'}';
    case 'sound':
      return p.audioName('sound/${a['sound']}');
    case 'background':
      return '${a['background']}';
    case 'map':
      return '${p.missionOf(intOf(a['map']))?['title'] ?? ''}';
    case 'lose':
      return '${a['text'] ?? ''}'.replaceAll('\n', ' ');
    case 'must_survive':
      return [
        for (final w in listOf(a['add'])) '+ $w',
        for (final w in listOf(a['remove'])) '- $w',
      ].join(', ');
  }
  return '';
}
