import 'audio.dart';
import 'campaign_diff.dart';
import 'campaign_edits.dart';
import 'picture_edits.dart';
import 'picture_id.dart';
import 'studio_project.dart';
import 'table_records.dart';

/// Something of the other campaign that has no place here as it is: [what], [why], and what can be done, as (answer,
/// words). While there is no [answer] nothing is taken over.
typedef TransferChoice = ({String key, String what, String why, List<(String, String)> options, String? answer});

/// Takes missions, leaders and rules over from another campaign. What they name comes along: dialogues, books, texts, English
/// names, pictures, sounds and music, and the items, units, terrain and equipment the other campaign has changed or added. Something
/// that would replace what this campaign has gets a number or key of its own, and the copy names that one.
///
/// So do heroes the other campaign has added. The heroes of the original, classes and spells stay as this campaign has
/// them: they belong to its whole course.
///
/// Nothing is put in the place of something else unasked: what finds no place here is one of the [choices], and
/// [StudioProject.planTransfer] tells them before anything is changed.
class Transfer {
  final StudioProject p;
  final CampaignFile from;

  /// What was decided, by [TransferChoice.key].
  final Map<String, String> answers;

  /// What has to be decided, or can be decided otherwise.
  final Map<String, TransferChoice> choices = {};

  /// What came along, by its kind.
  final Map<String, Set<String>> brought = {};

  /// The numbers copied missions have here.
  final Map<int, int> _levels = {};
  final Map<String, String> _dialogues = {};
  final Map<String, String> _books = {};
  final Map<String, int> _texts = {};
  final Map<PictureId, PictureId> _pictures = {};
  final Map<String, int> _records = {};
  final Map<String, String> _audio = {};
  final Map<String, String> _heroes = {};

  /// What does not come along, or works differently here.
  final Set<String> notes = {};

  Transfer(this.p, this.from, {this.answers = const {}});

  bool get _same => from == p.file;

  /// Every choice is made.
  bool get isDecided => choices.values.every((c) => c.answer != null);

  /// There is something to decide or to know about it.
  bool get needsReview => choices.isNotEmpty || notes.isNotEmpty;

  void bring(String kind, Object? name) => brought.putIfAbsent(kind, () => {}).add('$name');

  /// The answer to a question, or [usual]; null while it is open.
  String? ask(String key, String what, String why, List<(String, String)> options, {String? usual}) {
    final given = answers[key];
    final answer = options.any((o) => o.$1 == given) ? given : usual;
    choices[key] = (key: key, what: what, why: why, options: options, answer: answer);
    return answer;
  }

  /// A copy of a record whose names are right in this campaign. Only inside [StudioProject.edit].
  Json take(Json record) {
    final copy = deepCopy(record) as Json;
    if (!_same) {
      _walk(copy, _adopt);
      _names(copy);
      _heroNames(copy);
    }
    return copy;
  }

  static void _walk(Object? node, void Function(Json) visit) {
    if (node is Json) {
      visit(node);
      for (final v in node.values.toList()) {
        _walk(v, visit);
      }
    } else if (node is List) {
      for (final v in node) {
        _walk(v, visit);
      }
    }
  }

  static final RegExp _addedHero = RegExp(r'^(hero:|squad:)?(Hero\d+)$');

  /// Puts the keys added heroes have here into a copied record, wherever they stand.
  void _heroNames(Object? node) {
    Object? now(Object? v) {
      final m = v is String ? _addedHero.firstMatch(v) : null;
      return m == null ? v : '${m[1] ?? ''}${_hero(m[2]!)}';
    }

    if (node is Json) {
      for (final key in node.keys.toList()) {
        node[key] = now(node[key]);
        _heroNames(node[key]);
      }
    } else if (node is List) {
      for (var i = 0; i < node.length; i++) {
        node[i] = now(node[i]);
        _heroNames(node[i]);
      }
    }
  }

  /// The key of an added hero in this campaign; he comes along when it does not have him.
  String _hero(String key) => _heroes.putIfAbsent(key, () {
        final at = kHeroKeys.indexOf(key);
        List<dynamic> heroesOf(Json doc) => listOf(mapOf(mapOf(doc['tables'])['start_armies'])['leaders']);
        final theirs = mapOf(at < 0 ? null : heroesOf(from.doc).elementAtOrNull(at));
        if ('${theirs['name'] ?? ''}'.isEmpty) return key;
        final name = '${theirs['name']}';
        final room = p.canAddRecord('start_armies');
        final namesake = p.heroKeys.skip(kOriginalHeroes).where((own) => p.hero(own)['name'] == theirs['name']).firstOrNull;
        final unlike = namesake == null ? const <String>[] : _unlike(theirs, p.hero(namesake));
        if (namesake != null && unlike.isEmpty) return namesake;
        if (namesake != null || !room) {
          final answer = ask(
            'hero/$key',
            'Hero $name',
            namesake != null ? 'This campaign has a $name of its own. The other one has ${unlike.join('; ')}' : 'All ${p.mostRecords('start_armies')} places for heroes are taken',
            [
              if (room) ('new', 'Add him as another hero'),
              for (final own in p.heroKeys) (own, own == namesake ? 'Use $name of this campaign' : 'Replace him by ${p.hero(own)['name']}'),
            ],
            usual: namesake,
          );
          if (answer != 'new') return answer ?? key;
        }
        bring('hero', name);
        return kHeroKeys[p.takeRecord('start_armies', _heroCopy(theirs))];
      });

  /// What a hero of the other campaign has otherwise than [ours]: "AP 12 instead of 10".
  List<String> _unlike(Json theirs, Json ours) {
    final (there, here) = (mapOf(from.doc['pictures']), mapOf(p.doc['pictures']));
    bool sameLook(PictureId a, PictureId b) => there['$a'] == null && here['$b'] == null ? a == b : sameJson(there['$a'], here['$b']);
    Object? text(Json doc, Object? id) => mapOf(doc['texts'])['$id'] ?? id;
    Object? plain(Object? r) => r is Json ? ({...r}..remove('id')) : r;
    String? list(String field, String table, String words) {
      final (a, b) = ([for (final n in listOf(theirs[field])) _their(table).elementAtOrNull(intOf(n))], [for (final n in listOf(ours[field])) listOf(p.table(table)).elementAtOrNull(intOf(n))]);
      if (sameJson([...a.map(plain)], [...b.map(plain)])) return null;
      String names(List<Object?> all) {
        final known = [for (final r in all) if ('${mapOf(r)[TableRecords.nameFieldOf(table)] ?? ''}' case final name when name.isNotEmpty && mapOf(r)['id'] != 0) name];
        return known.isEmpty ? 'none' : known.join(', ');
      }

      return names(a) == names(b) ? '$words of the same name but with other values' : '$words ${names(a)} instead of ${names(b)}';
    }

    PictureId portrait(Json r) => PictureId.portrait('${r['portrait'] ?? ''}');
    PictureId figure(Json r) => PictureId.figure('el', intOf(r['portrait_id'], 100) - 100);
    return [
      ..._values(theirs, ours, const {'slot', 'unit_id', 'portrait', 'portrait_id', 'equip_slots', 'recruit_types', 'next_classes', 'info_text', 'death_text'}),
      ?list('equip_slots', 'items', 'equipment'),
      ?list('recruit_types', 'recruit_units', 'units to buy'),
      ?list('next_classes', 'classes', 'promotions'),
      if (!sameLook(portrait(theirs), portrait(ours))) 'another portrait',
      if (!sameLook(figure(theirs), figure(ours))) 'another figure',
      for (final (field, words) in const [('info_text', 'information'), ('death_text', 'words at the death')])
        if (!sameJson(text(from.doc, theirs[field]), text(p.doc, ours[field]))) 'other $words',
    ];
  }

  /// The fields two records do not agree in, with both values.
  static List<String> _values(Json theirs, Json ours, [Set<String> skip = const {}]) {
    String say(Object? v) => switch (v) { null => 'none', true => 'on', false => 'off', final List<dynamic> l => l.map(say).join('/'), final Json r => [for (final e in r.entries) '${CampaignDiff.nameOfField(e.key).toLowerCase()} ${say(e.value)}'].join(' '), _ => '$v' };
    return [
      for (final key in {...theirs.keys, ...ours.keys})
        if (!skip.contains(key) && !sameJson(theirs[key], ours[key])) '${CampaignDiff.nameOfField(key)} ${say(theirs[key])} instead of ${say(ours[key])}',
    ];
  }

  /// The records of a table as the other campaign has them.
  List<dynamic> _their(String table) => recordsOf(table, mapOf(from.doc['tables'])[table] ?? p.originals.tables[table]);

  Json _heroCopy(Json theirs) {
    final copy = deepCopy(theirs) as Json;
    _names(copy);
    if (copy['portrait'] is String) copy['portrait'] = _picture(PictureId.portrait('${copy['portrait']}')).name;
    copy['portrait_id'] = 100 + _picture(PictureId.figure('el', intOf(copy['portrait_id'], 100) - 100)).number;
    copy['equip_slots'] = <dynamic>[for (final n in listOf(copy['equip_slots'])) _record('items', intOf(n))];
    copy['recruit_types'] = <dynamic>[for (final n in listOf(copy['recruit_types'])) _record('recruit_units', intOf(n))];
    copy['next_classes'] = <dynamic>[...{for (final n in listOf(copy['next_classes'])) ?_promotion(copy, intOf(n))}];
    _spells(copy);
    return copy;
  }

  /// The class of this campaign a hero is promoted to; classes do not come along.
  int? _promotion(Json hero, int n) {
    final (theirs, ours) = (mapOf(_their('classes').elementAtOrNull(n)), p.classes.elementAtOrNull(n));
    if (ours != null && sameJson(theirs, ours)) return n;
    final title = '${theirs['title'] ?? ''}';
    final alike = p.classes.indexWhere((c) => mapOf(c)['title'] == title);
    final answer = ask(
      'class/${hero['name']}/$n',
      'Promotion of ${hero['name']} to $title',
      alike < 0 ? 'This campaign has no such class, and classes stay as each campaign has them' : 'That class is another one here. There it has ${_values(theirs, mapOf(p.classes[alike]), const {'id'}).join('; ')}',
      [('', 'Leave this promotion out'), for (final (i, c) in p.classes.indexed) if (i > 0) ('$i', 'Promote to ${mapOf(c)['title']}')],
    );
    return int.tryParse(answer ?? '');
  }

  void _adopt(Json r) {
    void change<T extends Object>(String key, Object? Function(T old) now) {
      final old = r[key];
      if (old is T) r[key] = now(old);
    }

    if (r['type'] == 'dialogue') change<String>('dialogue', _dialogue);
    if (r['type'] == 'book') change<String>('book', _book);
    for (final key in ['dialogues', 'start_dialogues']) {
      change<List<dynamic>>(key, (old) => <dynamic>[for (final d in old) _dialogue('$d')]);
    }
    change<num>('info_text', (n) => _text(n.toInt()));
    change<num>('death_text', (n) => _text(n.toInt()));

    change<String>('portrait', (name) => _picture(PictureId.portrait(name)).name);
    change<String>('picture', (name) => _picture(PictureId.screen(name)).name);
    change<num>('background', (n) => _picture(PictureId.battle(n.toInt())).number);
    change<num>('battle_background', (n) => _picture(PictureId.battle(n.toInt())).number);
    if (r['sheet'] is String) change<num>('row', (n) => _picture(PictureId.figure('${r['sheet']}', n.toInt())).number);
    final leader = r['squad'] is Json;
    if (leader) {
      change<num>('portrait_id', (n) => 100 + _picture(PictureId.figure('el', n.toInt() - 100)).number);
      change<List<dynamic>>('equip_slots', (old) => <dynamic>[for (final n in old) _record('enemy_equipment_names', intOf(n))]);
      _spells(r);
    }
    final units = !leader && hasHeroFigure('${r['hero']}') ? 'oa' : 'ea';
    change<num>('combat_archetype', (n) => _picture(PictureId.figure(units, n.toInt())).number);

    for (final key in ['item_id', 'reward_item', 'drop_item']) {
      change<num>(key, (n) => _record('items', n.toInt()));
    }
    change<num>('unit_type', (n) => _record('recruit_units', n.toInt()));

    for (final key in const ['sound', 'shot', 'clash', 'cry']) {
      change<String>(key, (name) => _recording('sound/$name').substring(6));
    }
    for (final pieces in [r['music'], if (r['type'] == 'music') r]) {
      if (pieces is! Json) continue;
      for (final key in const ['player', 'computer', 'after', 'defeat']) {
        if (pieces[key] is num) pieces[key] = int.parse(_recording('music/${intOf(pieces[key])}').substring(6));
      }
    }
  }

  /// A recording of the other campaign; one that stands in for an original comes under a name of its own.
  String _recording(String id) => _audio.putIfAbsent(id, () {
        final theirs = mapOf(from.doc['audio'])[id];
        if (theirs is! Json || sameJson(p.ownAudio[id], theirs)) return id;
        for (final MapEntry(:key, :value) in p.ownAudio.entries) {
          if (key.split('/').first == id.split('/').first && mapOf(value)['data'] == theirs['data']) return key;
        }
        final to = p.hasAudio(id) ? p.freeAudio(CampaignAudio.kindOf(id), id.substring(6)) : id;
        if (to == null) {
          final own = p.ownAudio.entries.where((e) => e.key.split('/').first == id.split('/').first);
          return ask('audio/$id', 'Recording "${theirs['name']}"', 'There is no number left for another one', [for (final e in own) (e.key, 'Use "${mapOf(e.value)['name']}"')]) ?? id;
        }
        bring('recording', theirs['name']);
        _ours('audio')[to] = deepCopy(theirs);
        return to;
      });

  // ------------------------------------------------------------- missions

  /// Copies of a mission and its second maps, with free numbers.
  List<Json> mission(Json source) {
    final sources = from.missions.where((m) => m['level'] == source['level'] || m['second_map_of'] == source['level']).toList();
    final taken = {for (final m in p.file.missions) intOf(m['level'])};
    for (final m in sources) {
      var level = 1;
      while (!taken.add(level)) {
        level++;
      }
      _levels[intOf(m['level'])] = level;
    }
    final parts = [for (final m in sources) take(m)];
    for (final m in parts) {
      m['level'] = _levels[intOf(m['level'])];
      if (m.containsKey('second_map_of')) m['second_map_of'] = _levels[intOf(m['second_map_of'])];
      _walk(m, (r) {
        if (r['type'] == 'map') r['map'] = _levels[intOf(r['map'])] ?? r['map'];
      });
      if (!_same) _ground(m);
    }
    return parts;
  }

  /// The tiles of a mission: own pictures and changed terrain of the other campaign.
  void _ground(Json m) {
    final set = intOf(m['tile_set'], 1);
    final theirs = mapOf(from.doc['pictures']);
    final used = <int>{};
    mapTiles(m, (t) {
      used.add(t);
      return t;
    });
    final numbers = <int, int>{};
    final terrain = <String, dynamic>{};
    for (final t in used) {
      final shown = theirs.containsKey('tile/$set/$t') ? t : t % kTilesPerSet;
      final number = theirs.containsKey('tile/$set/$shown') ? _picture(PictureId.tile(set, shown)).number : shown;
      if (number != shown) numbers[t] = number;
      final index = _terrainOf(m, set, t);
      final now = _record('tile_table', index);
      if (now != index || number != shown || mapOf(m['terrain']).containsKey('$t')) terrain['${numbers[t] ?? t}'] = now;
    }
    if (numbers.isNotEmpty) mapTiles(m, (t) => numbers[t] ?? t);
    terrain.isEmpty ? m.remove('terrain') : m['terrain'] = terrain;
  }

  /// Number of the terrain a tile has in the other campaign.
  int _terrainOf(Json m, int set, int tile) {
    final own = mapOf(m['terrain'])['$tile'] ?? mapOf(mapOf(from.doc['pictures'])['tile/$set/$tile'])['terrain'];
    if (own != null) return intOf(own);
    final numbers = listOf(mapOf(p.originals.tables['lfc_tables'])['$set']);
    return tile < numbers.length ? intOf(numbers[tile]) : tile;
  }

  /// Gives every tile a mission names the number [now] says.
  static void mapTiles(Json m, int Function(int tile) now) {
    final grid = TileGrid.ofMission(m);
    for (var y = 0; y <= grid.height; y++) {
      for (var x = 0; x <= grid.width; x++) {
        grid.setTile(x, y, now(grid.tile(x, y)));
      }
    }
    m['map'] = grid.encode();
    void number(Json r, String key) {
      if (r[key] is num) r[key] = now(intOf(r[key]));
    }

    void numbers(Json r, String key) {
      if (r[key] is List) r[key] = <dynamic>[for (final t in r[key]) now(intOf(t))];
    }

    List<dynamic> cells(Object? list) => <dynamic>[for (final c in listOf(list)) <dynamic>[c[0], c[1], now(intOf(c[2]))]];

    numbers(m, 'deadly_tiles');
    if (m['fog'] is Json) {
      number(m['fog'] as Json, 'tile');
      numbers(m['fog'] as Json, 'open');
    }
    for (final c in listOf(m['chests'])) {
      number(c as Json, 'open_tile');
    }
    for (final f in mapOf(m['floods']).values) {
      f['waves'] = <dynamic>[for (final wave in listOf(f['waves'])) cells(wave)];
    }
    for (final e in listOf(m['events'])) {
      for (final a in listOf(e['do']).cast<Json>()) {
        if (a['type'] == 'tiles') a['tiles'] = cells(a['tiles']);
        if (a['type'] == 'deadly') numbers(a, 'tiles');
      }
    }
  }

  // --------------------------------------------------------- what is named

  Json _ours(String key) => p.doc.putIfAbsent(key, () => <String, dynamic>{}) as Json;

  String _dialogue(String key) {
    final theirs = mapOf(from.doc['dialogues'])[key];
    if (theirs == null) return key;
    return _dialogues.putIfAbsent(key, () {
      final ours = _ours('dialogues');
      if (sameJson(ours[key], theirs)) return key;
      final free = CampaignEdits.free(key, (k) => ours.containsKey(k) || (k != key && CampaignEdits.mentions(p.doc['missions'], k)));
      bring('dialogue', key);
      ours[free] = take(theirs as Json);
      return free;
    });
  }

  String _book(String key) {
    final theirs = mapOf(from.doc['books'])[key];
    if (theirs == null) return key;
    return _books.putIfAbsent(key, () {
      final copy = deepCopy(theirs) as Json;
      if (copy['cover'] is String) copy['cover'] = _picture(PictureId.screen('${copy['cover']}')).name;
      for (final chapter in listOf(copy['chapters']).cast<Json>()) {
        if (chapter['from'] == kAfterVictory) continue;
        final opens = chapter.remove('from');
        final now = opens == null ? null : _opens(intOf(opens));
        if (now != null) chapter['from'] = now;
      }
      _walk(copy, _adopt);
      final ours = _ours('books');
      if (sameJson(ours[key], copy)) return key;
      final free = CampaignEdits.free(key, (k) => ours.containsKey(k) || (k != key && CampaignEdits.mentions(p.doc['missions'], k)));
      bring('book', copy['title']);
      ours[free] = copy;
      return free;
    });
  }

  /// The mission here that opens the chapters a mission of the other campaign opens; null: they are open from the start.
  int? _opens(int level) {
    if (_levels[level] case final now?) return now;
    final theirs = from.missions.where((m) => m['level'] == level).firstOrNull;
    final answer = ask(
      'opens/$level',
      'Chapters that open with "${theirs?['title'] ?? 'mission $level'}"',
      'That mission is not part of this campaign',
      [('', 'Open from the start'), for (final m in p.file.listed) ('${m['level']}', 'Open with mission ${p.missionLabel(m)}')],
      usual: '',
    );
    return int.tryParse(answer ?? '');
  }

  int _text(int id) {
    final theirs = mapOf(from.doc['texts'])['$id'];
    if (theirs == null) return id;
    return _texts.putIfAbsent('$id', () {
      bring('text about a leader', id);
      return p.addText(deepCopy(theirs) as Json);
    });
  }

  /// The English names of what is named in a copied record.
  void _names(Object? copied) {
    for (final MapEntry(key: name, value: english) in mapOf(from.doc['translations']).entries) {
      if (!mapOf(p.doc['translations']).containsKey(name) && CampaignEdits.mentions(copied, name)) _ours('translations')[name] = english;
    }
  }

  /// A picture of the other campaign; it takes the place of an original one only under a number of its own.
  PictureId _picture(PictureId id) => _pictures.putIfAbsent(id, () {
        final theirs = mapOf(from.doc['pictures'])['$id'];
        final fallen = id.kind == PictureKind.figure ? mapOf(from.doc['pictures'])['${PictureId.fallen(id.group, id.number)}'] : null;
        if (theirs == null && fallen == null) return id;
        final ours = mapOf(p.doc['pictures'])['$id'];
        if (theirs != null && sameJson(ours, theirs)) return id;
        final isFree = ours == null && !p.pictureExists(id);
        final to = isFree ? id : _freeLike(id);
        if (to == null) {
          final kind = '$id'.substring(0, '$id'.lastIndexOf('/') + 1);
          final own = [for (final key in mapOf(p.doc['pictures']).keys) if (key.startsWith(kind)) ?PictureId.parse(key)];
          final answer = ask('picture/$id', id.label, 'There is no number left for another picture of this kind', [
            ('$id', 'Show the picture this campaign has under its number'),
            for (final other in own) if (other != id) ('$other', 'Show ${other.label}'),
          ]);
          return PictureId.parse(answer ?? '$id') ?? id;
        }
        bring('picture', to.label);
        final copy = deepCopy(theirs ?? const <String, dynamic>{}) as Json;
        // The look of an original picture counted for how it fights and what the ground is.
        if (to != id && id.kind == PictureKind.figure && id.original != null) copy.putIfAbsent('like', () => id.number);
        if (id.kind == PictureKind.tile) copy['terrain'] = _record('tile_table', _terrainOf(const {}, int.parse(id.group), id.number));
        if (theirs != null) _ours('pictures')['$to'] = copy;
        if (fallen != null) _ours('pictures')['${PictureId.fallen(to.group, to.number)}'] = deepCopy(fallen);
        if (mapOf(from.doc['pictures'])['${id.english}'] case final Json english when id.kind.hasLanguages && !id.isEnglish) _ours('pictures')['${to.english}'] = deepCopy(english);
        return to;
      });

  PictureId? _freeLike(PictureId id) {
    if (id.kind.isNamed) {
      final name = CampaignEdits.free(id.name, (n) => p.pictureNames(id.kind).contains(n));
      return PictureId.parse('${id.kind.name}/$name');
    }
    final n = p.freeNumber(id.kind, id.group);
    return n == null ? null : PictureId.parse('${id.kind.name}/${id.group.isEmpty ? '' : '${id.group}/'}$n');
  }

  /// The number a record of a table has here. One the other campaign has not changed keeps its number.
  int _record(String table, int index) => _records.putIfAbsent('$table/$index', () {
        final all = mapOf(from.doc['tables'])[table];
        final theirs = all == null ? null : listOf(all).elementAtOrNull(index);
        if (theirs == null || sameJson(theirs, listOf(p.originals.tables[table]).elementAtOrNull(index))) return index;
        final ours = listOf(p.table(table));
        Json plain(Object? r) => {...mapOf(r)}..remove('id');
        final same = theirs is Json ? ours.indexWhere((r) => sameJson(plain(r), plain(theirs))) : ours.indexOf(theirs);
        if (same >= 0) return same;
        final kind = TableRecords.nameOfKind(table);
        final name = mapOf(theirs)[TableRecords.nameFieldOf(table)];
        if (ours.length >= p.mostRecords(table)) {
          final answer = ask('$table/$index', '${kind[0].toUpperCase()}${kind.substring(1)} $name', 'The table is full: ${ours.length} records',
              [for (final (i, r) in ours.indexed) ('$i', 'Use ${mapOf(r)[TableRecords.nameFieldOf(table)]}')]);
          return int.tryParse(answer ?? '') ?? index;
        }
        bring(kind, name);
        final own = p.ownTable(table) as List;
        own.add(theirs is Json ? {..._recordCopy(table, theirs), 'id': own.length} : theirs);
        return own.length - 1;
      });

  Json _recordCopy(String table, Json theirs) {
    final copy = deepCopy(theirs) as Json;
    _names(copy);
    if (table == 'items' && copy['icon'] is num) copy['icon'] = _picture(PictureId.item(intOf(copy['icon']))).number;
    if (copy['sounds'] is Json) _adopt(copy['sounds'] as Json);
    if (table == 'recruit_units') copy['sprite_id'] = _picture(PictureId.figure('oa', intOf(copy['sprite_id']))).number;
    if (table == 'tile_table' && copy['ground'] is num) copy['ground'] = _picture(PictureId.ground(intOf(copy['ground']))).number;
    return copy;
  }

  void _spells(Json leader) {
    final mask = maskOf(leader['spell_mask_hex']);
    final theirs = listOf(mapOf(mapOf(from.doc['tables'])['spells'])['spells']);
    for (var id = 0; id < theirs.length && id < p.spells.length; id++) {
      if (spellSt(mask, id) > 0 && !sameJson(theirs[id], p.spells[id])) {
        notes.add('The spell ${theirs[id]['name']} works as it does in this campaign. In the other one it has ${_values(mapOf(theirs[id]), mapOf(p.spells[id])).join('; ')}');
      }
    }
  }
}

extension Transfers on StudioProject {
  /// What a transfer would do, without doing it: [work] runs on a copy of the campaign.
  Transfer planTransfer(CampaignFile from, void Function(Transfer transfer) work, {Map<String, String> answers = const {}}) {
    final transfer = Transfer(this, from, answers: answers);
    final now = file.doc;
    file.doc = deepCopy(now) as Json;
    try {
      work(transfer);
    } finally {
      file.doc = now;
    }
    return transfer;
  }

  /// Copies a mission of any open campaign, with its second maps, behind the last one of this campaign. Returns what
  /// came along and what there is to say about it.
  Transfer copyMission(CampaignFile from, Json source, {Map<String, String> answers = const {}}) {
    final transfer = Transfer(this, from, answers: answers);
    var level = 1;
    edit(() {
      final parts = transfer.mission(source);
      level = intOf(parts.first['level']);
      (doc['missions'] as List).addAll(parts);
    }, name: 'Copy ${source['title']}');
    selectLevel(level);
    return transfer;
  }

  /// A copy of a record of the campaign [from] that is right here. Only inside [edit].
  Json adopted(Json record, CampaignFile from, [Map<String, String> answers = const {}]) => Transfer(this, from, answers: answers).take(record);

  /// A campaign of its own with one mission of the open one, to pass it on.
  Transfer missionAsCampaign(String name, Json mission) {
    final from = file;
    addCampaign(name);
    return copyMission(from, mission);
  }
}
