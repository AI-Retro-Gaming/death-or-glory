import 'dart:convert';
import 'dart:math';
import 'studio_project.dart';

/// An event, or an entry of victory and defeat, as the game looked at it in a test play.
class TracedRule {
  final int level;
  final int round;

  /// "events", "victory" or "defeat", its place there, and the id of an event.
  final String list;
  final int index;
  final String id;

  /// One of [kMoments].
  final String moment;
  final bool met;

  /// How often the event had happened before.
  final int count;

  /// Whether the condition and each one in it is met, by its path as a [Spot] has it: "if", "if/all/0".
  final Map<String, bool> parts;

  /// The single conditions by their path, and whether each is as the rule wants it: below a "not" it must not be met.
  Map<String, bool> get conditions => {
        for (final MapEntry(key: path, value: met) in parts.entries)
          if (!parts.keys.any((k) => k.startsWith('$path/'))) path: met == '/not'.allMatches(path).length.isEven,
      };

  /// The places of the actions that were carried out.
  final List<int> actions = [];

  /// It was looked at again with the same outcome, [times] rounds in all, up to this one.
  int until;
  int times = 1;

  TracedRule._(Json j)
      : level = intOf(j['level']),
        round = intOf(j['round']),
        until = intOf(j['round']),
        list = '${j['rule']}',
        index = intOf(j['index']),
        id = '${j['id'] ?? ''}',
        moment = '${j['moment']}',
        met = j['met'] == true,
        count = intOf(j['count']),
        parts = {for (final e in mapOf(j['parts']).entries) e.key: e.value == true};

  /// The game plays the end of a turn again when the player had to choose in it: the later telling counts. After a move
  /// the same event can be looked at many times.
  bool _isAgain(TracedRule o) =>
      moment != 'move' && o.moment == moment && o.level == level && o.round == round && o.list == list && o.index == index && o.count == count;

  bool _isOf(Json j) => level == intOf(j['level']) && list == j['again'] && index == intOf(j['index']);

  /// Where the rule stands in the campaign now, null when it is gone.
  int? placeIn(StudioProject p) {
    final rules = listOf(p.missionOf(level)?[list]).cast<Json>();
    if (id.isEmpty) return index < rules.length ? index : null;
    final at = rules.indexWhere((r) => '${r['id']}' == id);
    return at < 0 ? null : at;
  }
}

/// What the events did in the last test play, as the game tells it line by line (morgan_godot/src/app/EventTrace.gd).
class EventTrace {
  static const int _most = 5000;

  /// What the game was started with to know it again: another one that is still open says something else.
  final String run;

  /// The mark of a test play that starts now: no other tab has the same one.
  static String newRun() => '${runAt(DateTime.now())}-${Random().nextInt(0x7FFFFFFF).toRadixString(36)}';

  /// What the marks of [t] begin with: later ones come behind it in the order of texts.
  static String runAt(DateTime t) => t.microsecondsSinceEpoch.toRadixString(36);

  /// The rules the game was started with, by the number of the mission and their list.
  final Map<int, Map<String, List<dynamic>>> _tested;

  /// The oldest first.
  final List<TracedRule> rules = [];

  EventTrace([this.run = '', List<dynamic> missions = const []])
      : _tested = {
          for (final m in missions)
            intOf(m['level']): {for (final list in const ['events', 'victory', 'defeat']) list: deepCopy(listOf(m[list])) as List},
        };

  /// The rule as it was tested.
  Json testedRule(TracedRule r) => mapOf(_tested[r.level]?[r.list]?.elementAtOrNull(r.index));

  /// Takes a line. Returns the party that won a mission and the level it goes on to, null for every other line.
  ({int next, Json party})? read(String line) {
    final Json told;
    try {
      told = mapOf(jsonDecode(line));
    } on FormatException {
      return null;
    }
    if ('${told['run'] ?? ''}' != run) return null;
    if (told['again'] is String) {
      final at = rules.lastIndexWhere((r) => r._isOf(told));
      if (at < 0 || rules[at].met || rules[at].until == intOf(told['round'])) return null;
      rules.add(rules.removeAt(at)
        ..until = intOf(told['round'])
        ..times += 1);
    } else if (told['rule'] is String) {
      final rule = TracedRule._(told);
      rules.removeWhere(rule._isAgain);
      rules.add(rule);
      if (rules.length > _most) rules.removeAt(0);
    } else if (told['acted'] is num) {
      rules.where((r) => r.met && r.list == 'events' && r.index == intOf(told['acted']) && r.level == intOf(told['level'])).lastOrNull?.actions.add(intOf(told['action']));
    } else if (told['party'] is Json) {
      return (next: intOf(told['next'], -1), party: whole(told['party']) as Json);
    }
    return null;
  }

  /// The game writes whole numbers as 3.0.
  static Object? whole(Object? v) => switch (v) {
        final double d when d == d.roundToDouble() => d.toInt(),
        final Json m => <String, dynamic>{for (final e in m.entries) e.key: whole(e.value)},
        final List<dynamic> l => <dynamic>[for (final x in l) whole(x)],
        _ => v,
      };
}
