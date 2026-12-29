import 'studio_project.dart';

/// Whether the condition [c] of a rule is met whenever [x] is, by what the two say: the order of names, cells and parts and
/// what stands for its usual value make no difference. [counts] can leave out a part of [x]; the second value it gets is
/// false for a part that must not be met.
bool implies(Json x, Json c, bool Function(Json part, bool isMet) counts, [bool isMet = true]) {
  bool sub(Json x, Json c) => implies(x, c, counts, isMet);
  Iterable<Json> parts(Json c, String key) => listOf(c[key]).map(mapOf);
  if (c.isEmpty) return true;
  (x, c) = (_byName(x), _byName(c));
  if (c['all'] is List) return parts(c, 'all').every((part) => sub(x, part));
  if (x['any'] is List) return parts(x, 'any').isNotEmpty && parts(x, 'any').every((part) => sub(part, c));
  if (x['all'] is List && parts(x, 'all').any((part) => sub(part, c))) return true;
  if (c['any'] is List) return parts(c, 'any').any((part) => sub(x, part));
  if (x['not'] != null && c['not'] != null) return implies(mapOf(c['not']), mapOf(x['not']), (_, _) => true) && _leaves(mapOf(x['not'])).every((part) => counts(part, !isMet));
  if (x['type'] == null || x['type'] != c['type'] || !counts(x, isMet)) return false;
  return switch (x['type']) {
    'round' => x['from'] == true ? c['from'] == true && intOf(x['n']) >= intOf(c['n']) : (c['from'] == true ? intOf(x['n']) >= intOf(c['n']) : intOf(x['n']) == intOf(c['n'])),
    'event' => x['event'] == c['event'] && intOf(x['rounds']) >= intOf(c['rounds']),
    'le' => x['who'] == c['who'] && intOf(x['below']) <= intOf(c['below']),
    'at' => sameJson(x['who'], c['who']) && _cells(c).containsAll(_cells(x)),
    'dead' => sameJson(x['who'], c['who']),
    _ => true,
  };
}

/// What has to be met so that one of [conditions] is, for every way the parts can turn out that are met in some of them and
/// not in others: "A and B" and "A and not B" are met with A in each of the two ways.
List<Json> waysOf(List<Json> conditions) {
  final all = conditions.map(_split).toList();
  final leaves = [for (final c in all) ..._signed(c, true)];
  final open = <Json>[];
  for (final (part, isMet) in leaves) {
    if (!isMet && open.length < 4 && !open.any((other) => _isSame(part, other)) && leaves.any((l) => l.$2 && _follows(l.$1, part))) open.add(part);
  }
  var ways = [_anyOf(all)];
  for (final part in open) {
    ways = [for (final way in ways) for (final isMet in const [true, false]) _given(way, part, isMet)];
  }
  return ways;
}

const Json _never = {'any': <dynamic>[]};
bool _isNever(Json c) => c['any'] is List && listOf(c['any']).isEmpty;
bool _follows(Json x, Json c) => implies(x, c, (_, _) => true);
bool _isSame(Json a, Json b) => _follows(a, b) && _follows(b, a);

Json _anyOf(Iterable<Json> parts) => parts.any((c) => c.isEmpty) ? const {} : {'any': <dynamic>[...parts.where((c) => !_isNever(c))]};
Json _allOf(Iterable<Json> parts) {
  final open = parts.where((c) => c.isNotEmpty).toList();
  return open.isEmpty ? const {} : (open.any(_isNever) ? _never : {'all': <dynamic>[...open]});
}

/// [c] with every part changed by [change]; what is met in any case or never shortens it.
Json _changed(Json c, Json Function(Json leaf) change) {
  if (c['all'] is List) return _allOf(listOf(c['all']).map((part) => _changed(mapOf(part), change)));
  if (c['any'] is List) return _anyOf(listOf(c['any']).map((part) => _changed(mapOf(part), change)).toList());
  if (c['not'] == null) return change(c);
  final part = _changed(mapOf(c['not']), change);
  return part.isEmpty ? _never : (_isNever(part) ? const {} : {'not': part});
}

Json _split(Json c) => _changed(c, _byName);
Json _given(Json c, Json part, bool isMet) =>
    _changed(c, (leaf) => isMet ? (_follows(part, leaf) ? const {} : leaf) : (_follows(leaf, part) ? _never : leaf));

/// The parts of [c], with false for those that must not be met.
Iterable<(Json, bool)> _signed(Json c, bool isMet) => c.isEmpty
    ? const []
    : c['not'] != null
        ? _signed(mapOf(c['not']), !isMet)
        : c['all'] is List || c['any'] is List
            ? listOf(c['all'] ?? c['any']).expand((part) => _signed(mapOf(part), isMet))
            : [(c, isMet)];

Iterable<Json> _leaves(Json c) {
  final parts = [...listOf(c['all']), ...listOf(c['any']), if (c['not'] != null) c['not']];
  return parts.isEmpty ? [c] : parts.map(mapOf).expand(_leaves);
}

/// A condition about several names as a group of conditions about one each.
Json _byName(Json c) {
  final isPlace = c['type'] == 'at';
  if (!isPlace && c['type'] != 'dead' || listOf(c['who']).length < 2) return c;
  final all = isPlace ? c['every'] == true : c['one'] != true;
  return {all ? 'all' : 'any': <dynamic>[for (final who in listOf(c['who'])) <String, dynamic>{...c, 'who': <dynamic>[who]}]};
}

/// The cells of a place, each as one number.
Set<int> _cells(Json c) => {
      for (final (x, y) in cellsOf(c['cells'])) y * kMapStride + x,
      if (listOf(c['rect']) case [final left, final top, final right, final bottom])
        for (var y = intOf(top); y <= intOf(bottom); y++)
          for (var x = intOf(left); x <= intOf(right); x++) y * kMapStride + x,
      for (var y = 0; y < kMapStride; y++)
        if (c['north_of'] != null && y < intOf(c['north_of']) || c['south_of'] != null && y > intOf(c['south_of']))
          for (var x = 0; x < kMapStride; x++) y * kMapStride + x,
    };
