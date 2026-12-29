import 'dart:math' as math;
import 'package:flutter/material.dart';
import '../../models/event_words.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../map_painter.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import '../view3d/models_page.dart';
import 'cell_fields.dart';
import 'event_forms.dart';
import 'mission_forms.dart';
import 'mission_outline.dart';
import 'template_menu.dart';
import 'tile_palette.dart';

/// The right side of the map: the tiles while a tool paints, else the properties of what is chosen.
class MapInspector extends StatelessWidget {
  final MissionState state;
  const MapInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    if (state.tool == MapTool.flood && state.picking == null) {
      return Column(children: [
        if (state.flood case final id?) _FloodHead(state, id) else Nothing('Water or lava that changes the map wave by wave.', action: AddButton('New flood', onPressed: state.addFlood)),
        if (state.flood != null) Expanded(child: TilePalette(state)),
      ]);
    }
    if (state.tool.paints && state.picking == null) return TilePalette(state);
    final s = state.chosen;
    if (s == null) return _MapSummary(state);
    return KeyedSubtree(key: ValueKey(s), child: _of(context, p, s));
  }

  Widget _of(BuildContext context, StudioProject p, Sel s) {
    final m = state.mission;
    final rec = s.kind == 'cells' ? null : state.recOf(s);
    switch (s.kind) {
      case 'cells':
        return _CellInspector(state);
      case 'own_heroes':
        final key = '${rec!['hero']}';
        return _body(
          InspectorHead(p.whoName('hero:$key'),
              detail: '${p.hero(key)['title'] ?? 'Hero'}', leading: CutBox(context.assets.cut(p.heroFigure(key)), size: 32), actions: [
                In3D.figure(p.heroFigure(key)),
                IconAction(Icons.open_in_new, 'Values in the database', () => context.workspace.goTo(Spot(Area.tables, list: 'start_armies', index: kHeroKeys.indexOf(key))), size: 15),
                _delete('Remove from the mission'),
              ]),
          [Section('Deployment', children: [HeroStart(rec, level: state.level)])],
        );
      case 'initial_enemies':
        return LeaderInspector(state, slot: intOf(rec!['slot']));
      case 'slot':
        return p.leader(s.index) == null
            ? Nothing('Slot ${s.index + 1} is empty', action: AddButton('Add a leader', onPressed: () => addLeader(context, state, slot: s.index)))
            : LeaderInspector(state, slot: s.index);
      case 'reserve':
        return _body(
          InspectorHead('${rec!['name']}',
              detail: 'Reserve: an event can bring him into a slot', leading: CutBox(context.assets.cut(p.leaderFigure(rec.json)), size: 32), actions: [In3D.figure(p.leaderFigure(rec.json)), _delete('Delete')]),
          [
            Section('In the reserve', children: [_ReserveName(state, s.key)]),
            LeaderForm(rec),
          ],
        );
      case 'chests':
        return _body(InspectorHead('Chest', detail: chestContent(p, rec!.json), actions: [_delete('Delete')]), [
          Section('Place', children: [CellBox(rec)]),
          Section('Content', children: [
            NumberBox(rec, 'gold', 'Gold', max: 99999),
            NumberBox(rec, 'xp', 'Points', max: 99999),
            ChoiceBox(rec, 'item_id', 'Item', itemOptions(p), none: 'None'),
          ]),
          Section('Opening', children: [
            ChoiceBox(rec, 'opens', 'Opened by', const [('hero', 'Heroes only')], none: 'Any figure of the player'),
            TileBox(label: 'Tile when open', set: intOf(m['tile_set'], 1), value: rec['open_tile'] as int?, none: 'Stays as it is', onChanged: (v) => rec.set('open_tile', v)),
            SoundBox(rec, 'sound', 'Sound'),
          ]),
        ]);
      case 'waypoint':
        return _body(InspectorHead('Waypoint', detail: 'A goal for leaders the computer moves', actions: [_delete('Delete')]), [
          Section('Place', children: [CellBox(rec!)]),
        ]);
      case 'speakers':
        return _body(
          InspectorHead(p.nameOf(m, s), detail: 'Stands on the map only while he speaks in a dialogue', actions: [_delete('Delete')]),
          [
            Section('Speaker', children: [
              CellBox(rec!),
              PictureBox(
                label: 'Figure',
                value: '${rec['sheet']}${rec['row']}',
                cell: 72,
                choices: () => [
                  for (final sheet in ['el', 'ol'])
                    for (final c in context.figureChoices(sheet)) (value: '$sheet${c.value}', label: c.label, cut: c.cut, id: c.id),
                ],
                onChanged: (v) => rec.change((r) => r
                  ..['sheet'] = '$v'.substring(0, 2)
                  ..['row'] = int.parse('$v'.substring(2))),
              ),
            ]),
          ],
        );
      case 'floods':
        return _FloodHead(state, s.key);
    }
    final action = s.key.startsWith('do/');
    return _body(
      InspectorHead(action ? actionLabel(rec!['type']) : conditionLabel(rec!.json), detail: 'In the event "${p.nameOf(m, sel(s.kind, s.index))}"', actions: [
        IconAction(Icons.account_tree_outlined, 'Open the event', () => state.show(s, on: MissionView.events), size: 15),
      ]),
      [Section('Properties', children: [action ? ActionForm(rec) : ConditionForm(rec, s.key)])],
    );
  }

  Widget _delete(String tip) => IconAction(Icons.delete_outline, tip, state.canDelete ? state.delete : null, size: 15);

  static Widget _body(Widget head, List<Widget> sections) =>
      Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [head, Expanded(child: InspectorBody(children: sections))]);
}

/// A leader of the army: where he starts, what he does, and his values.
class LeaderInspector extends StatelessWidget {
  final MissionState state;
  final int slot;
  const LeaderInspector(this.state, {super.key, required this.slot});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final record = state.recOf(sel('slot', slot));
    final at = listOf(state.mission['initial_enemies']).indexWhere((e) => intOf(e['slot']) == slot);
    final start = at < 0 ? null : state.rec.at('initial_enemies', at);
    final targets = listOf(state.mission['enemy_targets']);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead('${record['name']}', detail: 'Slot ${slot + 1}, ${mapOf(record['squad'])['name']}', leading: CutBox(context.assets.cut(p.leaderFigure(record.json)), size: 32), actions: [
        In3D.figure(p.leaderFigure(record.json)),
        Builder(
          builder: (button) => IconAction(Icons.more_horiz, 'More', () {
            final box = button.findRenderObject()! as RenderBox;
            menuAt(button, box.localToGlobal(box.size.bottomLeft(Offset.zero)), [
              MenuEntry('Copy', icon: Icons.copy, run: state.copy),
              MenuEntry('Duplicate into a free slot', icon: Icons.control_point_duplicate, run: state.canDuplicate ? state.duplicate : null),
              null,
              MenuEntry('Remove from the map', icon: Icons.wrong_location_outlined, run: at < 0 ? null : state.delete),
              MenuEntry('Delete from the army', icon: Icons.delete_outline, run: () {
                p.setLeader(slot, null);
                state.select(null);
              }),
            ]);
          }),
        ),
      ]),
      Expanded(
        child: InspectorBody(children: [
          Section('Deployment', children: [
            if (start == null) ...[
              const Note('He is not there at the start: an event can let him appear.'),
              AddButton('Place on the map', icon: Icons.add_location_alt_outlined, onPressed: () => state.place('slot:$slot')),
            ] else ...[
              PlacementBox(start),
              SwitchBox(start, 'active', 'Moves from the start', byDefault: true, help: 'Off: he stands still until an event wakes him'),
            ],
            ChoiceBox(record, 'faction', 'Side', kSides, fallback: 2),
          ]),
          Section('Orders', children: [
            ChoiceBox.of(
              label: 'Target',
              value: slot < targets.length ? targets[slot] : 'raven',
              options: targetOptions(p, now: targets.elementAtOrNull(slot)).where((o) => o.$1 != 'slot:$slot').toList(),
              onChanged: (v) => state.rec.set('enemy_targets', <dynamic>[
                for (var i = 0; i <= slot || i < targets.length; i++) i == slot ? v : (i < targets.length ? targets[i] : 'raven'),
              ]),
            ),
            ChoiceBox(record, 'bb_or_ai', 'Behaviour', kAiModes, fallback: 0),
            ChoiceBox(record, 'tactic', 'Squad', kTactics, fallback: 0),
            SwitchBox(record, 'march_first', 'Marches first', help: 'He goes towards his target, then his squad acts'),
            Note('He notices opponents up to ${sightOf(record.json)} cells away; otherwise he goes to his target.'),
          ]),
          LeaderForm(record),
        ]),
      ),
    ]);
  }
}

class _ReserveName extends StatefulWidget {
  final MissionState state;
  final String name;
  const _ReserveName(this.state, this.name);

  @override
  State<_ReserveName> createState() => _ReserveNameState();
}

class _ReserveNameState extends State<_ReserveName> {
  late String _typed = widget.name;
  bool _taken = false;

  /// Only the finished key counts: events that name the army follow it.
  void _take() {
    if (!mounted || _typed == widget.name) return;
    if (context.project.renameReserve(widget.name, _typed)) return widget.state.select(sel('reserve', 0, _typed));
    setState(() => _taken = true);
  }

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: (has) => has ? null : _take(),
        child: BoundText(
          id: 'reserve/${widget.name}',
          label: 'Key',
          value: widget.name,
          help: 'Events name him by it',
          problem: _taken ? 'It needs a key of its own' : '',
          onSubmitted: (_) => _take(),
          onChanged: (v) => _typed = v,
        ),
      );
}

/// Properties of a flood, its waves, and the one that is drawn.
class _FloodHead extends StatelessWidget {
  final MissionState state;
  final String id;
  const _FloodHead(this.state, this.id);

  @override
  Widget build(BuildContext context) {
    final flood = state.recOf(sel('floods', 0, id));
    final waves = flood.list('waves');
    final wave = state.wave;
    return FormScope(
      labelWidth: 98,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
        InspectorHead('Flood $id', detail: '${waves.length} waves', actions: [
          IconAction(Icons.delete_outline, 'Delete the flood', () {
            state.rec.child('floods').set(id, null, rebuild: true);
            state.select(null);
          }, size: 15),
        ]),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Rows([
            NumberBox(flood, 'per_round', 'Per round', max: 99, help: 'Waves per round from the start; 0: an event starts it'),
            PropRow(
              'Wave',
              child: Row(spacing: 3, children: [
                IconAction(Icons.chevron_left, 'The wave before', wave > 0 ? () => state.editFlood(id, wave - 1) : null, size: 16),
                SizedBox(
                  width: 40,
                  child: NumberBox.of(id: 'wave/$id', label: 'Wave', value: wave + 1, min: 1, max: math.max(1, waves.length), bare: true, onChanged: (v) => state.editFlood(id, v! - 1)),
                ),
                IconAction(Icons.chevron_right, 'The next wave', wave < waves.length - 1 ? () => state.editFlood(id, wave + 1) : null, size: 16),
                IconAction(Icons.add, 'Add a wave', () {
                  flood.add('waves', <dynamic>[], rebuild: false, name: 'Add wave');
                  state.editFlood(id, waves.length);
                }, size: 14),
                if (waves.length > 1) IconAction(Icons.remove, 'Delete this wave', () => flood.removeAt('waves', wave), size: 14),
              ]),
            ),
            Note('${waves.isEmpty ? 0 : listOf(waves[wave]).length} cells. Draw cells on the map: they get the chosen tile when the wave comes. Drawing over them takes them out.'),
            if (state.tool != MapTool.flood) AddButton('Draw on the map', icon: Icons.waves, onPressed: () => state.editFlood(id, wave)),
          ]),
        ),
      ]),
    );
  }
}

/// The marked cells: what they are, and what can be done with them.
class _CellInspector extends StatelessWidget {
  final MissionState state;
  const _CellInspector(this.state);

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final m = state.mission;
    final box = state.marked;
    if (box == null) return _MapSummary(state);
    final set = intOf(m['tile_set'], 1);
    final grid = p.grid(state.level);
    final tile = grid.tile(box.left, box.top);
    final one = box.width * box.height == 1;
    final closed = cellsOf(m['closed_cells']).toSet();
    final allClosed = box.cells.every(closed.contains);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(one ? 'Cell ${box.left}, ${box.top}' : '${box.width} x ${box.height} cells',
          detail: one ? 'Tile $tile, ${p.terrainOf(m, tile)['name'] ?? 'no terrain'}' : 'from ${box.left}, ${box.top} to ${box.right}, ${box.bottom}',
          leading: one ? CutView(context.assets.tilePicture(set, tile), scale: 1.5) : null),
      Expanded(
        child: InspectorBody(children: [
          Section('Tiles', children: [
            Wrap(spacing: 4, runSpacing: 4, children: [
              AddButton(one ? 'Paint with it' : 'Paint with this pattern', icon: Icons.brush_outlined, onPressed: () => state.takeStamp(grid.cut(box))),
              QuietButton('Copy', Icons.copy, (_) => state.copy()),
              if (!one)
                AddButton('Fill with tile ${state.stamp.tiles.first}',
                    icon: Icons.format_color_fill, onPressed: () => p.editGrid(state.level, (g) => g.stamp(box, state.stamp), name: 'Fill cells')),
              if (one) QuietButton('Edit the picture', Icons.edit_outlined, (_) => context.workspace.open(DocRef.picture('tile/$set/$tile'))),
            ]),
          ]),
          if (one)
            Section('Terrain', children: [
              PropRow(
                'Name',
                child: ChoiceFace('${p.terrainOf(m, tile)['name'] ?? 'None'}',
                    onPressed: (_) => context.workspace.goTo(Spot(Area.tables, list: 'tile_table', index: p.terrainIndex(m, tile)))),
              ),
              for (final (type, label) in const [(0, 'On foot'), (1, 'Mounted'), (7, 'Hovering'), (5, 'Flying'), (2, 'Aquatic')])
                PropRow(label, child: Container(height: Dense.row, alignment: Alignment.centerLeft, child: Text(_cost(p, m, tile, type), style: Type.body))),
            ]),
          Section('On these cells', children: [
            SwitchBox.of(
                label: one ? 'Closed' : 'All closed',
                help: 'Figures may cross them but not stop there',
                value: allClosed,
                onChanged: (v) {
                  final now = v ? {...closed, ...box.cells} : closed.difference(box.cells.toSet());
                  state.rec.change((r) => now.isEmpty ? r.remove('closed_cells') : r['closed_cells'] = cellList(now), name: 'Change closed cells');
                },
              ),
            TemplateMenu(state, 'Create an event here', area: box),
          ]),
        ]),
      ),
    ]);
  }

  static String _cost(StudioProject p, Json m, int tile, int type) {
    final cost = p.moveCost(m, tile, type);
    final bonus = intOf(mapOf(p.terrainOf(m, tile)[moveClassOf(type)])['bonus']);
    return cost >= kImpassable ? 'cannot enter' : '${(cost / 256).toStringAsFixed(2)} steps${bonus == 0 ? '' : ', ${bonus > 0 ? '+' : ''}$bonus in a fight'}';
  }
}

/// The map itself, while nothing on it is chosen.
class _MapSummary extends StatelessWidget {
  final MissionState state;
  const _MapSummary(this.state);

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final m = state.rec;
    final troops = p.troopsOf(m.json);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead('${m['title'] ?? ''}', detail: m.has('second_map_of') ? 'Second map of ${p.missionLabel(p.armyMission!)}' : 'Mission ${p.numberOf(m.json)}'),
      Expanded(
        child: InspectorBody(children: [
          Section('Map', children: [
            ChoiceBox(m, 'tile_set', 'Tile set', [for (var i = 1; i <= kTileSets; i++) (i, 'Set $i${kUnusedTileSets.contains(i) ? ' (not in the original)' : ''}')], fallback: 1),
            _MapSize(key: ValueKey(p.revision), level: state.level),
            const Note('Dark: the game does not show column 0 and row 0. Hatched: shown, but nobody can stand there.'),
          ]),
          Section('Participants', children: [
            Note('${troops.where((t) => t.side == 0).length} heroes of the player, ${troops.where((t) => t.side == 1).length} allies, '
                '${troops.where((t) => t.side > 1).length} enemies, ${p.arrivalsOf(m.json).length} come later'),
          ]),
          Section('Rules of movement', children: [
            SwitchBox(m, 'closed_cells_stop', 'Computer leaders stop at closed cells', help: 'As in the original. Off: they go past'),
            SwitchBox(m, 'compact_heroes', 'Squads start close around their heroes'),
            SwitchBox(m, 'make_room', 'Everybody gets a place',
                help: 'Whose cell is taken, closed to him or cut off from his leader goes to the nearest free one, at the start and when an event brings him. Off: he is left out, as in the original'),
          ]),
        ]),
      ),
    ]);
  }
}

class _MapSize extends StatefulWidget {
  final int level;
  const _MapSize({super.key, required this.level});

  @override
  State<_MapSize> createState() => _MapSizeState();
}

class _MapSizeState extends State<_MapSize> {
  /// What is typed, for the button to take over.
  int? _width;
  int? _height;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final m = p.missionOf(widget.level)!;
    final (w, h) = (intOf(m['width']), intOf(m['height']));
    final (width, height) = (_width ?? w, _height ?? h);
    return PropRow(
      'Size',
      help: 'Columns and rows. The tiles outside stay stored: a larger size shows them again, and goes on with the last tiles where there are none. The game also draws one column and one row behind the last cells.',
      child: Row(spacing: 4, children: [
        SizedBox(width: 48, child: NumberBox.of(id: 'size/width', label: 'Columns', value: width, min: kMinSize, max: kMaxWidth, bare: true, onChanged: (v) => setState(() => _width = v))),
        const Text('x', style: Type.label),
        SizedBox(width: 48, child: NumberBox.of(id: 'size/height', label: 'Rows', value: height, min: kMinSize, max: kMaxHeight, bare: true, onChanged: (v) => setState(() => _height = v))),
        if ((width, height) != (w, h))
          Flexible(child: AddButton('Resize', icon: Icons.check, onPressed: () => p.resize(widget.level, width, height)))
        else if (p.grid(widget.level).emptyEdge != (right: false, bottom: false))
          Flexible(child: AddButton('Fill the edge', icon: Icons.format_color_fill, onPressed: () => p.resize(widget.level, w, h))),
      ]),
    );
  }
}
