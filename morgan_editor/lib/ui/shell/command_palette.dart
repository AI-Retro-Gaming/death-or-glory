import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/audio.dart';
import '../../models/book_edits.dart';
import '../../models/event_words.dart';
import '../../models/table_records.dart';
import '../database/database_page.dart';
import '../fields.dart';
import '../pictures.dart';
import '../pictures/picture_browser.dart';
import '../theme.dart';
import 'documents.dart';

/// A line of the search: what it is, where it belongs, and what happens when it is chosen.
class Hit {
  final String label;
  final String detail;
  final IconData? icon;

  /// Shown in place of the icon.
  final Cut Function()? picture;

  /// Other names it is found by.
  final String also;
  final VoidCallback run;
  Hit(this.label, this.detail, this.run, {this.icon, this.picture, this.also = ''});

  late final String _all = '$label $detail $also'.toLowerCase();

  /// Every word must occur.
  bool fits(String text) => text.toLowerCase().split(' ').every(_all.contains);
}

/// The words of a key, "Ctrl+S".
String keyLabel(SingleActivator k) => [
      if (k.control) 'Ctrl',
      if (k.alt) 'Alt',
      if (k.shift) 'Shift',
      switch (k.trigger) {
        LogicalKeyboardKey.delete => 'Del',
        LogicalKeyboardKey.escape => 'Esc',
        LogicalKeyboardKey.equal => '+',
        LogicalKeyboardKey.minus => '-',
        LogicalKeyboardKey.arrowLeft => 'Left',
        LogicalKeyboardKey.arrowRight => 'Right',
        _ => k.trigger.keyLabel,
      },
    ].join('+');

/// Every command that can be used now.
List<Hit> commandHits(List<Command> commands) => [
      for (final c in commands)
        if (c.run != null && c.menu.isNotEmpty)
          Hit(c.label, [c.menu, if (c.key != null) keyLabel(c.key!)].join('   '), c.run!, icon: c.icon),
    ];

/// Everything of the open campaign that can be gone to.
List<Hit> placeHits(Workspace w) {
  final p = w.project;
  Hit doc(DocRef ref, String detail) => Hit(w.titleOf(ref), detail, () => w.open(ref), icon: Documents.iconOf(ref));
  // Names are German; their English form finds them, too.
  Hit spot(String label, String detail, IconData icon, Spot s, {String? name}) =>
      Hit(label, detail, () => w.goTo(s), icon: icon, also: name == null ? '' : p.english(name));
  Hit picture(PictureId id, bool own) {
    final (name, label) = (pictureName(p, id), id.label);
    final kind = own ? 'Custom picture' : 'Picture';
    return Hit(name == id.name ? label : name, name == id.name ? kind : '$kind, $label', () => w.goTo(Spot(Area.pictures, key: '$id')),
        picture: () => w.assets.cut(id, id.kind == PictureKind.spell ? 1 : 0), also: '$label $id');
  }

  return [
    doc(DocRef.campaign, 'Campaign'),
    for (final m in p.file.missions) doc(DocRef.mission(intOf(m['level'])), 'Mission'),
    for (final t in kTables) doc(DocRef.table(t.key), 'Database'),
    doc(DocRef.loot, 'Items'),
    doc(DocRef.dialogues, 'Texts'),
    doc(DocRef.pictures, 'Pictures'),
    doc(DocRef.audio, 'Music'),
    doc(DocRef.models, 'Figures, spells, lands'),
    for (final m in p.file.missions) ...[
      for (final (i, l) in listOf(m['army']).indexed)
        if (l is Json) spot('${l['name']}', 'Leader, ${p.missionLabel(m)}', Icons.person_outline, Spot(Area.army, level: intOf(m['level']), list: 'army', index: i), name: '${l['name']}'),
      for (final (i, e) in listOf(m['events']).indexed)
        spot('${e['name'] ?? e['id']}: ${describe(p, mapOf(e['if']))}', 'Event, ${p.missionLabel(m)}', Icons.bolt,
            Spot(Area.events, level: intOf(m['level']), list: 'events', index: i)),
    ],
    for (final kind in AudioKind.values)
      for (final id in p.audioIds(kind))
        spot(p.audioName(id), kind == AudioKind.music ? 'Music' : 'Sound', kind == AudioKind.music ? Icons.library_music_outlined : Icons.graphic_eq, Spot(Area.audio, key: id)),
    for (final t in kTables)
      for (final i in p.recordNumbers(t.key)) spot(t.nameOf(p, i), t.label, t.icon, Spot(Area.tables, list: t.key, index: i), name: t.nameOf(p, i)),
    for (final key in p.dialogueKeys) spot(p.dialogueLabel(key), 'Dialogue', Icons.chat_bubble_outline, Spot(Area.dialogues, list: 'dialogues', key: key)),
    for (final MapEntry(:key, :value) in mapOf(p.doc['books']).entries) ...[
      spot(w.titleOf(DocRef.book(key)), 'Book', Icons.auto_stories_outlined, Spot(Area.books, key: key), name: '${value['title']}'),
      for (final (i, c) in listOf(value['chapters']).cast<Json>().indexed)
        spot(BookEdits.chapterLabel(c, i), 'Chapter, ${value['title']}', Icons.article_outlined, Spot(Area.books, key: key, index: i)),
    ],
    for (final own in const [true, false])
      for (final s in kShelves)
        for (final id in idsOf(p, s.kind, s.group))
          if (p.hasPicture(id) == own) picture(id, own),
  ];
}

/// Opens the search over [hits]; the chosen one runs once it has closed.
Future<void> searchFor(BuildContext context, List<Hit> hits, String hint) async {
  final chosen = await showDialog<Hit>(
    context: context,
    barrierColor: const Color(0x66000000),
    builder: (context) => Align(
      alignment: const Alignment(0, -0.7),
      child: Material(
        color: Tone.bar,
        elevation: 12,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(6), side: const BorderSide(color: Tone.line)),
        clipBehavior: Clip.antiAlias,
        child: SizedBox(width: 640, child: _Search(hits: hits, hint: hint)),
      ),
    ),
  );
  chosen?.run();
}

class _Search extends StatefulWidget {
  final List<Hit> hits;
  final String hint;
  const _Search({required this.hits, required this.hint});

  @override
  State<_Search> createState() => _SearchState();
}

class _SearchState extends State<_Search> {
  static const double _row = 28;
  static const int _rows = 14;
  final _scroll = ScrollController();
  late List<Hit> _found = widget.hits;
  int _marked = 0;

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  /// Hits whose name starts with the text come first.
  void _look(String text) => setState(() {
        final words = text.toLowerCase().split(' ').where((w) => w.isNotEmpty).toList();
        int rank(Hit h) {
          final label = h.label.toLowerCase();
          return words.isEmpty || label.startsWith(words.first) ? 0 : (label.contains(words.first) ? 1 : 2);
        }

        final fits = [for (final h in widget.hits) if (h.fits(text)) h];
        _found = [for (final r in const [0, 1, 2]) ...fits.where((h) => rank(h) == r)];
        _marked = 0;
        if (_scroll.hasClients) _scroll.jumpTo(0);
      });

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent || _found.isEmpty) return KeyEventResult.ignored;
    final by = switch (e.logicalKey) {
      LogicalKeyboardKey.arrowDown => 1,
      LogicalKeyboardKey.arrowUp => -1,
      LogicalKeyboardKey.pageDown => _rows - 1,
      LogicalKeyboardKey.pageUp => 1 - _rows,
      _ => 0,
    };
    if (by == 0) return KeyEventResult.ignored;
    setState(() => _marked = (_marked + by).clamp(0, _found.length - 1));
    final top = _marked * _row;
    if (top < _scroll.offset) _scroll.jumpTo(top);
    if (top + _row > _scroll.offset + _rows * _row) _scroll.jumpTo(top + _row - _rows * _row);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) => Focus(
        onKeyEvent: _key,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Padding(
            padding: const EdgeInsets.all(8),
            child: TextField(
              autofocus: true,
              style: Type.body.copyWith(fontSize: 14),
              decoration: InputDecoration(hintText: widget.hint, prefixIcon: const Icon(Icons.search, size: 16)),
              onChanged: _look,
              onSubmitted: (_) => _found.isEmpty ? null : Navigator.pop(context, _found[_marked]),
            ),
          ),
          SizedBox(
            height: _rows * _row,
            child: _found.isEmpty ? const Center(child: Text('Nothing found', style: Type.label)) : ListView.builder(
              controller: _scroll,
              itemExtent: _row,
              itemCount: _found.length,
              itemBuilder: (context, i) {
                final h = _found[i];
                return InkWell(
                  onTap: () => Navigator.pop(context, h),
                  child: Container(
                    color: i == _marked ? Tone.chosen : null,
                    padding: const EdgeInsets.symmetric(horizontal: 12),
                    child: Row(children: [
                      SizedBox(width: 22, child: Center(child: h.picture == null ? Icon(h.icon ?? Icons.chevron_right, size: 15, color: Tone.quiet) : CutBox(h.picture!(), size: 22))),
                      const SizedBox(width: 10),
                      Expanded(child: Text(h.label, style: Type.body, overflow: TextOverflow.ellipsis)),
                      const SizedBox(width: 12),
                      ConstrainedBox(constraints: const BoxConstraints(maxWidth: 220), child: Text(h.detail, style: Type.small, overflow: TextOverflow.ellipsis)),
                    ]),
                  ),
                );
              },
            ),
          ),
        ]),
      );
}
