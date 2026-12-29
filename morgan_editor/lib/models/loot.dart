import 'dart:math' as math;
import 'event_order.dart';
import 'scene.dart';
import 'spot.dart';
import 'studio_project.dart';
import 'table_records.dart';

/// The ways something comes to the player.
enum LootKind {
  start('At the start'),
  chest('Chests'),
  fall('Enemy drops'),
  event('Event rewards'),
  reward('Victory rewards');

  final String label;
  const LootKind(this.label);
}

/// The parts of a mission's list: an enemy by how he comes to the map.
enum LootGroup {
  heroes(''),
  starting('Starting enemies'),
  later('Reinforcements'),
  reserve('Reserve'),
  never('Never comes'),
  chests('Chests'),
  events('Event rewards'),
  reward('Victory reward');

  final String label;
  const LootGroup(this.label);
}

/// Something the player can win, and the fields of the record that hold it.
class Loot {
  final LootKind kind;
  final LootGroup group;

  /// The mission it is in, null for what the campaign starts with.
  final Json? mission;

  /// The record that holds it.
  final Json record;
  final Spot spot;
  final String name;

  /// More about it: the place of a leader, and what each of his units brings.
  final String detail;

  /// The units that come with a leader; how often a hero gets the points of an event, all heroes and all times together.
  final int heads;

  /// The place several armies can have, each instead of the one before it: only one of them is beaten there.
  final String place;

  /// How often it can be won, 0 without an end.
  final int runs;

  /// The leader does not leave his item: it is what the victory brings, which the game gives only once (DogRules.gd, _pay_rewards).
  final bool isSpare;

  /// The events one of which brings it, empty when it is there without them.
  final Set<String> events;

  /// The events that take the leader from the player alive ([EventOrder.saves]).
  final Set<String> savedBy;

  /// False where something else that is worth more excludes it: the sums are those of one battle.
  bool counts = true;

  /// One of [savedBy] is worth more than the leader: only his units are beaten.
  bool isSaved = false;
  Loot(this.kind, this.group, this.record, this.spot, this.name,
      {this.mission, this.detail = '', this.heads = 0, this.place = '', this.runs = 1, this.isSpare = false, this.events = const {}, this.savedBy = const {}});

  /// The field with the number of the item, '' where there is no single one.
  String get itemField => switch (kind) { LootKind.start => '', LootKind.fall => 'drop_item', LootKind.reward => 'reward_item', _ => 'item_id' };

  /// Numbers of the items in it.
  List<int> get items => kind == LootKind.start
      ? [for (final n in listOf(record['equip_slots'])) if (intOf(n) > 0) intOf(n)]
      : [if (!isSpare && record[itemField] is num) intOf(record[itemField])];

  bool get isEndless => runs == 0;
  int get _times => isEndless ? 1 : runs;
  int get _falls => isSaved ? 0 : _times;

  Json get _worth => kind == LootKind.fall ? mapOf(record['rewards']) : record;
  bool get hasNumbers => kind != LootKind.start && kind != LootKind.reward;
  int get gold => hasNumbers ? intOf(_worth[kind == LootKind.fall ? 'leader_gold' : 'gold']) : 0;
  int get points => hasNumbers ? intOf(_worth[kind == LootKind.fall ? 'leader_xp' : 'xp']) : 0;

  /// With what the units of a leader bring, with the points of an event for every hero, and as often as it comes: once where
  /// there is no end.
  int get allGold => gold * _falls + _ofUnits('unit_gold');
  int get allPoints => kind == LootKind.event ? points * heads : points * _falls + _ofUnits('unit_xp');
  List<int> get allItems => [for (var i = 0; i < _falls; i++) ...items];
  int _ofUnits(String field) => kind == LootKind.fall ? intOf(_worth[field]) * heads : 0;

  /// The leader with his units, in the same way.
  int get allUnits => heads;
  int get allLeaders => _falls;

  /// The player can get it.
  bool get isReachable => group != LootGroup.never;
}

/// The army of a slot or of the reserve on the map: how it comes, with how many units, how often (0: without an end), by
/// which events ([Loot.events]), and the place it shares with others ([Loot.place]).
typedef _Arrival = ({LootGroup group, int units, int allUnits, int runs, Set<String> events, String place});

/// The armies of a mission by their slot or their key in the reserve, and the events that save the leader of one.
typedef _Arrivals = ({Map<Object, _Arrival> armies, Map<Object, Set<String>> savedBy, Set<Object> friends});

/// Gold, points and items together; [more]: some of it can be won again without an end.
typedef Worth = ({int gold, int points, int items, bool more});
const Worth _nothing = (gold: 0, points: 0, items: 0, more: false);

/// What the player can get of [loot] in one battle.
Iterable<Loot> reachable(Iterable<Loot> loot) => loot.where((l) => l.isReachable && l.counts);

/// Of what cannot be had together the more valuable counts: gold and points weigh the same. The events of [needed] happen
/// in every won battle.
void _choose(List<Loot> loot, EventOrder order, Set<String> needed) {
  int worth(Iterable<Loot> l) => l.fold(0, (n, l) => n + l.allGold + l.allPoints + l.allItems.length);
  final reachable = [for (final l in loot) if (l.isReachable) l];
  // A leader falls, or an event saves him: his fall is as an event of its own, by his number.
  String fall(Loot l) => '!${reachable.indexOf(l)}';
  final clashes = [
    ...order.clashes(reachable.expand((l) => l.events)),
    for (final l in reachable) for (final event in l.savedBy) (event, fall(l)),
  ];

  /// What there is when the events of [out] do not happen.
  Set<Loot> without(Set<String> out) {
    for (final l in reachable) {
      l.isSaved = out.contains(fall(l));
    }
    final there = reachable.where((l) => (l.events.isEmpty || !out.containsAll(l.events))).toList();
    final best = <String, Loot>{};
    for (final l in there.where((l) => l.place.isNotEmpty)) {
      best.update(l.place, (b) => worth([l]) > worth([b]) ? l : b, ifAbsent: () => l);
    }
    return {for (final l in there) if (l.place.isEmpty || identical(best[l.place], l)) l};
  }

  // Every way to leave out one event of each clash; with very many of them no longer all.
  var tries = 500;
  (Set<String>, int) search(Set<String> asked) {
    tries--;
    final out = order.without(asked);
    final clash = clashes.where((c) => !out.contains(c.$1) && !out.contains(c.$2)).firstOrNull;
    if (clash == null) return (out, worth(without(out)) - (out.any(needed.contains) ? 1 << 30 : 0));
    final first = search({...asked, clash.$2});
    if (tries <= 0) return first;
    final second = search({...asked, clash.$1});
    return second.$2 > first.$2 ? second : first;
  }

  final best = without(search({}).$1);
  for (final l in loot) {
    l.counts = !l.isReachable || best.contains(l);
  }
}

Worth totalOf(Iterable<Loot> loot) => reachable(loot).fold(
      _nothing,
      (w, l) => (gold: w.gold + l.allGold, points: w.points + l.allPoints, items: w.items + l.allItems.length, more: w.more || l.isEndless),
    );

/// How well somebody plays the campaign.
enum LootScenario {
  sure('Guaranteed', 'What no winner can miss: victory rewards, and events every way to win needs, with the points of one hero. Enemies do not count, as not every death is paid. Nothing is spent.'),
  most('Maximum', 'What the player can have at most: every enemy beaten, every chest opened, every event met; of what excludes each other the more valuable. Nothing is spent.'),
  played('Last test plays', 'What the heroes had when a test play last went on to the mission, with everything spent before. The missions can come from different test plays.');

  final String label;
  final String help;
  const LootScenario(this.label, this.help);
}

/// A mission in the course of the campaign: what the player wins in it and has when it begins, as a [LootScenario]
/// has it, and what a full squad for every hero costs.
class MissionEconomy {
  final Json mission;

  /// False where nobody has played up to this mission.
  final bool isKnown;

  /// Heroes who buy units, and the places they have for them.
  final int heroes;
  final int units;
  final int enemies;
  final int enemyUnits;
  final Worth here;
  final Worth before;

  /// The price of full squads, with the cheapest units the heroes can buy and with the dearest ones a promotion can
  /// open to them.
  final int cheapest;
  final int dearest;

  /// The gold that is left when cheap full squads are bought: in every mission up to this one, or in this one alone
  /// when the earlier ones are paid already.
  final int balance;

  const MissionEconomy(this.mission,
      {this.isKnown = true, required this.heroes, required this.units, required this.enemies, required this.enemyUnits, required this.here, required this.before, required this.cheapest, required this.dearest, required this.balance});
}

extension LootList on StudioProject {
  /// What the heroes carry when they join.
  List<Loot> get startLoot => [
        for (final key in heroKeys)
          Loot(LootKind.start, LootGroup.heroes, hero(key), Spot(Area.tables, list: 'start_armies', index: kHeroKeys.indexOf(key)), whoName('hero:$key')),
      ];

  /// What can be won on a map. The army and the reward belong to the mission, not to its second map.
  List<Loot> lootOf(Json m) {
    final parts = partsOf(mainOf(m) ?? m);
    final order = EventOrder(parts);
    final all = [for (final part in parts) ..._lootOn(part, order)];
    _choose(all, order, _neededFor(parts));
    // The order within a group stays that of the mission.
    return [for (final g in LootGroup.values) ...all.where((l) => identical(l.mission, m) && l.group == g)];
  }

  List<Loot> _lootOn(Json m, EventOrder order) {
    final main = mainOf(m) ?? m;
    final (:armies, :savedBy, :friends) = _arrivals(main, order);

    Loot enemy(Json r, Spot spot, String name) {
      final army = armies[spot.key ?? spot.index!];
      final units = army?.allUnits ?? intOf(r['squad_count'], kMaxSquad);
      final spare = intOf(r['drop_item']) > 0 && r['drop_item'] == main['reward_item'];
      return Loot(LootKind.fall, army?.group ?? LootGroup.never, r, spot, name,
          mission: m,
          heads: units,
          runs: army?.runs ?? 1,
          place: army?.place ?? '',
          events: army?.events ?? const {},
          isSpare: spare,
          savedBy: savedBy[spot.key ?? spot.index!] ?? const {},
          detail: [
            spot.key == null ? 'Slot ${spot.index! + 1}' : 'Reserve "${spot.key}"',
            _perUnit(mapOf(r['rewards'])),
            _often(army?.runs ?? 1),
            if (spare) 'the item comes with the victory, not twice',
          ].where((t) => t.isNotEmpty).join(', '));
    }

    Loot treasure(Json r, Spot spot, String name) {
      final event = listOf(m['events'])[spot.index!] as Json;
      final isDone = EventOrder.done(event).any((a) => identical(a, r));
      final (:times, :more) = order.heroesAt('${event['id']}', r);
      final often = more ? 0 : (times.isEmpty ? 1 : times.length);
      return Loot(LootKind.event, isDone && times.isNotEmpty ? LootGroup.events : LootGroup.never, r, spot, name,
          mission: m,
          heads: times.fold(0, (n, heroes) => n + heroes.length),
          runs: often,
          events: {'${event['id']}'},
          detail: [if (r['xp'] != null) 'the points for every hero on the map', _often(often)].where((t) => t.isNotEmpty).join(', '));
    }

    return [
      for (final (r, spot, name) in placesOf(m))
        if (spot.list == 'chests')
          Loot(LootKind.chest, LootGroup.chests, r, spot, name, mission: m)
        else if (r['squad'] is Json && (armies.containsKey(spot.key ?? spot.index!) || intOf(r['faction'], 2) >= 2 && !friends.contains(spot.key ?? spot.index!)))
          enemy(r, spot, name)
        else if (r['type'] == 'treasure')
          treasure(r, spot, name),
      if (!m.containsKey('second_map_of'))
        Loot(LootKind.reward, LootGroup.reward, m, Spot(Area.mission, level: intOf(m['level']), list: 'reward_item'), 'After the victory', mission: m),
    ];
  }

  static String _often(int runs) => runs == 1 ? '' : (runs == 0 ? 'again and again' : 'up to $runs times');

  /// The armies that come to the maps of a mission against the player, by the slot of the mission's army or the key of its
  /// reserve, and those that come at his side.
  _Arrivals _arrivals(Json main, EventOrder order) {
    final out = <Object, _Arrival>{};
    final friends = <({Object army, int slot, Json spec, LootGroup group, String event})>[];
    Json recordOf(Object army) => mapOf(army is int ? listOf(main['army']).elementAtOrNull(army) : mapOf(main['reserve'])[army]);
    final inSlot = <int, Set<Object>>{};
    final comings = <Object, List<({String event, int units})>>{};
    void come(Object army, int slot, Json spec, LootGroup group, int runs, [String event = '']) {
      final record = recordOf(army);
      if (Scene.sideOf(spec, record) < 2) return friends.add((army: army, slot: slot, spec: spec, group: group, event: event));
      final listed = spec['units'] is List ? listOf(spec['units']).length : kMaxSquad;
      final units = intOf(spec['squad_count'] ?? (spec['units'] is List ? listed : record['squad_count']), kMaxSquad).clamp(0, listed);
      final before = out[army];
      // Another event brings him again after his fall.
      final isAnew = event.isNotEmpty && (comings[army] ?? const []).every((c) => order.canComeAgain(c.event, event, slot));
      final own = units * (runs == 0 ? 1 : runs);
      final all = before == null ? runs : (before.runs == 0 || runs == 0 ? 0 : (isAnew ? before.runs + runs : math.max(before.runs, runs)));
      // Of two who come at the same time the second takes the place of the first.
      final last = comings[army]?.last;
      final gone = last != null && last.event.isNotEmpty && event.isNotEmpty && (last.event == event || order.isSameTime(last.event, event)) ? last.units : null;
      (comings[army] ??= []).add((event: event, units: own));
      out[army] = (
        group: before?.group ?? group,
        units: math.max(before?.units ?? 0, units),
        allUnits: isAnew || gone != null ? (before?.allUnits ?? 0) - (gone ?? 0) + own : math.max(before?.allUnits ?? 0, own),
        runs: all,
        events: event.isEmpty || (before != null && before.events.isEmpty) ? const {} : {...?before?.events, event},
        place: '',
      );
      (inSlot[slot] ??= {}).add(army);
    }

    for (final e in partsOf(main).expand((part) => listOf(part['initial_enemies'])).cast<Json>()) {
      come(intOf(e['slot']), intOf(e['slot']), e, LootGroup.starting, 1);
    }
    // Those who take the place of an army that is still there, by their key: the slot, and the units they have.
    final heirs = <String, ({int slot, String event, Json? spec})>{};
    for (final id in order.inTime) {
      final event = order.events[id]!;
      final (:times, :more) = order.timesOf(id, fought: true);
      if (times.isEmpty) continue;
      for (final a in EventOrder.done(event).where((a) => a['type'] == 'appear' && a['hero'] == null)) {
        final (army, slot) = (a['army'], intOf(a['slot']));
        if (army != null && Scene.sideOf(a, recordOf('$army')) >= 2 && (a['here'] == true || EventOrder.slotsThere(event).contains(slot))) {
          heirs.putIfAbsent('$army', () => (slot: slot, event: id, spec: a['here'] == true ? null : a));
        } else if (a['here'] != true) {
          come(army == null ? slot : '$army', slot, a, army == null ? LootGroup.later : LootGroup.reserve, more ? 0 : times.length, id);
        }
      }
    }
    // Who changes to the other side can be beaten from then on.
    for (final MapEntry(key: id, value: event) in order.events.entries) {
      final all = EventOrder.done(event).toList();
      if (!all.any((a) => a['type'] == 'side') || order.timesOf(id, fought: true).times.isEmpty) continue;
      for (final f in friends.toList()) {
        // In the event that brings him, those behind that.
        final then = all.skip(all.indexWhere((a) => identical(a, f.spec)) + 1).where((a) => a['type'] == 'side' && listOf(a['who']).map(EventOrder.slotOf).contains(f.slot));
        if (then.isEmpty || intOf(then.last['side']) < 2 || out.containsKey(f.army)) continue;
        if (f.event.isEmpty || f.event == id || order.canPrecede(f.event, id)) come(f.army, f.slot, {...f.spec, 'side': 2}, f.group, 1, id);
      }
    }
    for (final MapEntry(key: army, value: heir) in heirs.entries) {
      if (out.containsKey(army)) continue;
      final others = inSlot[heir.slot];
      if (others == null) {
        come(army, heir.slot, heir.spec ?? const {'side': 2}, LootGroup.reserve, 1, heir.event);
        continue;
      }
      final place = '${main['level']}/${heir.slot}';
      final first = others.contains(heir.slot) ? heir.slot : others.first;
      // Where the other one stands he has the units that one still has.
      final units = [for (final o in others) out[o]!.units].reduce((a, b) => a > b ? a : b);
      if (heir.spec case final spec?) {
        come(army, heir.slot, spec, LootGroup.reserve, 1, heir.event);
        inSlot[heir.slot]!.remove(army);
      }
      out[army] = (group: LootGroup.reserve, units: out[army]?.units ?? units, allUnits: out[army]?.units ?? units, runs: 1, events: {heir.event}, place: place);
      final (:group, units: own, :allUnits, :runs, :events, place: _) = out[first]!;
      out[first] = (group: group, units: own, allUnits: allUnits, runs: runs, events: events, place: place);
    }
    // Of several who are in a slot one after the other the one who is worth least is saved.
    final savedBy = <Object, Set<String>>{};
    int worth(Object army) {
      final rewards = mapOf(recordOf(army)['rewards']);
      return intOf(rewards['leader_gold']) + intOf(rewards['leader_xp']);
    }

    for (final MapEntry(key: id, value: event) in order.events.entries) {
      for (final slot in EventOrder.slotsSaved(event)) {
        final armies = [
          for (final army in {...?inSlot[slot], for (final h in heirs.entries) if (h.value.slot == slot) h.key})
            if (out[army] case final there? when there.events.isEmpty || !there.events.every((e) => order.excludes(e, id))) army,
        ]..sort((a, b) => worth(a).compareTo(worth(b)));
        if (armies.isNotEmpty && armies.every((a) => out[a]!.runs == 1 && order.saves(id, slot, a))) (savedBy[armies.first] ??= {}).add(id);
      }
    }
    return (armies: out, savedBy: savedBy, friends: {for (final f in friends) f.army});
  }

  static String _perUnit(Json rewards) {
    final (gold, points) = (intOf(rewards['unit_gold']), intOf(rewards['unit_xp']));
    final worth = [if (gold != 0) '$gold gold', if (points != 0) '$points ${points == 1 ? 'point' : 'points'}'].join(', ');
    return worth.isEmpty ? '' : 'each unit $worth';
  }

  /// How often each item is found or carried; [more]: again and again. An item of a mission that comes only in another way
  /// than the most valuable one is there once.
  Map<int, ({int count, bool more})> get itemCounts {
    final counts = <int, ({int count, bool more})>{};
    void add(int item, bool more) {
      final before = counts[item];
      counts[item] = (count: (before?.count ?? 0) + 1, more: (before?.more ?? false) || more);
    }

    for (final all in [startLoot, for (final m in file.missions) lootOf(m)]) {
      final seen = <int>{};
      for (final l in reachable(all)) {
        for (final n in l.allItems) {
          add(n, l.isEndless);
          seen.add(n);
        }
      }
      for (final n in all.where((l) => l.isReachable && (!l.counts || l.isSaved)).expand((l) => l.items)) {
        if (seen.add(n)) add(n, false);
      }
    }
    return counts;
  }

  /// The events of a mission that have happened when somebody wins, whichever way he does.
  static Set<String> _neededFor(Iterable<Json> parts) {
    final order = EventOrder(parts);
    final wins = [
      for (final part in parts)
        for (final v in listOf(part['victory'])) order.neededBy(mapOf(v['if'])),
      for (final MapEntry(key: id, value: event) in order.events.entries)
        if (EventOrder.done(event).any((a) => a['type'] == 'win')) {id, ...order.needs(id)},
    ];
    return wins.isEmpty ? {} : wins.reduce((a, b) => a.intersection(b));
  }

  /// What the player wins in a mission even if he takes only what the victory brings.
  Worth _sureOf(Json m, List<Loot> loot) {
    final needed = _neededFor(partsOf(m));
    return loot.where((l) => l.isReachable).fold(_nothing, (w, l) {
      final sure = switch (l.kind) {
        LootKind.start || LootKind.reward => true,
        // The game pays for the fallen only when the player's side has beaten them (DogRules.gd, _pay_rewards).
        LootKind.chest || LootKind.fall => false,
        LootKind.event => needed.contains('${mapOf(listOf(l.mission?['events']).elementAtOrNull(l.spot.index ?? -1))['id']}'),
      };
      return sure ? (gold: w.gold + l.gold, points: w.points + l.points, items: w.items + l.items.length, more: false) : w;
    });
  }

  /// The missions in their order, with what the player can have by then at most.
  List<MissionEconomy> get economy => economyAs(LootScenario.most);

  /// The missions as a scenario has them. [played] gives the party a test play brought to a mission.
  List<MissionEconomy> economyAs(LootScenario scenario, {Json? Function(Json mission)? played}) {
    final out = <MissionEconomy>[];
    Worth before = (gold: intOf(doc['starting_gold'], 300), points: 0, items: totalOf(startLoot).items, more: false);
    var spent = 0;
    for (final m in file.listed) {
      final loot = [for (final part in partsOf(m)) ...lootOf(part)];
      final buyers = {
        for (final h in listOf(m['own_heroes']))
          if (intOf(h['faction']) == 0 && h['recruits'] != false && h['guest'] != true) '${h['hero']}': kMaxSquad - intOf(h['squad_count']),
      };
      var (cheapest, dearest, units) = (0, 0, 0);
      for (final MapEntry(key: hero, value: places) in buyers.entries) {
        final (low, high) = _pricesOf(hero);
        cheapest += low * places;
        dearest += high * places;
        units += places;
      }
      spent += cheapest;
      final here = switch (scenario) { LootScenario.sure => _sureOf(m, loot), LootScenario.most => totalOf(loot), LootScenario.played => _nothing };
      final party = scenario == LootScenario.played ? played?.call(m) : null;
      if (party != null) {
        final heroes = mapOf(party['heroes']).values.map(mapOf);
        before = (
          gold: intOf(party['gold']),
          points: heroes.fold(0, (n, h) => n + intOf(h['xp'])),
          items: listOf(party['bag']).length + heroes.fold(0, (n, h) => n + listOf(h['items']).where((i) => intOf(i) > 0).length),
          more: false,
        );
        spent = cheapest;
      }
      final enemies = reachable(loot).where((l) => l.kind == LootKind.fall);
      out.add(MissionEconomy(m,
          isKnown: scenario != LootScenario.played || party != null || out.isEmpty,
          heroes: buyers.length,
          units: units,
          enemies: enemies.fold(0, (n, l) => n + l.allLeaders),
          enemyUnits: enemies.fold(0, (n, l) => n + l.allUnits),
          here: here,
          before: before,
          cheapest: cheapest,
          dearest: dearest,
          balance: before.gold - spent));
      before = (gold: before.gold + here.gold, points: before.points + here.points, items: before.items + here.items, more: before.more || here.more);
    }
    return out;
  }

  /// The price of the cheapest unit a hero buys as he starts, and of the dearest one he can buy after promotions.
  (int, int) _pricesOf(String key) {
    int priceOf(Object? unit) => intOf(mapOf(units.elementAtOrNull(unit is Json ? intOf(unit['unit_id'], -1) : intOf(unit, -1)))['gold_cost']);
    final first = [for (final u in listOf(hero(key)['recruit_types'])) priceOf(u)];
    final all = [...first];
    final seen = <int>{};
    final next = [for (final c in listOf(hero(key)['next_classes'])) intOf(c, -1)];
    while (next.isNotEmpty) {
      final c = next.removeLast();
      if (!seen.add(c)) continue;
      final own = mapOf(classes.elementAtOrNull(c));
      all.addAll([for (final u in listOf(own['recruit_types'])) priceOf(u)]);
      next.addAll([for (final n in listOf(own['next_classes'])) intOf(n, -1)]);
    }
    int pick(List<int> of, int Function(int, int) which) => of.isEmpty ? 0 : of.reduce(which);
    return (pick(first, (a, b) => a < b ? a : b), pick(all, (a, b) => a > b ? a : b));
  }
}
