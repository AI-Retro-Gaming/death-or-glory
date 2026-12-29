import 'package:flutter/material.dart';
import '../../models/event_words.dart';
import '../dialogue/dialogue_fields.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'cell_fields.dart';
import 'event_forms.dart';
import 'template_menu.dart';

/// One rule of the mission as sentences: when it is looked at, its conditions as a tree, and its actions in their
/// order. What is chosen has its properties at the right.
class EventsView extends StatelessWidget {
  final MissionState state;
  const EventsView(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final s = state.chosen;
    if (s == null || !kRuleLists.contains(s.kind)) {
      return Nothing('Events tell what happens in the mission: when a condition is met, their actions run in their order. Choose one at the left, or add one.',
          action: _templates(context));
    }
    final list = s.kind;
    final rule = state.rec.at(list, s.index);
    final whole = sel(list, s.index);
    final conditions = _flat(mapOf(rule['if']), 'if', 0);
    final actions = rule.list('do').cast<Json>();
    return ListView(padding: const EdgeInsets.fromLTRB(20, 14, 20, 40), children: [
      Align(
        alignment: Alignment.topLeft,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 800),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Line(
              selected: s == whole,
              title: true,
              onTap: () => state.select(whole),
              child: Row(children: [
                Icon(list == 'events' ? Icons.bolt : (list == 'victory' ? Icons.emoji_events_outlined : Icons.heart_broken_outlined), size: 18, color: Tone.sky),
                const SizedBox(width: 8),
                Expanded(child: Text(p.nameOf(state.mission, whole), style: Type.title, overflow: TextOverflow.ellipsis)),
                Text(_moment(rule, list), style: Type.small),
              ]),
            ),
            const _Word('WHEN'),
            for (final (path, depth, c) in conditions)
              _Line(
                selected: s.key == path,
                edge: Tone.sky,
                indent: depth * 22,
                onTap: () => state.select(sel(list, s.index, path)),
                actions: _conditionActions(rule, list, s.index, path),
                child: Text(_own(p, c), style: Type.body, maxLines: 3, overflow: TextOverflow.ellipsis),
              ),
            if (list == 'events') ...[
              _Word('THEN', action: _addAction(rule, s.index)),
              if (actions.isEmpty) const Padding(padding: EdgeInsets.all(8), child: Note('Nothing happens yet. Add an action.')),
              ReorderableListView.builder(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                buildDefaultDragHandles: false,
                itemCount: actions.length,
                onReorderItem: (from, to) {
                  rule.move('do', from, to);
                  state.select(sel(list, s.index, 'do/$to'));
                },
                itemBuilder: (context, i) => _Line(
                  key: ValueKey(i),
                  selected: s.key == 'do/$i',
                  onTap: () => state.select(sel(list, s.index, 'do/$i')),
                  onDoubleTap: _way(context, actions[i], sel(list, s.index, 'do/$i'))?.go,
                  marks: [
                    if (_way(context, actions[i], sel(list, s.index, 'do/$i')) case final way?) IconAction(way.icon, way.tip, way.go, size: 14),
                  ],
                  actions: [
                    IconAction(Icons.control_point_duplicate, 'Duplicate', () => _on(sel(list, s.index, 'do/$i'), state.duplicate), size: 13),
                    IconAction(Icons.close, 'Delete', () => _on(sel(list, s.index, 'do/$i'), state.delete), size: 13),
                  ],
                  child: Row(children: [
                    ReorderableDragStartListener(
                        index: i, child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator, size: 15, color: Tone.faint))),
                    SizedBox(width: 24, child: Text('${i + 1}', style: Type.small, textAlign: TextAlign.center)),
                    Padding(padding: const EdgeInsets.only(right: 8), child: Icon(_iconOf(actions[i]['type']), size: 15, color: Tone.quiet)),
                    Expanded(child: _Sentence(actionLabel(actions[i]['type']), describeAction(p, actions[i]))),
                  ]),
                ),
              ),
            ] else ...[
              _Word(list == 'victory' ? 'THEN THE MISSION IS WON' : 'THEN THE MISSION IS LOST'),
              Note(list == 'victory'
                  ? 'One victory that is met decides the battle. If a victory and a defeat are met at the same time, the victory counts.'
                  : 'One defeat that is met decides the battle. The mission is lost as well when somebody falls who must survive (Settings).'),
            ],
          ]),
        ),
      ),
    ]);
  }

  void _on(Sel s, VoidCallback run) {
    state.select(s);
    run();
  }

  static String _moment(Rec rule, String list) {
    final at = kMoments.where((o) => o.$1 == (rule['at'] ?? (list == 'events' ? 'move' : 'computer'))).firstOrNull?.$2 ?? '';
    final times = intOf(rule['times'], 1);
    return list == 'events' ? '$at, ${times == 0 ? 'every time' : (times == 1 ? 'once' : 'at most $times times')}' : at;
  }

  /// A condition as a sentence; the parts of a group stand below it.
  static String _own(StudioProject p, Json c) {
    if (['all', 'any', 'not'].any(c.containsKey) || c.isEmpty) return conditionLabel(c);
    final words = describe(p, c);
    return words.trim().isEmpty ? conditionLabel(c) : words[0].toUpperCase() + words.substring(1);
  }

  static IconData _iconOf(Object? type) => switch (type) {
        'dialogue' => Icons.chat_bubble_outline,
        'win' => Icons.emoji_events_outlined,
        'lose' => Icons.heart_broken_outlined,
        'treasure' => Icons.inventory_2_outlined,
        'sound' || 'music' => Icons.music_note_outlined,
        'book' => Icons.menu_book_outlined,
        _ => switch (kActionGroups.where((g) => g.$2.contains(type)).firstOrNull?.$1) {
            'Leaders' => Icons.person_outline,
            'Map' => Icons.grid_on,
            'Effects' => Icons.auto_awesome_outlined,
            _ => Icons.place_outlined,
          },
      };

  /// Where what an action is about can be seen: its dialogue, the second map, or its cells.
  ({IconData icon, String tip, VoidCallback go})? _way(BuildContext context, Json a, Sel s) {
    if (a['type'] == 'dialogue') {
      return (
        icon: Icons.open_in_new,
        tip: 'Open the dialogue',
        go: () => context.workspace.goTo(Spot(Area.dialogues, list: 'dialogues', key: '${a['dialogue']}')),
      );
    }
    if (a['type'] == 'map') return (icon: Icons.open_in_new, tip: 'Open the second map', go: () => context.workspace.open(DocRef.mission(intOf(a['map']))));
    return state.cellsOfSel(s).isEmpty ? null : (icon: Icons.map_outlined, tip: 'Show on the map', go: () => state.show(s, on: MissionView.map));
  }

  static List<(String, int, Json)> _flat(Json c, String path, int depth) => [
        (path, depth, c),
        for (final group in ['all', 'any'])
          for (final (i, part) in listOf(c[group]).indexed) ..._flat(mapOf(part), '$path/$group/$i', depth + 1),
        if (c['not'] != null) ..._flat(mapOf(c['not']), '$path/not', depth + 1),
      ];

  List<Widget> _conditionActions(Rec rule, String list, int index, String path) {
    final steps = path.split('/');
    final inGroup = steps.length > 2 && int.tryParse(steps.last) != null;
    final c = rule.part(path);
    final isGroup = c.has('all') || c.has('any');
    final hasRoom = hasRoomFor(isGroup ? const {} : c.json, path);
    return [
      if (!hasRoom) const Tooltip(message: 'Conditions cannot lie deeper in one another: the game could not read the campaign', child: Icon(Icons.vertical_align_bottom, size: 13, color: Tone.quiet)),
      if (isGroup)
        AddMenu('Condition', options: hasRoom ? kConditions.sublist(1) : const [], onSelected: (v) {
          final group = c.has('all') ? 'all' : 'any';
          c.add(group, newCondition(v as String?), name: 'Add condition');
          state.select(sel(list, index, '$path/$group/${c.list(group).length - 1}'));
        })
      else
        for (final (group, label) in const [('all', 'and'), ('any', 'or')])
          if (path == 'if' || steps[steps.length - 2] != group)
            QuietButton(label, Icons.add, !hasRoom ? null : (_) {
              // The condition becomes the first of a group.
              c.change((r) {
                final now = <String, dynamic>{...r};
                r
                  ..clear()
                  ..[group] = <dynamic>[if (now.isNotEmpty) now, newCondition('round')];
              }, rebuild: true, name: 'Add condition');
              state.select(sel(list, index, '$path/$group/${c.list(group).length - 1}'));
            }),
      if (inGroup)
        IconAction(Icons.close, 'Delete', () {
          rule.part(steps.sublist(0, steps.length - 2).join('/')).removeAt(steps[steps.length - 2], int.parse(steps.last), name: 'Delete condition');
          state.select(sel(list, index));
        }, size: 13),
    ];
  }

  Widget _addAction(Rec rule, int index) => AddMenu('Action', options: [
        for (final (title, types) in kActionGroups) ...[
          (kGroup, title),
          for (final t in types) (t, actionLabel(t)),
        ],
      ], onSelected: (type) {
        // Behind the chosen action, or at the end.
        final chosen = state.selected?.key ?? '';
        final at = chosen.startsWith('do/') ? int.parse(chosen.substring(3)) + 1 : rule.list('do').length;
        rule.change((e) => (e.putIfAbsent('do', () => <dynamic>[]) as List).insert(at, newAction('$type', state.p)), rebuild: true, name: 'Add action');
        state.select(sel('events', index, 'do/$at'));
      });

  Widget _templates(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
        FilledButton(onPressed: () => state.addRule('events'), child: const Text('Add an event')),
        TemplateMenu(state, 'From a template'),
      ]);
}

/// What stands above the rules.
List<Widget> eventsToolbar(BuildContext context, MissionState state) => [
      AddButton('Event', onPressed: () => state.addRule('events')),
      TemplateMenu(state, 'Template'),
      const Spacer(),
      Tooltip(
        message: 'End of a round:\n1  victory and defeat "before the computer", events, victory and defeat again\n2  the computer moves\n'
            '3  floods and deadly tiles\n4  victory and defeat "after the computer", events, victory and defeat again\n5  next round\n'
            'Events run in the order of the list.',
        child: const Row(children: [Icon(Icons.schedule, size: 13, color: Tone.quiet), SizedBox(width: 5), Text('Order of a round', style: Type.small)]),
      ),
      const SizedBox(width: 6),
    ];

/// The properties of the chosen rule, condition or action.
class EventInspector extends StatelessWidget {
  final MissionState state;
  const EventInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final s = state.chosen;
    if (s == null || !kRuleLists.contains(s.kind)) return const Nothing('Nothing chosen');
    final rec = state.recOf(s);
    final onMap = state.cellsOfSel(s).isNotEmpty;
    final action = s.key.startsWith('do/');
    final title = s.key.isEmpty ? p.nameOf(state.mission, s) : (action ? actionLabel(rec['type']) : conditionLabel(rec.json));
    return Column(key: ValueKey(s), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(title, detail: s.key.isEmpty ? (s.kind == 'events' ? 'Event' : 'Rule') : (action ? 'Action ${int.parse(s.key.substring(3)) + 1}' : 'Condition'), actions: [
        if (onMap) IconAction(Icons.map_outlined, 'Show on the map', () => state.show(s, on: MissionView.map), size: 15),
        if (s.key.isEmpty) ...[
          if (s.kind == 'events') IconAction(Icons.bookmark_add_outlined, 'Keep as a template...', () => keepTemplate(context, state, s.index), size: 15),
          IconAction(Icons.control_point_duplicate, 'Duplicate', state.duplicate, size: 15),
          IconAction(Icons.delete_outline, 'Delete', state.canDelete ? state.delete : null, size: 15),
        ],
      ]),
      Expanded(
        child: InspectorBody(labelWidth: 114, children: [
          if (s.key.isNotEmpty)
            Section('Properties', children: [action ? ActionForm(rec) : ConditionForm(rec, s.key)])
          else ...[
            Section('Rule', children: [
              if (s.kind == 'events') ...[
                TextBox(rec, 'name', 'Name', shown: false, help: 'Only for the editor'),
                ChoiceBox(rec, 'at', 'Trigger timing', kMoments, help: kMomentsHelp),
                NumberBox(rec, 'times', 'Max. runs', fallback: 1, help: 'How often it can happen; 0: every time'),
              ] else ...[
                ChoiceBox(rec, 'at', 'Trigger timing', kMoments.sublist(1, 3), fallback: 'computer', help: kMomentsHelp),
                if (s.kind == 'defeat') TextPair(rec, 'text', 'Text', room: TextRoom.defeat, help: 'Under the picture of the defeat'),
                DialogueList(rec, 'dialogues', 'Dialogues'),
              ],
            ]),
            if (s.kind == 'events') _Followers(state, s),
          ],
        ]),
      ),
    ]);
  }
}

/// The events that wait for this one.
class _Followers extends StatelessWidget {
  final MissionState state;
  final Sel event;
  const _Followers(this.state, this.event);

  static bool _waits(Json c, Object? id) =>
      (c['type'] == 'event' && c['event'] == id) || [...listOf(c['all']), ...listOf(c['any']), if (c['not'] != null) c['not']].any((x) => _waits(mapOf(x), id));

  @override
  Widget build(BuildContext context) {
    final id = state.recOf(event)['id'];
    final found = [
      for (final list in kRuleLists)
        for (final (i, e) in state.rec.list(list).cast<Json>().indexed)
          if (_waits(mapOf(e['if']), id)) sel(list, i),
    ];
    if (found.isEmpty) return const SizedBox();
    return Section('Waiting for this event', children: [
      for (final s in found) ListRow(context.project.nameOf(state.mission, s), icon: Icons.subdirectory_arrow_right, onTap: () => state.select(s)),
    ]);
  }
}

class _Word extends StatelessWidget {
  final String text;
  final Widget? action;
  const _Word(this.text, {this.action});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 16, bottom: 4, left: 8),
        child: Row(children: [
          Text(text, style: Type.small.copyWith(color: Tone.leafText, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(width: 10),
          ?action,
        ]),
      );
}

/// What a line does, and with whom or what.
class _Sentence extends StatelessWidget {
  final String verb;
  final String rest;
  const _Sentence(this.verb, this.rest);

  @override
  Widget build(BuildContext context) => Text.rich(
        TextSpan(text: verb, style: Type.strong, children: [if (rest.isNotEmpty) TextSpan(text: '   $rest', style: Type.body.copyWith(color: Tone.quiet))]),
        maxLines: 2,
        overflow: TextOverflow.ellipsis,
      );
}

/// A line of the rule that can be chosen.
class _Line extends StatefulWidget {
  final Widget child;
  final bool selected;
  final double indent;
  final VoidCallback onTap;
  final VoidCallback? onDoubleTap;

  /// Buttons that are always there, and those of the line the pointer is on.
  final List<Widget> marks;
  final List<Widget> actions;

  /// The colour at its left: blue for conditions.
  final Color edge;

  /// The head of the rule, without a box around it.
  final bool title;
  const _Line({
    super.key,
    required this.child,
    required this.selected,
    required this.onTap,
    this.onDoubleTap,
    this.indent = 0,
    this.marks = const [],
    this.actions = const [],
    this.edge = Tone.faint,
    this.title = false,
  });

  @override
  State<_Line> createState() => _LineState();
}

class _LineState extends State<_Line> {
  bool _over = false;

  @override
  Widget build(BuildContext context) {
    final w = widget;
    return Padding(
      padding: EdgeInsets.only(left: w.indent, bottom: 3),
      child: MouseRegion(
        onEnter: (_) => setState(() => _over = true),
        onExit: (_) => setState(() => _over = false),
        child: GestureDetector(
          onDoubleTap: w.onDoubleTap,
          child: Material(
            color: w.selected ? Tone.chosen : (w.title ? Colors.transparent : Tone.card),
            borderRadius: BorderRadius.circular(3),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              canRequestFocus: false,
              onTap: w.onTap,
              child: Container(
                constraints: const BoxConstraints(minHeight: 32),
                decoration: w.title ? null : BoxDecoration(border: Border(left: BorderSide(color: w.edge, width: 3))),
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                child: Row(children: [Expanded(child: w.child), if (_over || w.selected) ...w.actions, ...w.marks]),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
