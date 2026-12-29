import 'package:flutter/material.dart';
import '../books/book_files.dart';
import '../campaign/campaign_page.dart';
import '../campaign/mission_dialogs.dart';
import '../database/database_page.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'documents.dart';

/// Everything a campaign consists of, as a tree; a click opens it.
class Explorer extends StatefulWidget {
  const Explorer({super.key});

  @override
  State<Explorer> createState() => _ExplorerState();
}

class _ExplorerState extends State<Explorer> {
  final Set<String> _closed = {};
  String _filter = '';

  bool _open(String group) => _filter.isNotEmpty || !_closed.contains(group);
  void _toggle(String group) => setState(() => _closed.contains(group) ? _closed.remove(group) : _closed.add(group));
  bool _fits(String text) => text.toLowerCase().contains(_filter);

  /// The line of the open document, and the document that was last brought into sight.
  final GlobalKey _line = GlobalKey();
  DocRef? _shown;

  void _follow(DocRef active) {
    if (_shown == active) return;
    _shown = active;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final line = _line.currentContext;
      if (line == null || !line.mounted) return;
      for (final policy in const [ScrollPositionAlignmentPolicy.keepVisibleAtEnd, ScrollPositionAlignmentPolicy.keepVisibleAtStart]) {
        Scrollable.ensureVisible(line, alignmentPolicy: policy);
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final w = context.workspace;
    _follow(w.active);
    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(6),
        child: TextField(
          style: Type.body,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Filter the campaign'),
          onChanged: (v) => setState(() => _filter = v.toLowerCase()),
        ),
      ),
      Expanded(
        child: SingleChildScrollView(
            child: Column(children: [
          if (_fits('Campaign')) _doc(w, DocRef.campaign, trouble: _worst(w, (f) => f.spot.area == Area.campaign)),
          _group('Missions', Icons.folder_outlined, count: p.file.listed.length, action: IconAction(Icons.add, 'New mission', () => newMission(context), size: 14)),
          if (_open('Missions'))
            for (final m in p.file.listed)
              for (final part in p.partsOf(m))
                if (_fits(p.missionLabel(part)))
                  _doc(w, DocRef.mission(intOf(part['level'])),
                      indent: part.containsKey('second_map_of') ? 30 : 16, trouble: w.troubleOf(intOf(part['level'])), menu: () => _missionMenu(part)),
          _group('Books', Icons.library_books_outlined,
              count: mapOf(p.doc['books']).length,
              action: Row(children: [
                IconAction(Icons.note_add_outlined, 'Book from a text file', () => bookFromFile(context), size: 14),
                IconAction(Icons.add, 'New book', () => newBook(context), size: 14),
              ])),
          if (_open('Books'))
            for (final key in mapOf(p.doc['books']).keys)
              if (_fits(w.titleOf(DocRef.book(key))))
                _doc(w, DocRef.book(key), indent: 16, trouble: _worst(w, (f) => f.spot.area == Area.books && f.spot.key == key), menu: () => bookMenu(context, key)),
          if (_fits('Items & loot')) _doc(w, DocRef.loot),
          if (_fits('Dialogues & texts'))
            _doc(w, DocRef.dialogues, count: mapOf(p.doc['dialogues']).length, trouble: _worst(w, (f) => f.spot.area == Area.dialogues)),
          if (_fits('Find & translate')) _doc(w, DocRef.texts),
          if (_fits('Pictures')) _doc(w, DocRef.pictures, count: mapOf(p.doc['pictures']).length, trouble: _worst(w, (f) => f.spot.area == Area.pictures)),
          if (_fits('Sounds & music')) _doc(w, DocRef.audio, count: mapOf(p.doc['audio']).length, trouble: _worst(w, (f) => f.spot.area == Area.audio)),
          if (_fits('3D models')) _doc(w, DocRef.models),
          _group('Database', Icons.storage_outlined),
          if (_open('Database'))
            for (final t in kTables)
              if (_fits(t.label))
                _doc(w, DocRef.table(t.key),
                    indent: 16, changed: p.hasOwnTable(t.key), trouble: _worst(w, (f) => f.spot.area == Area.tables && f.spot.list == t.key)),
        ])),
      ),
    ]);
  }

  Widget _group(String name, IconData icon, {int? count, Widget? action}) => ListRow(
        name,
        icon: icon,
        detail: count == null ? '' : '$count',
        open: _open(name),
        onToggle: () => _toggle(name),
        onTap: () => _toggle(name),
        trailing: action,
      );

  Widget _doc(Workspace w, DocRef ref, {double indent = 0, int trouble = 0, bool changed = false, int count = 0, List<MenuEntry?> Function()? menu}) => ListRow(
        w.titleOf(ref),
        key: w.active == ref ? _line : null,
        icon: Documents.iconOf(ref),
        indent: indent,
        detail: count == 0 ? '' : '$count custom',
        selected: w.active == ref,
        onTap: () => w.open(ref),
        menu: menu,
        trailing: Row(mainAxisSize: MainAxisSize.min, children: [
          if (changed)
            const Tooltip(message: 'Differs from the original', child: Padding(padding: EdgeInsets.all(4), child: Icon(Icons.circle, size: 6, color: Tone.leafText))),
          ProblemMark(trouble),
        ]),
      );

  List<MenuEntry?> _missionMenu(Json m) {
    final p = context.project;
    final level = intOf(m['level']);
    return [
      MenuEntry('Open', icon: Icons.map_outlined, run: () => context.workspace.open(DocRef.mission(level))),
      if (!m.containsKey('second_map_of')) ...[
        MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: () => p.copyMission(p.file, m)),
        MenuEntry('Add a second map', icon: Icons.add_to_photos_outlined, run: () => newMission(context, secondOf: level)),
        MenuEntry('New campaign from this mission', icon: Icons.drive_file_move_outline, run: () => missionAsCampaign(context, m)),
      ],
      null,
      MenuEntry('Delete', icon: Icons.delete_outline, run: () => deleteMission(context, m)),
    ];
  }

  static int _worst(Workspace w, bool Function(Finding f) within) {
    var worst = 0;
    for (final f in w.problems.where(within)) {
      if (f.error) return 2;
      if (!w.isOriginals(f)) worst = 1;
    }
    return worst;
  }
}
