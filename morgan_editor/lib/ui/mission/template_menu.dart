import 'package:flutter/material.dart';
import '../../models/event_templates.dart';
import '../../models/own_templates.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import '../transfer_dialog.dart';
import 'mission_state.dart';

/// Adds events from a template: one of the editor's, or one the user has kept. On the map they are made for an [area].
class TemplateMenu extends StatelessWidget {
  final MissionState state;
  final String label;
  final CellRect? area;
  const TemplateMenu(this.state, this.label, {super.key, this.area});

  static List<Json> ownOf(Workspace w) => listOf(w.memory[OwnTemplates.memoryKey]).cast<Json>();

  /// Those of the editor that are about a place.
  static const int _ofPlaces = 5;

  @override
  Widget build(BuildContext context) {
    final own = ownOf(context.workspace);
    return AddMenu(
      label,
      options: [
        for (final t in area == null ? kEventTemplates : kEventTemplates.take(_ofPlaces)) t,
        if (own.isNotEmpty) ...[
          (kGroup, 'Own templates'),
          for (final (i, t) in own.indexed) (i, '${t['name']}'),
          (#forget, 'Forget own templates...'),
        ],
      ],
      onSelected: (v) => switch (v) {
        final int i => _useOwn(context, own[i]),
        #forget => _forget(context),
        _ => _use('$v'),
      },
    );
  }

  void _use(String template) {
    state.rec.add('events', eventFrom(state.p, state.mission, template, area: area), name: 'Add event');
    _show();
  }

  void _show() => _showLast(state);

  Future<void> _useOwn(BuildContext context, Json kept) async {
    final p = state.p;
    final level = state.level;
    final at = area == null ? null : (area!.left, area!.top);
    CampaignFile from;
    try {
      from = OwnTemplates.read(p, kept);
    } on FormatException catch (e) {
      return say(context, 'This template cannot be read: ${e.message}');
    }
    final shape = TemplateShape.withTroops(from, p);
    final template = '${kept['name']}';
    if (shape == null) return _addOwn(context, state, template, from, null);
    // Without a place of its own on this map, or when it does not fit there, the user sees where it comes to lie.
    if (at == null || shape.outside(at, p.missionOf(level)!) > 0) return state.placeTemplate((name: template, from: from, shape: shape));
    await _addOwn(context, state, template, from, at);
  }

  Future<void> _forget(BuildContext context) => showDialog<void>(
        context: context,
        builder: (_) => Studio.of(context).around(StatefulBuilder(builder: (context, refresh) {
          final w = context.workspace;
          return AlertDialog(
            title: const Text('Own templates'),
            content: SizedBox(
              width: 420,
              child: SingleChildScrollView(
                child: Column(mainAxisSize: MainAxisSize.min, children: [
                  for (final t in ownOf(w))
                    ListRow('${t['name']}', icon: Icons.bookmark_outline, trailing: IconAction(Icons.delete_outline, 'Forget', () {
                      w.memory[OwnTemplates.memoryKey] = [for (final other in ownOf(w)) if (other['name'] != t['name']) other];
                      refresh(() {});
                      state.refresh();
                    }, size: 15)),
                  if (ownOf(w).isEmpty) const Nothing('None kept'),
                ]),
              ),
            ),
            actions: [FilledButton(onPressed: () => Navigator.pop(context), child: const Text('Done'))],
          );
        })),
      );
}

void _showLast(MissionState state) => state.show(sel('events', state.rec.list('events').length - 1), on: MissionView.events);

Future<void> _addOwn(BuildContext context, MissionState state, String name, CampaignFile from, (int, int)? at) async {
  final (p, level) = (state.p, state.level);
  final answers = await reviewTransfer(context, from, 'Add "$name"', (t) => t.events(level, at: at), action: 'Add');
  if (answers == null || p.missionOf(level) == null) return;
  p.edit(() => Transfer(p, from, answers: answers).events(level, at: at), rebuild: true, name: 'Add $name');
  _showLast(state);
}

/// Puts the template the place tool holds on a cell, if it fits there or may be cut off.
Future<void> putTemplate(BuildContext context, MissionState state, (int, int) at) async {
  final t = state.template!;
  if (!state.cutTemplate && t.shape.outside(at, state.mission) > 0) return;
  state.escape();
  await _addOwn(context, state, t.name, t.from, at);
}

/// Keeps the event at [index], with those linked to it, as a template for every campaign.
Future<void> keepTemplate(BuildContext context, MissionState state, int index) async {
  final studio = Studio.of(context);
  final chosen = await showDialog<(String, Set<int>)>(context: context, builder: (_) => studio.around(_KeepDialog(state, index)));
  if (chosen == null || !context.mounted) return;
  final (name, events) = chosen;
  final (p, w) = (studio.project, studio.workspace);
  final Json kept;
  try {
    kept = OwnTemplates.kept(p, name, OwnTemplates.make(p, events, name));
    OwnTemplates.read(p, kept);
  } on FormatException catch (e) {
    return say(context, 'These events cannot be kept while there are errors in them: ${e.message}');
  }
  w.memory[OwnTemplates.memoryKey] = [for (final t in TemplateMenu.ownOf(w)) if (t['name'] != name) t, kept];
  state.refresh();
  say(context, 'Kept: "$name" is among the templates of every campaign');
}

class _KeepDialog extends StatefulWidget {
  final MissionState state;
  final int index;
  const _KeepDialog(this.state, this.index);

  @override
  State<_KeepDialog> createState() => _KeepDialogState();
}

class _KeepDialogState extends State<_KeepDialog> {
  late final List<Json> _events = listOf(widget.state.mission['events']).cast<Json>();
  late final Set<int> _chosen = OwnTemplates.linked(_events, {widget.index});
  late final TextEditingController _name = TextEditingController(text: _nameOf(widget.index));

  String _nameOf(int i) => '${_events[i]['name'] ?? _events[i]['id']}';

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final p = widget.state.p;
    final name = _name.text.trim();
    final taken = TemplateMenu.ownOf(context.workspace).any((t) => t['name'] == name);
    final leaders = {for (final slot in OwnTemplates.slotsIn([for (final i in _chosen) _events[i]])) ?p.leader(slot)?['name']};
    return AlertDialog(
      title: const Text('Keep as a template'),
      content: SizedBox(
        width: 460,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
          TextField(controller: _name, autofocus: true, decoration: const InputDecoration(hintText: 'Name'), onChanged: (_) => setState(() {})),
          const Text('Its events. Those that wait for each other are chosen already.', style: Type.label),
          Flexible(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxHeight: 260),
              child: SingleChildScrollView(
                child: Column(children: [
                  for (final (i, _) in _events.indexed)
                    ListRow(
                      _nameOf(i),
                      leading: Icon(_chosen.contains(i) ? Icons.check_box : Icons.check_box_outline_blank, size: 16, color: _chosen.contains(i) ? Tone.leaf : Tone.quiet),
                      onTap: () => setState(() => _chosen.contains(i) ? _chosen.remove(i) : _chosen.add(i)),
                    ),
                ]),
              ),
            ),
          ),
          Note('With their places${leaders.isEmpty ? '' : ', the leaders ${leaders.join(', ')}'} and the dialogues, books and pictures they name.${taken ? ' It replaces the template with this name.' : ''}'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: name.isEmpty || _chosen.isEmpty ? null : () => Navigator.pop(context, (name, _chosen)), child: const Text('Keep')),
      ],
    );
  }
}
