import 'package:flutter/material.dart';
import '../../models/test_party.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';

/// Shows the parties a mission is played with, to choose one and to change it. Returns them as they are then, and whether
/// the mission is to be played; null when the dialog was left.
Future<(TestParties, bool)?> askTestPlay(BuildContext context, TestParties parties) {
  final studio = Studio.of(context);
  return showDialog<(TestParties, bool)>(context: context, builder: (_) => studio.around(_TestPlay(parties)));
}

class _TestPlay extends StatefulWidget {
  final TestParties parties;
  const _TestPlay(this.parties);

  @override
  State<_TestPlay> createState() => _TestPlayState();
}

class _TestPlayState extends State<_TestPlay> {
  late final TestParties _parties = TestParties(widget.parties.p, widget.parties.mission, widget.parties.kept);

  /// Changes the active party. Those that follow from the campaign stay as they are: a copy is changed.
  void _change(void Function(Json party) change) => setState(() {
        final now = _parties.active;
        change((now.own ? now : _parties.add(now)).party);
      });

  void _set(String hero, String field, Object? value) => _change((party) {
        final heroes = party.putIfAbsent('heroes', () => <String, dynamic>{}) as Json;
        final h = heroes.putIfAbsent(hero, () => <String, dynamic>{}) as Json;
        value == null ? h.remove(field) : h[field] = value;
        if (h.isEmpty) heroes.remove(hero);
      });

  Future<void> _rename(TestParty party) async {
    final name = await askText(context, 'Name of the party', initial: party.name, action: 'Rename');
    if (name == null || name == party.name || !mounted) return;
    if (_parties.rename(party, name)) return setState(() {});
    say(context, 'Another party has this name');
  }

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final main = _parties.mission;
    final active = _parties.active;
    final missing = TestParties.missing(p, active.party);
    return AlertDialog(
      title: Text('Play "${main['title']}"'),
      content: SizedBox(
        width: 980,
        height: 440,
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          SizedBox(
            width: 210,
            child: ListView(children: [
              GroupTitle('Parties of this mission', actions: [IconAction(Icons.add, 'New party, a copy of this one', () => setState(() => _parties.add(active)), size: 14)]),
              for (final x in _parties.all)
                ListRow(
                  x.name,
                  height: 28,
                  icon: x.own ? Icons.group_outlined : Icons.auto_awesome_motion_outlined,
                  selected: x.name == active.name,
                  onTap: () => setState(() => _parties.active = x),
                  actions: [
                    if (x.own) ...[
                      IconAction(Icons.edit_outlined, 'Rename', () => _rename(x), size: 13),
                      IconAction(Icons.delete_outline, 'Delete', () => setState(() => _parties.remove(x)), size: 13),
                    ],
                  ],
                ),
            ]),
          ),
          const VerticalDivider(width: 21),
          Expanded(
            child: SingleChildScrollView(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
                Note(switch (active.name) {
                  TestParties.atStart => 'The heroes and the gold of the start. A change makes a party of your own.',
                  TestParties.withLoot => 'All gold of the start and of the missions before, nothing spent, and their points shared by the heroes. A change makes a party of your own.',
                  TestParties.fromPlay => 'As the party came out of the mission before, in its last test play. A change makes a party of your own.',
                  _ => 'The party as it would come from the earlier missions. The editor keeps it for this mission; it is not part of the campaign.',
                }),
                if (missing.isNotEmpty)
                  Row(children: [
                    Expanded(child: Column(children: [for (final text in missing.values) Problem(text)])),
                    AddButton('Remove what is missing', icon: Icons.build_outlined, onPressed: () => _change((party) => TestParties.repair(p, party))),
                  ]),
                SizedBox(
                  width: 260,
                  child: NumberBox.of(
                      id: 'play/gold', label: 'Gold', value: intOf(active.party['gold']), max: 99999, onChanged: (v) => _change((party) => party['gold'] = v)),
                ),
                const SizedBox(height: 6),
                Row(children: [
                  const SizedBox(width: 156),
                  for (final (label, width) in const [('Class', 160.0), ('Points', 70.0), ('Right hand', 130.0), ('Left hand', 130.0)])
                    Padding(padding: const EdgeInsets.only(right: 6), child: SizedBox(width: width, child: Text(label, style: Type.small))),
                  const Text('Fallen', style: Type.small),
                ]),
                for (final key in p.heroKeys)
                  if (p.heroesOf(main).contains(key)) _hero(p, active, key),
                const SizedBox(height: 6),
                SizedBox(
                  width: 560,
                  child: ManyBox(
                    label: 'In the bag',
                    values: listOf(active.party['bag']),
                    options: itemOptions(p),
                    help: 'Items the heroes have with them and nobody wears yet: they can be put on before the mission',
                    onChanged: (v) => _change((party) => v.isEmpty ? party.remove('bag') : party['bag'] = v),
                  ),
                ),
              ]),
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        OutlinedButton(onPressed: () => Navigator.pop(context, (_parties, false)), child: const Text('Keep')),
        FilledButton.icon(
          autofocus: true,
          onPressed: missing.isEmpty ? () => Navigator.pop(context, (_parties, true)) : null,
          icon: const Icon(Icons.play_arrow, size: 16),
          label: const Text('Play'),
        ),
      ],
    );
  }

  Widget _hero(StudioProject p, TestParty active, String key) {
    final h = mapOf(mapOf(active.party['heroes'])[key]);
    // Until one is chosen the hero has what he starts with.
    final items = listOf(h['items'] ?? p.hero(key)['equip_slots']);
    Widget choice(double width, Object? value, Options known, ValueChanged<Object?> onChanged) {
      // Something the tables no longer have stays visible.
      final options = [...known, if (known.every((o) => o.$1 != value)) (value, 'No. $value is missing')];
      return Padding(
        padding: const EdgeInsets.only(right: 6),
        child: SizedBox(
          width: width,
          child: ChoiceFace(options.firstWhere((o) => o.$1 == value).$2, onPressed: (face) async {
            final i = await pickFrom(face, options);
            if (i != null) onChanged(options[i].$1);
          }),
        ),
      );
    }

    return Row(children: [
      SizedBox(width: 28, child: CutBox(context.assets.cut(p.heroFigure(key)), size: 22)),
      SizedBox(width: 128, child: Text(p.whoName('hero:$key'), style: Type.body, overflow: TextOverflow.ellipsis)),
      choice(160, h['class'], [(null, 'As at the start'), for (final (i, c) in p.classes.indexed) (i, '${c['title']} (rank ${c['rank']})')], (v) => _set(key, 'class', v)),
      Padding(
        padding: const EdgeInsets.only(right: 6),
        child: SizedBox(
          width: 70,
          child: NumberBox.of(
              id: 'play/$key/xp', label: 'Points', value: h['xp'] as int?, max: 99999, empty: 'as at start', bare: true, onChanged: (v) => _set(key, 'xp', v)),
        ),
      ),
      for (var i = 0; i < 2; i++)
        choice(130, i < items.length ? intOf(items[i]) : 0, [(0, 'Nothing'), ...itemOptions(p)],
            (v) => _set(key, 'items', <dynamic>[for (var k = 0; k < 3; k++) k == i ? v : (k < items.length ? items[k] : 0)])),
      Checkbox(value: h['dead'] == true, onChanged: (v) => _set(key, 'dead', v == true ? true : null)),
    ]);
  }
}
