import 'campaign_edits.dart';
import 'loot.dart';
import 'studio_project.dart';

/// The heroes a mission is test played with, as they would come from earlier missions: {"gold", "bag": [items],
/// "heroes": {key: {"class", "xp", "items", "dead"}}} (see morgan_godot/src/app/FlowController.gd, start_with_party).
typedef TestParty = ({String name, Json party, bool own});

/// The parties of a mission: those that follow from the campaign, and those the user has made. They are kept by the
/// editor, not in the campaign.
class TestParties {
  final StudioProject p;
  final Json mission;

  /// {"active": name, "parties": {name: party}, "played": party} as the editor keeps it.
  final Json kept;

  TestParties(this.p, this.mission, Object? kept) : kept = deepCopy(mapOf(kept)) as Json;

  static const String atStart = 'As the campaign starts';
  static const String withLoot = 'With all loot so far';

  /// The heroes as they came out of a test play of the mission before.
  static const String fromPlay = 'From the last test play';

  Json get _own => kept.putIfAbsent('parties', () => <String, dynamic>{}) as Json;

  List<TestParty> get all => [
        (name: atStart, party: _start, own: false),
        if (_before case final before?) (name: withLoot, party: before, own: false),
        if (kept['played'] case final Json played) (name: fromPlay, party: played, own: false),
        for (final e in _own.entries) (name: e.key, party: e.value as Json, own: true),
      ];

  TestParty get active => all.firstWhere((x) => x.name == kept['active'], orElse: () => all.first);
  set active(TestParty party) => kept['active'] = party.name;

  Json get _start => {'gold': intOf(p.doc['starting_gold'], 300), 'heroes': <String, dynamic>{}};

  /// Everything the earlier missions can bring: their items in the bag, their points shared by the heroes.
  Json? get _before {
    final economy = p.economy.where((e) => identical(e.mission, mission)).firstOrNull;
    final heroes = p.heroesOf(mission);
    if (economy == null || identical(p.file.listed.first, mission) || heroes.isEmpty) return null;
    final points = economy.before.points ~/ heroes.length;
    return {
      'gold': economy.before.gold,
      'bag': <dynamic>[
        for (final m in p.file.listed.takeWhile((m) => !identical(m, mission)))
          for (final part in p.partsOf(m))
            for (final l in reachable(p.lootOf(part))) ...l.allItems,
      ],
      'heroes': <String, dynamic>{if (points > 0) for (final h in heroes) h: <String, dynamic>{'xp': points}},
    };
  }

  /// Adds an own party, a copy of [like], and makes it the active one.
  TestParty add(TestParty like) {
    var n = _own.length + 1;
    while (_own.containsKey('Party $n')) {
      n++;
    }
    _own['Party $n'] = deepCopy(like.party);
    kept['active'] = 'Party $n';
    return active;
  }

  /// False when another party has the name.
  bool rename(TestParty party, String to) {
    if (to.isEmpty || all.any((x) => x.name == to)) return false;
    kept['parties'] = <String, dynamic>{for (final e in _own.entries) e.key == party.name ? to : e.key: e.value};
    if (kept['active'] == party.name) kept['active'] = to;
    return true;
  }

  void remove(TestParty party) => _own.remove(party.name);

  /// What a party names that the campaign does not have any more, by hero and field.
  static Map<(String, String), String> missing(StudioProject p, Json party) => {
        for (final MapEntry(key: hero, value: h) in mapOf(party['heroes']).entries)
          if (!p.heroKeys.contains(hero))
            (hero, ''): 'There is no hero $hero any more'
          else ...{
            if (h['class'] != null && p.classes.elementAtOrNull(intOf(h['class'], -1)) == null) (hero, 'class'): '${p.hero(hero)['name']}: there is no class ${h['class']} any more',
            if (listOf(h['items']).any((n) => intOf(n) >= p.items.length)) (hero, 'items'): '${p.hero(hero)['name']}: an item does not exist any more',
          },
        if (listOf(party['bag']).any((n) => intOf(n) >= p.items.length)) ('', 'bag'): 'An item in the bag does not exist any more',
      };

  /// Takes out what the campaign does not have any more.
  static void repair(StudioProject p, Json party) {
    for (final (hero, field) in missing(p, party).keys) {
      if (hero.isEmpty) {
        party['bag'] = <dynamic>[for (final n in listOf(party['bag'])) if (intOf(n) < p.items.length) n];
        continue;
      }
      final heroes = party['heroes'] as Json;
      if (field.isEmpty) {
        heroes.remove(hero);
      } else if (field == 'items') {
        heroes[hero]['items'] = <dynamic>[for (final n in listOf(heroes[hero]['items'])) intOf(n) < p.items.length ? n : 0];
      } else {
        (heroes[hero] as Json).remove(field);
      }
    }
  }
}
