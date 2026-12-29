import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/graphics/png.dart';
import 'package:morgan_editor/graphics/picture_doc.dart';
import 'package:morgan_editor/graphics/raster.dart';
import 'package:morgan_editor/models/picture_id.dart';
import 'package:morgan_editor/models/book_edits.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/campaign_parts.dart';
import 'package:morgan_editor/models/picture_edits.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/services/studio_storage_io.dart' show readCampaign, writeParts;
import 'game_data.dart';

/// A campaign as separate files, and back.
void main() {
  late StudioProject p;

  /// A copy of the original with a table, a book and pictures of its own.
  setUp(() {
    p = StudioProject()..open(readOriginals(), []);
    p.addCampaign('Probe', from: p.files.first);
    final tile = Raster(24, 24)..set(3, 4, 0xff2040ff);
    p.edit(() {
      p.ownTable('items');
      p.doc['tables']['items'][0]['name'] = 'Größeres Schwert';
    });
    p.putRaster(PictureId.parse('tile/1/2')!, Look.pixel, tile);
    p.putPicture(PictureId.parse('tile/1/3')!, Look.pixel, PictureDoc.layered([Layer('Grund', tile), Layer('Glanz', tile, opacity: 90)]));
    p.addBook('Die Chronik', chapters: [
      {
        'title': 'Anfang',
        'parts': [
          {'text': 'Es war einmal.\n\nUnd so fort.'},
        ],
      },
    ]);
  });

  Json slim() => jsonDecode(jsonEncode(p.slim(p.doc))) as Json;

  test('every part is a file of its own, and joined they are the campaign', () {
    final files = CampaignParts.split(slim());
    expect(files.keys, contains(CampaignParts.root));
    expect(files.keys.where((f) => f.startsWith('missions/')).length, p.file.missions.length);
    expect(files.keys, containsAll(['values/items.json', 'books/die-chronik.json', 'pictures/tile-1-2.json', 'pictures/tile-1-2.pixel.png', 'pictures/tile-1-3.layers.pixel.2.png']));
    expect(readPng(files['pictures/tile-1-2.pixel.png']!)!.width, 24);
    expect(CampaignParts.join((path) => files[path]), equals(slim()));
    expect(files.keys.every((f) => RegExp(r'^[a-z0-9_./-]+$').hasMatch(f)), isTrue);
    expect(files[CampaignParts.root]!.length, lessThan(20000));
  });

  test('names that would meet in one file stay apart', () {
    final doc = {
      'id': 'x',
      'dialogues': {'A b': {'pages': []}, 'a-B': {'pages': []}, 'con': {'pages': []}, '..': {'pages': []}},
    };
    final files = CampaignParts.split(doc);
    expect(files.keys, [CampaignParts.root, 'dialogues/a-b.json', 'dialogues/a-b-2.json', 'dialogues/con_.json', 'dialogues/part.json']);
    expect(CampaignParts.join((path) => files[path]), equals(doc));
  });

  test('the ZIP opens again, also with a folder around it, and says what is wrong with it', () {
    final bytes = CampaignParts.zip(slim());
    final read = CampaignParts.read(p.originals.codec, bytes);
    expect(read, equals(slim()));
    expect(p.importCampaign(read), '');
    expect(() => CampaignParts.unzip(Uint8List.sublistView(bytes, 0, bytes.length ~/ 2)), throwsFormatException);
    Uint8List text(String s) => utf8.encode(s);
    expect(() => CampaignParts.join((path) => path == CampaignParts.root ? text(r'{"missions": [{"$file": "missions/1.json"}]}') : null),
        throwsA(isA<FormatException>().having((e) => e.message, 'message', 'missions/1.json is missing')));
    expect(() => CampaignParts.join((_) => text(r'{"a": {"$file": "campaign.json"}}')), throwsFormatException);
  });

  group('folder', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('morgan_parts'));
    tearDown(() => dir.deleteSync(recursive: true));

    test('a folder is written, read, and brought up to date', () async {
      final folder = '${dir.path}/probe';
      await writeParts(p, folder, p.doc);
      expect(await readCampaign(p, '$folder/campaign.json'), equals(slim()));
      // A file of somebody else stays, one of a part that is gone goes.
      File('$folder/pictures/notes.txt').writeAsStringSync('x');
      final before = File('$folder/books/die-chronik.json').lastModifiedSync();
      p.edit(() => (p.doc['pictures'] as Json).remove('tile/1/3'));
      await writeParts(p, folder, p.doc);
      expect(File('$folder/pictures/tile-1-3.json').existsSync(), isFalse);
      expect(File('$folder/pictures/tile-1-3.layers.pixel.2.png').existsSync(), isFalse);
      expect(File('$folder/pictures/notes.txt').existsSync(), isTrue);
      expect(File('$folder/books/die-chronik.json').lastModifiedSync(), before);
      expect(await readCampaign(p, '$folder/campaign.json'), equals(slim()));
    });

    test('a folder of something else is left alone, and a path out of it leads nowhere', () async {
      final folder = Directory('${dir.path}/probe')..createSync();
      File('${folder.path}/campaign.json').writeAsStringSync('{"id": "other"}');
      await expectLater(writeParts(p, folder.path, p.doc), throwsFormatException);
      expect(folder.listSync().length, 1);
      File('${dir.path}/out.json').writeAsStringSync('{}');
      File('${folder.path}/campaign.json').writeAsStringSync(r'{"a": {"$file": "../out.json"}}');
      await expectLater(readCampaign(p, '${folder.path}/campaign.json'), throwsFormatException);
    });
  });
}
