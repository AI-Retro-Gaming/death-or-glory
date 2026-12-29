import 'package:flutter/material.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import 'cell_fields.dart';
import 'light_section.dart';
import 'mission_forms.dart';

/// What belongs to a mission as a whole: its course, looks, music and ground.
class SettingsView extends StatelessWidget {
  final MissionState state;
  const SettingsView(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final m = state.rec;
    final second = m.has('second_map_of');
    final music = m.child('music', prune: false);
    final fog = m.child('fog', prune: false);
    final set = intOf(m['tile_set'], 1);
    final odd = p.numberOf(m.json) % 2;
    final open = listOf(fog['open']).map(intOf).toList();
    return PageBody(width: 760, children: [
      if (second) Section('Second map', help: 'An event of mission ${p.missionLabel(p.armyMission!)} leads here. Army, texts and story belong to that mission.', children: [
        TextBox(m, 'title', 'Name', shown: false, help: 'Only for the editor'),
      ]),
      Section('Mission rules', children: [
        ManyBox(
          id: '${m.path}/must_survive',
          label: 'Must survive',
          values: m.list('must_survive'),
          options: survivorOptions(p),
          help: 'The mission is lost when one of them falls',
          onChanged: (v) => m.set('must_survive', v),
        ),
        if (!second) ChoiceBox(m, 'reward_item', 'Reward', itemOptions(p), none: 'No item', help: 'Item for the victory'),
        OrderBox(m),
      ]),
      Section('Appearance', children: [
        ChoiceBox(m, 'tile_set', 'Tile set', [
          for (var i = 1; i <= kTileSets; i++) (i, 'Set $i${kUnusedTileSets.contains(i) ? ' (not in the original)' : ''}'),
        ], fallback: 1),
        PictureBox(
            id: '${m.path}/battle_background',
            label: 'Battle background', value: intOf(m['battle_background']), cell: 220, choices: () => context.battleChoices, onChanged: (v) => m.set('battle_background', v)),
      ]),
      LightSection(m),
      if (!second)
        Section('Music', children: [
          MusicBox(music, 'player', 'Player\'s round', fallback: 2 + 2 * odd),
          MusicBox(music, 'computer', 'Computer\'s round', fallback: 1 + 2 * odd),
          MusicBox(music, 'after', 'Story after the victory', none: 'Continue current music'),
          MusicBox(music, 'defeat', 'Defeat', none: 'Continue current music'),
        ]),
      Section('Fog of war', closed: !m.has('fog'), summary: 'off', children: [
        SwitchBox.of(
            label: 'Fog of war',
            value: m.has('fog'),
            help: 'Heroes uncover their command radius, units their movement range',
            onChanged: (v) => m.set('fog', v ? <String, dynamic>{} : null, rebuild: true)),
        if (m.has('fog')) ...[
          TileBox(label: 'Fog tile', set: set, value: fog['tile'] as int?, none: 'That of cell 2, 2', onChanged: (v) => fog.set('tile', v)),
          TilesBox(
              id: '${fog.path}/open',
              label: 'Without fog',
              set: set,
              values: open,
              max: 2,
              help: open.length == 1 ? 'Choose the second one, too, or none' : 'Two tiles. None chosen: those of the cells 1, 1 and 2, 1',
              onChanged: (v) => fog.set('open', v.isEmpty ? null : v)),
        ],
      ]),
      Section('Ground', children: [
        TilesBox(
            label: 'Deadly tiles',
            set: set,
            values: listOf(m['deadly_tiles']).map(intOf).toList(),
            help: 'Who stands there at the end of the round and cannot enter such a cell dies',
            onChanged: (v) => m.set('deadly_tiles', v.isEmpty ? null : v)),
        _TerrainChoice(m, set),
      ]),
    ]);
  }
}

/// Terrain of single tiles in this mission, in place of that of the tile set.
class _TerrainChoice extends StatelessWidget {
  final Rec m;
  final int set;
  const _TerrainChoice(this.m, this.set);

  @override
  Widget build(BuildContext context) {
    final p = m.project;
    final own = mapOf(m['terrain']);
    return Rows([
      for (final tile in own.keys)
        Row(children: [
          Expanded(child: ChoiceBox(m.child('terrain'), tile, 'Tile $tile is', [for (final (i, t) in p.terrain.indexed) (i, '$i ${t['name']}')])),
          CutView(context.assets.tilePicture(set, int.parse(tile)), scale: 1),
          IconAction(Icons.close, 'The terrain of the set', () => m.child('terrain').set(tile, null), size: 13),
        ]),
      PropRow(
        own.isEmpty ? 'Other terrain' : '',
        help: 'Every tile of a set has its terrain; in this mission it can be another one',
        child: AddButton('Give a tile another terrain', onPressed: () async {
          final c = await pickPicture(context, 'Tile with another terrain', context.tileChoices(set), cell: 64);
          if (c != null) m.child('terrain').set('${c.value}', p.terrainIndex(m.json, c.value as int));
        }),
      ),
    ]);
  }
}
