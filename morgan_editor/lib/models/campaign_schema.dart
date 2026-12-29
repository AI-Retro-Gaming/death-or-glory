import 'contract.dart';

/// How closely a value is compared with the format.
enum Strictness {
  /// As the game reads a file.
  game,

  /// Still worked on: parts may be missing, numbers, texts and lists of any size.
  draft,

  /// Sent to the editor's API: parts may be missing and lists and texts empty, all else as the game wants it, and
  /// no field that neither the format nor the original data at that place knows.
  api,

  /// Notes the fields the original data has beyond the format; it is not checked.
  learn,

  /// Collects the fields the game passes over: those neither the format nor the original data at that place knows.
  stray,
}

/// A field [key] of [owner] that the game passes over; [at] is its place, like "missions 2 / initial_enemies 1 / drop".
typedef StrayField = ({Json owner, String key, String at});

/// The description of the campaign format that the game checks its files with (data/campaign_schema.json,
/// CampaignSchema.gd).
class CampaignSchema {
  final Json _types;
  const CampaignSchema(this._types);

  factory CampaignSchema.fromJson(Object? json) => CampaignSchema(mapOf(mapOf(json)['types']));

  /// Places that are not what [type] says, like "missions 2 / events 1 / at". The game refuses a file with any of
  /// them. A [draft] may lack parts and hold numbers and texts of any size: it is still worked on.
  List<String> faults(Object? value, {Object type = 'campaign', bool draft = false, Strictness? strictness}) {
    final found = <String>[];
    final how = strictness ?? (draft ? Strictness.draft : Strictness.game);
    if (_types.isNotEmpty) _Comparison(_types, how, found).compare(value, type, '', 0);
    return found;
  }

  /// The fields of a campaign the game passes over.
  List<StrayField> strays(Object? campaign) {
    final found = <StrayField>[];
    if (_types.isNotEmpty) _Comparison(_types, Strictness.stray, [], strays: found).compare(campaign, 'campaign', '', 0);
    return found;
  }

  /// The type of a field of a type with fields, like that of "starting_gold" of "campaign"; null if it has none.
  Object? fieldType(String type, String field) {
    final fields = mapOf(mapOf(_types[type])['fields']);
    return fields[field] ?? fields['$field!'];
  }

  /// Notes the fields [value] has beyond the format, so that [Strictness.api] lets them through at the same place.
  /// The original data has some that the game does not read.
  void learn(Object? value, {Object type = 'campaign'}) {
    if (_types.isNotEmpty) _Comparison(_types, Strictness.learn, []).compare(value, type, '', 0);
  }

  /// Names of the fields of a type with fields.
  List<String> fieldsOf(String type) => [for (final name in mapOf(mapOf(_types[type])['fields']).keys) name.replaceFirst('!', '')];

  /// The field must be there.
  bool isNeeded(String type, String field) => mapOf(mapOf(_types[type])['fields']).containsKey('$field!');
}

class _Comparison {
  static const int _maxDepth = 60;

  /// Fields of the original data beyond the format, by the type that has them.
  static final Expando<Set<String>> _learned = Expando();

  final Json types;
  final Strictness how;
  final List<String> found;
  final List<StrayField>? strays;
  _Comparison(this.types, this.how, this.found, {this.strays});

  bool get draft => how == Strictness.draft;
  bool get api => how == Strictness.api;

  void compare(Object? value, Object? named, String at, int depth) {
    final type = mapOf(named is String ? types[named] : named);
    if (depth > _maxDepth) return _wrong(at);
    if (type.containsKey('nullable')) {
      if (value != null) compare(value, type['nullable'], at, depth + 1);
    } else if (type['or'] case final List<dynamic> kinds) {
      _oneOf(kinds, value, at, depth);
    } else if (type.containsKey('fields')) {
      value is Json ? _fields(value, type, at, depth) : _wrong(at);
    } else if (type.containsKey('map')) {
      if (value is! Json) return _wrong(at);
      value.forEach((key, v) => compare(v, type['map'], _under(at, key), depth + 1));
    } else if (type.containsKey('list') || type.containsKey('tuple')) {
      value is List ? _list(value, type, at, depth) : _wrong(at);
    } else if (!_isPlain(value, type)) {
      _wrong(at);
    }
  }

  void _wrong(String at) => found.add(at.isEmpty ? 'format' : at);

  static String _under(String at, String key) => at.isEmpty ? key : '$at / $key';

  void _oneOf(List<dynamic> kinds, Object? value, String at, int depth) {
    if (how == Strictness.stray) {
      bool isOf(Object? kind) {
        final faults = <String>[];
        _Comparison(types, Strictness.draft, faults).compare(value, kind, at, depth + 1);
        return faults.isEmpty;
      }

      return compare(value, kinds.where(isOf).firstOrNull ?? kinds.last, at, depth + 1);
    }
    var faults = <String>[];
    for (final kind in kinds) {
      faults = [];
      _Comparison(types, how, faults).compare(value, kind, at, depth + 1);
      if (faults.isEmpty) return;
    }
    value is Map || value is List ? found.addAll(faults) : _wrong(at);
  }

  void _list(List<dynamic> value, Json type, String at, int depth) {
    final tuple = listOf(type['tuple']);
    final sized = tuple.isNotEmpty
        ? value.length == tuple.length
        : draft || ((value.length >= intOf(type['min']) || (api && value.isEmpty)) && value.length <= intOf(type['max'], 100));
    if (!sized) return _wrong(at);
    for (final (i, v) in value.indexed) {
      compare(v, tuple.isEmpty ? type['list'] : tuple[i], '$at ${i + 1}', depth + 1);
    }
  }

  /// [known]: fields of the type this one is a case of.
  void _fields(Json value, Json type, String at, int depth, {Set<String> known = const {}}) {
    final own = <String>{...known};
    for (final MapEntry(key: name, value: inner) in mapOf(type['fields']).entries) {
      final needed = name.endsWith('!');
      final key = needed ? name.substring(0, name.length - 1) : name;
      own.add(key);
      if (value.containsKey(key)) {
        compare(value[key], inner, _under(at, key), depth + 1);
      } else if (needed && how == Strictness.game) {
        _wrong(_under(at, key));
      }
    }
    final by = type['by'];
    if (by != null && value.containsKey(by)) {
      final kind = mapOf(type['cases'])[value[by]];
      if (kind == null) return _wrong(_under(at, '$by'));
      final inner = mapOf(kind is String ? types[kind] : kind);
      if (inner.containsKey('fields')) return _fields(value, inner, at, depth + 1, known: {...own, '$by'});
      return compare(value, kind, at, depth + 1);
    }
    final beyond = value.keys.where((k) => !own.contains(k));
    if (how == Strictness.learn) {
      (_learned[type] ??= {}).addAll(beyond);
    } else if (api || strays != null) {
      final learned = _learned[type] ?? const {};
      for (final key in beyond.where((k) => !learned.contains(k))) {
        strays?.add((owner: value, key: key, at: _under(at, key)));
        if (api) found.add('${_under(at, key)} is no field of the format');
      }
    }
  }

  bool _isPlain(Object? value, Json type) {
    if (how == Strictness.stray) return true;
    if (type.containsKey('bool')) return value is bool;
    if (type['int'] ?? type['number'] case final List<dynamic> limits) {
      if (value is! num || !value.isFinite) return false;
      if (draft) return true;
      return value >= limits[0] && value <= limits[1] && (type.containsKey('number') || value == value.floorToDouble());
    }
    if (value is! String) return false;
    if (type['one'] case final List<dynamic> values) return values.contains(value);
    if (type['pattern'] case final String pattern) return RegExp(pattern).hasMatch(value);
    if (draft || api && value.isEmpty) return true;
    final (least, most) = (intOf(type['min']), intOf(type['text']));
    // The game counts letters, which are one or two UTF-16 units each: where these leave no doubt, as with pictures and
    // sounds, nobody has to go through millions of them.
    if (value.length >= least * 2 && value.length <= most) return true;
    if (value.length < least || value.length > most * 2) return false;
    final letters = value.runes.length;
    return letters >= least && letters <= most;
  }
}
