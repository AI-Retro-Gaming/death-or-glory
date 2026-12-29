import 'dart:math' as math;
import 'implied.dart';
import 'studio_project.dart';

/// Which events of a mission, its second maps included, can happen in one battle, as far as their rules tell.
class EventOrder {
  final Map<String, Json> events = {};

  /// The map each of them belongs to.
  final Map<String, Json> _maps = {};

  final List<Json> _allMaps;

  /// An event of which it is assumed that it happens in a round and in no other, and for a fall whether it comes in the turn of
  /// the computer.
  final (String, int, bool)? _given;

  EventOrder(Iterable<Json> maps, [this._given]) : _allMaps = maps.toList() {
    for (final m in _allMaps) {
      for (final e in listOf(m['events']).cast<Json>()) {
        events['${e['id']}'] = e;
        _maps['${e['id']}'] = m;
      }
    }
  }

  /// What an event does: the game leaves it behind the first action that ends the mission or goes to another map.
  static Iterable<Json> done(Json event) sync* {
    for (final a in listOf(event['do']).cast<Json>()) {
      yield a;
      if (const {'win', 'lose', 'map'}.contains(a['type'])) return;
    }
  }

  /// The conditions of an event that must all be met.
  static Iterable<Json> _must(Json condition) => condition['all'] is List ? listOf(condition['all']).map(mapOf).expand(_must) : [condition];
  static Iterable<Json> _needs(Json event) => _must(mapOf(event['if']));

  /// How often an event can happen, 0 without an end. A round that comes only once, or a look at the event itself, makes it
  /// happen once, too.
  static int runs(Json event) {
    final times = intOf(event['times'], 1);
    if (times == 1) return 1;
    final once = _needs(event).any((c) =>
        (c['type'] == 'round' && c['from'] != true && const {'round', 'computer'}.contains(event['at'])) || mapOf(c['not'])['event'] == event['id']);
    return once ? 1 : (times < 0 ? 0 : times);
  }

  /// The enemy slot of a leader or his squad in the words of the rules.
  static int? slotOf(Object? who) {
    final parts = '$who'.split(':');
    return parts.length == 2 && const {'slot', 'squad'}.contains(parts.first) ? int.tryParse(parts.last) : null;
  }

  /// The enemy slots without whose leader or units on the map a condition is not met; with [alive], also those whose leader
  /// must live.
  static Set<int> _slotsFor(Json c, {bool alive = false}) {
    Set<int> of(Object? list) => listOf(list).map(slotOf).nonNulls.toSet();
    if (c['all'] is List) return {for (final part in listOf(c['all'])) ..._slotsFor(mapOf(part), alive: alive)};
    if (c['any'] is List) {
      final ways = [for (final part in listOf(c['any'])) _slotsFor(mapOf(part), alive: alive)];
      return ways.isEmpty ? {} : ways.reduce((a, b) => a.intersection(b));
    }
    if (c['type'] == 'at') return listOf(c['who']).length == 1 || c['every'] == true ? of(c['who']) : {};
    final not = mapOf(c['not']);
    return alive && not['type'] == 'dead' && (listOf(not['who']).length == 1 || not['one'] == true) ? of(not['who']) : {};
  }

  /// The enemy slots an event needs on the map: it waits for them at a place.
  static Set<int> slotsThere(Json event) => _slotsFor(mapOf(event['if']));

  /// The enemy slots whose leaders an event takes from the player before he can beat them: it needs them alive, and they leave
  /// the map or change to his side.
  static Set<int> slotsSaved(Json event) {
    final alive = _slotsFor(mapOf(event['if']), alive: true);
    return {for (final a in done(event).where((a) => a['type'] == 'leave' || a['type'] == 'side' && intOf(a['side']) < 2)) ...listOf(a['who']).map(slotOf).nonNulls}.intersection(alive);
  }

  /// The events that have happened before [id] can, whichever way it comes to it.
  Set<String> needs(String id) => neededBy(mapOf(events[id]?['if']), {id});

  /// Those that have happened when a condition is met. [seen] ends circles.
  Set<String> neededBy(Json c, [Set<String> seen = const {}]) {
    if (c['all'] is List) return {for (final part in listOf(c['all'])) ...neededBy(mapOf(part), seen)};
    if (c['any'] is List) {
      final ways = [for (final part in listOf(c['any'])) neededBy(mapOf(part), seen)];
      return ways.isEmpty ? {} : ways.reduce((a, b) => a.intersection(b));
    }
    if (c['type'] != 'event') return {};
    final id = '${c['event']}';
    return {id, if (!seen.contains(id)) ...neededBy(mapOf(events[id]?['if']), {...seen, id})};
  }

  /// Something brings a leader back into a slot after [after]: with [army], another one does not count.
  bool _isBackAfter(String after, int slot, {String but = '', Object? army}) {
    final before = {for (final id in needs(after)) if (runs(events[id] ?? const {}) == 1) id};
    return events.entries.any((e) =>
        e.key != but &&
        !before.contains(e.key) &&
        !(e.key != after && _forbids(after, e.key)) &&
        done(e.value).any((x) =>
            x['type'] == 'appear' && x['hero'] == null && x['here'] != true && intOf(x['slot']) == slot && (army == null || x['army'] == null || x['army'] == army) ||
            army != null && x['type'] == 'side' && intOf(x['side']) >= 2 && listOf(x['who']).map(slotOf).contains(slot)));
  }

  /// The leader in a slot, of the army [army], is lost to the player once the event has happened.
  bool saves(String event, int slot, Object army) => slotsSaved(events[event]!).contains(slot) && !_isBackAfter(event, slot, army: army);

  /// After [first] the condition of [then], or the end of the mission, does not let it happen any more.
  bool _forbids(String first, String then) =>
      done(events[first]!).any((x) => x['type'] == 'win' || x['type'] == 'lose' || x['type'] == 'map' && identical(_maps[first], _maps[then])) ||
      _needs(events[then]!).any((c) => mapOf(c['not'])['event'] == first && intOf(mapOf(c['not'])['rounds']) == 0);

  /// Once [first] has happened, [then] cannot any more: forbidden, or it takes somebody off the map the other one needs there,
  /// and nobody brings him back.
  bool _ends(String first, String then) =>
      _forbids(first, then) ||
      done(events[first]!).where((x) => x['type'] == 'leave').expand((x) => listOf(x['who'])).map(slotOf).nonNulls.any(
          (slot) => slotsThere(events[then]!).contains(slot) && !_isBackAfter(first, slot, but: then));

  /// Only one of the two can happen.
  bool excludes(String a, String b) => _ends(a, b) && _ends(b, a);

  // ------------------------------------------------------------- moments

  static const List<String> _moments = ['move', 'round', 'computer'];
  static int _momentOf(Json? event) => _moments.indexOf('${event?['at']}');

  /// Moves and falls are up to the player, and can come more than once in a round.
  static bool _isOnceARound(Json event) => _momentOf(event) > 0;

  /// The fall that is assumed comes in the turn of the computer: behind everything before it.
  bool _isLateFall(String id) => _given?.$1 == id && _given!.$3;

  /// Where each event stands in the list of its map.
  late final Map<String, int> _places = {for (final (i, id) in events.keys.indexed) id: i};

  /// The highest round a condition names with all the rounds that conditions wait for, and the last one to look at one by one,
  /// with room for these waits behind it: from then on nothing changes any more.
  late final (int, int) _rounds = () {
    var (highest, delays, waits) = (0, 0, 0);
    void look(Json c) {
      if (c['type'] == 'round') highest = math.max(highest, intOf(c['n']));
      delays += intOf(c['rounds']);
      for (final part in [...listOf(c['all']), ...listOf(c['any']), if (c['not'] != null) c['not']]) {
        look(mapOf(part));
      }
    }

    for (final e in events.values) {
      look(mapOf(e['if']));
      if (_isOnceARound(e)) waits += runs(e);
    }
    for (final entry in _allMaps.expand((m) => [...listOf(m['victory']), ...listOf(m['defeat'])])) {
      look(mapOf(mapOf(entry)['if']));
    }
    final last = math.min(highest + delays, 1000);
    return (last, math.min(last + delays + waits + 3, 2000));
  }();
  int get _horizon => _rounds.$2;

  /// The course of a battle that does not end, for every event round by round: whether it happens then, null where that is up
  /// to the player, and how often it has surely happened by then. When somebody comes to the second map is up to him, too.
  late final Map<String, ({List<bool?> happens, List<int> least})> _course = () {
    final all = {for (final id in events.keys) id: (happens: <bool?>[false], least: <int>[0])};
    final most = {for (final id in events.keys) id: 0};
    final ids = events.keys.toList()..sort((a, b) => _momentOf(events[a]) * 1000 + _places[a]! - _momentOf(events[b]) * 1000 - _places[b]!);
    for (var round = 1; round <= _horizon; round++) {
      for (final (:happens, :least) in all.values) {
        happens.add(false);
        least.add(least.last);
      }
      // Moves can wait for one another in any order.
      var isDone = false;
      for (var pass = 0; !isDone && pass <= ids.length; pass++) {
        isDone = true;
        for (final id in ids) {
          final (:happens, :least) = all[id]!;
          final event = events[id]!;
          final (times, before) = (runs(event), least[round - 1]);
          var now = times > 0 && before >= times || isTooLate(id) ? false : _isMet(mapOf(event['if']), round, all, (e) => e == id || _isBehind(e, id));
          if (now == true && (!_isOnceARound(event) || _maps[id]!.containsKey('second_map_of'))) now = null;
          if (_given case (final given, final at, _) when given == id) now = round == at && now != false;
          final count = now == true ? before + 1 : before;
          if (now == true && times > 0 && most[id]! >= times) now = null;
          if (happens[round] != now || least[round] != count) isDone = false;
          happens[round] = now;
          least[round] = count;
        }
      }
      for (final id in ids) {
        if (all[id]!.happens[round] != false) most[id] = most[id]! + 1;
      }
    }
    return all;
  }();

  /// Whether a condition is met in a round, null where that is up to the player. [isLater]: an event has its turn in the round
  /// only after the condition is looked at.
  bool? _isMet(Json c, int round, Map<String, ({List<bool?> happens, List<int> least})> course, bool Function(String event) isLater) {
    if (c.isEmpty) return true;
    final (all, any) = (c['all'], c['any']);
    if (all is List || any is List) {
      final parts = [for (final part in listOf(all ?? any)) _isMet(mapOf(part), round, course, isLater)];
      final decides = all is! List;
      return parts.contains(decides) ? decides : (parts.contains(null) ? null : !decides);
    }
    if (c['not'] != null) {
      final met = _isMet(mapOf(c['not']), round, course, isLater);
      return met == null ? null : !met;
    }
    if (c['type'] == 'round') return c['from'] == true ? round >= intOf(c['n']) : round == intOf(c['n']);
    if (c['type'] != 'event') return null;
    final event = course['${c['event']}'];
    if (event == null) return false;
    // The game counts the rounds from the last time it has happened.
    final latest = isLater('${c['event']}') ? round - 1 : round;
    var isTooNew = false;
    for (var last = latest; last > 0; last--) {
      final happens = event.happens[last];
      if (happens == false) continue;
      if (round - last < intOf(c['rounds'])) {
        isTooNew = true;
        if (happens == true) return false;
      } else {
        return isTooNew || happens == null && event.least[latest] == 0 ? null : true;
      }
    }
    return false;
  }

  /// The rounds an event can happen in, [from] and [to], and the one by which it surely has.
  ({int from, int to, int sure}) _when(String id) => _whens[id] ??= () {
        final (:happens, :least) = _course[id]!;
        final (from, to, sure) = (happens.indexWhere((h) => h != false), happens.lastIndexWhere((h) => h != false), least.indexWhere((n) => n > 0));
        return (from: from < 0 ? _never : from, to: from < 0 || to == _horizon ? _never : to, sure: sure < 0 ? _never : sure);
      }();
  final Map<String, ({int from, int to, int sure})> _whens = {};

  /// The events in the order in which they can first happen.
  List<String> get inTime => events.keys.toList()..sort((a, b) => _pointOf(a, _when(a).from) * 1000 + _places[a]! - _pointOf(b, _when(b).from) * 1000 - _places[b]!);
  static const int _never = 1 << 30;

  /// Points of a battle, to compare them: the round, the moment in it, and the place in the list of the events. Victory and
  /// defeat are looked at before and after the events of a moment (DogEvents.gd, run_turn).
  static int _point(int round, int moment, int place) => round * 1000000 + moment * 100000 + place;
  static const int _behindAll = 99999;
  int _pointOf(String id, int round) {
    final moment = _momentOf(events[id]);
    // Moves and falls come at any time.
    return moment < 1 ? _point(round, 0, 0) : _point(round, moment, _places[id]! + 1);
  }

  /// Where the battle ends in any case on the map of an event, whatever the player does.
  int _endFor(String id) => _endOf[_maps[id]!]!;
  late final Map<Json, int> _endOf = Map.identity()..addEntries([for (final map in _allMaps) MapEntry(map, _endOn(map))]);
  int _endOn(Json map) => [
        _point(_never, 0, 0),
        for (final MapEntry(key: id, value: event) in events.entries)
          if (identical(_maps[id], map) && done(event).any((a) => a['type'] == 'win' || a['type'] == 'lose')) _pointOf(id, _when(id).sure),
        for (final at in const ['round', 'computer']) _decided(_decidedBy(map, at), at == 'round' ? 1 : 2, stays: map.containsKey('second_map_of')),
      ].reduce(math.min);
  int _endRoundFor(String id) => _endFor(id) ~/ _point(1, 0, 0);

  /// What the entries of victory and defeat of a moment wait for, in every way their common parts can turn out.
  static List<Json> _decidedBy(Json map, String at) =>
      waysOf([for (final entry in [...listOf(map['victory']), ...listOf(map['defeat'])].cast<Json>()) if ((entry['at'] ?? 'computer') == at) mapOf(entry['if'])]);

  /// Where one of [ends] surely decides, whichever of the ways it is. With [stays] it does so in every later round, too: the
  /// player can come to the map at any time.
  int _decided(List<Json> ends, int moment, {bool stays = false}) {
    bool isSure(int round) => ends.every((end) => _isMet(end, round, _course, (e) => _momentOf(events[e]) >= moment) == true);
    if (stays) {
      var from = _horizon + 1;
      while (from > 1 && isSure(from - 1)) {
        from--;
      }
      return _point(from > _horizon ? _never : from, moment, 0);
    }
    for (var round = 1; round <= _horizon; round++) {
      for (final (place, first) in [(0, moment), (_behindAll, moment + 1)]) {
        if (ends.every((end) => _isMet(end, round, _course, (e) => _isLateFall(e) ? moment == 1 : _momentOf(events[e]) >= first) == true)) return _point(round, moment, place);
      }
    }
    return _point(_never, 0, 0);
  }

  /// Within a round [a] is looked at only after [b].
  bool _isBehind(String a, String b) {
    final (first, then) = (_momentOf(events[a]), _momentOf(events[b]));
    if (_isLateFall(a)) return then == 0 || then == 1;
    return first >= 0 && then >= 0 && identical(_maps[a], _maps[b]) && (first > then || first == then && first > 0 && _places[a]! > _places[b]!);
  }

  /// Within a round: -1 when [a] is looked at before [b], 1 when behind it, 0 when it can be either.
  int _inRound(String a, String b) {
    final (first, then) = (_momentOf(events[a]), _momentOf(events[b]));
    if (first < 0 || then < 0 || !identical(_maps[a], _maps[b])) return 0;
    if (first != then) return first.compareTo(then);
    if (first == 0) return 0;
    return _places[a]!.compareTo(_places[b]!);
  }

  /// [a] can have happened when [b] does, in the round [at] if that is known.
  bool canPrecede(String a, String b, [int? at]) {
    final (first, then) = (_when(a), _when(b));
    // What repeats can lead to something that is there the next time.
    final isAgain = runs(events[b]!) != 1 && (at == null || at > then.from);
    if (a == b || _forbids(a, b) || needs(a).contains(b) && !isAgain) return false;
    final last = math.min(at ?? then.to, _endRoundFor(b));
    return first.from < last || first.from == last && _inRound(a, b) <= 0;
  }

  /// [a] has happened when [b] does, in the round [at] if that is known.
  bool _precedes(String a, String b, [int? at]) {
    if (a == b) return false;
    if (needs(b).contains(a)) return true;
    final (first, then) = (_when(a).sure, at ?? _when(b).from);
    return identical(_maps[a], _maps[b]) && (first < then || first == then && _inRound(a, b) < 0);
  }

  /// The battle is always over before the first time the event could happen.
  bool isAfterEnd(String id) => _when(id).from != _never && timesOf(id).times.isEmpty;

  /// The battle always ends on what the event waits for before it has its turn: victory and defeat are looked at first in a
  /// moment.
  bool isTooLate(String id) => _late[id] ??= _isTooLate(id);
  final Map<String, bool> _late = {};

  bool _isTooLate(String id) {
    final event = events[id]!;
    if (!_isOnceARound(event)) return false;
    final map = _maps[id]!;
    final before = [for (final e in listOf(map['events']).cast<Json>()) if (e['at'] == event['at'] && _places['${e['id']}']! < _places[id]! && !isTooLate('${e['id']}')) e];
    final still = event['at'] == 'computer' ? _standingStill : null;
    // Nothing between the two looks makes it so.
    bool isOld(Json c, bool isMet) => switch (c['type']) {
          'round' => true,
          // What has just happened is not yet a round ago.
          'event' => isMet && intOf(c['rounds']) > 0 || !before.any((e) => e['id'] == c['event'] || events['${c['event']}']?['at'] == 'fall' && done(e).any(_canKill)),
          _ => !before.expand(done).any((a) => _canChange(a, c, isMet, still)),
        };
    return _decidedBy(map, '${event['at']}').every((end) => implies(mapOf(event['if']), end, isOld));
  }

  /// The actions that neither move, add nor hurt anybody, or behind which no other event has its turn.
  static const Set<String> _quiet = {
    'treasure', 'dialogue', 'book', 'music', 'sound', 'view', 'quake', 'background', 'target', 'behaviour', 'waypoint', 'must_survive', 'tiles', 'flood', 'deadly', 'win', 'lose', 'map', //
  };

  /// The actions that bring, take away or turn figures but hurt nobody.
  static const Set<String> _moving = {'appear', 'leave', 'side'};
  static bool _canKill(Json action) => !_quiet.contains(action['type']) && !_moving.contains(action['type']);

  /// The leaders who can stand still until an event: the computer does not move them in its turn.
  late final Set<String> _standingStill = {
    for (final m in _allMaps) ...[
      for (final e in listOf(m['initial_enemies']).cast<Json>()) if (e['active'] == false) 'slot:${intOf(e['slot'])}',
      for (final h in listOf(m['own_heroes']).cast<Json>()) if (h['active'] == false) 'hero:${h['hero']}',
      for (final e in listOf(m['events']).cast<Json>())
        for (final a in done(e))
          if (a['active'] == false) ...(a['type'] == 'appear' ? [_comer(a)] : listOf(a['who']).map(_leaderOf)),
    ],
  };
  static String _leaderOf(Object? who) => '$who'.replaceFirst('squad:', 'slot:');
  static String _comer(Json appear) => appear['hero'] == null ? 'slot:${intOf(appear['slot'])}' : 'hero:${appear['hero']}';

  /// An action can bring it about that a condition about figures is met, or with [isMet] false that it is not. [still]: the
  /// leaders standing still, for an event after the computer's turn.
  static bool _canChange(Json action, Json c, bool isMet, [Set<String>? still]) {
    final does = action['type'];
    if (_quiet.contains(does)) return false;
    // Nobody comes to a place because somebody falls or leaves.
    if (isMet && c['type'] == 'at' && (does == 'leave' || const {'spell', 'cast'}.contains(does))) return false;
    // After the computer's turn no enemy is gone while one of them has moved in it (DogEvents.gd, _enemies_gone): only taking
    // away those who stand still can make it so.
    if (still != null && c['type'] == 'enemies_gone' && isMet) {
      final touched = _canKill(action) ? still : (does == 'appear' ? {_comer(action)} : listOf(action['who']).map(_leaderOf).toSet());
      if (touched.intersection(still).isEmpty) return false;
    }
    if (_canKill(action)) return true;
    if (c['type'] == 'enemies_gone' && isMet) {
      return does == 'leave' ? listOf(action['who']).any((who) => !'$who'.startsWith('hero:')) : action['side'] != null && intOf(action['side']) < 2 && action['hero'] == null;
    }
    if (c['who'] == null) return true;
    final moved = does == 'appear' ? {_comer(action)} : listOf(action['who']).map(_leaderOf).toSet();
    // One who changes sides stays where and as he is, one who leaves is not dead, and one who comes is not either.
    bool canTouch() => switch (does) {
          'side' => false,
          'leave' => c['type'] == 'at',
          _ => !isMet || c['type'] != 'dead',
        };
    return (c['who'] is List ? listOf(c['who']) : [c['who']]).any((who) {
      if (!'$who'.contains(':')) return true; // a whole side
      return moved.contains(_leaderOf(who)) && ('$who'.startsWith('squad:') || canTouch());
    });
  }

  /// The leader who comes to a slot by the event [then] can have fallen after he came by [first] ('' for the start): there is
  /// time for a fight between them, and [then] does not need him alive.
  bool canComeAgain(String first, String then, int slot) {
    if (_slotsFor(mapOf(events[then]!['if']), alive: true).contains(slot) || needs(then).any((e) => slotsSaved(events[e]!).contains(slot))) return false;
    if (first.isEmpty) return true;
    if (first == then) return false;
    return !isSameTime(first, then) && !excludes(first, then);
  }

  /// Both can only happen in the same moment of the same round.
  bool isSameTime(String first, String then) {
    final (a, b) = (_when(first), _when(then));
    return a.from == a.to && b.from == b.to && a.from == b.from && _momentOf(events[first]) == _momentOf(events[then]);
  }

  /// Every time an event can happen in a battle, with the round where that is certain: never when the battle is over before.
  /// [fought]: only with a fight between it and the end. With [more] there is no end, and the first time stands for all.
  ({List<int?> times, bool more}) timesOf(String id, {bool fought = false}) {
    var found = _timesOf(id, fought);
    for (final start in _countdowns.intersection(needs(id))) {
      // When the player starts it is open: the round that leaves most room counts.
      final (:from, :to, sure: _) = _when(start);
      final last = math.min(to, math.max(from, _rounds.$1 + 1));
      var most = 0;
      for (var round = from; round <= last && (found.more || most < found.times.length); round++) {
        for (final isLate in [false, if (events[start]!['at'] == 'fall') true]) {
          final way = (_starting[(start, round, isLate)] ??= EventOrder(_allMaps, (start, round, isLate)))._timesOf(id, fought);
          most = way.more ? _never : math.max(most, way.times.length);
        }
        if (most == _never) break;
      }
      if (most < (found.more ? _never : found.times.length)) found = (times: List.filled(most, null), more: false);
    }
    return found;
  }

  /// The events up to the player from which an end of the battle can count its rounds.
  late final Set<String> _countdowns = {
    for (final c in [
      for (final map in _allMaps)
        for (final entry in [...listOf(map['victory']), ...listOf(map['defeat'])]) mapOf(mapOf(entry)['if']),
      for (final event in events.values)
        if (done(event).any((a) => a['type'] == 'win' || a['type'] == 'lose')) mapOf(event['if']),
    ])
      for (final id in _waitsFor(c))
        if (events[id] case final event? when runs(event) == 1 && _when(id).from != _never && _when(id).sure == _never) id,
  };
  final Map<(String, int, bool), EventOrder> _starting = {};

  ({List<int?> times, bool more}) _timesOf(String id, bool fought) {
    final (event, happens) = (events[id]!, _course[id]!.happens);
    final (times, moment) = (runs(event), _momentOf(event));
    final (end, endRound) = (_endFor(id), _endRoundFor(id));
    bool isInTime(int round) => fought && round == endRound ? moment < end ~/ _point(0, 1, 0) % 10 : _pointOf(id, round) <= end;
    final rounds = [for (final (round, h) in happens.indexed) if (h != false && isInTime(round)) round];
    final goesOn = happens.last != false && endRound > _horizon;
    if (rounds.isEmpty) return (times: const [], more: false);
    if (times == 0 && (goesOn || !_isOnceARound(event))) return (times: const [null], more: true);
    if (!goesOn && _isOnceARound(event) && rounds.every((round) => happens[round] == true)) return (times: rounds, more: false);
    return (times: List.filled(goesOn || !_isOnceARound(event) ? times : (times == 0 ? rounds.length : math.min(times, rounds.length)), null), more: false);
  }

  /// The player's heroes who can be there each time an event does [action].
  ({List<Set<String>> times, bool more}) heroesAt(String id, Json action) {
    final (:times, :more) = timesOf(id);
    late final open = _heroesAt(id, action, null);
    return (times: [for (final round in times) round == null ? open : _heroesAt(id, action, round)], more: more);
  }

  /// Guests are not on the player's list.
  Set<String> _heroesAt(String id, Json action, int? round) {
    final map = _maps[id]!;
    bool isOwn(Json h) => intOf(h['faction'] ?? h['side']) == 0 && h['guest'] != true;
    final start = {for (final h in listOf(map['own_heroes']).cast<Json>()) if (isOwn(h)) '${h['hero']}'};
    // Who comes to the player or is lost to him, by which events of the map.
    final changes = <String, List<({String event, bool comes})>>{};
    void change(Object? hero, String event, bool comes) => (changes['$hero'] ??= []).add((event: event, comes: comes));
    for (final e in listOf(map['events']).cast<Json>()) {
      for (final a in done(e)) {
        if (identical(a, action)) break;
        if (a['type'] == 'appear' && a['hero'] != null) change(a['hero'], '${e['id']}', isOwn(a));
        for (final who in a['type'] == 'leave' || a['type'] == 'side' ? listOf(a['who']) : const []) {
          if ('$who'.startsWith('hero:')) change('$who'.substring(5), '${e['id']}', a['type'] == 'side' && intOf(a['side']) == 0);
        }
      }
    }
    bool isThere(String hero) {
      final all = changes[hero] ?? const [];
      bool isBefore(String a, String b) => a != b && (b == id || _precedes(a, b));
      // What has surely happened by then, and how the last events of it left him; of some it is open which was the last.
      final sure = all.where((c) => c.event == id || _precedes(c.event, id, round)).toList();
      final last = {for (final c in sure) if (!sure.any((other) => isBefore(c.event, other.event))) c.event: c.comes};
      if (last.isEmpty ? start.contains(hero) : last.containsValue(true)) return true;
      return all.any((c) => c.comes && !sure.contains(c) && canPrecede(c.event, id, round) && !last.keys.any((l) => isBefore(c.event, l)));
    }

    return {...start, ...changes.keys}.where(isThere).toSet();
  }

  /// The pairs of which only one can happen, of the events [of] and those they wait for.
  List<(String, String)> clashes(Iterable<String> of) {
    final all = <String>{};
    void add(String id) {
      if (!events.containsKey(id) || !all.add(id)) return;
      _waitsFor(mapOf(events[id]!['if'])).forEach(add);
    }

    of.forEach(add);
    final ids = all.toList();
    return [
      for (var i = 0; i < ids.length; i++)
        for (var k = i + 1; k < ids.length; k++)
          if (excludes(ids[i], ids[k])) (ids[i], ids[k]),
    ];
  }

  static Iterable<String> _waitsFor(Json c) => c['type'] == 'event' ? ['${c['event']}'] : [...listOf(c['all']), ...listOf(c['any'])].map(mapOf).expand(_waitsFor);

  /// The events that do not happen when those of [out] do not.
  Set<String> without(Set<String> out) {
    final all = {...out};
    bool canBe(Json c) {
      if (c['all'] is List) return listOf(c['all']).every((x) => canBe(mapOf(x)));
      if (c['any'] is List) return listOf(c['any']).any((x) => canBe(mapOf(x)));
      return c['type'] != 'event' || !all.contains('${c['event']}');
    }

    for (var before = -1; before < all.length;) {
      before = all.length;
      all.addAll([for (final e in events.entries) if (!all.contains(e.key) && !canBe(mapOf(e.value['if']))) e.key]);
    }
    return all;
  }
}
