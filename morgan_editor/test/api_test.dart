import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/services/assets.dart';
import 'package:morgan_editor/services/editor_api.dart';
import 'package:morgan_editor/services/studio_storage.dart';
import 'game_data.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  // The binding answers every request with 400; these tests speak with a real server.
  HttpOverrides.global = null;
  late Directory dir;
  late StudioProject p;
  late String base;
  final assets = GameAssets();
  final client = HttpClient();

  setUpAll(() async {
    dir = copyGame();
    p = StudioProject();
    await StudioStorage.load(p, '${dir.path}/data');
    await assets.load(p);
  });
  tearDownAll(() => dir.deleteSync(recursive: true));

  setUp(() async {
    final campaigns = Directory('${dir.path}/data/campaigns');
    if (campaigns.existsSync()) campaigns.deleteSync(recursive: true);
    p = StudioProject();
    await StudioStorage.load(p, '${dir.path}/data');
    final schema = await EditorApi.start(p, assets, () => const StudioSettings(), port: 0);
    base = schema.replaceFirst('/schema', '');
  });
  tearDown(EditorApi.stop);

  /// Status, headers and answer of a call; [body] null sends none.
  Future<(int, HttpHeaders, dynamic)> send(String method, String path,
      {Object? body, bool raw = false, String type = 'application/json', String? host, String? ifMatch, Map<String, String> more = const {}}) async {
    final request = await client.openUrl(method, Uri.parse('$base/$path'));
    if (host != null) request.headers.set(HttpHeaders.hostHeader, host);
    if (ifMatch != null) request.headers.set(HttpHeaders.ifMatchHeader, ifMatch);
    more.forEach(request.headers.set);
    if (body != null || raw) {
      request.headers.set(HttpHeaders.contentTypeHeader, type);
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final bytes = await response.fold<List<int>>([], (all, chunk) => all..addAll(chunk));
    final png = response.headers.contentType?.mimeType == 'image/png';
    return (response.statusCode, response.headers, png ? bytes : jsonDecode(utf8.decode(bytes)));
  }

  Future<(int, dynamic)> call(String method, String path, [Object? body]) async {
    final (status, _, answer) = await send(method, path, body: body);
    return (status, answer);
  }

  Future<int> status(String method, String path, [Object? body]) async => (await call(method, path, body)).$1;

  Future<String> error(String method, String path, [Object? body]) async => '${(await call(method, path, body)).$2['error']}';

  Future<Json> mission(String campaign, int level) async => (await call('GET', 'campaigns/$campaign/missions/$level')).$2['mission'] as Json;

  Future<void> newCampaign([String name = 'Probe']) async {
    expect(await status('POST', 'campaigns', {'name': name}), 200);
    expect(await status('POST', 'campaigns/${p.file.id}/missions', {'title': 'Eins', 'width': 20, 'height': 15, 'ground': 4}), 200);
  }

  group('calls', () {
    test('the schema describes the calls under the campaigns; the old ones are gone', () async {
      final (_, schema) = await call('GET', 'schema');
      expect(schema['version'], '5.0');
      expect((schema['endpoints'] as Json).keys, contains('PUT /api/campaigns/{id}/missions/{level}'));
      expect(schema['map'], contains('(height + 1) rows'));
      for (final old in ['missions/1', 'check', 'tables/items']) {
        expect(await status('GET', old), 404, reason: old);
      }
      expect(await status('POST', 'missions', {'title': 'x'}), 404);
      expect((await send('GET', 'project', host: 'evil.example')).$1, 403);
      // What a page of another site can send without being asked first.
      expect((await send('POST', 'save', more: {'Origin': 'https://evil.example'})).$1, 403);
      expect((await send('GET', 'project', more: {'Sec-Fetch-Site': 'cross-site'})).$1, 403);
      expect((await send('GET', 'project', more: {'Sec-Fetch-Site': 'none'})).$1, 200);
      expect(await status('PATCH', 'project'), 405);
    });

    test('names and tiles say what a campaign can use', () async {
      final (_, names) = await call('GET', 'names');
      expect(names['portraits'], contains('ghorl'));
      expect((names['sounds'] as Json).keys, containsAll(['arrow', 'sword', 'death']));
      expect(names['figures']['el']['rows'], 53);
      expect(names['heroes'], containsPair('Raven', isA<String>()));
      final (_, tiles) = await call('GET', 'tiles/1');
      final list = (tiles['tiles'] as List).cast<Json>();
      expect(list, hasLength(256));
      expect(list.where((t) => '${t['name']}'.isNotEmpty), isNotEmpty);
      for (final t in list) {
        expect(t['blocked'], [for (final e in (t['cost'] as Json).entries) if ((e.value as int) >= 3000) e.key]);
      }
      expect(list.where((t) => t['picture'] == false).map((t) => t['tile']), containsAll([200, 255]));
      final (code, headers, picture) = await send('GET', 'tiles/1.png');
      expect((code, headers.contentType?.mimeType), (200, 'image/png'));
      expect((picture as List).take(4), [0x89, 0x50, 0x4E, 0x47]);
      expect(await status('GET', 'tiles/21'), 404);
      expect(await status('GET', 'tiles/x'), 404);
      await newCampaign();
      expect(await status('GET', 'tiles/2?campaign=probe&level=1'), 400);
      final (_, own) = await call('GET', 'tiles/1?campaign=probe&level=1');
      expect(own['level'], 1);
    });

    test('a POST or DELETE needs no body, a PUT does; a body must be JSON', () async {
      await newCampaign();
      expect(await status('POST', 'save'), 200);
      expect(await status('POST', 'campaigns/probe/missions', {'title': 'Zwei', 'width': 10, 'height': 10}), 200);
      expect(await status('DELETE', 'campaigns/probe/missions/2'), 200);
      expect(await status('PUT', 'campaigns/probe/fields/name'), 400);
      expect((await send('POST', 'save', body: {}, type: 'text/plain')).$1, 415);
    });
  });

  group('changes', () {
    test('new missions, painting and filling take only what fits', () async {
      expect(await error('POST', 'campaigns', {'name': 'Probe', 'colour': 'red'}), contains('"colour"'));
      expect(await status('POST', 'campaigns', {'name': 'Probe', 'copy_of': 'nothing'}), 404);
      expect(await status('POST', 'campaigns', {'name': 'x' * 61}), 400);
      final (_, made) = await call('POST', 'campaigns', {'name': 'Probe'});
      expect(made['id'], 'probe');
      expect(made['revision'], isA<int>());
      expect((made['problems'] as List).map((x) => x['text']), contains('The campaign has no mission'));
      for (final bad in <Json>[
        {'title': 'x', 'width': 100, 'height': 15},
        {'title': 'x', 'width': 20, 'height': 7},
        {'title': 'x', 'width': 20.5, 'height': 15},
        {'title': 'x', 'width': 20, 'height': 15, 'tile_set': 0},
        {'title': 'x', 'width': 20, 'height': 15, 'tile_set': 21},
        {'title': 'x', 'width': 20, 'height': 15, 'ground': 256},
        {'title': 'x', 'width': 20, 'height': 15, 'size': 3},
        {'width': 20, 'height': 15},
        {'title': 'x', 'width': 20, 'height': 15, 'second_map_of': 5},
      ]) {
        expect(await status('POST', 'campaigns/probe/missions', bad), anyOf(400, 404), reason: '$bad');
      }
      expect(p.file.missions, isEmpty);
      expect((await call('POST', 'campaigns/probe/missions', {'title': 'Eins', 'width': 20, 'height': 15})).$2['level'], 1);
      expect(await error('POST', 'campaigns/probe/missions/1/paint', {'cells': [[2, 2, 300]]}), contains('0 to 255'));
      expect(await error('POST', 'campaigns/probe/missions/1/paint', {'cells': [[21, 2, 3]]}), contains('(21, 2) is outside the map'));
      expect(await error('POST', 'campaigns/probe/missions/1/paint', {'cells': [[1, 2, 3], [1, 16, 3]]}), contains('cells 2'));
      for (final cells in [null, [], [[1, 2]], ['a'], [[1, 2, null]], [[1.5, 2, 3]], 3]) {
        expect(await status('POST', 'campaigns/probe/missions/1/paint', {'cells': cells}), 400, reason: '$cells');
      }
      expect(await status('POST', 'campaigns/probe/missions/1/fill', {'x': 30, 'y': 0, 'tile': 5}), 400);
      expect(await status('POST', 'campaigns/probe/missions/1/fill', {'x': 0, 'y': 0, 'tile': -1}), 400);
      expect(p.grid(1).tile(1, 2), isNot(3));
      expect(await status('POST', 'campaigns/probe/missions/1/paint', {'cells': [[1, 2, 3], [20, 15, 9]]}), 200);
      expect(await status('POST', 'campaigns/probe/missions/1/fill', {'x': 5, 'y': 5, 'tile': 7}), 200);
      final m = await mission('probe', 1);
      expect(m.containsKey('map'), isFalse);
      expect(m['tiles'], hasLength(16));
      expect(m['tiles'][0], hasLength(21));
      expect((m['tiles'][2][1], m['tiles'][15][20], m['tiles'][10][10]), (3, 9, 7));
    });

    test('a mission comes back as it was sent, or is refused with the place', () async {
      await newCampaign();
      final m = await mission('probe', 1);
      expect(await status('PUT', 'campaigns/probe/missions/1', m), 200);
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'level': 7}), contains('keeps its level'));
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'map': TileGrid.filled(1)}), contains('not both'));
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'tiles': (m['tiles'] as List).sublist(1)}), contains('16 rows'));
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'foo': 1}), contains('foo is no field'));
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'width': 70}), contains('"width"'));
      expect(
        await error('PUT', 'campaigns/probe/missions/1', {
          ...m,
          'initial_enemies': [{'slot': 9}],
        }),
        contains('initial_enemies 1 / slot'),
      );
      expect(
        await error('PUT', 'campaigns/probe/missions/1', {
          ...m,
          'army': [{'name': 'Grimm', 'le': 15}],
        }),
        contains('army 1 / le'),
      );
      expect(
        await error('PUT', 'campaigns/probe/missions/1', {
          ...m,
          'army': [{'name': 'Grimm', 'colour': 1}],
        }),
        contains('army 1 / colour is no field'),
      );
      expect(await error('PUT', 'campaigns/probe/missions/1', {...m, 'events': [{'do': [{'type': 'x'}]}]}), contains('Not as the format says'));
      final tiles = [for (final row in m['tiles'] as List) [for (final _ in row as List) 6]];
      final (_, answer) = await call('PUT', 'campaigns/probe/missions/1', {...m, 'tiles': tiles, 'title': 'Zwei'});
      expect(answer['level'], 1);
      expect((p.grid(1).tile(20, 15), p.mission!['title'], p.mission!.containsKey('tiles')), (6, 'Zwei', false));
      // Without tiles and map, the map stays.
      expect(await status('PUT', 'campaigns/probe/missions/1', {...m..remove('tiles'), 'title': 'Drei'}), 200);
      expect(p.grid(1).tile(20, 15), 6);
    });

    test('names the game does not have are errors of the check', () async {
      await newCampaign();
      final m = await mission('probe', 1);
      final (_, answer) = await call('PUT', 'campaigns/probe/missions/1', {
        ...m,
        'briefing': {'portrait': 'niemand', 'picture': 'nirgends'},
        'chests': [{'x': 3, 'y': 3, 'sound': 'gong'}],
        'speakers': {'99': {'x': 2, 'y': 2, 'sheet': 'zz', 'row': 0}},
      });
      final texts = [for (final x in answer['problems'] as List) '${x['text']}'];
      expect(texts, containsAll([contains('no portrait "niemand"'), contains('no picture "nirgends"'), contains('no sound "gong"'), contains('no sheet of figures "zz"')]));
      expect((await call('GET', 'campaigns/original/check')).$2['found'].where((x) => x['error'] == true), isEmpty);
    });

    test('fields and tables are changed one by one', () async {
      await newCampaign();
      expect((await call('GET', 'campaigns/probe/fields/starting_gold')).$2['value'], 300);
      expect(await status('PUT', 'campaigns/probe/fields/starting_gold', 500), 200);
      expect(p.doc['starting_gold'], 500);
      expect(await status('PUT', 'campaigns/probe/fields/starting_gold', -5), 400);
      expect(await status('PUT', 'campaigns/probe/fields/name', null), 400);
      expect(await status('PUT', 'campaigns/probe/fields/description', 'Kurz'), 200);
      expect((await send('PUT', 'campaigns/probe/fields/description', raw: true)).$1, 200);
      expect(p.doc.containsKey('description'), isFalse);
      for (final field in ['missions', 'tables', 'id', 'format', 'colour']) {
        expect(await status('GET', 'campaigns/probe/fields/$field'), 404, reason: field);
      }
      final (_, items) = await call('GET', 'campaigns/probe/tables/items');
      expect(items['own'], isFalse);
      final list = items['value'] as List;
      list[1]['name'] = 'Dolch';
      expect((await call('PUT', 'campaigns/probe/tables/items', list)).$2['own'], isTrue);
      expect(await error('PUT', 'campaigns/probe/tables/items', [{'name': 'Stab'}]), contains('tables / items'));
      expect(await status('PUT', 'campaigns/probe/tables/items', {'a': 1}), 400);
      expect((await call('DELETE', 'campaigns/probe/tables/items')).$2['own'], isFalse);
      expect(p.hasOwnTable('items'), isFalse);
      expect(await status('GET', 'campaigns/probe/tables/secrets'), 404);
    });

    test('the original campaign is locked', () async {
      final locked = contains('locked');
      expect(await error('PUT', 'campaigns/original', {'format': kFormat, 'version': 1, 'missions': []}), locked);
      expect(await error('POST', 'campaigns/original/missions', {'title': 'x', 'width': 20, 'height': 20}), locked);
      expect(await error('POST', 'campaigns/original/missions/1/paint', {'cells': [[1, 1, 1]]}), locked);
      expect(await error('PUT', 'campaigns/original/tables/items', []), locked);
      expect(await error('DELETE', 'campaigns/original'), locked);
      expect(await status('GET', 'campaigns/original/missions/1'), 200);
      expect(await status('PUT', 'campaigns/..%2Fx', {'format': kFormat, 'version': 1, 'missions': []}), 400);
    });

    test('copies of the original missions go back unchanged, whole and one by one', () async {
      expect(await status('POST', 'campaigns', {'name': 'Kopie', 'copy_of': 'original'}), 200);
      final levels = [for (final m in p.file.missions) intOf(m['level'])];
      expect(levels, hasLength(17));
      for (final level in levels) {
        final before = jsonEncode(p.missionOf(level));
        final (code, answer) = await call('PUT', 'campaigns/kopie/missions/$level', await mission('kopie', level));
        expect(code, 200, reason: 'mission $level: $answer');
        expect(jsonEncode(p.missionOf(level)), before, reason: 'mission $level');
      }
      final (_, whole) = await call('GET', 'campaigns/kopie');
      expect(await status('PUT', 'campaigns/kopie', whole['campaign']), 200);
      expect(await error('PUT', 'campaigns/kopie', {...whole['campaign'] as Json, 'id': 'other'}), contains('the address'));
      final (_, slim) = await call('GET', 'campaigns/kopie?maps=0');
      expect((slim['campaign']['missions'] as List).every((m) => !(m as Json).containsKey('map')), isTrue);
      expect(await status('POST', 'campaigns', {'name': 'Leer'}), 200);
      expect(await status('POST', 'campaigns/leer/missions', {'copy_of': {'campaign': 'original', 'level': 12}}), 200);
      expect(p.file.missions.map((m) => m['second_map_of']).nonNulls, hasLength(1));
      expect(await error('POST', 'campaigns/leer/missions', {'copy_of': {'campaign': 'original', 'level': 20}}), contains('second map'));
      expect(await status('POST', 'campaigns/leer/missions', {'copy_of': {'campaign': 'original', 'level': 99}}), 404);
    });
  });

  group('campaigns', () {
    test('a change on an older revision is refused', () async {
      await newCampaign();
      final (_, headers, first) = await send('GET', 'campaigns/probe/missions/1');
      final revision = first['revision'] as int;
      expect(headers.value(HttpHeaders.etagHeader), '"$revision"');
      final m = first['mission'] as Json;
      final (_, changed) = await call('PUT', 'campaigns/probe/missions/1?revision=$revision', {...m, 'title': 'Zwei'});
      expect(changed['revision'], isNot(revision));
      final (code, _, refused) = await send('PUT', 'campaigns/probe/missions/1', body: {...m, 'title': 'Drei'}, ifMatch: '"$revision"');
      expect((code, refused['revision']), (409, changed['revision']));
      expect(p.mission!['title'], 'Zwei');
      p.undo();
      expect((await call('GET', 'campaigns/probe')).$2['revision'], isNot(changed['revision']));
      expect((await send('PUT', 'campaigns/probe/fields/name', body: 'X', ifMatch: '"${changed['revision']}"')).$1, 409);
    });

    test('a call changes the campaign its address names, and opens it', () async {
      await newCampaign('Erste');
      await newCampaign('Zweite');
      expect(await status('POST', 'campaigns/erste/open'), 200);
      expect(p.file.id, 'erste');
      final before = p.files.firstWhere((f) => f.id == 'erste').stamp;
      expect(await status('POST', 'campaigns/zweite/missions/1/paint', {'cells': [[3, 3, 9]]}), 200);
      expect(p.file.id, 'zweite');
      expect(p.grid(1).tile(3, 3), 9);
      final erste = p.files.firstWhere((f) => f.id == 'erste');
      expect(erste.stamp, before);
      expect(TileGrid.ofMission(erste.missions.first).tile(3, 3), isNot(9));
      final (_, project) = await call('GET', 'project');
      expect(project['open'], 'zweite');
      expect((project['campaigns'] as List).map((c) => c['revision']), everyElement(isA<int>()));
    });

    test('a campaign is checked, pictured, saved and deleted', () async {
      await newCampaign();
      final (_, check) = await call('GET', 'campaigns/probe/check');
      expect(check['found'], isA<List>());
      final (_, _, plain) = await send('GET', 'campaigns/probe/missions/1/render.png');
      final (_, _, numbered) = await send('GET', 'campaigns/probe/missions/1/render.png?grid=1');
      expect((plain as List).take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);
      expect(numbered, isNot(plain));
      expect((await call('POST', 'save')).$2, {'written': ['probe.json']});
      expect(File('${dir.path}/data/campaigns/probe.json').existsSync(), isTrue);
      expect((await call('DELETE', 'campaigns/probe')).$2, {'deleted': 'probe'});
      expect(File('${dir.path}/data/campaigns/probe.json').existsSync(), isFalse);
      expect(await status('GET', 'campaigns/probe'), 404);
      expect(await status('POST', 'campaigns/original/playtest', {'level': 99}), 404);
    });

    test('a whole campaign is added, replaced and can be had back', () async {
      await newCampaign();
      final doc = (await call('GET', 'campaigns/probe')).$2['campaign'] as Json;
      expect(await status('PUT', 'campaigns/probe', {...doc, 'name': 'Neu'}), 200);
      expect(p.file.name, 'Neu');
      p.undo();
      expect(p.file.name, 'Probe');
      expect(await status('PUT', 'campaigns/andere', {...doc, 'id': null}), 200);
      expect(p.file.id, 'andere');
      expect(await error('PUT', 'campaigns/dritte', {...doc, 'id': null, 'starting_gold': -1}), contains('starting_gold'));
      expect(await error('PUT', 'campaigns/dritte', {...doc, 'id': null, 'farbe': 1}), contains('farbe is no field'));
    });
  });
}
