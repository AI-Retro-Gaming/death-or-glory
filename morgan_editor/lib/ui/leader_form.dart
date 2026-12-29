import 'package:flutter/material.dart';
import 'fields.dart';
import 'mission/cell_fields.dart';
import 'pictures.dart';
import 'theme.dart';

/// Targets of a leader the computer moves.
/// The first hero has two names in a campaign, "raven" and "hero:Raven"; the one that is there [now] is kept.
Options targetOptions(StudioProject p, {Object? now}) => [
      (now == 'hero:Raven' ? now : 'raven', p.whoName('hero:Raven')),
      ('self', 'Holds his place'),
      ('hold', 'Stays while his squad gathers'),
      ('waypoint', 'The waypoint'),
      for (final key in p.heroKeys.skip(1)) ('hero:$key', p.whoName('hero:$key')),
      for (var i = 0; i < kEnemySlots; i++)
        if (p.leader(i) != null) ('slot:$i', p.slotName(i)),
    ];

Options heroOptions(StudioProject p) => [for (final key in p.heroKeys) (key, p.whoName('hero:$key'))];

String signed(int n) => n > 0 ? '+$n' : '$n';

/// A piece of the enemies' equipment with what it adds, "Schild  AP +1  VP +1".
String worthOf(Json e) => [
      '${e['name']}',
      for (final (key, label) in const [('ap', 'AP'), ('vp', 'VP')])
        if (intOf(e[key]) != 0) '$label ${signed(intOf(e[key]))}',
    ].join('  ');

/// Items a hero can carry; number 14 is an entry of the original's equipment screen.
Options itemOptions(StudioProject p) => [
      for (final (i, item) in p.items.indexed)
        if (i != 0 && i != 14) (i, '${item['name']}'),
    ];

Options unitOptions(StudioProject p) => [for (final (i, u) in p.units.indexed) (i, '${u['name']} (${u['gold_cost']} gold)')];

/// Who can be on the list of those who must survive.
Options survivorOptions(StudioProject p) => [
      ...heroOptions(p),
      for (var i = 0; i < kEnemySlots; i++) ('EN[$i]', p.slotName(i)),
    ];

/// How a squad fights with its figure ("oa" a unit of a hero, "ea" any other). An own picture fights like the one it
/// names (DogBattle.left_squad_kind, right_squad_kind).
String fightingOf(StudioProject p, String sheet, int row) {
  final id = PictureId.figure(sheet, row);
  final n = intOf(p.picture(id)['like'], row);
  if (sheet == 'oa') return n == 14 ? 'Shoots arrows' : (n == 35 ? 'Fights hand to hand, shoots when attacked' : 'Fights hand to hand');
  if (n == 5 || n == 10 || n == 15) return 'Shoots arrows';
  return n == 1 || (n >= 27 && n <= 32) ? 'Throws spears' : 'Fights hand to hand';
}

/// The sounds of a figure in a battle, in place of the original ones.
class FightSounds extends StatelessWidget {
  final Rec rec;
  const FightSounds(this.rec, {super.key});

  @override
  Widget build(BuildContext context) {
    final sounds = rec.child('sounds');
    return Rows([
      for (final (key, label) in const [('shot', 'Shot'), ('clash', 'Clash'), ('cry', 'Cry')]) SoundBox(sounds, key, label, none: 'As in the original'),
    ]);
  }
}

/// The spells a leader or a class knows, each with the highest ST.
class SpellsBox extends StatelessWidget {
  final Rec rec;

  /// Marks the one spell a computer player uses.
  final bool computer;
  const SpellsBox(this.rec, {super.key, this.computer = false});

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    final mask = maskOf(rec['spell_mask_hex']);
    final (used, _) = firstSpell(mask);
    final known = [
      for (var id = 0; id < kSpellCount && id < p.spells.length; id++)
        if (spellSt(mask, id) > 0) id,
    ];
    void put(int id, int st) => rec.set('spell_mask_hex', withSpell(mask, id, st));
    // Those the spell has and the mask can hold, and the one he has now.
    List<int> strengths(int id) => {...p.strengthsOf(id).where((st) => st <= spellStLimit(id)), spellSt(mask, id)}.where((st) => st > 0).toList()..sort();
    return Spotted(id: '${rec.path}/spell_mask_hex', child: Rows([
      for (final id in known)
        Row(children: [
          Expanded(
            child: Text('${p.spells[id]['name']}', style: Type.body.copyWith(color: computer && id == used ? Tone.leafText : null), overflow: TextOverflow.ellipsis),
          ),
          for (final st in strengths(id))
            Padding(
              padding: const EdgeInsets.only(left: 3),
              child: InkWell(
                onTap: () => put(id, st),
                child: Container(
                  height: Dense.row - 4,
                  padding: const EdgeInsets.symmetric(horizontal: 7),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(color: st == spellSt(mask, id) ? Tone.chosen : Tone.field, borderRadius: BorderRadius.circular(3)),
                  child: Text('ST $st', style: Type.small.copyWith(color: st == spellSt(mask, id) ? Tone.sky : Tone.quiet)),
                ),
              ),
            ),
          IconAction(Icons.close, 'Forget', () => put(id, 0), size: 13),
        ]),
      AddMenu('Spell',
          options: [
            for (var id = 0; id < kSpellCount && id < p.spells.length; id++)
              if (!known.contains(id) && strengths(id).isNotEmpty) (id, '${p.spells[id]['name']}'),
          ],
          onSelected: (id) => put(id as int, strengths(id).first)),
      if (computer && used >= 0)
        Note(kOwnSideEffects.contains(intOf(p.spells[used]['effect_type'], 1)) && intOf(rec['faction'], 2) > 1
            ? 'He uses only ${p.spells[used]['name']}, which works for the player\'s side: he would spend his MP for nothing.'
            : 'He uses only ${p.spells[used]['name']}, always at its highest ST.'),
    ]));
  }
}

/// Number of a text about a leader: an original one or one of the campaign.
class LeaderText extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;

  /// Section of the original texts: "infos" or "deaths".
  final String section;
  const LeaderText(this.rec, this.field, this.label, this.section, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    final own = section == 'infos' ? 'info' : 'last_words';
    final id = intOf(rec[field]);
    final text = Rec.campaign(p).child('texts', prune: false).child('$id', prune: false);
    String short(String s) => s.replaceAll('\n', ' ');
    return Rows([
      ChoiceBox(
        rec,
        field,
        label,
        [
          for (final e in mapOf(p.doc['texts']).entries)
            if (int.tryParse(e.key) case final n?) (n, 'Custom ${e.key}: ${short('${e.value[own] ?? ''}')}'),
          for (final (n, words) in p.originals.texts(section)) (n, '$n: ${short(words)}'),
        ],
        fallback: 0,
      ),
      AddButton('Write a custom text', onPressed: () => rec.change((r) => r[field] = p.addText(<String, dynamic>{own: ''}), rebuild: true)),
      if (id >= kFirstOwnText) ...[
        if (own == 'last_words') TextPair(text, 'name', 'Shown name'),
        TextPair(text, own, label, lines: 3, room: TextRoom.dialogue),
      ],
    ]);
  }
}

/// Values of a leader: one of the heroes as he starts, or one of a mission's army.
class LeaderForm extends StatelessWidget {
  final Rec rec;
  final String? hero;
  const LeaderForm(this.rec, {super.key, this.hero});

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    final isHero = hero != null;
    final ownSheet = isHero && hasHeroFigure(hero!);
    final squad = rec.child('squad', prune: false);
    final rewards = rec.child('rewards', prune: false);
    final like = rec.child('strength_of');
    final slots = listOf(rec['equip_slots']);
    final (ap, vp) = p.equipmentBonus(slots);
    final Options things = isHero
        ? [(0, '${p.items.firstOrNull?['name'] ?? ''}'), ...itemOptions(p)]
        : [for (final (i, e) in p.equipment.indexed) (i, worthOf(e))];
    return Column(children: [
      Section('Identity', children: [
        NamePair(rec, 'name', 'Name'),
        NamePair(rec, 'title', 'Title'),
        TextBox(rec, 'initials', 'Initials'),
        PortraitBox(rec),
        PictureBox(
          label: 'Figure',
          value: intOf(rec['portrait_id'], 100),
          choices: () => context.figureChoices(ownSheet ? 'ol' : 'el', offset: 100),
          cell: 72,
          onChanged: (v) => rec.set('portrait_id', v),
        ),
      ]),
      Section('Strength', children: [
        Numbers(children: [
          NumberBox(rec, 'rank', 'Rank', min: 0, max: 3, fallback: 1),
          if (!isHero) NumberBox(rec, 'le', 'LE', min: 1, max: 9, fallback: 9, help: 'Life'),
          NumberBox(rec, 'ap', 'AP', max: 99, help: 'Attack'),
          NumberBox(rec, 'vp', 'VP', max: 99, help: 'Defence'),
          NumberBox(rec, 'bw', 'BW', max: 20, help: 'Movement'),
          if (isHero) NumberBox(rec, 'bb_or_ai', 'Command', max: 20, help: 'Radius in which his units take his bonus'),
          NumberBox(rec, 'a_plus', 'A+', max: 20, help: 'Bonus for the attack of his units'),
          NumberBox(rec, 'v_plus', 'V+', max: 20, help: 'Bonus for the defence of his units'),
          NumberBox(rec, 'mv', 'MV', max: 9, help: 'Immune to spells up to this ST'),
          NumberBox(rec, 'mp', 'MP', max: 99, help: 'Magic at the start'),
          NumberBox(rec, 'max_mp', 'Max. MP', max: 99),
          if (isHero) NumberBox(rec, 'xp_threshold', 'Promotion', max: 99999, help: 'Points he needs for it'),
        ]),
        ChoiceBox(rec, 'leader_move_type', 'Moves', kMoveTypes, fallback: 0),
        if (!isHero) ...[
          ChoiceBox(like, 'hero', 'As strong as', heroOptions(p), none: 'The values above', help: 'His strength follows a hero of the player', rebuild: true),
          if (like.has('hero'))
            Numbers(children: [
              for (final (key, label) in const [('ap', 'His AP'), ('vp', 'His VP'), ('squad_ap', 'Squad AP'), ('squad_vp', 'Squad VP')])
                NumberBox(like, key, label, min: -50, max: 50, empty: '-', help: 'The value of the hero plus this; empty: as above'),
            ]),
        ],
      ]),
      if (isHero) _HeroUnits(rec) else
        Section('Squad', summary: '${rec['squad_count'] ?? 8} ${squad['name']}', children: [
          NamePair(squad, 'name', 'Name'),
          Numbers(children: [
            NumberBox(rec, 'squad_count', 'Units', max: kMaxSquad, fallback: 8),
            NumberBox(squad, 'ap', 'AP', max: 99),
            NumberBox(squad, 'vp', 'VP', max: 99),
            NumberBox(squad, 'bw', 'BW', max: 20),
          ]),
          ChoiceBox(squad, 'move_type', 'Moves', kMoveTypes, fallback: 0),
          PictureBox(
              label: 'Figure', value: intOf(rec['combat_archetype']), choices: () => context.figureChoices('ea'), cell: 72, onChanged: (v) => rec.set('combat_archetype', v)),
          Note('${fightingOf(p, 'ea', intOf(rec['combat_archetype']))}. The way of fighting follows from the figure.'),
          FightSounds(squad),
        ]),
      Section('Spells', closed: maskOf(rec['spell_mask_hex']) == 0, summary: maskOf(rec['spell_mask_hex']) == 0 ? 'none' : '', children: [SpellsBox(rec, computer: !isHero)]),
      Section('Equipment',
          closed: !isHero,
          help: isHero ? 'Hands and storage' : 'What he holds in his hands adds up, unless a number of his own says otherwise.',
          children: [
            for (var i = 0; i < 3; i++)
              ChoiceBox.of(
                id: '${rec.path}/equip_slots/$i',
                label: const ['Right hand', 'Left hand', 'Storage'][i],
                value: i < slots.length ? intOf(slots[i]) : 0,
                options: things,
                onChanged: (v) => rec.set('equip_slots', <dynamic>[for (var k = 0; k < 3; k++) k == i ? v : (k < slots.length ? slots[k] : 0)]),
              ),
            if (!isHero) ...[
              Numbers(children: [
                NumberBox(rec, 'equip_ap_bonus', 'Equipment AP', min: -20, max: 50, empty: signed(ap), help: 'Empty: what the pieces in his hands are worth'),
                NumberBox(rec, 'equip_vp_bonus', 'Equipment VP', min: -20, max: 50, empty: signed(vp), help: 'Empty: what the pieces in his hands are worth'),
              ]),
              ChoiceBox(rec, 'drop_item', 'Drops item', itemOptions(p), none: 'Nothing', help: 'Only when he falls to an attack'),
            ],
          ]),
      Section('Defeat rewards', closed: true, help: isHero ? 'Only where he fights against the player' : null, children: [
        Numbers(children: [
          NumberBox(rewards, 'unit_gold', 'Gold per unit', max: 9999),
          NumberBox(rewards, 'leader_gold', 'Gold, leader', max: 9999),
          NumberBox(rewards, 'unit_xp', 'Points per unit', max: 9999),
          NumberBox(rewards, 'leader_xp', 'Points, leader', max: 9999),
        ]),
      ]),
      if (!isHero)
        Section('Abilities',
            closed: !const ['paralyzes', 'ghoul', 'berserk'].any((k) => rec[k] == true),
            summary: [
              for (final (key, name) in const [('paralyzes', 'paralyses'), ('ghoul', 'ghoul'), ('berserk', 'berserk')])
                if (rec[key] == true) name,
            ].join(', '),
            children: [
              SwitchBox(rec, 'paralyzes', 'Paralysing blow', help: 'Who survives it loses the next turn'),
              SwitchBox(rec, 'ghoul', 'Ghoul', help: 'Who falls by him rises as a ghoul'),
              SwitchBox(rec, 'berserk', 'Berserk', help: 'After his move he attacks any neighbour, also his own'),
            ]),
      Section('Texts and sounds', closed: true, children: [
        LeaderText(rec, 'info_text', 'Information', 'infos'),
        LeaderText(rec, 'death_text', 'Last words', 'deaths'),
        FightSounds(rec),
      ]),
    ]);
  }
}

class _HeroUnits extends StatelessWidget {
  final Rec rec;
  const _HeroUnits(this.rec);

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    return Section('Units and promotions', children: [
      ManyBox(
        id: '${rec.path}/recruit_types',
        label: 'Buys',
        values: listOf(rec['recruit_types']),
        options: unitOptions(p),
        onChanged: (v) => rec.set('recruit_types', v),
      ),
      ManyBox(
        id: '${rec.path}/next_classes',
        label: 'First promotion',
        values: listOf(rec['next_classes']),
        options: [for (final (i, c) in p.classes.indexed) (i, '${c['title']}')],
        max: 2,
        help: 'Two classes to choose from',
        onChanged: (v) => rec.set('next_classes', v),
      ),
    ]);
  }
}

/// Where a leader and his units appear: in the formation, close, unit by unit, or on the free cells of an area.
class PlacementBox extends StatelessWidget {
  final Rec rec;
  const PlacementBox(this.rec, {super.key});

  @override
  Widget build(BuildContext context) {
    final way = rec.has('cells') ? 'area' : (rec.has('units') ? 'units' : (rec['compact'] == true ? 'compact' : 'formation'));
    return Rows([
      if (way == 'area')
        CellsBox(rec, 'cells', label: 'Area', numbered: true, help: 'In the order it is filled')
      else
        CellBox(rec),
      ChoiceBox.of(
        label: 'Units stand',
        value: way,
        options: const [
          ('formation', 'In the wide formation'),
          ('compact', 'Close around him'),
          ('units', 'On chosen cells'),
          ('area', 'On the free cells of an area'),
        ],
        onChanged: (v) => rec.change((r) {
          r
            ..remove('cells')
            ..remove('units')
            ..remove('compact');
          if (v == 'compact') r['compact'] = true;
          if (v == 'units') r['units'] = <dynamic>[];
          if (v == 'area') r['cells'] = <dynamic>[];
        }, rebuild: true),
      ),
      if (way == 'units') CellsBox(rec, 'units', label: 'Their cells', numbered: true, max: kMaxSquad),
      NumberBox(rec, 'squad_count', 'Units', max: kMaxSquad, empty: way == 'units' ? 'one on each' : 'all'),
    ]);
  }
}

/// What a leader does while the computer moves him.
class BehaviourBox extends StatelessWidget {
  final Rec rec;

  /// What an empty field means.
  final String none;
  const BehaviourBox(this.rec, {super.key, required this.none});

  @override
  Widget build(BuildContext context) => Rows([
        ChoiceBox(rec, 'ai_mode', 'Behaviour', kAiModes, none: none),
        ChoiceBox(rec, 'tactic', 'Squad', kTactics, none: none),
        ChoiceBox(rec, 'march_first', 'Order', const [(true, 'He marches first, then the squad'), (false, 'The squad moves first')], none: none),
      ]);
}
