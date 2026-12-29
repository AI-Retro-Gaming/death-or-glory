import 'package:flutter/material.dart';
import '../../models/book_edits.dart';
import '../../models/event_words.dart';
import '../dialogue/dialogue_fields.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import 'cell_fields.dart';

/// Who a condition or action is about.
class WhoBox extends StatelessWidget {
  final Rec rec;

  /// Conditions can also name groups of figures and whole squads.
  final bool groups;
  const WhoBox(this.rec, {super.key, this.groups = false});

  static Options options(StudioProject p, {bool groups = false}) => [
        if (groups)
          for (final who in ['hero', 'own', 'ally', 'enemy']) (who, p.whoName(who)),
        for (final key in p.heroKeys) ('hero:$key', p.whoName('hero:$key')),
        for (var i = 0; i < kEnemySlots; i++) ('slot:$i', p.slotName(i)),
        if (groups)
          for (var i = 0; i < kEnemySlots; i++) ('squad:$i', p.whoName('squad:$i')),
      ];

  @override
  Widget build(BuildContext context) => ManyBox(
        id: '${rec.path}/who',
        label: 'Who',
        values: rec.list('who'),
        options: options(rec.project, groups: groups),
        nameOf: (v) => rec.project.whoName('$v'),
        onChanged: (v) => rec.set('who', v),
      );
}

/// One condition. The parts of "all", "any" and "not" are lines of their own in the rule, not in this form.
class ConditionForm extends StatelessWidget {
  final Rec c;

  /// Its place in the rule, as "if/all/1".
  final String at;
  const ConditionForm(this.c, this.at, {super.key});

  @override
  Widget build(BuildContext context) {
    final type = ['all', 'any', 'not'].where(c.has).firstOrNull ?? c['type'] as String?;
    final options = [for (final o in kConditions) if (o.$1 == type || canBecome(c.json, o.$1 as String?, at)) o];
    return Rows([
      ChoiceBox.of(label: 'Condition', value: type, options: options, onChanged: (v) => _become(v as String?)),
      if (options.length < kConditions.length) const Note('No group here: conditions cannot lie deeper in one another.'),
      ..._fields(type),
    ]);
  }

  void _become(String? type) => c.change((r) {
        final now = conditionAs(r, type);
        r
          ..clear()
          ..addAll(now);
      }, rebuild: true);

  List<Widget> _fields(String? type) {
    final p = c.project;
    switch (type) {
      case 'round':
        return [NumberBox(c, 'n', 'Round', min: 1, fallback: 1), SwitchBox(c, 'from', 'or later')];
      case 'at':
        return _place();
      case 'dead':
        return [WhoBox(c), if (c.list('who').length > 1) SwitchBox(c, 'one', 'One of them is enough')];
      case 'le':
        return [ChoiceBox(c, 'who', 'Who', WhoBox.options(p)), NumberBox(c, 'below', 'LE below', min: 1, max: 10)];
      case 'event':
        return [
          ChoiceBox(c, 'event', 'Event', [for (final e in eventsAround(p)) (e['id'], '${e['name'] ?? e['id']}')]),
          NumberBox(c, 'rounds', 'Rounds after it'),
        ];
      case 'all' || 'any':
        return [
          AddMenu('Add a condition to the group', options: hasRoomFor(const {}, at) ? kConditions.sublist(1) : const [], onSelected: (v) => c.add(type!, newCondition(v as String?), name: 'Add condition')),
        ];
      case 'not':
        return const [Note('Met while the condition below it is not.')];
    }
    return const [];
  }

  List<Widget> _place() {
    final rect = listOf(c['rect']);
    return [
      WhoBox(c, groups: true),
      if (c.list('who').length > 1) SwitchBox(c, 'every', 'All of them at the same time'),
      if (hasRoomForCells(c.json, at))
        CellsBox(c, 'cells', label: 'On the cells', help: 'Several places are joined by "or"')
      else
        const Note('No single cells here, only a rectangle: this condition lies too deep in others.'),
      PropRow(
        'Rectangle',
        help: 'First and last column and row',
        child: Row(children: [
          for (var i = 0; i < 4; i++)
            Padding(
              padding: const EdgeInsets.only(right: 4),
              child: SizedBox(
                width: 42,
                child: NumberBox.of(
                  id: '${c.path}/rect/$i',
                  label: const ['From column', 'From row', 'To column', 'To row'][i],
                  value: i < rect.length ? intOf(rect[i]) : null,
                  max: i.isEven ? kMaxWidth : kMaxHeight,
                  empty: '-',
                  bare: true,
                  onChanged: (v) => _setRect(i, v),
                ),
              ),
            ),
        ]),
      ),
      NumberBox(c, 'north_of', 'North of row', max: kMaxHeight, empty: '-'),
      NumberBox(c, 'south_of', 'South of row', max: kMaxHeight, empty: '-'),
    ];
  }

  /// Sides of the rectangle that are left empty lie at the edge of the map.
  void _setRect(int side, int? value) => c.change((r) {
        final old = listOf(r['rect']);
        final now = [for (var k = 0; k < 4; k++) k == side ? value : (k < old.length ? intOf(old[k]) : null)];
        const edges = [0, 0, kMaxWidth, kMaxHeight];
        final none = [for (var k = 0; k < 4; k++) now[k] == null || now[k] == edges[k]].every((x) => x);
        none ? r.remove('rect') : r['rect'] = <dynamic>[for (var k = 0; k < 4; k++) now[k] ?? edges[k]];
      }, merge: '${c.path}/rect/$side');
}

/// The fields of an action.
class ActionForm extends StatelessWidget {
  final Rec a;
  const ActionForm(this.a, {super.key});

  @override
  Widget build(BuildContext context) => Rows(_fields(context));

  List<Widget> _fields(BuildContext context) {
    final p = a.project;
    final m = p.mission!;
    final set = intOf(m['tile_set'], 1);
    switch (a['type']) {
      case 'appear':
        return _appear(p);
      case 'leave':
        return [WhoBox(a), SwitchBox(a, 'blink', 'They blink before')];
      case 'cast':
        return [WhoBox(a), const Note('Each casts his first spell on his own cell, if he has the MP.')];
      case 'side':
        return [WhoBox(a), ChoiceBox(a, 'side', 'New side', kSides)];
      case 'target':
        return [WhoBox(a), ChoiceBox(a, 'target', 'Target', targetOptions(p, now: a['target']))];
      case 'behaviour':
        return [
          WhoBox(a),
          BehaviourBox(a, none: 'Unchanged'),
          ChoiceBox(a, 'active', 'Moves', const [(true, 'From now on'), (false, 'Stands still')], none: 'Unchanged'),
        ];
      case 'tiles':
        return [TileChanges(a, set: set)];
      case 'waypoint' || 'view':
        return [CellBox(a)];
      case 'flood':
        return [
          ChoiceBox(a, 'flood', 'Flood', [for (final id in mapOf(m['floods']).keys) (id, id)], help: 'Drawn on the map with the tool "Flood waves"'),
          NumberBox(a, 'now', 'Waves immediately', empty: '0'),
          NumberBox(a, 'per_round', 'Waves per round', empty: 'as before', help: '0: stops'),
        ];
      case 'deadly':
        return [TilesBox(label: 'Deadly from now on', set: set, values: a.list('tiles').map(intOf).toList(), onChanged: (v) => a.set('tiles', v))];
      case 'spell':
        return [
          ChoiceBox.of(
              label: 'Spell',
              value: a['spell'],
              options: [for (final (i, s) in p.spells.indexed) (i, '${s['name']}')],
              onChanged: (v) => a.change((r) {
                r['spell'] = v;
                final strengths = p.strengthsOf(v! as int);
                if (strengths.isNotEmpty && !strengths.contains(r['st'])) r['st'] = strengths.last;
              })),
          ChoiceBox(a, 'st', 'ST', [for (final st in p.strengthsOf(intOf(a['spell']))) (st, '$st')]),
          CellBox(a),
        ];
      case 'dialogue':
        return [DialogueBox(a, 'dialogue')];
      case 'book':
        final chapters = p.chaptersOf('${a['book']}');
        return [
          ChoiceBox.of(
              id: '${a.path}/book',
              label: 'Book',
              value: a['book'],
              options: [for (final e in p.books.entries) (e.key, '${e.value['title']}')],
              trailing: IconAction(Icons.open_in_new, 'Open this book',
                  chapters.isEmpty ? null : () => context.workspace.goTo(Spot(Area.books, key: '${a['book']}', index: intOf(a['chapter'], 1) - 1)), size: 14),
              onChanged: (v) => a.change((r) => r
                ..['book'] = v
                ..remove('chapter'))),
          ChoiceBox.of(
              id: '${a.path}/chapter',
              label: 'Chapter',
              value: intOf(a['chapter'], 1),
              options: [for (final (i, c) in chapters.indexed) (i + 1, BookEdits.chapterLabel(c, i))],
              onChanged: (v) => a.set('chapter', v == 1 ? null : v)),
          Note(p.books.isEmpty ? 'The campaign has no book yet: make one in the project at the left.' : 'The player reads this chapter and then plays on.'),
        ];
      case 'treasure':
        return [
          NumberBox(a, 'gold', 'Gold', min: -99999, max: 99999),
          NumberBox(a, 'xp', 'Points', max: 99999, help: 'For every hero on the map'),
          ChoiceBox(a, 'item_id', 'Item', itemOptions(p), none: 'None'),
          SwitchBox(a, 'window', 'Shown like a found treasure'),
        ];
      case 'must_survive':
        return [
          for (final (key, label) in const [('add', 'Must survive from now on'), ('remove', 'Need not survive any more')])
            ManyBox(label: label, values: a.list(key), options: survivorOptions(p), onChanged: (v) => a.set(key, v.isEmpty ? null : v)),
        ];
      case 'quake':
        return [
          ChoiceBox(a, 'duration', 'Shakes for', const [(0.5, '0.5 seconds'), (1.5, '1.5 seconds'), (2.5, '2.5 seconds')],
              none: '0.9 seconds, as in the original'),
        ];
      case 'background':
        return [
          PictureBox(
              label: 'Picture',
              value: a['background'],
              cell: 220,
              choices: () => context.battleChoices,
              onChanged: (v) => a.set('background', v)),
        ];
      case 'music':
        return [MusicBox(a, 'player', 'Player\'s round'), MusicBox(a, 'computer', 'Computer\'s round')];
      case 'sound':
        return [SoundBox(a, 'sound', 'Sound', none: null)];
      case 'map':
        return [
          ChoiceBox(a, 'map', 'Map', [
            for (final x in p.partsOf(m))
              if (x.containsKey('second_map_of')) (x['level'], '${x['title']}'),
          ]),
          const Note('The heroes and leaders are placed as that map says. The actions after this one are left out.'),
        ];
      case 'lose':
        return [TextPair(a, 'text', 'Text under the picture', room: TextRoom.defeat)];
    }
    return const [];
  }

  List<Widget> _appear(StudioProject p) {
    final hero = a.has('hero');
    final here = !hero && a['here'] == true;
    return [
      ChoiceBox.of(
        id: '${a.path}/slot',
        label: 'Who',
        value: hero ? 'hero:${a['hero']}' : 'slot:${intOf(a['slot'])}',
        options: WhoBox.options(p),
        onChanged: (v) => a.change((r) {
          final who = '$v';
          for (final key in const ['hero', 'slot', 'army']) {
            r.remove(key);
          }
          who.startsWith('hero:') ? r['hero'] = who.substring(5) : r['slot'] = int.parse(who.substring(5));
          if (r['hero'] != null) r.remove('here');
        }, rebuild: true),
      ),
      if (!hero)
        ChoiceBox(a, 'army', 'Army', [for (final e in mapOf(p.armyMission!['reserve']).entries) (e.key, '${e.key}: ${e.value['name']}')],
            none: 'That of the slot', help: 'One of the reserve takes the slot over'),
      if (!hero)
        SwitchBox.of(
          label: 'Replace the army where it stands',
          help: 'It takes the place of the army of the slot, with as many units as that one has left. Nothing happens when the slot has none on the map.',
          value: here,
          onChanged: (v) => a.change((r) {
            for (final key in const ['here', 'x', 'y', 'cells', 'units', 'compact', 'squad_count']) {
              r.remove(key);
            }
            if (v) r['here'] = true;
          }, rebuild: true),
        ),
      if (!here) PlacementBox(a),
      ChoiceBox(a, 'side', 'Side', kSides, none: hero ? 'Player' : 'As in his record'),
      if (hero) ...[
        SwitchBox(a, 'guest', 'Guest', help: 'Not on the list of the player\'s heroes'),
        ChoiceBox(a, 'unit_type', 'Units', [for (final (i, u) in p.units.indexed) (i, '${u['name']}')], none: 'His own'),
      ],
      ChoiceBox(a, 'target', 'Target', targetOptions(p, now: a['target']), none: 'As before, or ${p.whoName('hero:Raven')}'),
      BehaviourBox(a, none: hero ? 'Careful, if the computer moves him' : 'As in his record'),
      SwitchBox(a, 'active', 'Moves from now on', byDefault: true),
      SwitchBox(a, 'blink', 'He blinks when he appears'),
    ];
  }
}

/// Tiles that change: for every picture the cells that get it.
class TileChanges extends StatelessWidget {
  final Rec a;
  final int set;
  const TileChanges(this.a, {super.key, required this.set});

  @override
  Widget build(BuildContext context) {
    final changes = a.list('tiles');
    final groups = <int, List<(int, int)>>{};
    for (final t in changes) {
      groups.putIfAbsent(intOf(t[2]), () => []).add((intOf(t[0]), intOf(t[1])));
    }
    void choose(int tile) => missionState(context).pick('Cells that become tile $tile', groups[tile] ?? const [], (cells) {
      a.set('tiles', <dynamic>[
        for (final t in changes)
          if (t[2] != tile) t,
        for (final (x, y) in cells) <dynamic>[x, y, tile],
      ]);
    });

    return Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
      for (final e in groups.entries)
        Tag(
          e.value.length == 1 ? '${e.value.first.$1}, ${e.value.first.$2}' : '${e.value.length} cells',
          leading: CutView(context.assets.tilePicture(set, e.key), scale: 0.8),
          onTap: () => choose(e.key),
        ),
      AddButton('Tile', onPressed: () async {
        final c = await pickPicture(context, 'The cells become', context.tileChoices(set), cell: 64);
        if (c != null && context.mounted) choose(c.value as int);
      }),
    ]);
  }
}
