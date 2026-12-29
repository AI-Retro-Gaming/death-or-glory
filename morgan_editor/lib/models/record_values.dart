import 'studio_project.dart';

/// Tables whose records lie in a list inside them, and the key of that list.
const Map<String, String> kInnerLists = {'spells': 'spells', 'start_armies': 'leaders'};

/// The records of a table.
List<dynamic> recordsOf(String table, Object? value) => listOf(kInnerLists.containsKey(table) ? mapOf(value)[kInnerLists[table]] : value);

/// A campaign file holds only what it changes: "values", by table and number of the record, the fields that differ
/// from the original. While a campaign is open its changed tables are whole ones.
abstract class RecordValues {
  /// Turns the "values" of a campaign into tables; returns why that cannot be done, or ''.
  static String expand(Json doc, Map<String, dynamic> originals) {
    final values = doc['values'];
    if (values == null) return doc['tables'] is Json ? _namesToRecords(doc['tables'] as Json, originals) : '';
    if (values is! Json) return 'values';
    final tables = {...mapOf(doc['tables'])};
    for (final MapEntry(key: table, value: records) in values.entries) {
      if (!kCampaignTables.contains(table) || records is! Json) return 'values / $table';
      final now = tables[table] = deepCopy(tables[table] ?? originals[table]);
      final list = recordsOf(table, now);
      final numbers = {for (final key in records.keys) int.tryParse(key) ?? -1: records[key]};
      for (final n in numbers.keys.toList()..sort()) {
        if (n < 0 || n > list.length) return 'values / $table / $n';
        n == list.length ? list.add(deepCopy(numbers[n])) : list[n] = _merged(list[n], numbers[n]);
      }
    }
    doc
      ..remove('values')
      ..['tables'] = tables;
    return _namesToRecords(tables, originals);
  }

  /// Older campaigns have only the names of the equipment.
  static String _namesToRecords(Json tables, Map<String, dynamic> originals) {
    if (tables['enemy_equipment_names'] case final List<dynamic> list) {
      final before = listOf(originals['enemy_equipment_names']);
      for (final (i, name) in list.indexed) {
        if (name is String) list[i] = <String, dynamic>{...mapOf(before.elementAtOrNull(i)), 'name': name};
      }
    }
    return '';
  }

  static dynamic _merged(Object? record, Object? changes) => record is Json && changes is Json
      ? {...record, for (final e in changes.entries) e.key: record[e.key] is Json ? _merged(record[e.key], e.value) : deepCopy(e.value)}
      : deepCopy(changes);

  /// The records of [now] that differ from [original], as "values" have them; null if they cannot say it: a record or
  /// field of the original is gone, or something beside the records is another.
  static Json? difference(String table, Object? now, Object? original) {
    final (records, before) = (recordsOf(table, now), recordsOf(table, original));
    if (records.length < before.length) return null;
    final inner = kInnerLists[table];
    if (inner != null && !sameJson({...mapOf(now)}..remove(inner), {...mapOf(original)}..remove(inner))) return null;
    final out = <String, dynamic>{};
    for (var i = 0; i < records.length; i++) {
      if (i >= before.length) {
        out['$i'] = records[i];
      } else if (!sameJson(records[i], before[i])) {
        final changes = _changes(records[i], before[i]);
        if (changes == null) return null;
        out['$i'] = changes.$1;
      }
    }
    return out;
  }

  /// What [now] has that [before] has not, in a record of its own as null can be a value; null if a field is gone.
  static (Object?,)? _changes(Object? now, Object? before) {
    if (now is! Json || before is! Json) return (now,);
    if (before.keys.any((k) => !now.containsKey(k))) return null;
    final out = <String, dynamic>{};
    for (final e in now.entries) {
      if (before.containsKey(e.key) && sameJson(e.value, before[e.key])) continue;
      final inner = before[e.key] is Json && e.value is Json ? _changes(e.value, before[e.key]) : (e.value,);
      if (inner == null) return null;
      out[e.key] = inner.$1;
    }
    return (out,);
  }
}
