import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import '../models/audio.dart';
import '../models/campaign_edits.dart';
import '../models/checker.dart';
import '../models/studio_project.dart';
import '../models/table_records.dart';
import '../ui/map_painter.dart';
import 'assets.dart';
import 'editor_api.dart';
import 'studio_storage.dart';
import 'studio_storage_io.dart' show saveAll;

const int _maxBody = 32 * 1024 * 1024;
const Duration _timeout = Duration(seconds: 15);
const String _version = '5.0';

HttpServer? _server;

Future<String> start(StudioProject project, GameAssets assets, StudioSettings Function() settings, ApiLog log, int port) async {
  await stop();
  try {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, port);
    server.idleTimeout = _timeout;
    _server = server;
    final api = _Api(project, assets, settings, log, server.port);
    server.listen(api.handle);
    return 'http://127.0.0.1:${server.port}/api/schema';
  } on SocketException catch (e) {
    return 'Port $port of this computer is not free: ${e.message}';
  }
}

Future<void> stop() async {
  final server = _server;
  _server = null;
  await server?.close(force: true);
}

/// A request that cannot be answered as it is.
class _Refused implements Exception {
  final int status;
  final String message;
  final Json more;
  const _Refused(this.status, this.message, [this.more = const {}]);
}

class _Png {
  final Uint8List bytes;
  const _Png(this.bytes);
}

/// The body of a request that has none.
const Object _none = Object();

/// Top-level fields of a campaign that have calls of their own or are nobody's to change.
const List<String> _ownCalls = ['id', 'format', 'version', 'missions', 'tables'];

const String _locked = 'The original campaign is locked: copy it or one of its missions';

class _Api {
  final StudioProject p;
  final GameAssets assets;
  final StudioSettings Function() settings;
  final ApiLog log;
  final int port;

  /// What the last test play a script has started told about the events.
  List<Object?> _heard = [];
  _Api(this.p, this.assets, this.settings, this.log, this.port);

  CampaignSchema get schema => p.originals.schema;


  Future<void> handle(HttpRequest request) async {
    final response = request.response;
    try {
      final result = await _answer(request);
      if (result is _Png) {
        response.headers.contentType = ContentType('image', 'png');
        response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
        response.add(result.bytes);
      } else {
        if (result is Json && result['revision'] is int) response.headers.set(HttpHeaders.etagHeader, '"${result['revision']}"');
        _json(response, 200, result);
      }
    } on _Refused catch (e) {
      _json(response, e.status, {'error': e.message, ...e.more});
    } on TypeError catch (e) {
      _json(response, 400, {'error': 'A value of the body has the wrong type: $e'});
    } on Object catch (e) {
      // Whatever goes wrong, the client gets an answer.
      _json(response, 500, {'error': '$e'});
    }
    try {
      await response.close();
    } on Exception {
      // The client has gone.
    }
  }

  static void _json(HttpResponse response, int status, Object? body) {
    response.statusCode = status;
    response.headers.contentType = ContentType.json;
    response.headers.set(HttpHeaders.cacheControlHeader, 'no-store');
    response.write(jsonEncode(body));
  }

  Future<Object?> _answer(HttpRequest request) async {
    // A page in a browser could reach the port under a name of its own.
    final host = request.headers.value(HttpHeaders.hostHeader);
    if (host != '127.0.0.1:$port' && host != 'localhost:$port') throw _Refused(403, 'The host "$host" is not accepted');
    // A page may send a request without a body to any address; the browser tells where it comes from.
    final site = request.headers.value('sec-fetch-site') ?? 'none';
    if (request.headers.value('origin') != null || site != 'none') throw const _Refused(403, 'Pages in a browser are not accepted');
    final method = request.method;
    if (!const ['GET', 'POST', 'PUT', 'DELETE'].contains(method)) throw _Refused(405, '$method is not accepted');
    log.add('$method ${request.uri.path}');
    final body = method == 'GET' ? _none : await _body(request);
    if (method == 'PUT' && identical(body, _none)) throw const _Refused(400, 'PUT needs a JSON body');
    final parts = request.uri.pathSegments;
    if (parts.length < 2 || parts.first != 'api') throw const _Refused(404, 'GET /api/schema describes the calls');
    return _route(_Call(method, parts.sublist(1), request.uri.queryParameters, body, request.headers.value(HttpHeaders.ifMatchHeader)));
  }

  static Future<Object?> _body(HttpRequest request) async {
    final bytes = BytesBuilder(copy: false);
    try {
      await for (final chunk in request.timeout(_timeout)) {
        bytes.add(chunk);
        if (bytes.length > _maxBody) throw const _Refused(413, 'The body is too large');
      }
    } on TimeoutException {
      throw const _Refused(408, 'The body did not arrive in time');
    }
    if (bytes.isEmpty) return _none;
    if (request.headers.contentType?.mimeType != 'application/json') throw const _Refused(415, 'Content-Type must be application/json');
    try {
      return jsonDecode(utf8.decode(bytes.takeBytes()));
    } on FormatException catch (e) {
      throw _Refused(400, 'This is not JSON: ${e.message}');
    }
  }

  Future<Object?> _route(_Call c) async {
    switch ((c.method, c.path)) {
      case ('GET', ['schema']):
        return _schema();
      case ('GET', ['project']):
        return _project();
      case ('POST', ['save']):
        return {'written': await saveAll(p)};
      case ('GET', ['names']):
        return _names();
      case ('GET', ['tiles', final set]):
        return _tiles(set, c.query);
      case ('POST', ['campaigns']):
        return _newCampaign(_object(c.body));
      case ('PUT', ['campaigns', final id]):
        return _putCampaign(id, c);
      case (_, ['campaigns', final id, ...final rest]):
        return _campaign(_file(id), rest, c);
    }
    throw const _Refused(404, 'GET /api/schema describes the calls');
  }

  // ------------------------------------------------------------ campaigns

  Json _project() => {
        'data_root': p.dataRoot,
        'open': p.file.id,
        'level': p.level,
        'campaigns': [
          for (final f in p.files)
            {
              'id': f.id,
              'name': f.name,
              'locked': f.locked,
              'changed': f.dirty,
              'revision': f.stamp,
              'missions': [
                for (final m in f.missions) {'level': m['level'], 'title': m['title'], 'second_map_of': ?m['second_map_of']},
              ],
            },
        ],
      };

  Json _newCampaign(Json b) {
    _only(b, const ['name', 'copy_of'], 'A new campaign');
    final name = _text(b, 'name');
    _strict(name, schema.fieldType('campaign', 'name') ?? 'name', 'name');
    final from = b['copy_of'] == null ? null : _file(_text(b, 'copy_of'));
    p.addCampaign(name, from: from);
    return _written({'id': p.file.id});
  }

  Json _putCampaign(String id, _Call c) {
    if (id == kOriginalId) throw const _Refused(409, _locked);
    final doc = _object(c.body);
    if (doc['id'] != null && doc['id'] != id) throw _Refused(400, 'The body has the id "${doc['id']}", the address "$id"');
    doc['id'] = id;
    final existing = p.files.where((f) => f.id == id).firstOrNull;
    if (existing != null) {
      _show(existing);
      _fresh(c);
    }
    _strict(doc, 'campaign', 'campaign');
    final problem = p.importCampaign(doc);
    if (problem.isNotEmpty) throw _Refused(400, problem);
    return _written({'id': id});
  }

  Future<Object?> _campaign(CampaignFile f, List<String> rest, _Call c) async {
    _show(f);
    final reads = c.method == 'GET' || (c.method == 'POST' && rest.length == 1 && const ['open', 'playtest'].contains(rest.first));
    if (!reads) {
      _unlocked();
      _fresh(c);
    }
    switch ((c.method, rest)) {
      case ('GET', []):
        return {
          'revision': f.stamp,
          'campaign': c.query['maps'] == '0'
              ? {
                  ...p.doc,
                  'missions': [for (final m in p.file.missions) {...m}..remove('map')],
                }
              : p.doc,
        };
      case ('DELETE', []):
        await StudioStorage.deleteFile(p, p.file);
        p.closeId(f.id);
        return {'deleted': f.id};
      case ('GET', ['fields', final name]):
        return {'name': _field(name), 'revision': f.stamp, 'value': p.doc[name]};
      case ('PUT', ['fields', final name]):
        return _putField(_field(name), c.body);
      case ('GET', ['tables', final name]):
        return {'name': _table(name), 'own': p.hasOwnTable(name), 'revision': f.stamp, 'value': p.table(name)};
      case ('PUT', ['tables', final name]):
        return _putTable(_table(name), c.body);
      case ('DELETE', ['tables', final name]):
        if (p.hasOwnTable(_table(name))) p.dropTable(name);
        return _written({'name': name, 'own': false});
      case ('POST', ['missions']):
        return _newMission(_object(c.body));
      case (_, ['missions', final level, ...final action]):
        return _onMission(c, _mission(level), action);
      case ('GET', ['check']):
        return {
          'revision': f.stamp,
          'found': [for (final x in Checker.run(p, assets.font)) _finding(x)],
        };
      case ('POST', ['playtest']):
        final party = _object(c.body);
        _mission('${party['level']}');
        final heard = _heard = [];
        return {'message': await StudioStorage.testPlay(p, settings(), party, (line) => heard.add(jsonDecode(line)))};
      case ('GET', ['playtest']):
        return {'told': _heard};
      case ('POST', ['open']):
        return _project();
    }
    throw const _Refused(404, 'GET /api/schema describes the calls');
  }

  /// Opens a campaign in the editor: a call changes the campaign its address names, and the person sees it.
  void _show(CampaignFile f) {
    if (p.file != f) p.select(p.files.indexOf(f));
  }

  void _unlocked() {
    if (p.locked) throw const _Refused(409, _locked);
  }

  /// Refuses a change based on an older state of the campaign (If-Match or ?revision=).
  void _fresh(_Call c) {
    final asked = c.query['revision'] ?? c.ifMatch?.replaceFirst('W/', '').replaceAll('"', '').trim();
    if (asked == null) return;
    if (int.tryParse(asked) != p.file.stamp) {
      throw _Refused(409, 'The campaign has changed since revision $asked; it is at revision ${p.file.stamp} now. Read it again.',
          {'revision': p.file.stamp});
    }
  }

  /// The answer to a change: what it made, the new revision and the errors the check finds now.
  Json _written(Json made) => {
        ...made,
        'revision': p.file.stamp,
        'problems': [
          for (final x in Checker.run(p, assets.font))
            if (x.error) _finding(x)..remove('error'),
        ],
      };

  static Json _finding(Finding x) => {
        'error': x.error,
        'level': x.level,
        'page': x.spot.area.name,
        if (x.spot.list.isNotEmpty) 'list': x.spot.list,
        'index': ?x.spot.index,
        'action': ?x.spot.action,
        if (x.spot.condition.isNotEmpty) 'condition': x.spot.condition,
        if (x.spot.field.isNotEmpty) 'field': x.spot.field,
        'key': ?x.spot.key,
        'text': x.text,
      };

  List<String> get _fieldNames => schema.fieldsOf('campaign').where((f) => !_ownCalls.contains(f)).toList();

  String _field(String name) {
    if (!_fieldNames.contains(name)) {
      throw _Refused(404, 'There is no field "$name" here; fields: ${_fieldNames.join(', ')}. Missions and tables have calls of their own');
    }
    return name;
  }

  Json _putField(String name, Object? value) {
    if (value == null) {
      if (schema.isNeeded('campaign', name)) throw _Refused(400, 'A campaign needs "$name"');
    } else {
      _strict(value, schema.fieldType('campaign', name)!, name);
    }
    p.edit(() => value == null ? p.doc.remove(name) : p.doc[name] = value, rebuild: true);
    return _written({'name': name});
  }

  Json _putTable(String name, Object? value) {
    if (value == null) {
      final used = p.usedAdded(name).values.expand((u) => u).map((u) => u.text).toSet();
      if (used.isNotEmpty) throw _Refused(409, 'Records this campaign has added are still used: ${used.take(8).join('; ')}');
      if (p.hasOwnTable(name)) p.dropTable(name);
    } else {
      _strict(value, schema.fieldType('tables', name) ?? 'tables', 'tables / $name');
      p.edit(() => (p.doc.putIfAbsent('tables', () => <String, dynamic>{}) as Json)[name] = value, rebuild: true);
    }
    return _written({'name': name, 'own': p.hasOwnTable(name)});
  }

  // ------------------------------------------------------------- missions

  Json _newMission(Json b) {
    if (b['copy_of'] != null) {
      _only(b, const ['copy_of'], 'A copied mission');
      final source = _object(b['copy_of'], '"copy_of"');
      _only(source, const ['campaign', 'level'], '"copy_of"');
      final from = _file(_text(source, 'campaign'));
      final level = _int(source, 'level');
      final m = from.missions.where((m) => intOf(m['level']) == level).firstOrNull;
      if (m == null) throw _Refused(404, 'The campaign "${from.id}" has no mission with the level $level');
      if (m.containsKey('second_map_of')) throw _Refused(400, 'Mission $level is a second map: copy mission ${m['second_map_of']}, it comes along');
      final open = p.planTransfer(from, (t) => t.mission(m)).choices.values.where((c) => c.answer == null);
      if (open.isNotEmpty) throw _Refused(409, 'Not copied, in the editor you can decide about it: ${open.map((c) => '${c.what}: ${c.why}').join('; ')}');
      p.copyMission(from, m);
      return _written({'level': p.level});
    }
    _only(b, const ['title', 'width', 'height', 'tile_set', 'ground', 'second_map_of'], 'A new mission');
    final title = _text(b, 'title');
    _strict(title, 'line', 'title');
    final width = _int(b, 'width', min: kMinSize, max: kMaxWidth);
    final height = _int(b, 'height', min: kMinSize, max: kMaxHeight);
    final tileSet = b['tile_set'] == null ? 1 : _int(b, 'tile_set', min: 1, max: kTileSets);
    final ground = b['ground'] == null ? p.usualGround(tileSet) : _int(b, 'ground', min: 0, max: 255);
    final main = b['second_map_of'] == null ? null : _mission('${_int(b, 'second_map_of')}');
    if (main != null && main.containsKey('second_map_of')) throw const _Refused(400, 'A second map has no second map of its own');
    p.addMission(title: title, width: width, height: height, tileSet: tileSet, ground: ground, secondOf: main == null ? null : intOf(main['level']));
    return _written({'level': p.level});
  }

  Future<Object?> _onMission(_Call c, Json m, List<String> action) async {
    final level = intOf(m['level']);
    switch ((c.method, action)) {
      case ('GET', []):
        final grid = p.grid(level);
        return {
          'revision': p.file.stamp,
          'mission': {
            ...m,
            'tiles': [
              for (var y = 0; y <= grid.height; y++) [for (var x = 0; x <= grid.width; x++) grid.tile(x, y)],
            ],
          }..remove('map'),
        };
      case ('GET', ['render.png']):
        return _Png(await renderMap(p, assets, m, layers: c.query['grid'] == '1' ? MapLayers.numberedCells : MapLayers.plain));
      case ('PUT', []):
        _replace(level, _object(c.body));
      case ('DELETE', []):
        p.removeMission(level);
        return _written({'deleted': level});
      case ('POST', ['paint']):
        final b = _object(c.body);
        _only(b, const ['cells'], 'paint');
        final raw = b['cells'];
        if (raw is! List || raw.isEmpty) throw const _Refused(400, '"cells" must be a list of [x, y, tile]');
        final grid = p.grid(level);
        final cells = [for (final (i, cell) in raw.indexed) _cell(cell, grid, 'cells ${i + 1}')];
        p.editGrid(level, (g) {
          for (final (x, y, tile) in cells) {
            g.setTile(x, y, tile);
          }
        });
      case ('POST', ['fill']):
        final b = _object(c.body);
        _only(b, const ['x', 'y', 'tile'], 'fill');
        final (x, y, tile) = _cell([b['x'], b['y'], b['tile']], p.grid(level), 'fill');
        p.editGrid(level, (g) => g.fill(x, y, tile));
      default:
        throw const _Refused(404, 'GET /api/schema describes the calls');
    }
    return _written({'level': level});
  }

  /// An [x, y, tile] of the map.
  static (int, int, int) _cell(Object? cell, TileGrid grid, String at) {
    if (cell is! List || cell.length != 3 || !cell.every(_isInt)) throw _Refused(400, '$at: a cell is [x, y, tile], three whole numbers');
    final (x, y, tile) = (intOf(cell[0]), intOf(cell[1]), intOf(cell[2]));
    if (!grid.contains(x, y)) {
      throw _Refused(400, '$at: ($x, $y) is outside the map, which has the columns 0 to ${grid.width} and the rows 0 to ${grid.height}');
    }
    if (tile < 0 || tile > 255) throw _Refused(400, '$at: a tile is a number from 0 to 255, not $tile');
    return (x, y, tile);
  }

  void _replace(int level, Json mission) {
    if (mission.containsKey('level') && mission['level'] != level) {
      throw _Refused(400, 'The body has the level ${mission['level']}, the address $level; a mission keeps its level');
    }
    if (mission.containsKey('tiles') && mission.containsKey('map')) throw const _Refused(400, 'Send "tiles" or "map", not both');
    final width = _int(mission, 'width', min: kMinSize, max: kMaxWidth);
    final height = _int(mission, 'height', min: kMinSize, max: kMaxHeight);
    mission['level'] = level;
    final tiles = mission.remove('tiles');
    if (tiles != null) {
      if (tiles is! List || tiles.length != height + 1) throw _Refused(400, '"tiles" must have ${height + 1} rows (0 to $height)');
      // Bytes beyond the cells stay as they were; some original maps have them.
      final grid = TileGrid.ofMission({'width': width, 'height': height, 'map': p.missionOf(level)!['map']});
      for (final (y, row) in tiles.indexed) {
        if (row is! List || row.length != width + 1) throw _Refused(400, '"tiles" row $y must have ${width + 1} tiles (columns 0 to $width)');
        for (final (x, tile) in row.indexed) {
          if (!_isInt(tile) || intOf(tile) < 0 || intOf(tile) > 255) throw _Refused(400, '"tiles" row $y column $x: a tile is a number from 0 to 255');
          grid.setTile(x, y, intOf(tile));
        }
      }
      mission['map'] = grid.encode();
    }
    mission.putIfAbsent('map', () => p.missionOf(level)!['map']);
    if (!TileGrid.isMap(mission['map'])) throw const _Refused(400, '"map" holds no map: Base64 of 64 x 65 bytes');
    _strict(mission, 'mission', 'mission');
    final missions = <dynamic>[for (final m in p.doc['missions'] as List) m['level'] == level ? mission : m];
    final problem = campaignProblem({...p.doc, 'missions': missions}, p.originals);
    if (problem.isNotEmpty) throw _Refused(400, problem);
    p.edit(() => p.doc['missions'] = missions, rebuild: true);
  }

  // ------------------------------------------------------- names and tiles

  Json _names() => {
        'portraits': p.originals.portraits,
        'pictures': {for (final (name, label) in kBackgrounds) '$name': label},
        'sounds': {for (final (name, label) in p.soundOptions) '$name': label},
        'music': {for (final (piece, label) in p.musicOptions) '$piece': label},
        'battle_backgrounds': [for (var i = 0; i < 5; i++) i],
        'light': {
          for (final (name, options) in [
            ('time', kTimesOfDay), ('weather', kWeathers), ('strength', kStrengths), ('mood', kMoods), ('sun', kSunSides), //
          ])
            name: {for (final (v, label) in options) '$v': label},
        },
        'battle_grounds': [for (var i = 0; i < kGroundPictures; i++) i],
        'heroes': {for (final key in p.heroKeys) key: p.whoName('hero:$key')},
        'figures': {
          for (final e in kFigureCounts.entries) e.key: {'rows': e.value, 'of': _sheetOf(e.key)},
        },
        'figure_rules': 'A leader\'s portrait_id is 100 + his row of "el" (heroes: "ol"); combat_archetype is the row of his '
            'units in "ea" (units of heroes: "oa"). A speaker names a sheet and a row of it.',
        'move_types': {for (final (v, label) in kMoveTypes) '$v': label},
        'ai_modes': {for (final (v, label) in kAiModes) '$v': label},
        'tactics': {for (final (v, label) in kTactics) '$v': label},
        'sides': {for (final (v, label) in kSides) '$v': label},
        'spell_effects': {for (final (v, label) in kEffects) '$v': label},
        'spell_targets': {for (final (v, label) in kTargetModes) '$v': label},
        'original_dialogues': p.originals.dialogueKeys,
        'original_texts': {
          'info': [for (final (id, _) in p.originals.texts('infos')) id],
          'last_words': [for (final (id, _) in p.originals.texts('deaths')) id],
        },
        'tables': kCampaignTables,
        'tile_sets': [for (var i = 1; i <= kTileSets; i++) i],
        'unused_tile_sets': kUnusedTileSets,
      };

  static String _sheetOf(String sheet) => switch (sheet) {
        'ol' => 'heroes',
        'el' => 'other leaders',
        'oa' => 'units of heroes',
        _ => 'other units',
      };

  Future<Object?> _tiles(String name, Map<String, String> query) async {
    final png = name.endsWith('.png');
    final set = int.tryParse(png ? name.substring(0, name.length - 4) : name);
    if (set == null || set < 1 || set > kTileSets) throw const _Refused(404, 'Tile sets are numbered 1 to $kTileSets');
    if (png) return _Png(await renderTileSheet(p, assets, set));
    var mission = <String, dynamic>{'tile_set': set};
    var table = listOf(p.originals.tables['tile_table']).cast<Json>();
    if (query['campaign'] != null) {
      _show(_file(query['campaign']!));
      table = p.terrain;
      if (query['level'] != null) {
        mission = _mission(query['level']!);
        final own = intOf(mission['tile_set'], 1);
        if (own != set) throw _Refused(400, 'Mission ${mission['level']} uses the tile set $own');
      }
    }
    return {
      'tile_set': set,
      'campaign': ?query['campaign'],
      'level': ?mission['level'],
      'about': 'One entry per tile number: its terrain (row of tile_table) and the name of it, the cost of a step per way of '
          'moving in 1/256 of a step (from $kImpassable on nobody can enter), the fight bonus per way of moving, and whether the '
          'tile has a picture. GET /api/tiles/$set.png shows the pictures.',
      'ways_of_moving': {
        for (final w in kMoveClasses) w: [for (final (v, _) in kMoveTypes) if (moveClassOf(intOf(v)) == w) v],
      },
      'tiles': [for (var tile = 0; tile < 256; tile++) _tile(mission, table, tile)],
    };
  }

  Json _tile(Json mission, List<Json> table, int tile) {
    final index = p.terrainIndex(mission, tile);
    final entry = index < table.length ? table[index] : <String, dynamic>{};
    final cost = {for (final w in kMoveClasses) w: intOf(mapOf(entry[w])['cost'], kImpassable)};
    return {
      'tile': tile,
      'terrain': index,
      'name': entry['name'] ?? '',
      'picture': tile < kTilesPerSet && assets.tilePicture(intOf(mission['tile_set'], 1), tile).exists,
      'cost': cost,
      'blocked': [for (final e in cost.entries) if (e.value >= kImpassable) e.key],
      'bonus': {for (final w in kMoveClasses) w: intOf(mapOf(entry[w])['bonus'])},
    };
  }

  // ------------------------------------------------------ parts of a call

  static bool _isInt(Object? v) => v is int || (v is double && v.isFinite && v == v.roundToDouble());

  static Json _object(Object? body, [String what = 'The body']) =>
      body is Json ? body : throw _Refused(400, '$what must be a JSON object');

  static int _int(Json b, String key, {int? min, int? max}) {
    final v = b[key];
    if (!_isInt(v)) throw _Refused(400, '"$key" must be a whole number');
    final n = intOf(v);
    if ((min != null && n < min) || (max != null && n > max)) throw _Refused(400, '"$key" must be from $min to $max, not $n');
    return n;
  }

  static String _text(Json b, String key) {
    final v = b[key];
    return v is String && v.isNotEmpty ? v : throw _Refused(400, '"$key" must be a text');
  }

  /// Refuses fields a call does not know.
  static void _only(Json b, List<String> known, String what) {
    final other = b.keys.where((k) => !known.contains(k)).toList();
    if (other.isNotEmpty) throw _Refused(400, '$what has no ${other.map((k) => '"$k"').join(', ')}; it takes ${known.join(', ')}');
  }

  /// Refuses what the format does not allow. Parts may be missing: the check names them.
  void _strict(Object? value, Object type, String what) {
    final faults = schema.faults(value, type: type, strictness: Strictness.api);
    if (faults.isEmpty) return;
    final shown = faults.take(6).map((f) => f == 'format' ? what : '$what / $f').join('; ');
    throw _Refused(400, 'Not as the format says: $shown${faults.length > 6 ? ' and ${faults.length - 6} more' : ''}');
  }

  CampaignFile _file(String id) => p.files.where((f) => f.id == id).firstOrNull ?? (throw _Refused(404, 'There is no campaign "$id"'));

  Json _mission(String level) =>
      p.missionOf(int.tryParse(level) ?? -1) ?? (throw _Refused(404, 'The campaign "${p.file.id}" has no mission with the level $level'));

  static String _table(String name) =>
      kCampaignTables.contains(name) ? name : throw _Refused(404, 'There is no table "$name"; tables: ${kCampaignTables.join(', ')}');

  // ---------------------------------------------------------------- schema

  Json _schema() => {
        'service': 'Morgan Studio editor API',
        'version': _version,
        'base_url': 'http://127.0.0.1:$port',
        'format': 'Campaigns, missions and tables have the fields of morgan_godot/data/campaign_schema.json; those of the original '
            'show how they are used. GET /api/names lists the names and numbers they can use, GET /api/tiles/{tile_set} what '
            'each tile number is.',
        'rules': [
          'Only the hosts 127.0.0.1:$port and localhost:$port are accepted, and no pages in a browser.',
          'A body is JSON with Content-Type: application/json, at most ${_maxBody ~/ 1024 ~/ 1024} MiB. A POST or DELETE with '
              'nothing to send needs no body.',
          'Every call under /api/campaigns/{id} opens that campaign in the editor window, so the person sees what changes. '
              'Changes can be undone there; POST /api/save writes them to the files.',
          'Every campaign has a revision that changes with every change, undo included. GET answers carry it, also as ETag. '
              'A change sent with If-Match: "N" or ?revision=N is refused with 409 when the campaign is no longer at N.',
          'A change answers {revision, problems}, with what it made: problems are the errors the check finds in the whole '
              'campaign afterwards.',
          'A change is refused with 400 and the place when a value is outside what the format allows or a field is unknown to '
              'it. What is only missing is taken and shows in problems.',
          'The campaign "$kOriginalId" is locked (409): copy it, or one of its missions.',
          'Errors: {"error": text} with 400 (the call is wrong), 403, 404 (no such thing), 405, 408, 409 (locked, or changed '
              'meanwhile), 413, 415, 500.',
          'Slots and list places in the texts of the check count from 1, as the editor shows them; in the file "slot": 3 is slot 4.',
        ],
        'map': 'A map has (height + 1) rows of (width + 1) tiles: "tiles"[y][x]. The game does not show row 0 and column 0; it '
            'shows the last row and column, but nobody can stand there. Width 8 to $kMaxWidth, height 8 to $kMaxHeight, tiles 0 to 255.',
        'endpoints': {
          'GET /api/schema': 'This description',
          'GET /api/project': 'Data folder, campaigns with revision and missions, the open one; "level" is the mission the editor window shows',
          'POST /api/save': 'Writes every changed campaign: {written: [files]}',
          'GET /api/names': 'Portraits, pictures, sounds, music, figures, heroes, move types and the other names and numbers a campaign uses',
          'GET /api/tiles/{tile_set}': 'Each tile number of a set: terrain, name, step costs, blocked ways of moving, fight bonus. '
              '?campaign=ID, also &level=N: with the campaign\'s own tile_table and the mission\'s terrain',
          'GET /api/tiles/{tile_set}.png': 'Picture of the 256 tiles of a set with their numbers; crossed out: no picture',
          'POST /api/campaigns': 'New campaign {name, copy_of?: id} → {id, revision, problems}',
          'GET /api/campaigns/{id}': '{revision, campaign}; ?maps=0 leaves out the maps of the missions',
          'PUT /api/campaigns/{id}': 'Replaces or adds a whole campaign: the body is a campaign as GET gives it, with its maps',
          'DELETE /api/campaigns/{id}': 'Deletes a campaign; its file goes to the backup folder',
          'GET /api/campaigns/{id}/fields/{name}': '{name, revision, value} of a top-level field: ${_fieldNames.join(', ')}',
          'PUT /api/campaigns/{id}/fields/{name}': 'The body is the new value; null removes the field',
          'GET /api/campaigns/{id}/tables/{name}': '{name, own, revision, value}: the campaign\'s own table, or the original one. '
              'Tables: ${kCampaignTables.join(', ')}',
          'PUT /api/campaigns/{id}/tables/{name}': 'The body is the campaign\'s own table, whole',
          'DELETE /api/campaigns/{id}/tables/{name}': 'Back to the original table',
          'POST /api/campaigns/{id}/missions': 'New mission {title, width, height, tile_set?, ground?, second_map_of?}, or '
              '{copy_of: {campaign, level}} with its second maps, dialogues and texts → {level, revision, problems}',
          'GET /api/campaigns/{id}/missions/{level}': '{revision, mission}: the mission with "tiles" instead of "map"',
          'PUT /api/campaigns/{id}/missions/{level}': 'Replaces a mission: the body is a mission as GET gives it. "tiles" or "map" '
              'replaces the map; without either the map stays',
          'DELETE /api/campaigns/{id}/missions/{level}': 'Removes a mission with its second maps',
          'POST /api/campaigns/{id}/missions/{level}/paint': '{cells: [[x, y, tile], …]}',
          'POST /api/campaigns/{id}/missions/{level}/fill': '{x, y, tile}: the connected area of the same tile',
          'GET /api/campaigns/{id}/missions/{level}/render.png': 'The map as the game shows it, with the figures; ?grid=1 adds the '
              'lines of the cells and the numbers of every fifth column and row',
          'GET /api/campaigns/{id}/check': '{revision, found: [{error, level, page, text}]}: what would not work in the game',
          'POST /api/campaigns/{id}/playtest': 'Starts the game on a mission: {level, gold?, bag?: [items], heroes?: {KEY: {class, xp, items, dead}}}',
          'GET /api/campaigns/{id}/playtest': '{told: [...]}: what the events did in the last test play started here (morgan_godot/src/app/EventTrace.gd)',
          'POST /api/campaigns/{id}/open': 'Shows the campaign in the editor window',
        },
      };
}

/// One request: method, path after /api/, query, body (or [_none]) and If-Match.
class _Call {
  final String method;
  final List<String> path;
  final Map<String, String> query;
  final Object? body;
  final String? ifMatch;
  const _Call(this.method, this.path, this.query, this.body, this.ifMatch);
}
