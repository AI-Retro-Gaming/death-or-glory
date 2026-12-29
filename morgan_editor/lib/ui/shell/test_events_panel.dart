import 'package:flutter/material.dart';
import '../../models/event_trace.dart';
import '../../models/event_words.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';

/// What the events did in the test play, the newest first: when the game looked at them, which parts of their conditions
/// were met, and what was carried out. A click leads to the event, to the part or to the action.
class TestEventsPanel extends StatefulWidget {
  const TestEventsPanel({super.key});

  @override
  State<TestEventsPanel> createState() => _TestEventsPanelState();
}

/// A line below a rule: a part of its condition, or an action.
typedef _Part = ({Object key, String text, IconData icon, Color color, Spot? spot});

class _TestEventsPanelState extends State<TestEventsPanel> {
  static const double _row = 24;
  bool _onlyMet = false;
  final Set<TracedRule> _open = {};
  Object? _shown;

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    return ValueListenableBuilder(valueListenable: w.traced, builder: (context, _, _) => _list(context, w.trace));
  }

  Widget _list(BuildContext context, EventTrace? trace) {
    if (trace == null) return const Nothing('Play a mission: what its events do is listed here while the game runs');
    final p = context.project;
    final rules = [for (final r in trace.rules.reversed) if (r.met || !_onlyMet) r];
    // A title for each round, each rule, and what is below the open ones.
    final rows = <Object>[];
    (int, int)? round;
    for (final r in rules) {
      if (round != (r.level, r.until)) rows.add(round = (r.level, r.until));
      rows.add(r);
      if (_open.contains(r)) rows.addAll(_partsOf(p, trace, r));
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Padding(
        padding: const EdgeInsets.fromLTRB(8, 2, 8, 0),
        child: Row(children: [
          SizedBox(width: 170, child: SwitchBox.of(label: 'Only what happened', value: _onlyMet, onChanged: (v) => setState(() => _onlyMet = v))),
          Text('${trace.rules.where((r) => r.met).length} of ${trace.rules.length} were met', style: Type.small),
        ]),
      ),
      Expanded(
        child: rows.isEmpty
            ? const Nothing('Nothing yet: events are looked at after a move, at the end of a round and when a leader falls')
            : ListView.builder(
                itemCount: rows.length,
                itemExtent: _row,
                itemBuilder: (context, i) => switch (rows[i]) {
                  (final int level, final int round) => _title(p, level, round),
                  final TracedRule r => _rule(context, p, trace, r),
                  final _Part part => ListRow(
                      part.text,
                      height: _row,
                      indent: 34,
                      leading: Icon(part.icon, size: 13, color: part.color),
                      selected: _shown == part.key,
                      onTap: part.spot == null ? null : () => _go(context, part.key, part.spot!),
                    ),
                  _ => const SizedBox(),
                },
              ),
      ),
    ]);
  }

  static Widget _title(StudioProject p, int level, int round) {
    final m = p.missionOf(level);
    return Container(
      alignment: Alignment.centerLeft,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      color: Tone.card,
      child: Text('${m == null ? 'Mission $level' : p.missionLabel(m)}, round $round', style: Type.strong, overflow: TextOverflow.ellipsis),
    );
  }

  void _go(BuildContext context, Object shown, Spot spot) {
    setState(() => _shown = shown);
    context.workspace.goTo(spot);
  }

  Widget _rule(BuildContext context, StudioProject p, EventTrace trace, TracedRule r) {
    final at = r.placeIn(p);
    final rule = trace.testedRule(r);
    final changed = at != null && !sameJson(rule, listOf(p.missionOf(r.level)?[r.list])[at]);
    final name = switch (r.list) {
      'events' => '${rule['name'] ?? r.id}',
      'victory' => 'Victory ${r.index + 1}',
      _ => 'Defeat ${r.index + 1}',
    };
    final conditions = r.conditions.values;
    final met = conditions.where((x) => x).length;
    final n = r.actions.length;
    return ListRow(
      name,
      height: _row,
      leading: Icon(r.met ? Icons.check_circle : Icons.radio_button_unchecked, size: 14, color: r.met ? Tone.leaf : Tone.faint),
      detail: r.met
              ? (r.list == 'events' ? '$n ${n == 1 ? 'action' : 'actions'}' : 'decided the mission')
              : '${conditions.length > 1 ? '$met of ${conditions.length} conditions met' : 'not met'}${r.times > 1 ? ' × ${r.times}, rounds ${r.round}–${r.until}' : ''}',
      trailing: Row(mainAxisSize: MainAxisSize.min, spacing: 12, children: [
        if (at == null || changed) Text(at == null ? 'Deleted since this test' : 'Changed since this test', style: Type.small.copyWith(color: Tone.warn)),
        Text(kMoments.where((m) => m.$1 == r.moment).firstOrNull?.$2 ?? '', style: Type.small),
      ]),
      faint: !r.met,
      selected: identical(_shown, r),
      open: _open.contains(r),
      onToggle: () => setState(() => _open.contains(r) ? _open.remove(r) : _open.add(r)),
      onTap: () {
        if (at != null) _go(context, r, Spot(Area.events, level: r.level, list: r.list, index: at));
        setState(() => _open.add(r));
      },
    );
  }

  /// The conditions one by one, and what was carried out, as they were in the test. Each leads to where it stands now.
  List<_Part> _partsOf(StudioProject p, EventTrace trace, TracedRule r) {
    final at = r.placeIn(p);
    final rule = trace.testedRule(r);
    final now = at == null ? const <String, dynamic>{} : listOf(p.missionOf(r.level)?[r.list])[at] as Json;
    Spot? action(int k, Json a) {
      final actions = listOf(now['do']);
      final to = sameJson(actions.elementAtOrNull(k), a) ? k : actions.indexWhere((x) => sameJson(x, a));
      return to < 0 ? null : Spot(Area.events, level: r.level, list: r.list, index: at, action: to);
    }

    // Names of leaders are those of the open mission.
    final here = p.partsOf(p.mission!).any((m) => intOf(m['level']) == r.level);
    return [
      for (final MapEntry(key: path, value: right) in r.conditions.entries)
        if (_condition(rule, path) case final c? when c.isNotEmpty)
          (
            key: (r, path),
            text: '${path.contains('/not') ? 'Not: ' : ''}${here ? describe(p, c) : conditionLabel(c)}',
            icon: right ? Icons.check : Icons.close,
            color: right ? Tone.leaf : Tone.warn,
            spot: sameJson(_condition(now, path), c) ? Spot(Area.events, level: r.level, list: r.list, index: at, condition: path) : null,
          ),
      for (final k in r.actions)
        if (listOf(rule['do']).elementAtOrNull(k) case final Json a)
          (
            key: (r, k),
            text: '${actionLabel(a['type'])}  ${here ? describeAction(p, a) : ''}',
            icon: Icons.play_arrow,
            color: Tone.sky,
            spot: action(k, a),
          ),
    ];
  }

  /// The condition at a path of the rule, null when there is none.
  static Json? _condition(Json rule, String path) {
    Object? node = rule;
    for (final step in path.split('/')) {
      node = int.tryParse(step) == null ? mapOf(node)[step] : listOf(node).elementAtOrNull(int.parse(step));
    }
    return node is Json ? node : null;
  }
}
