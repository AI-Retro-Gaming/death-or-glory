import 'package:flutter/material.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import '../theme.dart';

/// The properties of a class of heroes.
class ClassForm extends StatelessWidget {
  final Rec rec;
  final int index;
  const ClassForm(this.rec, this.index, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final classes = p.classes;
    return Column(children: [
      Section('Identity', children: [
        NamePair(rec, 'title', 'Title'),
        PictureBox(label: 'Figure', value: intOf(rec['portrait_id']), choices: () => context.figureChoices('ol', offset: 100), cell: 72, onChanged: (v) => rec.set('portrait_id', v)),
        PortraitBox(rec, none: 'Same as the hero'),
        ChoiceBox(rec, 'move_type', 'Moves', kMoveTypes, fallback: 0),
        SwitchBox(rec, 'berserk', 'Berserk', help: 'After his move he attacks any neighbour, also his own', keep: true),
      ]),
      Section('Strength', children: [
        Numbers(children: [
          NumberBox(rec, 'rank', 'Rank', min: 1, max: 3),
          NumberBox(rec, 'ap', 'AP', max: 99),
          NumberBox(rec, 'vp', 'VP', max: 99),
          NumberBox(rec, 'bw', 'BW', max: 20),
          NumberBox(rec, 'bb', 'Command', max: 20, help: 'Radius in which his units take his bonus'),
          NumberBox(rec, 'a_plus', 'A+', max: 20),
          NumberBox(rec, 'v_plus', 'V+', max: 20),
          NumberBox(rec, 'mv', 'MV', max: 9),
          NumberBox(rec, 'mp', 'MP', max: 99),
          NumberBox(rec, 'max_mp', 'Max. MP', max: 99),
          NumberBox(rec, 'xp_threshold', 'Promotion', max: 99999, help: 'Points he needs for the next one'),
        ]),
      ]),
      Section('Spells', children: [SpellsBox(rec)]),
      Section('Units and promotions', children: [
        ManyBox(
            id: '${rec.path}/recruit_types',
            label: 'Buys',
            values: [for (final u in rec.list('recruit_types')) u['unit_id']],
            options: unitOptions(p),
            max: 3,
            onChanged: (v) => rec.set('recruit_types', <dynamic>[for (final id in v) <String, dynamic>{'unit_id': id}])),
        ManyBox(
            id: '${rec.path}/next_classes',
            label: 'Promotions',
            values: rec.list('next_classes'),
            options: [for (final (i, c) in classes.indexed) if (i != index) (i, '${c['title']}')],
            max: 2,
            help: 'Two classes to choose from; at rank 3 there is none',
            onChanged: (v) => rec.set('next_classes', v)),
      ]),
      Section('Ways to this class', children: [_PromotionTree(classes, index)]),
    ]);
  }
}

/// The heroes and classes that lead to a class, and where it leads.
class _PromotionTree extends StatelessWidget {
  final List<Json> classes;
  final int chosen;
  const _PromotionTree(this.classes, this.chosen);

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final trees = [
      for (final key in p.heroKeys)
        for (final id in listOf(p.hero(key)['next_classes']).map(intOf))
          if (_reaches(id, {})) (p.whoName('hero:$key'), id),
    ];
    return SizedBox(
      width: double.infinity,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (trees.isEmpty) const Note('No hero can reach this class.'),
        for (final (hero, id) in trees) ...[Text(hero, style: Type.strong), ..._rows(id, 1, {})],
      ]),
    );
  }

  bool _reaches(int id, Set<int> seen) =>
      id == chosen || (id < classes.length && seen.add(id) && listOf(classes[id]['next_classes']).any((n) => _reaches(intOf(n), seen)));

  List<Widget> _rows(int id, int depth, Set<int> seen) {
    if (id >= classes.length || !seen.add(id)) return const [];
    final c = classes[id];
    return [
      Padding(
        padding: EdgeInsets.only(left: depth * 14.0, top: 2),
        child: Text('${c['title']}   AP ${c['ap']}  VP ${c['vp']}  BW ${c['bw']}  MP ${c['max_mp']}',
            style: Type.small.copyWith(color: id == chosen ? Tone.leafText : null)),
      ),
      for (final n in listOf(c['next_classes'])) ..._rows(intOf(n), depth + 1, seen),
    ];
  }
}

/// The properties of a unit heroes buy.
class UnitForm extends StatelessWidget {
  final Rec rec;
  const UnitForm(this.rec, {super.key});

  @override
  Widget build(BuildContext context) => Column(children: [
        Section('Identity', children: [
          NamePair(rec, 'name', 'Name'),
          PictureBox(label: 'Figure', value: intOf(rec['sprite_id']), choices: () => context.figureChoices('oa'), cell: 72, onChanged: (v) => rec.set('sprite_id', v)),
          Note('${fightingOf(rec.project, 'oa', intOf(rec['sprite_id']))}. The way of fighting follows from the figure.'),
        ]),
        Section('Strength', children: [
          Numbers(children: [
            NumberBox(rec, 'gold_cost', 'Price', max: 9999),
            NumberBox(rec, 'ap', 'AP', max: 99),
            NumberBox(rec, 'vp', 'VP', max: 99),
            NumberBox(rec, 'bw', 'BW', max: 20),
          ]),
          ChoiceBox(rec, 'move_combat_type', 'Moves', kMoveTypes, fallback: 0),
        ]),
        Section('Sounds in a battle', closed: true, children: [FightSounds(rec)]),
      ]);
}

/// The properties of an item.
class ItemForm extends StatelessWidget {
  final Rec rec;
  final int index;
  const ItemForm(this.rec, this.index, {super.key});

  static const _effects = [
    ('mp_per_rank', 'MP per rank', 'When he takes it, if he has MP'),
    ('mp_delta', 'MP bonus', 'Negative: fewer. Only if he has MP'),
    ('mp_mult', 'MP factor', 'Only if he has MP'),
    ('round_mp', 'MP per round', 'Up to his maximum'),
    ('round_le', 'LE per round', 'Per round'),
    ('mv_bonus', 'MV', 'Immunity to spells'),
    ('bb_bonus', 'Command', 'Added to his command radius'),
    ('command_radius_bonus', 'Reach', 'Of his orders while he carries it'),
  ];

  /// The magic of an item in words, for a line of the table.
  static String magicOf(Json r) {
    final special = mapOf(r['special']);
    String signed(int v) => v < 0 ? '$v' : '+$v';
    return [
      for (final (key, label, _) in _effects)
        if (intOf(special[key]) case final v when v != 0)
          switch (key) {
            'mp_mult' => 'MP x $v',
            'mp_delta' => 'MP ${signed(v)}',
            'round_mp' => 'MP ${signed(v)} per round',
            'round_le' => 'LE ${signed(v)} per round',
            _ => '$label ${signed(v)}',
          },
    ].join(', ');
  }

  @override
  Widget build(BuildContext context) {
    if (index == 0 || index == 14) return const Section('Not an item', children: [Note('The empty hand and an entry of the original\'s equipment screen.')]);
    final special = rec.child('special');
    return Column(children: [
      Section('Identity', children: [
        NamePair(rec, 'name', 'Name'),
        PictureBox(label: 'Icon', value: intOf(rec['icon'], index), choices: () => context.iconChoices, cell: 72, onChanged: (v) => rec.set('icon', v)),
      ]),
      Section('In a fight', children: [
        Numbers(children: [
          NumberBox(rec, 'ap_bonus', 'AP', min: -50, max: 50),
          NumberBox(rec, 'vp_bonus', 'VP', min: -50, max: 50),
        ]),
      ]),
      Section('Magic', help: 'Counts in both hands, not in the storage.', children: [
        Numbers(children: [for (final (key, label, help) in _effects) NumberBox(special, key, label, min: -50, max: 50, empty: '-', help: help)]),
      ]),
    ]);
  }
}

/// A piece of the equipment of enemy leaders.
class EquipmentForm extends StatelessWidget {
  final Rec rec;
  const EquipmentForm(this.rec, {super.key});

  @override
  Widget build(BuildContext context) => Column(children: [
        Section('Identity', children: [NamePair(rec, 'name', 'Name')]),
        Section('In a fight', children: [
          Numbers(children: [
            NumberBox(rec, 'ap', 'AP', min: -20, max: 50, help: 'Added to the attack of who holds it'),
            NumberBox(rec, 'vp', 'VP', min: -20, max: 50, help: 'Added to the defence of who holds it'),
          ]),
          const Note('What a leader holds in both hands adds up. A leader can have numbers of his own instead.'),
        ]),
      ]);
}

/// The properties of a terrain.
class TerrainForm extends StatelessWidget {
  final Rec rec;
  const TerrainForm(this.rec, {super.key});

  @override
  Widget build(BuildContext context) => Column(children: [
        Section('Identity', children: [
          NamePair(rec, 'name', 'Name'),
          PictureBox(label: 'In a battle', value: intOf(rec['ground']), choices: () => context.groundChoices, cell: 130, onChanged: (v) => rec.set('ground', v)),
        ]),
        Section('Movement and fight', help: 'A cost of 256 is one step; from $kImpassable on nobody can enter.', children: [
          for (final (key, label) in const [('foot', 'On foot'), ('mounted', 'Mounted'), ('hover', 'Hovering'), ('flier', 'Flying'), ('aquatic', 'Aquatic')])
            PropRow(
              label,
              child: Row(spacing: 4, children: [
                SizedBox(width: 56, child: NumberBox(rec.child(key, prune: false), 'cost', 'Cost of a step', max: 9999, bare: true)),
                SizedBox(width: 44, child: NumberBox(rec.child(key, prune: false), 'bonus', 'Bonus in a fight', min: -50, max: 50, bare: true)),
                Flexible(
                  child: SwitchBox.of(
                      label: 'Closed',
                      help: 'Nobody can enter',
                      value: intOf(mapOf(rec[key])['cost']) >= kImpassable,
                      onChanged: (v) => rec.child(key, prune: false).set('cost', v ? kImpassable : 256, rebuild: true)),
                ),
              ]),
            ),
        ]),
        Section('Colours on the level map', closed: true, children: [for (var k = 0; k < 4; k++) _ColourBox(rec, k)]),
      ]);
}

/// One of the four dots a terrain has on the level map.
class _ColourBox extends StatelessWidget {
  final Rec rec;
  final int index;
  const _ColourBox(this.rec, this.index);

  @override
  Widget build(BuildContext context) {
    final hex = '${listOf(rec['map_colors']).elementAtOrNull(index) ?? '000000'}';
    final colour = int.tryParse(hex, radix: 16);
    return Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 6, children: [
      Expanded(
        child: BoundText(
        id: '${rec.path}/colour$index',
        label: 'Map colour ${index + 1}',
        value: hex,
        problem: colour == null || hex.length != 6 ? 'Six digits, RRGGBB' : '',
        onChanged: (v) {
          if (RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(v)) rec.change((r) => (r['map_colors'] as List)[index] = v.toLowerCase(), merge: '${rec.path}/colour$index');
          },
        ),
      ),
      Container(width: 22, height: 22, margin: const EdgeInsets.only(top: 2), color: Color(0xFF000000 | (colour ?? 0))),
    ]);
  }
}
