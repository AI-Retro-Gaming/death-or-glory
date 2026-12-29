import 'campaign_edits.dart';
import 'studio_project.dart';

/// Ready-made events to start from. They are ordinary events; [area] is a place chosen on the map, or nothing.
const List<(String, String)> kEventTemplates = [
  ('reach', 'Dialogue when somebody gets to a place'),
  ('ambush', 'Ambush: a leader appears when somebody gets to a place'),
  ('later', 'Reinforcement in a later round'),
  ('treasure', 'Treasure at a place'),
  ('gate', 'Open a way: tiles change'),
  ('wake', 'A leader who stood still wakes up'),
  ('traitor', 'A leader changes sides'),
  ('limit', 'Turn limit: the mission is lost'),
  ('fallen', 'Dialogue when a leader has fallen'),
];

Json eventFrom(StudioProject p, Json mission, String template, {CellRect? area}) {
  final at = <String, dynamic>{
    'type': 'at',
    'who': <dynamic>['own'],
    if (area != null) 'rect': <dynamic>[area.left, area.top, area.right, area.bottom],
  };
  Json round(int n, {bool from = false}) => {'type': 'round', 'n': n, if (from) 'from': true};
  Json does(String type, Json more) => {'type': type, ...more};
  final slots = [for (var i = 0; i < kEnemySlots; i++) if (p.leader(i) != null) i];
  final starting = {for (final e in listOf(mission['initial_enemies'])) intOf(e['slot'])};
  final waiting = slots.where((i) => !starting.contains(i)).firstOrNull ?? slots.firstOrNull ?? 0;
  final somebody = 'slot:${slots.firstOrNull ?? 0}';
  final (x, y) = area == null ? (intOf(mission['width']) ~/ 2, intOf(mission['height']) ~/ 2) : ((area.left + area.right) ~/ 2, (area.top + area.bottom) ~/ 2);
  final dialogue = does('dialogue', {'dialogue': p.dialogueKeys.firstOrNull ?? ''});
  final appear = does('appear', {'slot': waiting, 'x': x, 'y': y});
  final (name, moment, condition, actions) = switch (template) {
    'reach' => ('Arrival', 'move', at, [dialogue]),
    'ambush' => ('Ambush', 'move', at, [appear]),
    'later' => ('Reinforcement', 'round', round(5), [appear]),
    'treasure' => ('Treasure', 'move', at, [does('treasure', {'gold': 100, 'window': true})]),
    'gate' => ('The way opens', 'move', at, [does('tiles', {'tiles': <dynamic>[]})]),
    'wake' => ('He wakes up', 'round', round(3), [does('behaviour', {'who': <dynamic>[somebody], 'active': true})]),
    'traitor' => ('Change of sides', 'round', round(5), [does('side', {'who': <dynamic>[somebody], 'side': 1})]),
    'limit' => ('Turn limit', 'round', round(30, from: true), [does('lose', {'text': 'Die Zeit ist abgelaufen'})]),
    _ => ('A leader has fallen', 'fall', <String, dynamic>{'type': 'dead', 'who': <dynamic>[somebody]}, [dialogue]),
  };
  return {'id': p.freeEventId(mission), 'name': name, 'at': moment, 'if': condition, 'do': <dynamic>[...actions]};
}
