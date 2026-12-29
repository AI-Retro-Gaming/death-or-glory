import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../dialogue/dialogue_fields.dart';
import '../fields.dart';
import '../map_painter.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'mission_dialogs.dart';

enum CampaignView {
  overview('Missions'),
  story('Opening and ending'),
  settings('Settings');

  final String label;
  const CampaignView(this.label);
}

class CampaignState extends DocState implements PlayChoice {
  final Workspace workspace;
  CampaignView view = CampaignView.overview;
  int chosen = 1;
  CampaignState(this.workspace);

  @override
  int? get playLevel => view == CampaignView.overview ? chosen : null;

  void update(VoidCallback change) {
    change();
    refresh();
  }

  @override
  List<Command> commands(BuildContext context) {
    final p = workspace.project;
    final m = p.missionOf(chosen);
    return [
      for (final (i, v) in CampaignView.values.indexed)
        Command('View', v.label, () => update(() => view = v),
            checked: v == view, key: SingleActivator([LogicalKeyboardKey.digit1, LogicalKeyboardKey.digit2, LogicalKeyboardKey.digit3][i], alt: true), group: 3),
      if (view == CampaignView.overview) ...[
        Command('Edit', 'Duplicate mission', m == null ? null : () => p.copyMission(p.file, m),
            icon: Icons.control_point_duplicate, key: const SingleActivator(LogicalKeyboardKey.keyD, control: true), group: 2),
        Command('Edit', 'Delete mission', m == null ? null : () => deleteMission(context, m), icon: Icons.delete_outline, key: const SingleActivator(LogicalKeyboardKey.delete), group: 2),
        Command('Edit', 'Open mission', m == null ? null : () => workspace.open(DocRef.mission(chosen)), key: const SingleActivator(LogicalKeyboardKey.enter), group: 2),
      ],
    ];
  }
}

List<Widget> campaignToolbar(BuildContext context, CampaignState state) => [
      Segments(options: [for (final v in CampaignView.values) (v, v.label)], value: state.view, onChanged: (v) => state.update(() => state.view = v! as CampaignView)),
      const Spacer(),
      if (state.view == CampaignView.overview) ...[
        AddButton('New mission', onPressed: () => newMission(context)),
        AddButton('Copy from another campaign', icon: Icons.copy, onPressed: () => copyMissions(context)),
      ],
    ];

class CampaignBody extends StatelessWidget {
  final CampaignState state;
  const CampaignBody(this.state, {super.key});

  @override
  Widget build(BuildContext context) => switch (state.view) {
        CampaignView.overview => _overview(context),
        CampaignView.story => _story(context),
        CampaignView.settings => _settings(context),
      };

  Widget _overview(BuildContext context) {
    final p = context.project;
    final missions = p.file.listed;
    if (missions.isEmpty) {
      return Nothing('This campaign has no mission yet.',
          action: Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
            FilledButton(onPressed: () => newMission(context), child: const Text('New mission')),
            OutlinedButton(onPressed: () => copyMissions(context), child: const Text('Copy one of the original')),
          ]));
    }
    return ReorderableListView.builder(
      padding: const EdgeInsets.all(12),
      buildDefaultDragHandles: false,
      itemCount: missions.length,
      onReorderItem: p.moveMission,
      itemBuilder: (context, i) => _Chapter(state, missions[i], i, key: ValueKey(intOf(missions[i]['level']))),
    );
  }

  Widget _story(BuildContext context) {
    final p = context.project;
    final c = Rec.campaign(p);
    final intro = c.child('intro');
    final w = context.workspace;
    // The preview shows the language that is typed.
    void look(bool english) => w.english == english ? null : w.update(() => w.english = english);
    String text(String key, bool english) => '${(english ? intro['${key}_en'] : null) ?? intro[key] ?? ''}';
    return PageBody(width: 900, labelWidth: 130, children: [
      Section('Text before the first mission', help: 'Without a text the campaign starts with the opening or the first mission.', children: [
        LayoutBuilder(builder: (context, room) {
          final form = Rows([
            TextPair(intro, 'title', 'Title', onFocus: look),
            TextPair(intro, 'subtitle', 'Subtitle', onFocus: look),
            TextPair(intro, 'text', 'Text', lines: 4, room: TextRoom.intro, onFocus: look),
            ScreenBox(intro, 'background', none: 'Island map'),
          ]);
          final preview = WindowPreview((en, scale) => GameWindow(background: '${intro['background'] ?? 'isle_map'}', english: en, scale: scale,
              layout: (font) => WindowLayout.intro(font, [text('title', en), text('subtitle', en)].where((s) => s.isNotEmpty).join(' - '), text('text', en))));
          return room.maxWidth < 680 ? Rows([form, preview]) : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [Expanded(child: form), SizedBox(width: 324, child: preview)]);
        }),
      ]),
      Section('Opening', help: 'Speeches before the first mission', children: [
        _scenes(c, 'opening', 'No opening', 'Werthas and Raven, as in the original', <dynamic>[context.project.newPage()]),
        if (c['opening'] is List) PagesForm(c, 'opening'),
      ]),
      Section('Ending', help: 'After the last mission', children: [
        _scenes(c, 'ending', 'One sentence', 'As in the original', <String, dynamic>{
          'pages': <dynamic>[
            <String, dynamic>{'portrait': 'rav', 'text': ''},
          ],
        }),
        if (c['ending'] is Json) ...[
          SwitchBox(c.child('ending', prune: false), 'sword', 'The sword falls into the stone', byDefault: true),
          PagesForm(c.child('ending', prune: false), 'pages', ending: true),
        ],
      ]),
    ]);
  }

  Widget _scenes(Rec c, String field, String none, String original, Object start) => ChoiceBox.of(
        label: 'Shown',
        value: c[field] == null || c[field] == 'original' ? c[field] : 'own',
        options: [(null, none), ('original', original), const ('own', 'Custom speeches')],
        onChanged: (v) => c.set(field, v == 'own' ? start : v, rebuild: true),
      );

  Widget _settings(BuildContext context) {
    final p = context.project;
    final c = Rec.campaign(p);
    return PageBody(width: 760, labelWidth: 150, children: [
      Section('Campaign', children: [
        TextPair(c, 'name', 'Name', room: TextRoom.title),
        TextBox(c, 'author', 'Author', shown: false),
        BothLanguages(
          'Description',
          german: TextBox(c, 'description', 'Description', lines: 3, shown: false, tag: 'DE'),
          english: TextBox(c, 'description_en', 'Description, English', lines: 3, shown: false, tag: 'EN', hint: 'As in German'),
        ),
        NumberBox(c, 'starting_gold', 'Gold at the start', max: 99999, fallback: 300),
        PropRow('Key', help: 'Saved games name the campaign by it', child: Container(height: Dense.row, alignment: Alignment.centerLeft, child: SelectableText(p.file.id, style: Type.label))),
      ]),
      Section('Music', children: [
        MusicBox(c.child('music'), 'title', 'Title and opening', none: 'Piece 0, as in the original'),
        MusicBox(c.child('music'), 'ending', 'Ending', none: 'Piece 0, as in the original'),
      ]),
      Section('Sounds', children: [
        for (final (key, label) in const [
          ('victory', 'Victory'),
          ('defeat', 'Defeat'),
          ('treasure', 'Found treasure'),
          ('reward', 'Reward for a leader'),
          ('promotion', 'Promotion'),
        ])
          SoundBox(c.child('sounds'), key, label),
      ]),
    ]);
  }
}

/// A mission in the order of the campaign.
class _Chapter extends StatelessWidget {
  final CampaignState state;
  final Json m;
  final int index;
  const _Chapter(this.state, this.m, this.index, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final level = intOf(m['level']);
    final chosen = level == state.chosen;
    final heroes = p.heroesOf(m);
    final must = listOf(m['must_survive']);
    final seconds = p.file.missions.where((s) => s['second_map_of'] == level).toList();
    final army = listOf(m['army']).nonNulls.length;
    return Padding(
      padding: const EdgeInsets.only(bottom: 6),
      child: Material(
        color: chosen ? Tone.chosen : Tone.card,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(5), side: BorderSide(color: chosen ? Tone.sky.withAlpha(120) : Tone.line)),
        clipBehavior: Clip.antiAlias,
        child: GestureDetector(
          onDoubleTap: () => context.workspace.open(DocRef.mission(level)),
          onSecondaryTapUp: (e) {
            state.update(() => state.chosen = level);
            menuAt(context, e.globalPosition, [
              MenuEntry('Open', icon: Icons.map_outlined, run: () => context.workspace.open(DocRef.mission(level))),
              MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: () => p.copyMission(p.file, m)),
              MenuEntry('Add a second map', icon: Icons.add_to_photos_outlined, run: () => newMission(context, secondOf: level)),
              MenuEntry('New campaign from this mission', icon: Icons.drive_file_move_outline, run: () => missionAsCampaign(context, m)),
              null,
              MenuEntry('Delete', icon: Icons.delete_outline, run: () => deleteMission(context, m)),
            ]);
          },
          child: InkWell(
            canRequestFocus: false,
            onTap: () => state.update(() => state.chosen = level),
            child: SizedBox(
              height: 78,
              child: LayoutBuilder(builder: (context, room) => Row(children: [
                SizedBox(
                  width: 28,
                  child: ReorderableDragStartListener(
                      index: index, child: const MouseRegion(cursor: SystemMouseCursors.grab, child: Icon(Icons.drag_indicator, size: 16, color: Tone.faint))),
                ),
                SizedBox(width: 26, child: Text('${index + 1}', style: Type.title.copyWith(color: Tone.quiet))),
                MapThumbnail(level, width: 104, height: 70),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(mainAxisAlignment: MainAxisAlignment.center, crossAxisAlignment: CrossAxisAlignment.start, spacing: 3, children: [
                    Text('${m['title'] ?? ''}'.isEmpty ? 'Without a title' : '${m['title']}', style: Type.title.copyWith(fontSize: 13.5), overflow: TextOverflow.ellipsis),
                    Text('${m['width']} x ${m['height']}, $army leaders, ${listOf(m['events']).length} events', style: Type.small, overflow: TextOverflow.ellipsis),
                    if (seconds.isNotEmpty)
                      Wrap(children: [
                        for (final s in seconds) QuietButton('${s['title']}', Icons.subdirectory_arrow_right, (_) => context.workspace.open(DocRef.mission(intOf(s['level'])))),
                      ]),
                  ]),
                ),
                // The title needs its room first.
                if (room.maxWidth >= 520)
                  for (final key in p.heroKeys.length > kOriginalHeroes ? p.heroKeys.where(heroes.contains).take(8) : p.heroKeys)
                  Tooltip(
                    message: '${p.whoName('hero:$key')}${heroes.contains(key) ? '' : ': not in this mission'}${must.contains(key) ? ', must survive' : ''}',
                    child: Container(
                      width: 26,
                      height: 30,
                      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: must.contains(key) ? Tone.leaf : Colors.transparent, width: 2))),
                      child: Opacity(opacity: heroes.contains(key) ? 1 : 0.14, child: Center(child: CutBox(context.assets.cut(p.heroFigure(key)), size: 22))),
                    ),
                  ),
                const SizedBox(width: 10),
                SizedBox(width: 26, child: ProblemMark(context.workspace.troubleOf(level))),
              ])),
            ),
          ),
        ),
      ),
    );
  }
}

/// Whether the check has found something: 2 an error, 1 a warning.
class ProblemMark extends StatelessWidget {
  final int trouble;
  const ProblemMark(this.trouble, {super.key});

  @override
  Widget build(BuildContext context) => trouble == 0
      ? const SizedBox()
      : Tooltip(
          message: trouble == 2 ? 'Has errors' : 'Has warnings',
          child: Icon(trouble == 2 ? Icons.error : Icons.warning_amber, size: 14, color: trouble == 2 ? Tone.bad : Tone.warn));
}

/// A small picture of a map with everybody on it.
class MapThumbnail extends StatelessWidget {
  final int level;
  final double width;
  final double height;
  const MapThumbnail(this.level, {super.key, required this.width, required this.height});

  @override
  Widget build(BuildContext context) => RepaintBoundary(
        child: CustomPaint(size: Size(width, height), painter: _ThumbnailPainter(context.project, context.assets, level)),
      );
}

class _ThumbnailPainter extends CustomPainter {
  final StudioProject p;
  final GameAssets assets;
  final int level;
  final (int, Object?) look;
  _ThumbnailPainter(this.p, this.assets, this.level) : look = (assets.stamp, _content(p, level));

  /// What the picture depends on: the map text and the places.
  static Object? _content(StudioProject p, int level) {
    final m = p.missionOf(level);
    return m == null ? null : Object.hash(m['map'], m['width'], m['height'], m['tile_set'], '${m['own_heroes']}${m['initial_enemies']}'.hashCode);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final m = p.missionOf(level);
    if (m == null) return;
    final map = mapSize(m);
    // The width is filled; a high map shows its middle.
    final scale = size.width / map.width;
    canvas
      ..clipRect(Offset.zero & size)
      ..translate(0, (size.height - map.height * scale) / 2)
      ..scale(scale);
    MapPainting(p, assets, m, MapLayers.plain, canvas).paint();
  }

  @override
  bool shouldRepaint(_ThumbnailPainter old) => old.look != look;
}

class CampaignInspector extends StatelessWidget {
  final CampaignState state;
  const CampaignInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final m = p.missionOf(state.chosen);
    if (state.view != CampaignView.overview || m == null) return const Nothing('Nothing chosen');
    final level = state.chosen;
    final w = context.workspace;
    final found = w.problems.where((f) => f.level == level && (f.error || !w.isOriginals(f))).toList();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead('${m['title'] ?? ''}', detail: 'Mission ${p.numberOf(m)}'),
      Expanded(
        child: InspectorBody(children: [
          Padding(padding: const EdgeInsets.all(12), child: Center(child: MapThumbnail(level, width: 290, height: 200))),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: Row(spacing: 8, children: [
              Expanded(child: FilledButton(onPressed: () => w.open(DocRef.mission(level)), child: const Text('Open'))),
              IconAction(Icons.control_point_duplicate, 'Duplicate', () => p.copyMission(p.file, m)),
              IconAction(Icons.add_to_photos_outlined, 'Add a second map', () => newMission(context, secondOf: level)),
              IconAction(Icons.delete_outline, 'Delete', () => deleteMission(context, m)),
              IconAction(Icons.drive_file_move_outline, 'New campaign from this mission, to pass it on', () => missionAsCampaign(context, m)),
            ]),
          ),
          const Divider(),
          Section('Goal', children: [Text('${mapOf(m['briefing'])['goal'] ?? 'None'}', style: Type.body)]),
          Section('Problems', summary: '${found.length}', children: [
            if (found.isEmpty) const Note('None'),
            for (final f in found)
              ListRow(
                f.text,
                lines: 2,
                height: 38,
                leading: Icon(f.error ? Icons.error : Icons.warning_amber, size: 14, color: f.error ? Tone.bad : Tone.warn),
                onTap: () => w.showProblem(f),
              ),
          ]),
        ]),
      ),
    ]);
  }
}
