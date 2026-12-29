import 'package:flutter/material.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import 'cell_fields.dart';

/// The start of a hero: an entry of "own_heroes".
class HeroStart extends StatelessWidget {
  final Rec rec;
  final int level;
  const HeroStart(this.rec, {super.key, required this.level});

  @override
  Widget build(BuildContext context) {
    final side = intOf(rec['faction']);
    final second = context.project.missionOf(level)!.containsKey('second_map_of');
    final squadOfHis = rec['recruits'] == false || rec['guest'] == true || side != 0;
    return Rows([
      CellBox(rec),
      ChoiceBox.of(
        label: 'Side',
        value: side,
        options: kSides,
        onChanged: (v) => rec.change((r) {
          r['faction'] = v;
          // Without a mode the computer would leave him standing; only a guest buys nothing.
          if (v == 0) {
            r
              ..remove('ai_mode')
              ..remove('guest');
          } else {
            r
              ..putIfAbsent('ai_mode', () => 1)
              ..putIfAbsent('guest', () => true);
          }
        }, rebuild: true),
      ),
      SwitchBox(rec, 'guest', 'Guest', help: 'Not refreshed for the mission, not on the recruiting and equipment screens'),
      if (rec['guest'] != true && !second) SwitchBox(rec, 'recruits', 'Buys units and equipment before the battle', byDefault: true),
      NumberBox(rec, 'squad_count', second ? 'Units, all fresh' : 'Units he brings', max: kMaxSquad, empty: second ? 'his own' : null),
      if (squadOfHis || second)
        PictureBox(
            label: 'Figure of the units',
            value: rec['combat_archetype'],
            none: 'His own',
            choices: () => context.figureChoices(hasHeroFigure('${rec['hero']}') ? 'oa' : 'ea'),
            cell: 72,
            onChanged: (v) => rec.set('combat_archetype', v)),
      if (side != 0) ...[
        ChoiceBox(rec, 'ai_mode', 'Behaviour', kAiModes, fallback: 1),
        ChoiceBox(rec, 'tactic', 'Squad', kTactics, none: 'As in his record'),
        ChoiceBox(rec, 'ai_target', 'Target', targetOptions(context.project, now: rec['ai_target']), none: context.project.whoName('hero:Raven')),
        SwitchBox(rec, 'march_first', 'Marches first'),
        SwitchBox(rec, 'active', 'Moves from the start', byDefault: true),
      ],
    ]);
  }
}

/// Order in which the leaders of the computer move.
class OrderBox extends StatelessWidget {
  final Rec m;
  const OrderBox(this.m, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = m.project;
    return ManyBox(
      label: 'Order of moves',
      values: m.list('ai_order'),
      options: [
        for (var i = 0; i < kEnemySlots; i++) ('slot:$i', p.slotName(i)),
        for (final key in p.heroKeys) ('hero:$key', p.whoName('hero:$key')),
      ],
      nameOf: (v) => p.whoName('$v'),
      help: 'In which the computer moves its leaders. None chosen: the slots in their order. Who is missing in a list does not move.',
      onChanged: (v) => m.set('ai_order', v.isEmpty ? null : v),
    );
  }
}
