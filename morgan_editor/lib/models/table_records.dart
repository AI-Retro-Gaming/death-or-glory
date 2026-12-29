import 'scene.dart';
import 'spot.dart';
import 'studio_project.dart';

/// Where something of a table is used, in words, and the place.
typedef Use = ({String text, Spot spot});

/// A place that names a record by its number: how to give it another one, and where it is. The number of a [spot]
/// beyond what the editor can show is that of the part it belongs to.
typedef _Ref = ({int number, void Function(int now) put, String text, Spot spot});

/// Fields of a mission's records that hold the number of an item.
const List<(String, String)> _itemFields = [('item_id', 'Item'), ('reward_item', 'Reward'), ('drop_item', 'Dropped item')];

/// Adding, copying and removing the records of the tables: heroes, classes, units, items, spells, terrain, equipment.
extension TableRecords on StudioProject {
  /// Most records a table can have; the schema has the same numbers.
  int mostRecords(String table) => switch (table) {
        'start_armies' => kHeroKeys.length,
        'spells' => kSpellCount,
        'tile_table' => 2000,
        _ => 1000,
      };

  /// The numbers of the records there are. A hero without a name is an empty place of the game.
  List<int> recordNumbers(String table) => table == 'start_armies'
      ? [for (final key in heroKeys) kHeroKeys.indexOf(key)]
      : [for (var i = 0; i < recordsOf(table, this.table(table)).length; i++) i];

  bool canAddRecord(String table) => recordNumbers(table).length < mostRecords(table);

  /// Adds a record, a copy of the record [like] or an empty one, and returns its number.
  int addRecord(String table, {int? like, String? name}) {
    var at = 0;
    edit(() {
      final list = recordsOf(table, ownTable(table));
      final field = nameFieldOf(table);
      final record = like == null ? _fresh(table) : deepCopy(list[like]) as Json;
      if (name != null) {
        record[field] = name;
      } else if (like != null) {
        record[field] = _numbered('${record[field]}', {for (final r in list) '${mapOf(r)[field]}'});
      }
      if (table == 'items' && like != null) {
        record
          ..['icon'] ??= like
          ..remove('boss_drop')
          ..remove('reward_mission');
      }
      at = takeRecord(table, record);
    }, rebuild: true, name: 'Add ${nameOfKind(table)}');
    return at;
  }

  /// Puts a record into the first free place of a table and returns its number. Only inside [edit].
  int takeRecord(String table, Json record) {
    final list = recordsOf(table, ownTable(table));
    if (table != 'start_armies') {
      if (record.containsKey('id')) record['id'] = list.length;
      list.add(record);
      return list.length - 1;
    }
    final at = [for (var i = kOriginalHeroes; i < kHeroKeys.length; i++) i].firstWhere((i) => i >= list.length || '${mapOf(list[i])['name'] ?? ''}'.isEmpty);
    while (list.length <= at) {
      list.add(<String, dynamic>{});
    }
    // What belongs to the place stays with it.
    final place = list[at] as Json;
    list[at] = <String, dynamic>{
      ...place,
      ...record,
      for (final key in const ['slot', 'unit_id'])
        if (place.containsKey(key)) key: place[key],
    };
    return at;
  }

  static String _numbered(String name, Set<String> taken) {
    final base = name.replaceFirst(RegExp(r' \d+$'), '');
    var n = 2;
    while (taken.contains('$base $n')) {
      n++;
    }
    return '$base $n';
  }

  /// "hero", "item", for buttons and the history.
  static String nameOfKind(String table) => switch (table) {
        'start_armies' => 'hero',
        'classes' => 'class',
        'recruit_units' => 'unit',
        'items' => 'item',
        'spells' => 'spell',
        'tile_table' => 'terrain',
        _ => 'piece of equipment',
      };

  static String nameFieldOf(String table) => table == 'classes' ? 'title' : 'name';

  static Json _fresh(String table) => switch (table) {
        'start_armies' => {
            'name': 'Neuer Held', 'title': '', 'initials': 'NH', 'faction': 0, 'rank': 0, 'bb_or_ai': 3, 'mv': 0, //
            'ap': 14, 'vp': 11, 'bw': 7, 'a_plus': 2, 'v_plus': 2, 'mp': 0, 'max_mp': 0, 'xp': 0, 'xp_threshold': 100,
            'spell_mask_hex': '0x00000000', 'equip_slots': <dynamic>[0, 0, 0], 'leader_move_type': 0, 'portrait_id': 101, 'portrait': 'unter',
            'info_text': 0, 'death_text': 0, 'recruit_types': <dynamic>[], 'next_classes': <dynamic>[],
            'rewards': <String, dynamic>{'unit_xp': 1, 'leader_xp': 5, 'unit_gold': 5, 'leader_gold': 50},
          },
        'classes' => {
            'title': 'Neue Klasse', 'rank': 1, 'bb': 3, 'mv': 0, 'move_type': 0, 'ap': 16, 'vp': 13, 'bw': 7, 'a_plus': 3, 'v_plus': 3, //
            'mp': 0, 'max_mp': 0, 'xp_threshold': 300, 'portrait_id': 101, 'spell_mask_hex': '0x00000000', 'recruit_types': <dynamic>[],
            'next_classes': <dynamic>[], 'id': 0,
          },
        'recruit_units' => {'id': 0, 'name': 'Neue Einheit', 'move_combat_type': 0, 'ap': 12, 'vp': 8, 'bw': 7, 'gold_cost': 20, 'sprite_id': 0},
        'items' => {'id': 0, 'name': 'Neuer Gegenstand', 'ap_bonus': 0, 'vp_bonus': 0, 'icon': 1},
        'spells' => {
            'name': 'Neuer Zauber', 'mp_cost': <dynamic>[2, 4, 6], 'target_mode': 1, 'effect_type': 1, 'anim_id': 5, 'frames': <dynamic>[0, 1, 2, 3, 0, 1, 2, 3], //
            'anim_only_valid_targets': false, 'shakes_screen': false,
            'levels': <dynamic>[
              for (var st = 1; st <= 3; st++) <String, dynamic>{'radius': st, 'ring_values': <dynamic>[for (var ring = st; ring > 0; ring--) ring]},
            ],
          },
        'tile_table' => {
            'name': 'Neues Gelände', 'ground': 0, 'map_colors': <dynamic>['448844', '448844', '448844', '448844'], //
            for (final way in const ['foot', 'mounted', 'hover', 'flier', 'aquatic'])
              way: <String, dynamic>{'cost': way == 'aquatic' ? kImpassable : 256, 'bonus': 0},
          },
        _ => {'name': 'Neues Stück', 'ap': 0, 'vp': 0},
      };

  /// The places that use a record.
  List<Use> usesOfRecord(String table, int index) => [
        for (final r in _refs(table)) if (r.number == index) (text: r.text, spot: r.spot),
      ];

  /// Only what the campaign has added can go; the records of the original are known by their numbers.
  bool isAdded(String table, int index) => index >= recordsOf(table, originals.tables[table]).length || (table == 'start_armies' && index >= kOriginalHeroes);

  /// The added records of a table that something outside the table names, with the places: without the table they would
  /// name nothing.
  Map<int, List<Use>> usedAdded(String table) {
    final out = <int, List<Use>>{};
    for (final r in _refs(table)) {
      if (!isAdded(table, r.number) || (r.spot.area == Area.tables && r.spot.list == table)) continue;
      out.putIfAbsent(r.number, () => []).add((text: r.text, spot: r.spot));
    }
    return out;
  }

  /// Removes a record nobody uses. Those behind it move up, and so do the numbers that name them.
  void removeRecord(String table, int index) {
    if (!isAdded(table, index)) return;
    edit(() {
      final own = ownTable(table);
      final list = recordsOf(table, own);
      if (table == 'start_armies') {
        // Heroes keep their places, their keys are in the missions.
        final empty = listOf(mapOf(originals.tables[table])['leaders']).elementAtOrNull(index);
        list[index] = empty == null ? <String, dynamic>{} : deepCopy(empty);
        while (list.length > listOf(mapOf(originals.tables[table])['leaders']).length && mapOf(list.last).isEmpty) {
          list.removeLast();
        }
        return;
      }
      // Later numbers first: a number that was put is not met again.
      final later = _refs(table).where((r) => r.number > index).toList();
      for (final r in later) {
        r.put(r.number - 1);
      }
      list.removeAt(index);
      for (var i = index; i < list.length; i++) {
        if (mapOf(list[i]).containsKey('id')) list[i]['id'] = i;
      }
    }, rebuild: true, name: 'Delete ${nameOfKind(table)}');
  }

  // --------------------------------------------------------- what names what

  Iterable<_Ref> _refs(String table) sync* {
    switch (table) {
      case 'start_armies':
        yield* _heroRefs();
      case 'classes':
        yield* _listed('start_armies', 'next_classes', 'Promotion of');
        yield* _listed('classes', 'next_classes', 'Promotion of');
      case 'recruit_units':
        yield* _listed('start_armies', 'recruit_types', 'Bought by');
        yield* _listed('classes', 'recruit_types', 'Bought by');
        yield* _inMissions([('unit_type', 'Comes with')]);
      case 'items':
        yield* _listed('start_armies', 'equip_slots', 'Carried at the start by', nothing: 0);
        yield* _inMissions(_itemFields);
      case 'spells':
        yield* _spellRefs();
      case 'tile_table':
        yield* _terrainRefs();
      case 'enemy_equipment_names':
        yield* _leaderSlots();
    }
  }

  /// Numbers in a list of the records of a table, also when they stand in a record {unit_id: n}.
  Iterable<_Ref> _listed(String table, String field, String words, {int? nothing}) sync* {
    for (final (i, r) in recordsOf(table, this.table(table)).indexed) {
      if ('${mapOf(r)[nameFieldOf(table)] ?? ''}'.isEmpty) continue;
      final list = listOf(mapOf(r)[field]);
      for (final (k, v) in list.indexed) {
        final n = v is Json ? intOf(v['unit_id'], -1) : intOf(v, -1);
        if (n < 0 || n == nothing) continue;
        yield (
          number: n,
          put: (now) {
            final own = recordsOf(table, ownTable(table))[i][field] as List;
            own[k] is Json ? own[k]['unit_id'] = now : own[k] = now;
          },
          text: '$words ${r[nameFieldOf(table)]}',
          spot: Spot(Area.tables, list: table, index: i),
        );
      }
    }
  }

  String _in(Json mission) => 'mission ${numberOf(mission)}${mission.containsKey('second_map_of') ? 'b' : ''}';

  /// Every record of a mission with its place in the editor: leaders, chests, actions, those who start, the mission.
  Iterable<(Json, Spot, String)> placesOf(Json m) sync* {
    final level = intOf(m['level']);
    yield (m, Spot(Area.mission, level: level), 'The end');
    for (final (i, l) in listOf(m['army']).indexed) {
      if (l is Json) yield (l, Spot(Area.army, level: level, list: 'army', index: i), '${l['name']}');
    }
    for (final MapEntry(:key, :value) in mapOf(m['reserve']).entries) {
      yield (value as Json, Spot(Area.army, level: level, list: 'reserve', key: key), '${value['name']}');
    }
    for (final (i, c) in listOf(m['chests']).indexed) {
      yield (c as Json, Spot(Area.map, level: level, list: 'chests', index: i), 'Chest at ${c['x']}, ${c['y']}');
    }
    for (final (i, h) in listOf(m['own_heroes']).indexed) {
      yield (h as Json, Spot(Area.map, level: level, list: 'own_heroes', index: i), whoName('hero:${h['hero']}'));
    }
    for (final (i, e) in listOf(m['events']).indexed) {
      for (final (k, a) in listOf(mapOf(e)['do']).indexed) {
        yield (a as Json, Spot(Area.events, level: level, list: 'events', index: i, action: k), 'Event ${e['name'] ?? e['id']}');
      }
    }
  }

  Iterable<_Ref> _inMissions(List<(String, String)> fields) sync* {
    for (final m in file.missions) {
      for (final (r, spot, name) in placesOf(m)) {
        for (final (field, words) in fields) {
          if (r[field] is! num) continue;
          yield (number: intOf(r[field]), put: (now) => r[field] = now, text: '$name, ${_in(m)}: ${words.toLowerCase()}', spot: spot);
        }
      }
    }
  }

  Iterable<_Ref> _leaderSlots() sync* {
    for (final m in file.missions) {
      for (final (r, spot, name) in placesOf(m)) {
        if (r['squad'] is! Json) continue;
        final slots = listOf(r['equip_slots']);
        for (var k = 0; k < slots.length; k++) {
          if (intOf(slots[k]) > 0) yield (number: intOf(slots[k]), put: (now) => slots[k] = now, text: '$name, ${_in(m)}', spot: spot);
        }
      }
    }
  }

  /// The strengths of the spells of a record are packed into one number: moving one is done over the whole mask.
  Iterable<_Ref> _spellRefs() sync* {
    Iterable<_Ref> of(Json r, String text, Spot spot, Json Function() writable) sync* {
      final mask = maskOf(r['spell_mask_hex']);
      for (var id = 0; id < spells.length && id < kSpellCount; id++) {
        final st = spellSt(mask, id);
        if (st == 0) continue;
        yield (
          number: id,
          put: (now) {
            final w = writable();
            w['spell_mask_hex'] = withSpell(maskOf(withSpell(maskOf(w['spell_mask_hex']), id, 0)), now, st.clamp(0, spellStLimit(now)));
          },
          text: text,
          spot: spot,
        );
      }
    }

    for (final table in const ['start_armies', 'classes']) {
      for (final (i, r) in recordsOf(table, this.table(table)).indexed) {
        final name = '${mapOf(r)[nameFieldOf(table)] ?? ''}';
        if (name.isNotEmpty) yield* of(r as Json, 'Known by $name', Spot(Area.tables, list: table, index: i), () => recordsOf(table, ownTable(table))[i] as Json);
      }
    }
    for (final m in file.missions) {
      for (final (r, spot, name) in placesOf(m)) {
        if (r['squad'] is Json) yield* of(r, 'Known by $name, ${_in(m)}', spot, () => r);
        if (r['type'] == 'spell') yield (number: intOf(r['spell']), put: (now) => r['spell'] = now, text: '$name, ${_in(m)}', spot: spot);
      }
    }
  }

  Iterable<_Ref> _terrainRefs() sync* {
    for (final m in file.missions) {
      final own = mapOf(m['terrain']);
      for (final tile in own.keys.toList()) {
        yield (number: intOf(own[tile]), put: (now) => own[tile] = now, text: 'Tile $tile, ${_in(m)}', spot: Spot(Area.mission, level: intOf(m['level']), list: 'terrain'));
      }
    }
    for (final MapEntry(:key, :value) in mapOf(doc['pictures']).entries) {
      if (value is Json && value['terrain'] is num) {
        yield (number: intOf(value['terrain']), put: (now) => value['terrain'] = now, text: PictureId.parse(key)?.label ?? key, spot: Spot(Area.pictures, key: key));
      }
    }
  }

  /// Everything that names a hero, by his key or "hero:KEY".
  Iterable<_Ref> _heroRefs() sync* {
    Iterable<_Ref> within(Object? node, String text, Spot spot) sync* {
      final found = <int>{};
      _heroesIn(node, found);
      for (final i in found) {
        yield (number: i, put: (_) {}, text: text, spot: spot);
      }
    }

    for (final m in file.missions) {
      final level = intOf(m['level']);
      for (final (r, spot, name) in placesOf(m)) {
        if (!identical(r, m)) yield* within(r, '$name, ${_in(m)}', spot);
      }
      for (final list in kRuleLists) {
        for (final (i, e) in listOf(m[list]).indexed) {
          yield* within({...mapOf(e)}..remove('do'), 'A condition, ${_in(m)}', Spot(Area.events, level: level, list: list, index: i));
        }
      }
      yield* within([m['must_survive'], m['enemy_targets'], m['ai_order']], 'The settings of ${_in(m)}', Spot(Area.mission, level: level));
    }
    for (final MapEntry(:key, :value) in mapOf(doc['dialogues']).entries) {
      yield* within(value, 'Dialogue $key', Spot(Area.dialogues, list: 'dialogues', key: key));
    }
    if (doc['opening'] is List) yield* within(doc['opening'], 'The opening', const Spot(Area.campaign, list: 'opening'));
  }

  static final Map<String, int> _heroNumbers = {
    for (final (i, key) in kHeroKeys.indexed) ...{key: i, 'hero:$key': i, 'squad:$key': i},
  };

  static void _heroesIn(Object? node, Set<int> found) {
    if (node is Json) {
      for (final v in node.values) {
        _heroesIn(v, found);
      }
    } else if (node is List) {
      for (final v in node) {
        _heroesIn(v, found);
      }
    } else if (_heroNumbers[node] case final n?) {
      found.add(n);
    }
  }

  /// Where heroes are named that the campaign does not have.
  List<Use> get missingHeroes {
    final there = recordNumbers('start_armies').toSet();
    return [
      for (final r in _refs('start_armies'))
        if (!there.contains(r.number)) (text: '${r.text}: there is no hero ${kHeroKeys[r.number]}', spot: r.spot),
    ];
  }
}
