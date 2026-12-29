import 'package:flutter/material.dart';
import '../../models/event_words.dart';
import '../fields.dart';
import '../leader_picker.dart';
import '../pictures.dart';
import '../map_painter.dart';
import '../rows.dart';
import '../theme.dart';
import '../transfer_dialog.dart';
import 'cell_fields.dart';
import 'template_menu.dart';

/// Everything a mission holds, below the project: the things on the map, or the rules while the events are shown.
class MissionOutline extends StatelessWidget {
  final MissionState state;
  const MissionOutline(this.state, {super.key});

  @override
  Widget build(BuildContext context) => ListView(
        key: PageStorageKey('outline/${state.level}/${state.view == MissionView.events}'),
        children: state.view == MissionView.events ? _rules(context) : _things(context),
      );

  Widget _add(String tip, VoidCallback run) => IconAction(Icons.add, tip, run, size: 14);

  List<Widget> _rules(BuildContext context) {
    final p = context.project;
    return [
      for (final (list, title, tip) in const [('events', 'Events', 'Add an event'), ('victory', 'Victory', 'Add a victory'), ('defeat', 'Defeat', 'Add a defeat')]) ...[
        GroupTitle(title, count: state.rec.list(list).length, actions: [_add(tip, () => state.addRule(list))]),
        for (final (i, e) in state.rec.list(list).cast<Json>().indexed)
          ListRow(
            list == 'events' ? '${e['name'] ?? e['id']}' : describe(p, mapOf(e['if'])),
            detail: list == 'events' ? describe(p, mapOf(e['if'])) : 'the mission is ${list == 'victory' ? 'won' : 'lost'}',
            lines: 3,
            height: 50,
            icon: list == 'events' ? Icons.bolt : (list == 'victory' ? Icons.emoji_events_outlined : Icons.heart_broken_outlined),
            selected: state.selected?.kind == list && state.selected?.index == i,
            onTap: () => state.select(sel(list, i)),
            menu: () => _ruleMenu(context, list, i),
          ),
      ],
    ];
  }

  void _move(Sel s, int to) {
    state.rec.move(s.kind, s.index, to);
    state.select(sel(s.kind, to));
  }

  List<MenuEntry?> _ruleMenu(BuildContext context, String list, int i) {
    final last = state.rec.list(list).length - 1;
    return [
      MenuEntry('Copy', icon: Icons.copy, run: state.copy),
      MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: state.duplicate),
      if (list == 'events') MenuEntry('Keep as a template...', icon: Icons.bookmark_add_outlined, run: () => keepTemplate(context, state, i)),
      null,
      MenuEntry('Move up', icon: Icons.arrow_upward, run: i > 0 ? () => _move(sel(list, i), i - 1) : null),
      MenuEntry('Move down', icon: Icons.arrow_downward, run: i < last ? () => _move(sel(list, i), i + 1) : null),
      null,
      MenuEntry('Delete', icon: Icons.delete_outline, run: state.delete),
    ];
  }

  // ------------------------------------------------------- things on the map

  List<Widget> _things(BuildContext context) {
    final p = context.project;
    final m = state.mission;
    final set = context.assets;
    Widget figure(PictureId id) => CutBox(set.cut(id), size: 18);
    Widget dot(int side) => Container(width: 7, height: 7, margin: const EdgeInsets.only(right: 6), decoration: BoxDecoration(color: sideColor(side), shape: BoxShape.circle));
    Widget row(Sel s, String title, {String detail = '', Widget? leading, IconData? icon, int? side, bool later = false, List<Widget> actions = const []}) => ListRow(
          title,
          detail: detail,
          leading: leading,
          icon: icon,
          trailing: Row(mainAxisSize: MainAxisSize.min, children: [
            if (later)
              const Tooltip(
                  message: 'Not on the map at the start: an event can let him appear',
                  child: Padding(padding: EdgeInsets.only(right: 6), child: Icon(Icons.schedule, size: 12, color: Tone.quiet))),
            if (side != null) dot(side),
          ]),
          actions: actions,
          selected: state.selected == s,
          onTap: () => state.show(s, on: MissionView.map),
          menu: () => [
            MenuEntry('Copy', icon: Icons.copy, run: state.canCopy ? state.copy : null),
            MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: state.canDuplicate ? state.duplicate : null),
            null,
            if (s.kind == 'own_heroes') ...[
              MenuEntry('Earlier in the order', icon: Icons.arrow_upward, run: s.index > 0 ? () => _move(s, s.index - 1) : null),
              MenuEntry('Later in the order', icon: Icons.arrow_downward, run: s.index < listOf(m['own_heroes']).length - 1 ? () => _move(s, s.index + 1) : null),
              null,
            ],
            MenuEntry(s.kind == 'initial_enemies' ? 'Remove from the map' : 'Delete', icon: Icons.delete_outline, run: state.canDelete ? state.delete : null),
          ],
        );
    Widget placing(String what) => IconAction(Icons.add_location_alt_outlined, 'Place on the map', () => state.place(what), size: 14);

    final starts = {for (final (i, e) in listOf(m['initial_enemies']).indexed) intOf(e['slot']): i};
    final slots = [for (var i = 0; i < kEnemySlots; i++) if (p.leader(i) != null) i];
    final missing = [for (final key in p.heroKeys) if (!listOf(m['own_heroes']).any((h) => h['hero'] == key)) (key as Object?, p.whoName('hero:$key'))];
    final reserve = mapOf(p.armyMission?['reserve']);
    final arrivals = p.arrivalsOf(m);
    final floods = mapOf(m['floods']);
    return [
      GroupTitle('Heroes', count: listOf(m['own_heroes']).length, help: 'In the order of the recruiting and equipment screens; the right button moves one', actions: [
        if (missing.isNotEmpty) _PickAdd('Place a hero', missing, (v) => state.place('hero:$v')),
      ]),
      for (final t in p.troopsOf(m).where((t) => t.sel.kind == 'own_heroes')) row(t.sel, t.name, leading: figure(t.lead), side: t.side),
      GroupTitle('Leaders', count: slots.length, help: 'The army of this mission: eight slots', actions: [
        if (slots.length < kEnemySlots) _add('Add a leader', () => addLeader(context, state)),
      ]),
      for (final i in slots)
        if (starts[i] case final int at)
          row(sel('initial_enemies', at), '${p.leader(i)!['name']}',
              detail: ['Slot ${i + 1}', ?mapOf(p.leader(i)!['squad'])['name']].join(', '), leading: figure(p.leaderFigure(p.leader(i))), side: intOf(p.leader(i)!['faction'], 2))
        else
          row(sel('slot', i), '${p.leader(i)!['name']}',
              detail: 'Slot ${i + 1}', later: true, leading: figure(p.leaderFigure(p.leader(i))), side: intOf(p.leader(i)!['faction'], 2), actions: [placing('slot:$i')]),
      if (arrivals.isNotEmpty) ...[
        GroupTitle('Reinforcements', count: arrivals.length, help: 'Events let them appear'),
        for (final t in arrivals)
          row(t.sel, t.name, detail: '${mapOf(listOf(m['events'])[t.sel.index])['name'] ?? describe(p, mapOf(mapOf(listOf(m['events'])[t.sel.index])['if']))}', leading: figure(t.lead), side: t.side),
      ],
      GroupTitle('Reserve', count: reserve.length, help: 'Armies an event can bring into a slot', actions: [_add('Add an army to the reserve', () => addLeader(context, state, reserve: true))]),
      for (final e in reserve.entries) row(sel('reserve', 0, e.key), '${e.value['name']}', detail: e.key, leading: figure(p.leaderFigure(e.value as Json))),
      GroupTitle('Places', actions: [
        _PickAdd('Place a chest or the waypoint', const [('chest', 'Chest'), ('waypoint', 'Waypoint')], (v) => state.place('$v')),
      ]),
      for (final (i, c) in listOf(m['chests']).cast<Json>().indexed) row(sel('chests', i), 'Chest', detail: chestContent(p, c), icon: Icons.inventory_2_outlined),
      if (m['waypoint'] != null) row(sel('waypoint'), 'Waypoint', detail: '${m['waypoint']['x']}, ${m['waypoint']['y']}', icon: Icons.flag_outlined),
      for (final key in mapOf(m['speakers']).keys) row(sel('speakers', 0, key), p.nameOf(m, sel('speakers', 0, key)), detail: 'only speaks', icon: Icons.chat_bubble_outline),
      GroupTitle('Floods', count: floods.length, help: 'Water or lava that changes the map wave by wave', actions: [_add('New flood', state.addFlood)]),
      for (final e in floods.entries) row(sel('floods', 0, e.key), e.key, detail: '${listOf(e.value['waves']).length} waves', icon: Icons.waves),
    ];
  }
}

/// A plus that opens a list of what to add.
class _PickAdd extends StatelessWidget {
  final String tip;
  final Options options;
  final ValueChanged<Object?> onChosen;
  const _PickAdd(this.tip, this.options, this.onChosen);

  @override
  Widget build(BuildContext context) => Builder(
        builder: (anchor) => IconAction(Icons.add, tip, () async {
          final i = await pickFrom(anchor, options);
          if (i != null) onChosen(options[i].$1);
        }, size: 14),
      );
}

String chestContent(StudioProject p, Json c) => [
      if (intOf(c['gold']) != 0) '${c['gold']} gold',
      if (intOf(c['xp']) != 0) '${c['xp']} points',
      if (c['item_id'] != null) '${p.items.elementAtOrNull(intOf(c['item_id']))?['name'] ?? ''}',
    ].join(', ');

/// Offers a new leader or a copy of one of any mission, for a free slot or the reserve.
Future<void> addLeader(BuildContext context, MissionState state, {bool reserve = false, int? slot}) async {
  final p = context.project;
  final chosen = await pickLeader(context);
  if (chosen == null) return;
  final (record, from) = chosen;
  if (!context.mounted) return;
  final answers = await reviewTransfer(context, from, 'Copy ${record['name']}', (t) => t.take(record));
  if (answers == null) return;
  if (reserve) return state.show(sel('reserve', 0, p.addReserve(record, from: from, answers: answers)), on: MissionView.map);
  final free = slot ?? [for (var i = 0; i < kEnemySlots; i++) i].where((i) => p.leader(i) == null).firstOrNull;
  if (free == null) return;
  p.setLeader(free, record, from: from, answers: answers);
  state
    ..show(sel('slot', free), on: MissionView.map)
    ..place('slot:$free');
}
