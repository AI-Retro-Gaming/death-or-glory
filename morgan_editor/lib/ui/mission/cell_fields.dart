import 'package:flutter/material.dart';
import '../fields.dart';
import 'mission_state.dart';

export 'mission_state.dart';

/// The state of the open mission, wherever a form of it stands.
MissionState missionState(BuildContext context, [int? level]) {
  final w = context.workspace;
  final at = level ?? w.project.level;
  return w.state(DocRef.mission(at), () => MissionState(w, at));
}

/// One cell, {"x", "y"} of a record; it is chosen on the map.
class CellBox extends StatelessWidget {
  final Rec rec;
  final String label;
  const CellBox(this.rec, {super.key, this.label = 'Cell'});

  @override
  Widget build(BuildContext context) {
    final set = rec['x'] is num;
    final state = missionState(context);
    return PropRow(
      label,
      child: Row(children: [
        for (final (key, name, most) in const [('x', 'Column', kMaxWidth), ('y', 'Row', kMaxHeight)])
          Padding(padding: const EdgeInsets.only(right: 4), child: SizedBox(width: 48, child: NumberBox(rec, key, name, max: most, fallback: null, bare: true))),
        IconAction(
          Icons.my_location,
          'Choose on the map',
          () => state.pick(label, [if (set) (intOf(rec['x']), intOf(rec['y']))], single: true, (cells) => rec.change((r) => r
            ..['x'] = cells.first.$1
            ..['y'] = cells.first.$2, rebuild: true)),
          size: 15,
        ),
      ]),
    );
  }
}

/// Several cells, a list of [x, y] in a record; they are drawn on the map.
class CellsBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final bool numbered;
  final int max;
  final String? help;
  const CellsBox(this.rec, this.field, {super.key, required this.label, this.numbered = false, this.max = 999, this.help});

  @override
  Widget build(BuildContext context) {
    final cells = cellsOf(rec[field]);
    final state = missionState(context);
    void pick() => state.pick(label, cells, numbered: numbered, max: max, (chosen) => rec.set(field, chosen.isEmpty ? null : cellList(chosen), rebuild: true));
    return PropRow(
      label,
      id: '${rec.path}/$field',
      help: help,
      child: Row(children: [
        Expanded(
          child: ChoiceFace(
            cells.isEmpty ? 'None' : (cells.length > 2 ? '${cells.length} cells' : cells.map((c) => '${c.$1}, ${c.$2}').join('   ')),
            onPressed: null,
          ),
        ),
        IconAction(Icons.edit_location_alt_outlined, 'Draw on the map', pick, size: 15),
        if (cells.isNotEmpty) IconAction(Icons.close, 'None', () => rec.set(field, null, rebuild: true), size: 14),
      ]),
    );
  }
}
