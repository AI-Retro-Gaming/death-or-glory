import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/graphics/palette.dart';
import 'package:morgan_editor/graphics/picture_doc.dart';
import 'package:morgan_editor/graphics/png.dart';
import 'package:morgan_editor/graphics/raster.dart';
import 'package:morgan_editor/graphics/selection.dart';
import 'game_data.dart';

/// A picture drawn in letters: '.' is clear, the others are colours.
Raster draw(List<String> lines, [Map<String, Rgba> colours = const {'r': 0xFF0000FF, 'g': 0xFF00FF00, 'b': 0xFFFF0000}]) {
  final r = Raster(lines.first.length, lines.length);
  for (final (y, line) in lines.indexed) {
    for (var x = 0; x < line.length; x++) {
      r.set(x, y, colours[line[x]] ?? kClear);
    }
  }
  return r;
}

Set<(int, int)> points(Selection s) => {
      for (var y = 0; y < s.height; y++)
        for (var x = 0; x < s.width; x++)
          if (s.contains(x, y)) (x, y),
    };

void main() {
  test('the pictures of the game are read, and written again they are the same and not larger', () {
    var (before, after) = (0, 0);
    for (final f in Directory('$game/assets').listSync(recursive: true).whereType<File>().where((f) => f.path.endsWith('.png'))) {
      final data = f.readAsBytesSync();
      final r = readPng(data);
      expect(r, isNotNull, reason: f.path);
      final again = writePng(r!);
      expect(readPng(again)!.sameAs(r..pixels.setAll(0, r.pixels.map((c) => alphaOf(c) == 0 ? kClear : c))), isTrue, reason: f.path);
      before += data.length;
      after += again.length;
    }
    expect(after, lessThan(before));
  });

  test('full colours survive, damaged files are refused', () {
    final random = Random(1);
    final r = Raster(40, 30, Uint32List.fromList([for (var i = 0; i < 1200; i++) rgba(random.nextInt(256), random.nextInt(256), i % 256, 1 + i % 255)]));
    final data = writePng(r);
    expect(readPng(data)!.sameAs(r), isTrue);
    for (var cut = 0; cut < data.length; cut += 97) {
      expect(readPng(Uint8List.sublistView(data, 0, cut)), isNull);
    }
    expect(readPng(data, maxPixels: 100), isNull);
  });

  test('pictures turn, roll and scale', () {
    final r = draw(['rg.', 'b..']);
    expect(r.mirrored().sameAs(draw(['.gr', '..b'])), isTrue);
    expect(r.flipped().sameAs(draw(['b..', 'rg.'])), isTrue);
    expect(r.turnedRight().sameAs(draw(['br', '.g', '..'])), isTrue);
    expect(r.rolled(1, 1).sameAs(draw(['.b.', '.rg'])), isTrue);
    expect(r.scaledHard(6, 4).at(2, 0), r.at(1, 0));
    final soft = draw(['rr', 'rr']).scaledSoft(5, 5);
    expect(soft.pixels.toSet(), {rgba(255, 0, 0)});
    expect(draw(['r.', '..']).scaledSoft(1, 1).at(0, 0), rgba(255, 0, 0, 64));
  });

  test('layers meet as they should', () {
    expect(over(rgba(0, 0, 0), rgba(255, 255, 255, 128)), rgba(128, 128, 128));
    expect(over(kClear, rgba(9, 8, 7, 100)), rgba(9, 8, 7, 100));
    expect(over(rgba(200, 100, 0), rgba(128, 255, 255), blend: Blend.multiply), rgba(100, 100, 0));
    expect(over(rgba(200, 100, 0), rgba(100, 100, 100), blend: Blend.add), rgba(255, 200, 100));
  });

  test('selections: wand, lasso, combining', () {
    final r = draw(['rr.r', 'r..r', '...r']);
    expect(points(Selection.like(r, 0, 0)), {(0, 0), (1, 0), (0, 1)});
    expect(points(Selection.like(r, 0, 0, connected: false)), hasLength(6));
    expect(points(Selection.like(r, 0, 0, connected: false, within: const PixelRect(0, 0, 2, 3))), hasLength(3));
    final left = Selection.rect(4, 3, const PixelRect(0, 0, 2, 3));
    final top = Selection.rect(4, 3, const PixelRect(0, 0, 4, 1));
    expect(points(Selection.combine(left, top, SelectMode.intersect)!), {(0, 0), (1, 0)});
    expect(points(Selection.combine(left, top, SelectMode.add)!), hasLength(8));
    expect(Selection.combine(left, left, SelectMode.subtract), isNull);
    expect(points(Selection.lasso(4, 3, [(0, 0), (3, 0), (0, 2)])), containsAll([(0, 0), (3, 0), (0, 2), (1, 1)]));
    expect(Selection.rect(9, 9, const PixelRect(3, 3, 3, 3)).shrunk().bounds, const PixelRect(4, 4, 1, 1));
    expect(points(Selection.rect(9, 9, const PixelRect(4, 4, 1, 1)).grown()), hasLength(5));
  });

  test('lines, ellipses and freehand strokes', () {
    expect(linePoints((0, 0), (3, 1)), hasLength(4));
    expect(linePoints((2, 2), (2, 2)), [(2, 2)]);
    expect(rectPoints(const PixelRect(0, 0, 4, 3)), hasLength(10));
    final circle = ellipsePoints(const PixelRect(0, 0, 8, 8));
    expect(circle.toSet().map((p) => (7 - p.$1, p.$2)).toSet(), circle.toSet(), reason: 'the same on both sides');
    expect(ellipsePoints(const PixelRect(0, 0, 1, 1), filled: true), [(0, 0)]);
    expect(pixelPerfect([(0, 0), (1, 0), (1, 1), (2, 1), (2, 2)]), [(0, 0), (1, 1), (2, 2)]);
  });

  test('palettes: read, write, nearest, shades, fewer colours', () {
    final greys = Palette([for (final v in [0, 80, 160, 240]) rgba(v, v, v)]);
    expect(Palette.parse(greys.toGpl('Greys'))!.colours, greys.colours);
    expect(Palette.parse('JASC-PAL\n0100\n2\n255 0 0\n0 255 0\n')!.colours, [rgba(255, 0, 0), rgba(0, 255, 0)]);
    expect(Palette.parse('ff0000\n#00ff00')!.colours, hasLength(2));
    expect(Palette.parse('no palette'), isNull);
    expect(greys.nearest(rgba(90, 85, 80)), rgba(80, 80, 80));
    expect(greys.shade(rgba(80, 80, 80), 1), rgba(160, 160, 160));
    expect(greys.shade(rgba(0, 0, 0), -1), rgba(0, 0, 0));
    final wide = Raster(16, 16, Uint32List.fromList([for (var i = 0; i < 256; i++) rgba(i, i, i)]));
    expect(Palette.reducedOf(wide, 8).colours, hasLength(8));
    expect(greys.reduce(wide, dither: true).colours().keys.every(greys.contains), isTrue);
    for (final c in [rgba(10, 200, 60), rgba(255, 0, 0), rgba(1, 2, 3)]) {
      final (h, s, v) = toHsv(c);
      expect(differ(fromHsv(h, s, v), c), lessThan(2));
    }
    expect(adjusted(wide).sameAs(wide), isTrue);
  });

  group('the document', () {
    const red = 0xFF0000FF;
    PictureDoc open(List<String> lines, {int? cell}) => PictureDoc(draw(lines), cellWidth: cell, cellHeight: cell);
    void stroke(PictureDoc d, List<(int, int)> points, {Brush brush = const Brush(), Rgba colour = red, Ink ink = Ink.paint, bool mirror = false, PixelRect? clip, bool wrap = false}) => d
      ..beginStroke(colour, brush, mirrorX: mirror, ink: ink, clip: clip, wrap: wrap)
      ..strokeTo(points)
      ..endStroke();

    test('strokes, mirrored and wrapped, each one step of undo', () {
      final d = open(['....', '....']);
      stroke(d, [(0, 0), (1, 0)], mirror: true);
      expect(d.flat().sameAs(draw(['rrrr', '....'])), isTrue);
      expect(d.dirty, isTrue);
      d.undo();
      expect(d.flat().content().isEmpty, isTrue);
      expect(d.dirty, isFalse);
      stroke(d, [(0, 0)], mirror: true, brush: const Brush(size: 2));
      expect(d.flat().sameAs(draw(['rrrr', 'rrrr'])), isTrue, reason: 'an even tip has an even mirror image');
      d.undo();
      stroke(d, [(1, 0)], brush: const Brush(size: 3), clip: const PixelRect(0, 0, 2, 2), wrap: true);
      expect(d.flat().sameAs(draw(['rr..', 'rr..'])), isTrue);
    });

    test('a stroke does not cover twice, and one that touches nothing is no step', () {
      final d = open(['..']);
      stroke(d, [(0, 0), (1, 0), (0, 0)], brush: const Brush(opacity: 100));
      expect(alphaOf(d.flat().at(0, 0)), 100);
      d.undo();
      stroke(d, [(9, 9)]);
      expect(d.canUndo, isFalse);
      d
        ..beginStroke(red, const Brush())
        ..strokeTo([(0, 0)])
        ..strokeTo([(1, 0)], anew: true)
        ..endStroke();
      expect(d.flat().sameAs(draw(['.r'])), isTrue);
    });

    test('a selection limits strokes, is lifted, moved and laid down', () {
      final d = open(['rr..', '....']);
      d.select(Selection.rect(4, 2, const PixelRect(0, 0, 1, 1)));
      stroke(d, [(0, 0), (1, 0), (2, 0)], colour: 0xFF00FF00);
      expect(d.flat().sameAs(draw(['gr..', '....'])), isTrue);
      d
        ..lift()
        ..moveFloating(1, 0, merge: 'drag')
        ..moveFloating(1, 1, merge: 'drag');
      expect(d.flat().sameAs(draw(['.r..', '..g.'])), isTrue);
      expect(d.selection!.bounds, const PixelRect(2, 1, 1, 1));
      d.undo();
      expect(d.flat().sameAs(draw(['gr..', '....'])), isTrue);
      d
        ..redo()
        ..select(null);
      expect(d.floating, isNull);
      expect(d.layer.raster.sameAs(draw(['.r..', '..g.'])), isTrue);
    });

    test('layers are added, merged, hidden and moved', () {
      final d = open(['r.']);
      d.addLayer();
      stroke(d, [(0, 0), (1, 0)], colour: 0xFF00FF00);
      expect(d.flat().sameAs(draw(['gg'])), isTrue);
      d.changeLayer(1, visible: false);
      expect(d.flat().sameAs(draw(['r.'])), isTrue);
      d
        ..undo()
        ..moveLayer(0);
      expect(d.flat().sameAs(draw(['rg'])), isTrue);
      d
        ..choose(1)
        ..mergeDown();
      expect(d.layers, hasLength(1));
      expect(d.flat().sameAs(draw(['rg'])), isTrue);
    });

    test('layers become one without a change of the picture, or not at all', () {
      PictureDoc pile(List<Layer> layers) => PictureDoc.layered([for (final l in layers) l]);
      Layer layer(Rgba c, {int opacity = 255, Blend blend = Blend.normal, bool visible = true}) =>
          Layer('l', Raster(2, 1)..set(0, 0, c), opacity: opacity, blend: blend, visible: visible);
      const green = 0xFF00FF00;
      const blue = 0xC0FF0000;
      void same(PictureDoc d) {
        final before = d.flat().copy();
        d.mergeDown();
        expect((d.layers.last.opacity, d.layers.last.blend), (255, Blend.normal));
        for (var x = 0; x < 2; x++) {
          expect(differ(d.flat().at(x, 0), before.at(x, 0)), lessThan(3));
        }
      }

      same(pile([layer(red, opacity: 128), layer(green)]));
      same(pile([layer(red), layer(blue, opacity: 77, blend: Blend.values.last)]));
      same(pile([layer(red), layer(green, opacity: 90), layer(blue, opacity: 200)]));
      expect(pile([layer(red, visible: false), layer(green)]).canMergeDown, isFalse);
      expect(pile([layer(red), layer(green), layer(blue, blend: Blend.values.last)]).canMergeDown, isFalse);
      expect((pile([layer(red)])..mergeDown()).canMergeDown, isFalse);
    });

    test('fill, outline, replace and change stay in their cell', () {
      final d = open(['.....r', '......', '......'], cell: 3);
      d.fillAt(0, 0, red, within: d.cell(0));
      expect(d.flat().sameAs(draw(['rrr..r', 'rrr...', 'rrr...'])), isTrue);
      d
        ..replaceColour(red, 0xFF00FF00, where: d.cell(1))
        ..outline(0xFFFF0000, where: d.cell(1));
      expect(d.flat().sameAs(draw(['rrr.bg', 'rrr..b', 'rrr...'])), isTrue);
      d.change((r) => r.mirrored(), where: d.cell(1));
      expect(d.flat().sameAs(draw(['rrrgb.', 'rrrb..', 'rrr...'])), isTrue);
      expect((d.cells, d.cellAt(5, 2)), (2, 1));
    });
  });
}
