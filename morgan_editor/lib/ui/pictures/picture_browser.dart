import 'package:flutter/material.dart';
import '../../graphics/png.dart';
import '../../services/studio_storage.dart';
import '../dialogue/dialogues_page.dart' show UseList;
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import '../view3d/models_page.dart';
import 'picture_files.dart';
import 'picture_state.dart';

/// A kind of picture, with its tile set or sheet of figures.
typedef Shelf = ({PictureKind kind, String group, String label});

final List<Shelf> kShelves = [
  for (final kind in const [PictureKind.screen, PictureKind.window, PictureKind.portrait, PictureKind.item, PictureKind.spell, PictureKind.battle, PictureKind.ground])
    (kind: kind, group: '', label: kind.label),
  for (final s in kSheetNames.entries) (kind: PictureKind.figure, group: s.key, label: s.value),
  for (final s in kSheetNames.entries) (kind: PictureKind.fallen, group: s.key, label: '${s.value}, fallen'),
  for (var i = 1; i <= kTileSets; i++) (kind: PictureKind.tile, group: '$i', label: 'Set $i'),
];

/// The pictures of a kind, in the order of their numbers or names.
List<PictureId> idsOf(StudioProject p, PictureKind kind, String group) => [
      if (kind.isNamed)
        for (final name in p.pictureNames(kind)) PictureId.parse('${kind.name}/$name')
      else
        for (final n in p.pictureNumbers(kind, group)) PictureId.parse([kind.name, if (group.isNotEmpty) group, '$n'].join('/')),
    ].nonNulls.toList();

/// What a picture is called: by the campaign, by what the original shows with it, or by its number.
String pictureName(StudioProject p, PictureId id) => '${p.picture(id)['name'] ?? id.known ?? (id.isEnglish ? '${id.german.name}, English' : id.name)}';

/// The browser as it is open: the shelf, what of it is shown, the chosen picture.
class PicturesState extends DocState {
  final Workspace workspace;
  Shelf shelf = kShelves.first;
  bool onlyOwn = false;
  double size = 72;
  PictureId? chosen;
  PicturesState(this.workspace);

  void update(VoidCallback change) {
    change();
    refresh();
  }

  List<PictureId> get shown => [
        for (final id in idsOf(workspace.project, shelf.kind, shelf.group))
          if (!onlyOwn || workspace.project.hasPicture(id)) id,
      ];

  @override
  List<Command> commands(BuildContext context) {
    final id = chosen;
    return [
      Command('Edit', 'Edit the picture', id == null ? null : () => workspace.open(DocRef.picture('$id')), icon: Icons.edit_outlined, group: 2),
      Command('Edit', 'Add a copy of it', id == null || id.kind.isClosed ? null : () => addCopy(context, id), icon: Icons.add_photo_alternate_outlined, group: 2),
    ];
  }
}

List<Widget> picturesToolbar(BuildContext context, PicturesState state) => [
      SizedBox(width: 180, child: SwitchBox.of(label: 'Custom pictures only', value: state.onlyOwn, onChanged: (v) => state.update(() => state.onlyOwn = v))),
      const Spacer(),
      if (state.chosen != null && !state.chosen!.kind.isClosed) AddButton('Add a copy', icon: Icons.add_photo_alternate_outlined, onPressed: () => addCopy(context, state.chosen!)),
      if (state.shelf.kind != PictureKind.window) MenuButton('Whole sheet', icon: Icons.grid_on, tip: 'All pictures of this shelf as one PNG, for other programs', entries: () => [
            MenuItemButton(onPressed: () => exportSheet(context, state), child: const Text('Export as PNG...')),
            MenuItemButton(onPressed: () => importSheet(context, state), child: const Text('Import a PNG...')),
          ]),
      IconAction(Icons.photo_size_select_small, 'Smaller', () => state.update(() => state.size = (state.size - 24).clamp(48, 240)), size: 15),
      IconAction(Icons.photo_size_select_large, 'Larger', () => state.update(() => state.size = (state.size + 24).clamp(48, 240)), size: 15),
    ];

/// The kinds of pictures, with the number of own ones.
class PicturesOutline extends StatelessWidget {
  final PicturesState state;
  const PicturesOutline(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final own = <String, int>{};
    for (final id in p.pictures.keys.map(PictureId.parse).nonNulls) {
      own.update('${id.kind}/${id.group}', (n) => n + 1, ifAbsent: () => 1);
    }
    var kind = '';
    return ListView(children: [
      for (final s in kShelves) ...[
        if (s.group.isNotEmpty && s.kind != PictureKind.fallen && kind != s.kind.label) GroupTitle(kind = s.kind.label),
        ListRow(
          s.label,
          detail: own['${s.kind}/${s.group}'] == null ? '' : '${own['${s.kind}/${s.group}']} custom',
          indent: s.group.isEmpty ? 0 : 8,
          selected: state.shelf == s,
          onTap: () => state.update(() {
            state.shelf = s;
            state.chosen = null;
          }),
        ),
      ],
    ]);
  }
}

class PicturesBody extends StatelessWidget {
  final PicturesState state;
  const PicturesBody(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final ids = state.shown;
    if (ids.isEmpty) return const Nothing('The campaign has no custom pictures here.\nOpen one of the original and draw on it, or add a copy.');
    final wide = state.shelf.kind.width > 100 || state.shelf.kind == PictureKind.window;
    return GridView.builder(
      key: PageStorageKey('shelf/${state.shelf.kind}/${state.shelf.group}'),
      padding: const EdgeInsets.all(10),
      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: wide ? state.size * 2.4 : state.size, mainAxisExtent: (wide ? state.size * 1.7 : state.size) + 18, mainAxisSpacing: 6, crossAxisSpacing: 6),
      itemCount: ids.length,
      itemBuilder: (context, i) => PictureCell(
        ids[i],
        chosen: ids[i] == state.chosen,
        onTap: () => state.update(() => state.chosen = ids[i]),
        onOpen: () => context.workspace.open(DocRef.picture('${ids[i]}')),
      ),
    );
  }
}

/// A picture in a grid: a green dot marks own ones, an M those with a modern picture.
class PictureCell extends StatelessWidget {
  final PictureId id;
  final bool chosen;
  final bool named;
  final VoidCallback onTap;
  final VoidCallback? onOpen;
  const PictureCell(this.id, {super.key, required this.chosen, required this.onTap, this.onOpen, this.named = true});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final record = p.picture(id);
    final name = pictureName(p, id);
    final cut = context.assets.cut(id, id.kind == PictureKind.spell ? 1 : 0);
    return Tooltip(
      message: '${id.label}${name == id.name ? '' : ': $name'}${onOpen == null ? '' : '\nDouble click: edit'}',
      child: GestureDetector(
        onDoubleTap: onOpen,
        onSecondaryTapUp: (e) {
          onTap();
          menuAt(context, e.globalPosition, [
            MenuEntry('Edit', icon: Icons.edit_outlined, run: () => context.workspace.open(DocRef.picture('$id'))),
            if (id.kind.hasLanguages) MenuEntry(id.isEnglish ? 'German version' : 'English version', icon: Icons.translate, run: () => otherLanguage(context, id)),
            if (!id.kind.isClosed) MenuEntry('Add a copy', icon: Icons.add_photo_alternate_outlined, run: () => addCopy(context, id)),
          ]);
        },
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: Container(
            decoration: BoxDecoration(color: chosen ? Tone.chosen : null, border: Border.all(color: chosen ? Tone.sky : Colors.transparent), borderRadius: BorderRadius.circular(3)),
            padding: const EdgeInsets.all(2),
            child: Stack(children: [
              Column(children: [
                Expanded(child: LayoutBuilder(builder: (context, room) => Center(child: _fitted(cut, room.biggest)))),
                if (named) Text(name, style: Type.small, overflow: TextOverflow.ellipsis),
              ]),
              if (record.containsKey('pixel')) const Positioned(right: 1, top: 1, child: Icon(Icons.circle, size: 7, color: Tone.leaf)),
              if (record.containsKey('modern')) Positioned(left: 1, top: 0, child: Text('M', style: Type.small.copyWith(color: Tone.sky, fontWeight: FontWeight.w700))),
            ]),
          ),
        ),
      ),
    );
  }

  static Widget _fitted(Cut cut, Size room) {
    final fit = [room.width / cut.size.width, room.height / cut.size.height].reduce((a, b) => a < b ? a : b);
    return fit <= 0 || !fit.isFinite ? const SizedBox() : CutView(cut, scale: fit >= 1 ? fit.floorToDouble() : fit);
  }
}

class PicturesInspector extends StatelessWidget {
  final PicturesState state;
  const PicturesInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final id = state.chosen;
    final all = idsOf(p, state.shelf.kind, state.shelf.group);
    if (id == null || !p.pictureExists(id)) {
      final own = all.where(p.hasPicture).length;
      final modern = all.where((id) => p.picture(id).containsKey('modern')).length;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        InspectorHead(state.shelf.kind == PictureKind.tile ? 'Tiles of set ${state.shelf.group}' : state.shelf.label),
        Expanded(
          child: InspectorBody(children: [
            Section('This shelf', children: [
              PropRow('Pictures', child: _Value('${all.length}')),
              PropRow('Custom', child: _Value('$own')),
              if (state.shelf.kind.isInModern) PropRow('Modern', help: 'How many have a picture for the windows of "Modern (3D)"', child: _Value('$modern of ${all.length}')),
              if (state.shelf.kind != PictureKind.window) PropRow('Size', child: _Value('${state.shelf.kind.width} x ${state.shelf.kind.height}')),
            ]),
          ]),
        ),
      ]);
    }
    final own = p.hasPicture(id);
    final width = id.width.toDouble();
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(id.label, detail: own ? (id.original == null ? 'Added by this campaign' : 'Changed by this campaign') : 'As in the original', actions: [
        if (id.kind == PictureKind.figure) In3D.figure(id),
      ]),
      Expanded(
        child: InspectorBody(children: [
          Padding(
            padding: const EdgeInsets.all(12),
            child: Center(
              child: Wrap(spacing: 4, runSpacing: 4, children: [
                for (var f = 0; f < id.frames; f++)
                  CutView(context.assets.cut(id, f), scale: id.frameWidth > 100 ? 280 / id.frameWidth : (width > 90 ? 2 : (id.frameWidth > 40 ? 2 : 4))),
              ]),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            child: FilledButton(onPressed: () => context.workspace.open(DocRef.picture('$id')), child: const Text('Edit')),
          ),
          UseList(p.usesOf(id), byGame: id.shownByGame),
        ]),
      ),
    ]);
  }
}

class _Value extends StatelessWidget {
  final String text;
  const _Value(this.text);

  @override
  Widget build(BuildContext context) => Container(height: Dense.row, alignment: Alignment.centerLeft, child: Text(text, style: Type.body));
}

// ------------------------------------------------------------ whole sheets

/// Tiles lie ten beside each other as in the files of the original, other pictures below each other.
int _columns(PictureKind kind) => kind == PictureKind.tile || kind == PictureKind.item ? 10 : 1;

Raster _pixels(BuildContext context, PictureId id) =>
    context.project.layersOf(id, Look.pixel)?.fold<Raster>(Raster(id.width, id.height), (all, l) => l.visible ? (all..draw(l.raster, 0, 0, opacity: l.opacity, blend: l.blend)) : all) ??
    context.assets.original(id) ??
    Raster(id.width, id.height);

Future<void> exportSheet(BuildContext context, PicturesState state) async {
  final ids = idsOf(context.project, state.shelf.kind, state.shelf.group);
  final columns = _columns(state.shelf.kind);
  final (w, h) = (ids.first.width, ids.first.height);
  final sheet = Raster(w * columns, h * ((ids.length + columns - 1) ~/ columns));
  for (final (i, id) in ids.indexed) {
    sheet.put(_pixels(context, id), i % columns * w, i ~/ columns * h);
  }
  final name = [state.shelf.kind.name, if (state.shelf.group.isNotEmpty) state.shelf.group].join('-');
  final written = await StudioStorage.put('$name.png', writePng(sheet), what: 'Picture');
  if (written != null && context.mounted) say(context, 'Written: $written');
}

/// Reads a sheet as [exportSheet] writes it; only the pictures that differ become own ones.
Future<void> importSheet(BuildContext context, PicturesState state) async {
  final file = (await StudioStorage.choose(what: 'Picture', endings: const ['png'])).firstOrNull;
  if (file == null || !context.mounted) return;
  final ids = idsOf(context.project, state.shelf.kind, state.shelf.group);
  final columns = _columns(state.shelf.kind);
  final (w, h) = (ids.first.width, ids.first.height);
  final sheet = readPng(file.bytes);
  if (sheet == null) return say(context, '${file.name} is no PNG the editor can read');
  final rows = (ids.length + columns - 1) ~/ columns;
  if (sheet.width != w * columns || sheet.height != h * rows) {
    return say(context, '${file.name} has ${sheet.width} x ${sheet.height} pixels. A sheet of this shelf has ${w * columns} x ${h * rows}; export it once to see how it is laid out.');
  }
  final p = context.project;
  final changed = <PictureId, Raster>{};
  for (final (i, id) in ids.indexed) {
    final r = sheet.crop(PixelRect(i % columns * w, i ~/ columns * h, w, h));
    if (!r.sameAs(_pixels(context, id))) changed[id] = r;
  }
  if (changed.isEmpty) return say(context, 'Nothing differs from the pictures the campaign has');
  p.edit(() => changed.forEach((id, r) => p.putRaster(id, Look.pixel, r)), name: 'Import ${file.name}');
  say(context, '${changed.length} of ${ids.length} pictures changed');
}
