import 'dart:convert';
import 'package:flutter/services.dart';
import 'package:morgan_editor/graphics/picture_head.dart';
import 'package:morgan_editor/graphics/png.dart';
import 'package:morgan_editor/models/campaign_parts.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/ui/pictures/picture_browser.dart';
import 'package:morgan_editor/ui/pictures/picture_state.dart';
import 'window.dart';

/// Drawing: what is drawn belongs to the campaign, and nothing of it is left when it is undone.
void main() {
  setUpWindow();
  setUp(() => PictureState.kit
    ..tool = DrawTool.pencil
    ..colour = 0xFFFF0000
    ..other = 0xFFFFFFFF
    ..mirrorX = false
    ..wrap = false
    ..source = PaletteSource.picture);

  const tile = 'tile/1/2';

  /// The window with the pictures of the game.
  Future<void> showDrawing(WidgetTester tester) async {
    p.dataRoot = '$game/data';
    await tester.runAsync(() => w.assets.load(p));
    await show(tester);
  }

  PictureState open(String id) {
    w.open(DocRef.picture(id));
    return w.pictureAt(id);
  }

  void stroke(PictureState s, List<(int, int)> points) {
    s.press(points.first.$1, points.first.$2);
    for (final (x, y) in points.skip(1)) {
      s.drag(x, y);
    }
    s.release();
  }

  Raster stored(String id, Look look) => readPng(base64Decode('${mapOf(mapOf(p.doc['pictures'])[id])[look.name]}'))!;

  window('a stroke is in the campaign at once, and undone it is gone', (tester) async {
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    expect(p.doc.containsKey('pictures'), isFalse, reason: 'looking changes nothing');
    stroke(s, [(2, 3), (5, 3)]);
    expect(stored(tile, Look.pixel).at(4, 3), 0xFFFF0000);
    stroke(s, [(0, 0)]);
    s.undo();
    expect(stored(tile, Look.pixel).at(0, 0), isNot(0xFFFF0000));
    expect(stored(tile, Look.pixel).at(4, 3), 0xFFFF0000);
    s.undo();
    expect(s.canUndo, isFalse);
    expect(p.doc.containsKey('pictures'), isFalse, reason: 'as in the original again');
    s.redo();
    expect(stored(tile, Look.pixel).at(2, 3), 0xFFFF0000);
    await tester.pump();
  });

  window('undo of the campaign takes a whole session of drawing back, and the picture follows', (tester) async {
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    stroke(s, [(2, 3)]);
    stroke(s, [(3, 3)]);
    w.open(DocRef.campaign);
    await tester.pump();
    w.campaign.undo();
    await tester.pump();
    expect(p.doc.containsKey('pictures'), isFalse);
    expect(w.pictureAt(tile).doc!.flat().at(2, 3), isNot(0xFFFF0000));
  });

  window('a modern picture has four times the pixels and stands beside the pixel one', (tester) async {
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    s.showLook(Look.modern);
    await tester.pump();
    expect(s.doc, isNull);
    s.press(1, 1);
    s.release();
    s.startModern();
    await tester.pump();
    expect((stored(tile, Look.modern).width, stored(tile, Look.modern).height), (96, 96));
    expect(p.hasPicture(PictureId.parse(tile)!), isTrue);
    expect(mapOf(mapOf(p.doc['pictures'])[tile]).containsKey('pixel'), isFalse, reason: 'the pixel one is still the original');
    stroke(s, [(95, 95)]);
    expect(stored(tile, Look.modern).at(95, 95), 0xFFFF0000);
    s.showLook(Look.pixel);
    stroke(s, [(23, 23)]);
    expect(stored(tile, Look.pixel).at(23, 23), 0xFFFF0000);
    expect(Checker.run(p, w.assets.font).where((f) => f.error && f.spot.area == Area.pictures), isEmpty);
  });

  window('a frame keeps its strokes to itself, a tile that wraps goes on at the other side', (tester) async {
    await showDrawing(tester);
    final s = open('figure/oa/2');
    await tester.pump();
    PictureState.kit.wrap = true;
    s.showFrame(1);
    stroke(s, [(0, 0), (-1, 0)]);
    final drawn = stored('figure/oa/2', Look.pixel);
    expect(drawn.at(16, 0), 0xFFFF0000);
    expect(drawn.at(31, 0), 0xFFFF0000, reason: 'wrapped inside its own frame');
    expect(drawn.at(15, 0), isNot(0xFFFF0000));
  });

  window('keys draw, choose and undo in the picture that is open', (tester) async {
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    w.focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyG);
    await tester.pump();
    expect(PictureState.kit.tool.label, 'Fill');
    stroke(s, [(3, 3)]);
    expect(p.doc.containsKey('pictures'), isTrue);
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyZ);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(p.doc.containsKey('pictures'), isFalse);
  });

  window('a new tile gets a free number, its ground, and can be used on a map', (tester) async {
    newMap();
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    final id = p.addPicture(s.id, s.pixels)!;
    expect(id.number, greaterThanOrEqualTo(100));
    p.editGrid(p.level, (g) => g.stamp(const CellRect(5, 5, 5, 5), TileStamp.one(id.number)), name: 'x');
    expect(p.terrainOf(p.mission!, id.number)['name'], p.terrainOf(p.mission!, 2)['name']);
    expect(Checker.run(p, w.assets.font).where((f) => f.error), isEmpty);
    p.dropPicture(id);
    expect(Checker.run(p, w.assets.font).map((f) => f.text), contains(startsWith('Tile ${id.number} has no picture')), reason: 'the map still has it');
  });

  window('drawing on a picture of the original makes an own version', (tester) async {
    p.select(0);
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    stroke(s, [(2, 3)]);
    await tester.pump();
    expect(p.locked, isFalse);
    expect(p.file.doc.containsKey('pictures'), isTrue);
    expect(p.files.first.doc.containsKey('pictures'), isFalse);
    expect(s.canUndo, isTrue);
  });

  window('what a mission shows comes along to another campaign', (tester) async {
    newMap();
    await showDrawing(tester);
    final s = open(tile);
    await tester.pump();
    stroke(s, [(2, 3)]);
    w.flush();
    p.edit(() {
      (p.ownTable('items') as List)[1]['name'] = 'Zauberstab';
      p.editGrid(p.level, (g) => g.stamp(const CellRect(5, 5, 5, 5), TileStamp.one(2)));
      p.mission!['reward_item'] = 1;
    });
    final from = p.file;
    final drawn = mapOf(p.doc['pictures'])[tile]['pixel'];
    p.addCampaign('Zweite');
    p.copyMission(from, from.missions.single);
    final number = p.grid(p.level).tile(5, 5);
    expect(number, isNot(2), reason: 'the original tile of this campaign stays');
    expect(mapOf(p.doc['pictures'])['tile/1/$number']['pixel'], drawn);
    final reward = intOf(p.mission!['reward_item']);
    expect(p.items[reward]['name'], 'Zauberstab');
    expect(p.items[1]['name'], isNot('Zauberstab'));
    expect(Checker.run(p, w.assets.font).where((f) => f.error), isEmpty);
  });

  window('what is selected goes along to the next frame, and nothing out of sight changes', (tester) async {
    await showDrawing(tester);
    final s = open('figure/oa/2');
    await tester.pump();
    s.use(DrawTool.select);
    stroke(s, [(2, 2), (5, 6)]);
    expect(s.doc!.selection!.bounds, const PixelRect(2, 2, 4, 5));
    s.showFrame(1);
    expect(s.doc!.selection!.bounds, const PixelRect(18, 2, 4, 5));
    final first = s.doc!.flat().crop(s.doc!.cell(0));
    w.focus.requestFocus();
    await tester.pump();
    await tester.sendKeyEvent(LogicalKeyboardKey.delete);
    await tester.pump();
    expect(s.doc!.flat().at(19, 4), kClear);
    expect(s.doc!.flat().crop(s.doc!.cell(0)).sameAs(first), isTrue);
    s
      ..undo()
      ..undo();
    expect((s.frame, s.doc!.selection!.bounds), (0, const PixelRect(2, 2, 4, 5)), reason: 'the frame of that selection is shown again');
    // Moved over the edge, the pixels do not end up in the other frame.
    final second = s.doc!.flat().crop(s.doc!.cell(1));
    s.use(DrawTool.move);
    stroke(s, [(3, 3), (15, 3)]);
    s.escape();
    expect(s.doc!.flat().crop(s.doc!.cell(1)).sameAs(second), isTrue);
  });

  /// 96 x 96 pixels in one colour, in the three forms of a WebP.
  const webps = [
    'UklGRloAAABXRUJQVlA4IE4AAADwBACdASpgAGAAPm02mUmkIyKhIOgAgA2JaQB2AAAQOqvl7jT3k306dOnTp06dHAAA/vAb3/+hRsomKf//2ln/1LP/qWf4qAAAAAAAAAA=',
    'UklGRiQAAABXRUJQVlA4TBcAAAAvX8AXAAdQjyIXpf9hABLC//1SRP9TPwA=',
    'UklGRo4AAABXRUJQVlA4WAoAAAAQAAAAXwAAXwAAQUxQSBQAAAABD/C8/4iIDGLBxF96SXRF9D91H1ZQOCBUAAAAsAQAnQEqYABgAD61WqlQJyUkIqDoAOAWiWkAAAd2VXy9xp7yb6dOnTp06dN8AAD+6+C/owk/F9/4NkinOX//5aDdv8/v+f3YPeeBCk+icwgAAAAA',
  ];
  Iterable<String> faults() => Checker.run(p, w.assets.font).where((f) => f.spot.area == Area.pictures).map((f) => f.text);

  window('a WebP is known by its head and stays as it is until somebody draws on it', (tester) async {
    await showDrawing(tester);
    for (final file in webps) {
      final head = pictureHeadOf(file)!;
      expect((head.webp, head.width, head.height), (true, 96, 96));
      p.edit(() => p.doc['pictures'] = <String, dynamic>{
            tile: <String, dynamic>{'modern': file},
          });
      expect(faults(), isEmpty);
    }
    expect(CampaignParts.split(p.doc).keys.where((name) => name.endsWith('.webp')).length, 1);
    final s = open(tile);
    s.showLook(Look.modern);
    expect(s.doc, isNull);
    expect(s.waiting, isTrue);
    await tester.runAsync(() async {
      while (s.waiting) {
        await Future<void>.delayed(const Duration(milliseconds: 10));
      }
    });
    await tester.pump();
    expect((s.doc!.width, s.doc!.height, s.isWebp), (96, 96, true));
    expect(redOf(s.doc!.flat().at(50, 50)), greaterThan(150));
    expect(p.picture(PictureId.parse(tile)!)['modern'], webps.last, reason: 'looking changes nothing');
    final copy = p.addPicture(PictureId.parse(tile)!, w.assets.original(PictureId.parse(tile)!))!;
    expect(p.picture(copy)['modern'], webps.last);
    stroke(s, [(95, 95)]);
    expect(s.isWebp, isFalse);
    expect(stored(tile, Look.modern).at(95, 95), 0xFFFF0000);
  });

  window('pictures the game would refuse are named', (tester) async {
    await showDrawing(tester);
    p.edit(() => p.doc['pictures'] = <String, dynamic>{
          tile: <String, dynamic>{'pixel': webps.first},
          'tile/1/3': <String, dynamic>{'modern': 'x' * 80},
          'screen/tower': <String, dynamic>{'modern': webps.first},
          'window/nothing': <String, dynamic>{'modern': webps.first},
          'window/schatz_en': <String, dynamic>{},
        });
    expect(faults(), [
      'Tile 2 of set 1, pixel picture: it must be a PNG, not a WebP',
      'Tile 3 of set 1, modern picture: it is damaged, or neither PNG nor WebP',
      'Screen tower, modern picture has 96 x 96 pixels and needs 1280 x 960',
      '"window/nothing" names no picture of the game',
      'Treasure (schatz), English has no picture',
    ]);
  });

  window('the windows of the game can be drawn, and have a version for the English mode', (tester) async {
    await showDrawing(tester);
    for (final name in kWindowParts.keys) {
      final id = PictureId.window(name);
      final original = w.assets.sheetOf(id)!;
      expect((original.width, original.height), (id.width, id.height), reason: name);
    }
    w.open(DocRef.pictures);
    await tester.pump();
    w.pictures.update(() => w.pictures.shelf = kShelves.firstWhere((s) => s.kind == PictureKind.window));
    await tester.pump();
    expect(find.text('Status bar (menue_hud)'), findsOneWidget);
    expect(find.text('Whole sheet'), findsNothing);
    final menu = PictureId.screen('f1f2');
    expect(menu.label, 'Title menu (f1f2)');
    final s = open('$menu');
    await tester.pumpAndSettle();
    expect(find.text('The windows of the game'), findsOneWidget);
    await tester.tap(find.text('Add an English version'));
    await tester.pumpAndSettle();
    expect(w.active, DocRef.picture('screen/f1f2_en'));
    expect(p.hasPicture(menu), isFalse);
    expect(stored('screen/f1f2_en', Look.pixel).sameAs(s.pixels), isTrue);
    expect(p.pictureNames(PictureKind.screen).skipWhile((name) => name != 'f1f2').take(2), ['f1f2', 'f1f2_en']);
    expect(PictureId.parse('window/befoer_en')!.width, 64);
  });
}
