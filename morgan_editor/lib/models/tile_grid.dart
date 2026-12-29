import 'dart:collection';
import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';
import 'contract.dart';

/// Cells from ([left], [top]) to ([right], [bottom]), both included.
class CellRect {
  final int left;
  final int top;
  final int right;
  final int bottom;
  const CellRect(this.left, this.top, this.right, this.bottom);

  /// The rectangle with two corners, whichever comes first.
  CellRect.between((int, int) a, (int, int) b)
      : this(math.min(a.$1, b.$1), math.min(a.$2, b.$2), math.max(a.$1, b.$1), math.max(a.$2, b.$2));

  int get width => right - left + 1;
  int get height => bottom - top + 1;
  bool contains(int x, int y) => x >= left && x <= right && y >= top && y <= bottom;

  Iterable<(int, int)> get cells sync* {
    for (var y = top; y <= bottom; y++) {
      for (var x = left; x <= right; x++) {
        yield (x, y);
      }
    }
  }

  @override
  bool operator ==(Object other) =>
      other is CellRect && other.left == left && other.top == top && other.right == right && other.bottom == bottom;

  @override
  int get hashCode => Object.hash(left, top, right, bottom);
}

/// A pattern of tiles to paint with.
class TileStamp {
  final int width;
  final int height;
  final List<int> tiles;
  const TileStamp(this.width, this.height, this.tiles);
  TileStamp.one(int tile) : this(1, 1, [tile]);

  int at(int x, int y) => tiles[y % height * width + x % width];
}

/// The tiles of one map. Cells reach from 0 to [width] and [height], both included: the last column and row are
/// shown by the game although nobody can stand there.
class TileGrid {
  final int width;
  final int height;
  final Uint8List raw;

  TileGrid(this.width, this.height, this.raw);

  factory TileGrid.ofMission(Json m) {
    final raw = Uint8List(kMapBytes);
    final stored = base64Decode('${m['map'] ?? ''}');
    raw.setRange(0, stored.length < kMapBytes ? stored.length : kMapBytes, stored);
    return TileGrid(intOf(m['width'], kMinSize), intOf(m['height'], kMinSize), raw);
  }

  /// The same tiles as a map of another size. The game shows one column and one row behind the last cells; what comes into
  /// view and holds nothing goes on with the last tiles before it.
  TileGrid resized(int width, int height) {
    final out = TileGrid(width, height, Uint8List.fromList(raw));
    final empty = emptyEdge;
    // The last column and row that hold tiles.
    final (right, bottom) = (this.width - (empty.right ? 1 : 0), this.height - (empty.bottom ? 1 : 0));
    for (var y = 0; y <= height; y++) {
      for (var x = 0; x <= width; x++) {
        if ((x > right || y > bottom) && out.tile(x, y) == 0) out.setTile(x, y, tile(math.min(x, right), math.min(y, bottom)));
      }
    }
    return out;
  }

  /// Whether the column and the row behind the last cells hold only tile 0, while those before them do not.
  ({bool right, bool bottom}) get emptyEdge {
    bool column(int x) => [for (var y = 1; y < height; y++) tile(x, y)].every((t) => t == 0);
    bool row(int y) => [for (var x = 1; x < width; x++) tile(x, y)].every((t) => t == 0);
    return (right: contains(width, 0) && column(width) && !column(width - 1), bottom: contains(0, height) && row(height) && !row(height - 1));
  }

  /// The "map" of a mission holds a whole map.
  static bool isMap(Object? map) {
    try {
      return map is String && base64Decode(map).length == kMapBytes;
    } on FormatException {
      return false;
    }
  }

  static String filled(int tile) => base64Encode(Uint8List(kMapBytes)..fillRange(0, kMapBytes, tile));

  String encode() => base64Encode(raw);

  bool contains(int x, int y) => x >= 0 && x <= width && y >= 0 && y <= height && x < kMapStride && y < kMapRows;

  /// Figures can stand here.
  bool isField(int x, int y) => x >= 0 && x < width && y >= 0 && y < height;

  /// The game shows this cell.
  bool isShown(int x, int y) => x >= 1 && y >= 1 && contains(x, y);

  int tile(int x, int y) => contains(x, y) ? raw[y * kMapStride + x] : 0;

  /// The numbers of the tiles the game shows, each once.
  Set<int> get shownTiles => {
        for (var y = 0; y <= height; y++)
          for (var x = 0; x <= width; x++)
            if (isShown(x, y)) tile(x, y),
      };

  void setTile(int x, int y, int tile) {
    if (contains(x, y)) raw[y * kMapStride + x] = tile & 0xFF;
  }

  /// Puts a pattern into a rectangle of cells; it repeats from the cell [origin], or from the corner.
  void stamp(CellRect at, TileStamp pattern, {(int, int)? origin}) {
    final (ox, oy) = origin ?? (at.left, at.top);
    for (var y = at.top; y <= at.bottom; y++) {
      for (var x = at.left; x <= at.right; x++) {
        setTile(x, y, pattern.at(x - ox, y - oy));
      }
    }
  }

  TileStamp cut(CellRect at) => TileStamp(at.width, at.height, [
        for (var y = at.top; y <= at.bottom; y++)
          for (var x = at.left; x <= at.right; x++) tile(x, y),
      ]);

  /// Replaces the connected area of the same tile around a cell.
  void fill(int sx, int sy, int tile) {
    if (!contains(sx, sy)) return;
    final old = this.tile(sx, sy);
    if (old == tile) return;
    final open = Queue<(int, int)>()..add((sx, sy));
    setTile(sx, sy, tile);
    while (open.isNotEmpty) {
      final (x, y) = open.removeFirst();
      for (final (dx, dy) in const [(-1, 0), (1, 0), (0, -1), (0, 1)]) {
        if (contains(x + dx, y + dy) && this.tile(x + dx, y + dy) == old) {
          setTile(x + dx, y + dy, tile);
          open.add((x + dx, y + dy));
        }
      }
    }
  }
}
