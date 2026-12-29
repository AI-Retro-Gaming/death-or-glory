import 'package:flutter/material.dart';
import '../canvas_view.dart';
import '../fields.dart';
import '../map_painter.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'cell_fields.dart';
import 'template_menu.dart';

/// The map of a mission with the tools beside it.
class MapScene extends StatelessWidget {
  final MissionState state;
  const MapScene(this.state, {super.key});

  (int, int) _cell(Offset at) => ((at.dx / kCell).floor(), (at.dy / kCell).floor());

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final assets = context.assets;
    final m = state.mission;
    final grid = p.grid(state.level);
    final workspace = context.workspace;
    final picking = state.picking;
    final look = (p.file.stamp, assets.stamp, state.level);
    final flood = state.tool == MapTool.flood || state.selected?.kind == 'floods' ? state.flood : null;
    final comparison = workspace.comparison;
    final difference = comparison?.shown;
    final changed = difference == null || difference.spot.level != state.level ? const <(int, int)>[] : difference.cells;
    final layers = MapLayers(
      shown: {...state.overlays},
      selected: picking == null ? state.chosen : null,
      flood: flood,
      box: state.selected?.kind == 'cells' ? state.marked : null,
      marked: picking?.cells ?? const [],
      numbered: picking?.numbered ?? false,
      passable: state.passable,
      changed: changed,
      before: changed.isNotEmpty && comparison!.asBefore ? difference!.map : null,
    );
    void painting(Canvas canvas, Rect shown, double zoom, void Function(MapPainting) draw) => draw(MapPainting(p, assets, m, layers, canvas, zoom: zoom, seen: shown));
    bool inside((int, int) c) => grid.contains(c.$1, c.$2);

    return Row(children: [
      _Tools(state),
      Expanded(
        child: Stack(children: [
          Positioned.fill(
            child: CanvasView(
              port: state.port,
              content: mapSize(m),
              cursor: picking != null || state.tool != MapTool.select ? SystemMouseCursors.precise : SystemMouseCursors.basic,
              layers: [
                CanvasLayer((canvas, shown, zoom) => painting(canvas, shown, zoom, (x) => x.ground(shown: shown)), stamp: look),
                CanvasLayer((canvas, shown, zoom) => painting(canvas, shown, zoom, (x) => x.over())),
                CanvasLayer((canvas, shown, zoom) => _pointer(canvas, shown, zoom), repaint: state.hover),
              ],
              onDown: (at, _) {
                workspace.focus.requestFocus();
                if (state.tool == MapTool.place && state.template != null && picking == null) {
                  if (inside(_cell(at))) putTemplate(context, state, _cell(at));
                  return;
                }
                if (inside(_cell(at))) state.press(_cell(at).$1, _cell(at).$2);
              },
              onDrag: (at, _) {
                final (x, y) = _cell(at);
                state.drag(x.clamp(0, grid.width), y.clamp(0, grid.height));
              },
              onUp: (cancelled) => state.release(cancelled: cancelled),
              onHover: (at) {
                final cell = at == null ? null : _cell(at);
                state.hover.value = cell == null || !inside(cell) ? null : cell;
                workspace.pointer.value = cell == null || !inside(cell) ? '' : describeCell(p, m, cell.$1, cell.$2);
              },
              onDoubleTap: () {
                final s = state.chosen;
                if (s != null && kRuleLists.contains(s.kind)) state.show(s, on: MissionView.events);
              },
              onMenu: picking != null
                  ? null
                  : (at, global) {
                      final (x, y) = _cell(at);
                      if (!inside((x, y))) return;
                      state.pointAt(x, y);
                      menuAt(context, global, _menu(context, x, y));
                    },
            ),
          ),
          if (picking != null) Positioned(top: 10, left: 10, right: 10, child: Center(child: _PickBar(state, picking))),
          if (picking == null && changed.isNotEmpty)
            Positioned(
              top: 10,
              left: 10,
              right: 10,
              child: Center(
                child: _Banner(
                  '${changed.length} ${changed.length == 1 ? 'cell differs' : 'cells differ'} from "${comparison!.title.trim()}"',
                  cancel: 'Close',
                  onCancel: () => workspace.update(() => comparison.shown = null),
                  more: [
                    Segments(options: const [(false, 'Now'), (true, 'Before')], value: comparison.asBefore, onChanged: (v) => workspace.update(() => comparison.asBefore = v! as bool)),
                  ],
                ),
              ),
            )
          else if (picking == null && state.tool == MapTool.place && state.template != null)
            Positioned(top: 10, left: 10, right: 10, child: Center(child: _TemplateBar(state, state.template!)))
          else if (picking == null && state.tool == MapTool.place)
            Positioned(top: 10, left: 10, right: 10, child: Center(child: _Banner('Click where ${state.placingName} goes', onCancel: state.escape))),
        ]),
      ),
    ]);
  }

  List<MenuEntry?> _menu(BuildContext context, int x, int y) {
    final p = context.project;
    final s = state.chosen;
    final set = intOf(state.mission['tile_set'], 1);
    final tile = p.grid(state.level).tile(x, y);
    return [
      if (s != null && s.kind != 'cells') ...[
        MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: state.canDuplicate ? state.duplicate : null),
        MenuEntry(s.kind == 'initial_enemies' ? 'Remove from the map' : 'Delete', icon: Icons.delete_outline, run: state.canDelete ? state.delete : null),
        if (kRuleLists.contains(s.kind)) MenuEntry('Open the event', icon: Icons.account_tree_outlined, run: () => state.show(s, on: MissionView.events)),
        null,
      ],
      MenuEntry('Copy these tiles', icon: Icons.copy, run: s?.kind == 'cells' ? state.copy : null),
      MenuEntry('Paint with this tile', icon: Icons.brush_outlined, run: () => state.takeStamp(TileStamp.one(tile))),
      MenuEntry('Edit the picture of tile $tile', icon: Icons.edit_outlined, run: () => context.workspace.open(DocRef.picture('tile/$set/$tile'))),
      null,
      ...placeMenu(context, state, (what) => state.putDown(what, x, y), verb: 'Place '),
    ];
  }

  /// The cells the tool works on, below the pointer.
  void _pointer(Canvas canvas, Rect shown, double zoom) {
    final at = state.hover.value;
    final box = state.drawing;
    final pen = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5 / zoom
      ..color = Colors.white;
    Rect rectOf(CellRect r) => cellRect(r.left, r.top).expandToInclude(cellRect(r.right, r.bottom));
    if (box != null) {
      final cells = CellRect.between(box.$1, box.$2);
      _tiles(canvas, cells);
      canvas.drawRect(rectOf(cells), pen);
      return;
    }
    if (at == null) return;
    final tool = state.picking != null ? MapTool.select : state.tool;
    final cells = tool == MapTool.brush ? state.brushAt(at.$1, at.$2) : CellRect(at.$1, at.$2, at.$1, at.$2);
    if (tool == MapTool.brush) _tiles(canvas, cells, origin: state.stampOrigin(at.$1, at.$2));
    if (tool == MapTool.rectangle || tool == MapTool.fill || tool == MapTool.flood) _tiles(canvas, cells);
    if (state.inHand case final inHand?) {
      final painting = MapPainting(state.p, state.workspace.assets, state.mission, MapLayers.plain, canvas, zoom: zoom, seen: shown);
      if (state.picking == null && state.template != null) return painting.places(state.template!.shape, at);
      if (state.p.roomAt(state.mission, inHand, at.$1, at.$2) case final room?) painting.formation(room);
      final figure = state.figureOf(inHand);
      if (figure != null) paintCut(canvas, state.workspace.assets.cut(figure), cellRect(at.$1, at.$2), tint: _shadow);
    }
    canvas.drawRect(rectOf(cells), pen..color = tool == MapTool.select ? const Color(0x90FFFFFF) : Colors.white);
  }

  static const Color _shadow = Color(0xA6FFFFFF);

  /// What the tool would put there, over the tiles that are there now.
  void _tiles(Canvas canvas, CellRect cells, {(int, int)? origin}) {
    final (ox, oy) = origin ?? (cells.left, cells.top);
    final grid = state.p.grid(state.level);
    final set = intOf(state.mission['tile_set'], 1);
    for (final (x, y) in cells.cells) {
      if (grid.contains(x, y)) paintCut(canvas, state.workspace.assets.tilePicture(set, state.stamp.at(x - ox, y - oy)), cellRect(x, y), tint: _shadow);
    }
  }
}

/// A cell in words, for the status bar.
String describeCell(StudioProject p, Json mission, int x, int y) {
  final grid = p.grid(intOf(mission['level']));
  final tile = grid.tile(x, y);
  final place = !grid.isShown(x, y) ? 'not shown by the game' : (grid.isField(x, y) ? '' : 'border, nobody can stand here');
  return ['Column $x, row $y', 'tile $tile', '${p.terrainOf(mission, tile)['name'] ?? 'no terrain'}', if (place.isNotEmpty) place].join('   ');
}

/// What can be put on the map. Leaders often share a name: their slot and picture tell them apart.
List<MenuEntry?> placeMenu(BuildContext context, MissionState state, void Function(String what) run, {String verb = ''}) {
  final p = state.p;
  String label(String name) => verb.isEmpty ? name : '$verb${name.toLowerCase()}';
  Widget picture(PictureId id) => CutBox(context.assets.cut(id), size: 20);
  final leaders = [
    for (var i = 0; i < kEnemySlots; i++)
      if (p.leader(i) != null && !listOf(state.mission['initial_enemies']).any((e) => intOf(e['slot']) == i))
        MenuEntry('${p.leader(i)!['name']}', detail: 'Slot ${i + 1}', picture: picture(p.leaderFigure(p.leader(i))), run: () => run('slot:$i')),
  ];
  final heroes = [
    for (final key in p.heroKeys)
      if (!listOf(state.mission['own_heroes']).any((h) => h['hero'] == key))
        MenuEntry(p.whoName('hero:$key'), picture: picture(p.heroFigure(key)), run: () => run('hero:$key')),
  ];
  return [
    MenuEntry(label('Chest'), icon: Icons.inventory_2_outlined, run: () => run('chest')),
    MenuEntry(label('Waypoint'), icon: Icons.flag_outlined, run: () => run('waypoint')),
    if (leaders.isNotEmpty) MenuEntry(label('Leader'), icon: Icons.person_outline, more: leaders),
    if (heroes.isNotEmpty) MenuEntry(label('Hero'), icon: Icons.shield_outlined, more: heroes),
  ];
}

class _Tools extends StatelessWidget {
  final MissionState state;
  const _Tools(this.state);

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 36,
      decoration: const BoxDecoration(color: Tone.card, border: Border(right: BorderSide(color: Tone.line))),
      padding: const EdgeInsets.only(top: 6),
      child: Column(spacing: 3, children: [
        for (final t in MapTool.values) ...[
          if (t == MapTool.brush || t == MapTool.place) Container(height: 1, width: 18, color: Tone.line, margin: const EdgeInsets.symmetric(vertical: 3)),
          IconAction(t.icon, '${t.label} (${t.key.keyLabel})', () => state.use(t), active: state.tool == t && state.picking == null, size: 18),
        ],
      ]),
    );
  }
}

class _Banner extends StatelessWidget {
  final String text;
  final VoidCallback onCancel;
  final String cancel;
  final List<Widget> more;
  const _Banner(this.text, {required this.onCancel, this.cancel = 'Cancel', this.more = const []});

  @override
  Widget build(BuildContext context) => Material(
        color: Tone.skyBox,
        elevation: 4,
        borderRadius: BorderRadius.circular(5),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 4, 6, 4),
          child: Row(mainAxisSize: MainAxisSize.min, spacing: 6, children: [
            Flexible(child: Text(text, style: Type.body, overflow: TextOverflow.ellipsis)),
            const SizedBox(width: 8),
            ...more,
            TextButton(onPressed: onCancel, child: Text(cancel)),
          ]),
        ),
      );
}

/// Says whether a template fits where the pointer is; only when the user says so its places outside the map are cut off.
class _TemplateBar extends StatelessWidget {
  final MissionState state;
  final PlacedTemplate template;
  const _TemplateBar(this.state, this.template);

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: state.hover,
        builder: (context, at, _) {
          final n = at == null ? 0 : template.shape.outside(at, state.mission);
          return _Banner(
            n == 0 ? 'Click where the first place of "${template.name}" goes' : '$n ${n == 1 ? 'cell' : 'cells'} outside the map',
            onCancel: state.escape,
            more: [
              TextButton.icon(
                onPressed: () => state.update(() => state.cutTemplate = !state.cutTemplate),
                icon: Icon(state.cutTemplate ? Icons.check_box : Icons.check_box_outline_blank, size: 15),
                label: const Text('Cut off what is outside'),
              ),
            ],
          );
        },
      );
}

/// Says what cells are being chosen, and ends it.
class _PickBar extends StatelessWidget {
  final MissionState state;
  final CellPick pick;
  const _PickBar(this.state, this.pick);

  @override
  Widget build(BuildContext context) => _Banner(
        pick.single ? '${pick.title}: click its cell' : '${pick.title}: click or draw cells, ${pick.cells.length} chosen',
        onCancel: () => state.endPick(take: false),
        more: [
          if (!pick.single) ...[
            TextButton(onPressed: () => state.update(pick.cells.clear), child: const Text('Clear')),
            FilledButton(onPressed: state.endPick, child: const Text('Done')),
          ],
        ],
      );
}

/// What stands above the map: brush, overlays, zoom.
List<Widget> mapToolbar(BuildContext context, MissionState state) {
  Widget toggle(String label, bool on, VoidCallback flip) => MenuItemButton(
        closeOnActivate: false,
        leadingIcon: Icon(on ? Icons.check_box_outlined : Icons.check_box_outline_blank, size: 16, color: on ? Tone.sky : Tone.quiet),
        onPressed: () => state.update(flip),
        child: Text(label),
      );
  return [
    if (state.tool == MapTool.brush) ...[
      const Text('Size', style: Type.small),
      Segments(options: const [(1, '1'), (2, '2'), (3, '3'), (5, '5')], value: state.brush, onChanged: (v) => state.update(() => state.brush = v! as int)),
    ],
    Builder(
      builder: (context) => MenuButton('Place', icon: Icons.add_location_alt_outlined, entries: () => MenuEntry.widgets(placeMenu(context, state, state.place))),
    ),
    const Spacer(),
    MenuButton('Show', icon: Icons.layers_outlined, active: state.passable != null, entries: () => [
          for (final o in MapOverlay.values)
            toggle(o.label, state.overlays.contains(o), () => state.overlays.contains(o) ? state.overlays.remove(o) : state.overlays.add(o)),
          const Divider(),
          for (final (type, name) in const [(0, 'on foot'), (1, 'mounted'), (7, 'hovering'), (5, 'flying'), (2, 'aquatic')])
            toggle('Blocked $name', state.passable == type, () => state.passable = state.passable == type ? null : type),
        ]),
    ZoomBar(state.port),
  ];
}
