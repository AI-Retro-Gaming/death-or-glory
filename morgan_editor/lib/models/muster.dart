import 'campaign_edits.dart';
import 'scene.dart' show Sel;
import 'studio_project.dart';

/// Where the game puts the figures of a map (DogArmies.gd, place): one leader with his units after the other.
class Muster {
  /// How far from their leader figures look for a cell in a mission that makes room, in steps.
  static const int _steps = 8;
  static const List<(int, int)> _beside = [(-1, 0), (1, 0), (0, -1), (0, 1)];

  final StudioProject p;
  final Json m;

  /// The cells of the leaders who start on the map: no unit takes one in a mission that makes room.
  final Set<(int, int)> _kept;
  final Set<(int, int)> _taken = {};

  /// Everybody who starts on the map ([Scene.musterOf]): his cells, the leader first, null for who is left out.
  late final Map<Sel, List<(int, int)?>> starts;
  final TileGrid _grid;

  Muster(this.p, this.m, {Iterable<Json> starting = const []})
      : _grid = p.grid(intOf(m['level'])),
        _kept = {for (final s in starting) if (s['x'] is num) (intOf(s['x']), intOf(s['y']))};

  bool get _makesRoom => m['make_room'] == true;
  bool _isOpen((int, int) c, int move) => p.moveCost(m, _grid.tile(c.$1, c.$2), move) < kImpassable;
  bool _isFree((int, int) c) => _grid.isField(c.$1, c.$2) && !_taken.contains(c);

  /// Puts somebody on the map with his units, who move in the ways [moves]: their cells, the leader first, null for who
  /// is left out.
  List<(int, int)?> place(Json spec, int count, (int, int) moves, {bool compact = false}) {
    final area = cellsOf(spec['cells']);
    if (area.isNotEmpty) return _inArea(_makesRoom ? _withRoom(area, moves.$1) : area, count, moves.$2);
    final wishes = placementCells(spec, count, compact: compact);
    final wish = wishes.first;
    final at = _makesRoom ? _room(wish, wish, moves.$1, leads: true) : (_isFree(wish) ? wish : _around(wish, moves.$1));
    if (at == null) return [for (final _ in wishes) null];
    _taken.add(at);
    // A formation goes along with its leader, units with cells of their own do not.
    final (dx, dy) = spec['units'] is List ? (0, 0) : (at.$1 - wish.$1, at.$2 - wish.$2);
    return [at, for (final (x, y) in wishes.skip(1)) _unit(at, (x + dx, y + dy), moves.$2)];
  }

  (int, int)? _unit((int, int) leader, (int, int) wish, int move) {
    final at = _makesRoom ? _room(leader, wish, move) : (_isFree(wish) ? wish : null);
    if (at != null) _taken.add(at);
    return at;
  }

  /// The free cells of an area in their order; in a mission that makes room the rest stand around the leader.
  List<(int, int)?> _inArea(List<(int, int)> area, int count, int move) {
    final out = <(int, int)?>[];
    for (final c in area) {
      if (out.length <= count && _isFree(c) && _taken.add(c)) out.add(c);
    }
    final leader = out.firstOrNull;
    while (out.length <= count) {
      out.add(_makesRoom && leader != null ? _unit(leader, leader, move) : null);
    }
    return out;
  }

  /// In a mission that makes room the cells closed to the leader are passed over; where all are taken he comes as near as he
  /// can.
  List<(int, int)> _withRoom(List<(int, int)> area, int move) {
    final open = area.where((c) => _isOpen(c, move)).toList();
    if (open.any(_isFree)) return open;
    return [?area.map((c) => _room(c, c, move, leads: true)).nonNulls.firstOrNull];
  }

  /// The free cell nearest to [wish] a figure can walk to from [start].
  (int, int)? _room((int, int) start, (int, int) wish, int move, {bool leads = false}) {
    int far((int, int) c) => (c.$1 - wish.$1) * (c.$1 - wish.$1) + (c.$2 - wish.$2) * (c.$2 - wish.$2);
    final steps = {start: 0};
    final todo = [start];
    (int, int)? best;
    for (var i = 0; i < todo.length; i++) {
      final c = todo[i];
      final open = _grid.isField(c.$1, c.$2) && _isOpen(c, move);
      if (open && !_taken.contains(c) && (leads || !_kept.contains(c)) && (best == null || far(c) < far(best))) {
        best = c;
        if (c == wish) return c;
      }
      if (steps[c]! >= _steps || !open && c != start) continue;
      for (final (dx, dy) in _beside) {
        final next = (c.$1 + dx, c.$2 + dy);
        if (!_grid.isField(next.$1, next.$2) || steps.containsKey(next)) continue;
        steps[next] = steps[c]! + 1;
        todo.add(next);
      }
    }
    return best;
  }

  /// Without room for everybody only a leader goes to another cell when his own is taken: in squares around it.
  (int, int)? _around((int, int) c, int move) {
    for (var r = 1; r < 8; r++) {
      for (var y = c.$2 - r; y <= c.$2 + r; y++) {
        for (var x = c.$1 - r; x <= c.$1 + r; x++) {
          if (((x - c.$1).abs() == r || (y - c.$2).abs() == r) && _isFree((x, y)) && _isOpen((x, y), move)) return (x, y);
        }
      }
    }
    return null;
  }
}
