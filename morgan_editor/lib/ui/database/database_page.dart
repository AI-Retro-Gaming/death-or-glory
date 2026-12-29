import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/table_records.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import '../view3d/models_page.dart';
import 'database_forms.dart';
import 'database_grid.dart';
import 'reset_dialog.dart';
import 'spell_form.dart';

/// A column of a table: what it shows, and the number it edits. [field] can lead into the record ("foot/cost").
class DbColumn {
  final String label;
  final String field;
  final double width;
  final int min;
  final int max;
  final String? help;

  /// Words instead of the value of the field; such a column is edited at the right.
  final String Function(StudioProject p, Json r)? words;
  const DbColumn(this.label, this.field, {this.width = 52, this.min = 0, this.max = 99, this.help, this.words});

  Object? of(StudioProject p, Object? r) => r is! Json ? null : (words != null ? words!(p, r) : partOf(r, field));
}

/// A table of the campaign as the database shows it.
class DbTable {
  final String key;
  final String label;
  final IconData icon;

  /// Key of the list in a table that has several.
  final String? inner;
  final String nameField;
  final String help;
  final List<DbColumn> columns;
  final Cut Function(GameAssets assets, Json r, int index)? picture;
  /// Leads to the 3D form of a record.
  final In3D Function(Json r, int index)? in3D;
  final Widget Function(Rec rec, int index) form;
  const DbTable(this.key, this.label, this.icon, {this.inner, this.nameField = 'name', required this.help, required this.columns, this.picture, this.in3D, required this.form});

  static DbTable of(String key) => kTables.firstWhere((t) => t.key == key, orElse: () => kTables.first);

  String nameOf(StudioProject p, int i) => '${mapOf(recordsOf(key, p.table(key)).elementAtOrNull(i))[nameField] ?? ''}';
}

String _moves(int type) => kMoveTypes.where((m) => m.$1 == type).firstOrNull?.$2 ?? '$type';
String _spells(StudioProject p, Json r) {
  final mask = maskOf(r['spell_mask_hex']);
  return [for (var i = 0; i < p.spells.length && i < kSpellCount; i++) if (spellSt(mask, i) > 0) '${p.spells[i]['name']} ${spellSt(mask, i)}'].join(', ');
}

/// The first place that uses a record, and how many more do.
String _where(StudioProject p, String table, Json r) {
  final uses = p.usesOfRecord(table, recordsOf(table, p.table(table)).indexOf(r));
  return uses.isEmpty ? 'nowhere' : '${uses.first.text}${uses.length > 1 ? ', and ${uses.length - 1} more' : ''}';
}

String _cost(Object? cost) => intOf(cost) >= kImpassable ? 'closed' : (intOf(cost) / 256).toStringAsFixed(1);

final List<DbTable> kTables = [
  DbTable('start_armies', 'Heroes', Icons.shield_outlined,
      inner: 'leaders',
      help: 'How the heroes of the player start',
      picture: (a, r, i) => a.figure(i < 6 ? 'ol' : 'el', intOf(r['portrait_id'], 100) - 100),
      in3D: (r, i) => In3D.figure(PictureId.figure(i < 6 ? 'ol' : 'el', intOf(r['portrait_id'], 100) - 100)),
      columns: [
        DbColumn('Title', '', width: 120, words: (p, r) => '${r['title'] ?? ''}'),
        const DbColumn('Rank', 'rank', max: 3),
        const DbColumn('AP', 'ap', help: 'Attack'),
        const DbColumn('VP', 'vp', help: 'Defence'),
        const DbColumn('BW', 'bw', max: 20, help: 'Movement'),
        const DbColumn('A+', 'a_plus', max: 20),
        const DbColumn('V+', 'v_plus', max: 20),
        const DbColumn('MV', 'mv', max: 9),
        const DbColumn('MP', 'mp'),
        const DbColumn('MP max', 'max_mp'),
        const DbColumn('Command', 'bb_or_ai', max: 20, width: 64),
        const DbColumn('Points', 'xp_threshold', max: 99999, width: 58),
        DbColumn('Spells', '', width: 200, words: _spells),
      ],
      form: (rec, i) => LeaderForm(rec, hero: kHeroKeys[i])),
  DbTable('classes', 'Classes', Icons.military_tech_outlined,
      nameField: 'title',
      help: 'What heroes become by a promotion',
      picture: (a, r, i) => a.figure('ol', intOf(r['portrait_id'], 100) - 100),
      in3D: (r, i) => In3D.figure(PictureId.figure('ol', intOf(r['portrait_id'], 100) - 100)),
      columns: [
        const DbColumn('Rank', 'rank', min: 1, max: 3),
        const DbColumn('AP', 'ap'),
        const DbColumn('VP', 'vp'),
        const DbColumn('BW', 'bw', max: 20),
        const DbColumn('A+', 'a_plus', max: 20),
        const DbColumn('V+', 'v_plus', max: 20),
        const DbColumn('MV', 'mv', max: 9),
        const DbColumn('MP', 'mp'),
        const DbColumn('MP max', 'max_mp'),
        const DbColumn('Command', 'bb', max: 20, width: 64),
        const DbColumn('Points', 'xp_threshold', max: 99999, width: 58),
        DbColumn('Leads to', '', width: 220, words: (p, r) => listOf(r['next_classes']).map((c) => '${p.classes.elementAtOrNull(intOf(c))?['title'] ?? c}').join(', ')),
        DbColumn('Spells', '', width: 200, words: _spells),
      ],
      form: ClassForm.new),
  DbTable('recruit_units', 'Units', Icons.groups_outlined,
      help: 'What heroes buy before a mission',
      picture: (a, r, i) => a.figure('oa', intOf(r['sprite_id'])),
      in3D: (r, i) => In3D.figure(PictureId.figure('oa', intOf(r['sprite_id']))),
      columns: [
        const DbColumn('Price', 'gold_cost', max: 9999, width: 58),
        const DbColumn('AP', 'ap'),
        const DbColumn('VP', 'vp'),
        const DbColumn('BW', 'bw', max: 20),
        DbColumn('Moves', '', width: 110, words: (p, r) => _moves(intOf(r['move_combat_type']))),
        DbColumn('Fights', '', width: 260, words: (p, r) => fightingOf(p, 'oa', intOf(r['sprite_id']))),
      ],
      form: (rec, i) => UnitForm(rec)),
  DbTable('items', 'Items', Icons.diamond_outlined,
      help: 'What heroes find and carry',
      picture: (a, r, i) => a.itemIcon(intOf(r['icon'], i)),
      columns: [
        const DbColumn('AP', 'ap_bonus', min: -50, max: 50),
        const DbColumn('VP', 'vp_bonus', min: -50, max: 50),
        DbColumn('Magic', '', width: 240, words: (p, r) => ItemForm.magicOf(r)),
        DbColumn('Found', '', width: 300, words: (p, r) => _where(p, 'items', r)),
      ],
      form: ItemForm.new),
  DbTable('spells', 'Spells', Icons.auto_fix_high,
      inner: 'spells',
      help: 'What heroes, classes and leaders can cast',
      picture: (a, r, i) => a.spellFrame(intOf(r['anim_id']), 1),
      in3D: (r, i) => In3D.spell(i),
      columns: [
        DbColumn('Effect', '', width: 220, words: (p, r) => kEffects.where((e) => e.$1 == r['effect_type']).firstOrNull?.$2 ?? ''),
        DbColumn('Target', '', width: 130, words: (p, r) => kTargetModes.where((e) => e.$1 == r['target_mode']).firstOrNull?.$2 ?? ''),
        DbColumn('MP', '', width: 90, words: (p, r) => [for (final (i, l) in listOf(r['levels']).indexed) if (l != null) listOf(r['mp_cost']).elementAtOrNull(i)].join(' / ')),
        DbColumn('Values', '', width: 200, words: (p, r) => [for (final l in listOf(r['levels'])) if (l != null) listOf(l['ring_values']).take(intOf(l['radius'], 1)).join(' ')].join(' | ')),
      ],
      form: (rec, i) => SpellForm(rec)),
  DbTable('tile_table', 'Terrain', Icons.terrain_outlined,
      help: 'How tiles are walked on, and what they are worth in a fight. Costs are in steps.',
      picture: (a, r, i) => a.ground(intOf(r['ground'])),
      columns: [
        for (final (key, label) in const [('foot', 'Foot'), ('mounted', 'Mounted'), ('hover', 'Hover'), ('flier', 'Flying'), ('aquatic', 'Aquatic')]) ...[
          DbColumn(label, '', width: 64, help: '$label: cost in steps', words: (p, r) => _cost(mapOf(r[key])['cost'])),
          DbColumn('+', '$key/bonus', width: 40, min: -50, max: 50, help: '$label: bonus in a fight'),
        ],
      ],
      form: (rec, i) => TerrainForm(rec)),
  DbTable('enemy_equipment_names', 'Enemy equipment', Icons.hardware_outlined,
      help: 'What the leaders of the other side hold in their hands: it adds to their AP and VP',
      columns: [
        const DbColumn('AP', 'ap', min: -20, max: 50, help: 'Attack'),
        const DbColumn('VP', 'vp', min: -20, max: 50, help: 'Defence'),
        DbColumn('Carried by', '', width: 340, words: (p, r) => _where(p, 'enemy_equipment_names', r)),
      ],
      form: (rec, i) => EquipmentForm(rec)),
];

/// A table as it is open: the chosen record, filter and order.
class DbState extends DocState {
  final Workspace workspace;
  final DbTable table;
  int _selected = 0;
  String filter = '';

  /// Column the rows are sorted by: -2 the number, -1 the name.
  int sort = -2;
  bool down = false;
  final ScrollController scroll = ScrollController();

  /// How far the columns behind the name are moved to the left.
  final ScrollController across = ScrollController();

  /// The column whose number of the chosen record is being typed, null while the record as a whole is chosen.
  int? column;

  /// The cell at the other corner of a marked block, by the number of its record and its column.
  (int, int)? corner;

  /// What stands in the cell is no value for it: it waits there for a better one.
  bool wrong = false;

  /// The campaign before the last step and the number in the cell, as they were when its typing began.
  (Json?, Object?) _began = (null, null);

  /// The order the rows had when the typing began: a row does not run away from the number that sorts it.
  List<int>? _order;

  DbState(this.workspace, this.table);

  StudioProject get p => workspace.project;

  /// The chosen record while the filter lets it be seen: what is out of sight is neither shown nor changed.
  int? get chosen => shown.contains(selected) ? selected : null;

  /// The record that was chosen last; the first one when it is gone.
  int get selected {
    final there = p.recordNumbers(table.key);
    return there.contains(_selected) ? _selected : (_selected >= there.length ? there.last : there.first);
  }

  void update(VoidCallback change) {
    change();
    refresh();
  }

  /// Counts how often the filter was taken away, for its field to start anew.
  int unfiltered = 0;

  void select(int i) => update(() {
        _selected = i;
        _leave();
      });

  void _leave() {
    column = null;
    corner = null;
    wrong = false;
    _order = null;
  }

  void sortBy(int column) => update(() {
        down = sort == column && !down;
        sort = column;
        _leave();
      });

  void search(String text) => update(() {
        filter = text;
        _leave();
      });

  // ---------------------------------------------------------------- cells

  /// The columns with a number that can be typed.
  late final List<int> numbers = [for (final (i, c) in table.columns.indexed) if (c.words == null) i];

  /// Puts the keyboard into a cell. With [extend] the block from the cell that is edited to this one is marked.
  void edit(int record, int col, {bool extend = false}) {
    if (extend && column != null) return update(() => corner = (record, col) == (selected, column) ? null : (record, col));
    p.endMerge();
    final order = shown;
    update(() {
      _selected = record;
      _leave();
      column = col;
      _order = order;
      _began = (p.file.before, _number);
    });
    showRow(record);
  }

  /// The cell [across] columns and [down] rows further; behind the last number of a row the next one begins. In a cell
  /// with something wrong it stays.
  void step(int across, int down) {
    final now = column;
    if (now == null || wrong) return;
    final rows = shown;
    var at = numbers.indexOf(now) + across;
    var row = rows.indexOf(selected) + down;
    if (at < 0 || at >= numbers.length) {
      row += across;
      at = (at + numbers.length) % numbers.length;
    }
    if (row >= 0 && row < rows.length) edit(rows[row], numbers[at]);
  }

  Object? get _number {
    final (rec, field) = cell(selected, column!);
    return rec[field];
  }

  /// The record as a whole again; a number that is being typed is dropped.
  void leaveCell() {
    p.endMerge();
    final (before, number) = _began;
    if (column != null && !identical(p.file.before, before) && _number != number) p.undo();
    update(_leave);
    workspace.focus.requestFocus();
  }

  /// The records and columns of the marked block, or of the one cell.
  (List<int>, List<int>) get block {
    final (record, col) = corner ?? (selected, column ?? numbers.first);
    List<int> between(List<int> all, int a, int b) {
      final (i, k) = (all.indexOf(a), all.indexOf(b));
      return i < 0 || k < 0 ? [a] : all.sublist(i < k ? i : k, (i < k ? k : i) + 1);
    }

    return (between(shown, selected, record), between(numbers, column ?? numbers.first, col));
  }

  bool inBlock(int record, int col) => corner != null && block.$1.contains(record) && block.$2.contains(col);

  /// The record that holds the number of a cell, and the name it has there.
  (Rec, String) cell(int record, int col) {
    final steps = table.columns[col].field.split('/');
    final rec = Rec.table(p, table.key, record, inner: table.inner);
    return (steps.length == 1 ? rec : rec.part(steps.sublist(0, steps.length - 1).join('/')), steps.last);
  }

  /// The marked numbers as a spreadsheet takes them.
  String copied() {
    final (records, columns) = block;
    final all = recordsOf(table.key, p.table(table.key));
    return [for (final i in records) [for (final c in columns) '${table.columns[c].of(p, all[i]) ?? 0}'].join('\t')].join('\n');
  }

  /// Puts numbers, as a spreadsheet copies them, into the cells from the chosen one on, as one step. Returns what is
  /// wrong with them, one line each; nothing is changed then. An empty cell leaves the number as it is.
  List<String> pasteNumbers(String text) {
    final lines = [for (final line in text.trimRight().split(RegExp(r'\r\n|\r|\n'))) line.split('\t')];
    final (records, columns) = block;
    final rows = shown.sublist(shown.indexOf(records.first));
    final cols = numbers.sublist(numbers.indexOf(columns.first));
    final wide = lines.fold(0, (w, l) => l.length > w ? l.length : w);
    final wrong = <String>[
      if (lines.length > rows.length) '${lines.length} rows are too many: from here on there are ${rows.length}',
      if (wide > cols.length) '$wide columns are too many: from here on there are ${cols.length} with numbers',
    ];
    final values = <(int, int, int)>[];
    if (wrong.isEmpty) {
      for (final (y, line) in lines.indexed) {
        for (final (x, cell) in line.indexed) {
          if (cell.trim().isEmpty) continue;
          final c = table.columns[cols[x]];
          final v = int.tryParse(cell.trim());
          if (v == null || v < c.min || v > c.max) {
            wrong.add('${table.nameOf(p, rows[y])}, ${c.label}: "${cell.trim()}" is ${v == null ? 'no whole number' : 'not between ${c.min} and ${c.max}'}');
          } else {
            values.add((rows[y], cols[x], v));
          }
        }
      }
    }
    if (wrong.isNotEmpty || values.isEmpty) return wrong.isEmpty ? ['There is no number in it'] : wrong;
    p.edit(() {
      for (final (record, col, v) in values) {
        final (rec, field) = cell(record, col);
        rec.set(field, v);
      }
    }, rebuild: true, name: values.length == 1 ? 'Paste a number' : 'Paste ${values.length} numbers');
    update(() {
      _selected = rows.first;
      column = cols.first;
      _began = (p.file.before, _number);
      corner = lines.length * wide > 1 ? (rows[lines.length - 1], cols[wide - 1]) : null;
    });
    return const [];
  }

  // ----------------------------------------------------------------- rows

  /// Selects a record and brings its row into sight; a filter that hides it goes.
  void reveal(int i) {
    if (!shown.contains(i)) {
      filter = '';
      unfiltered++;
    }
    select(i);
    showRow(i);
  }

  /// Brings the row of a record into sight, and the cell that is edited.
  void showRow(int i) {
    // The table may be shown only with the next frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      if (column != null && across.hasClients) {
        final left = [for (final c in table.columns.take(column!)) c.width].fold(0.0, (a, b) => a + b);
        final room = across.position.viewportDimension - DatabaseGrid.frozen;
        if (across.offset > left) across.jumpTo(left);
        if (across.offset < left + table.columns[column!].width - room) across.jumpTo(left + table.columns[column!].width - room);
      }
      final (top, view) = (shown.indexOf(i) * DatabaseGrid.row, scroll.position.viewportDimension);
      // One row more stays in sight on either side.
      final low = top - DatabaseGrid.row;
      final high = top + 2 * DatabaseGrid.row - view;
      if (scroll.offset > low) scroll.jumpTo(low < 0 ? 0 : low);
      if (scroll.offset < high) scroll.jumpTo(high < scroll.position.maxScrollExtent ? high : scroll.position.maxScrollExtent);
    });
  }

  /// The numbers of the records in the order they are shown.
  List<int> get shown {
    if (_order case final order? when order.every(p.recordNumbers(table.key).toSet().contains)) return order;
    final records = recordsOf(table.key, p.table(table.key));
    final words = filter.toLowerCase();
    final out = [for (final i in p.recordNumbers(table.key)) if (table.nameOf(p, i).toLowerCase().contains(words)) i];
    if (sort == -2) return down ? out.reversed.toList() : out;
    Object value(int i) => sort < 0 ? table.nameOf(p, i) : table.columns[sort].of(p, records[i]) ?? 0;
    int compare(int a, int b) {
      final (x, y) = (value(a), value(b));
      final c = x is num && y is num ? x.compareTo(y) : '$x'.compareTo('$y');
      return c == 0 ? a.compareTo(b) : c;
    }

    return out..sort((a, b) => down ? compare(b, a) : compare(a, b));
  }

  /// "hero", "item", for buttons.
  String get kind => TableRecords.nameOfKind(table.key);

  bool get canAdd => p.canAddRecord(table.key);

  void add() => reveal(p.addRecord(table.key));

  void duplicate() => reveal(p.addRecord(table.key, like: chosen!));

  bool get canDelete => chosen != null && p.isAdded(table.key, chosen!);

  /// Removes the chosen record, or says why it has to stay.
  Future<void> delete(BuildContext context) async {
    final name = table.nameOf(p, selected);
    if (!canDelete) {
      return tell(context, 'This $kind cannot be deleted',
          '"$name" is one of the original\'s records, and the game knows those by their numbers. Change it as you like, or leave it unused: the player only meets what a mission, hero or class names.');
    }
    final uses = p.usesOfRecord(table.key, selected);
    if (uses.isNotEmpty) {
      return tell(context, '"$name" is still used', '${uses.take(12).map((u) => u.text).join('\n')}${uses.length > 12 ? '\nand ${uses.length - 12} more' : ''}\n\nTake it out there first.');
    }
    p.removeRecord(table.key, selected);
    refresh();
  }

  bool get isOwn => chosen != null && p.isOwnRecord(table.key, chosen!);

  @override
  List<Command> commands(BuildContext context) => [
        Command('Edit', 'New $kind', canAdd ? add : null, icon: Icons.add, key: const SingleActivator(LogicalKeyboardKey.enter, control: true), group: 2),
        Command('Edit', 'Duplicate $kind', canAdd && chosen != null ? duplicate : null,
            icon: Icons.control_point_duplicate, key: const SingleActivator(LogicalKeyboardKey.keyD, control: true), group: 2),
        Command('Edit', 'Reset $kind to the original', isOwn && p.originalRecord(table.key, selected) != null ? () => p.resetRecord(table.key, selected) : null,
            icon: Icons.settings_backup_restore, group: 2),
        Command('Edit', 'Delete $kind', chosen == null ? null : () => delete(context), icon: Icons.delete_outline, key: const SingleActivator(LogicalKeyboardKey.delete), group: 2),
        for (final (key, by) in const [(LogicalKeyboardKey.arrowDown, 1), (LogicalKeyboardKey.arrowUp, -1)])
          Command('', 'Next record', () {
            final rows = shown;
            if (rows.isNotEmpty) reveal(rows[chosen == null ? 0 : (rows.indexOf(selected) + by).clamp(0, rows.length - 1)]);
          }, key: SingleActivator(key)),
        if (numbers.isNotEmpty) Command('Edit', 'Edit the numbers of the $kind', chosen == null ? null : () => edit(selected, numbers.first), key: const SingleActivator(LogicalKeyboardKey.enter), group: 2),
      ];

  @override
  void dispose() {
    scroll.dispose();
    across.dispose();
    super.dispose();
  }
}

List<Widget> databaseToolbar(BuildContext context, DbState state) {
  final p = context.project;
  final t = state.table;
  final own = p.hasOwnTable(t.key);
  final numbers = p.recordNumbers(t.key);
  final added = numbers.where((i) => p.isAdded(t.key, i)).length;
  final changed = numbers.where((i) => p.isOwnRecord(t.key, i)).length - added;
  return [
    AddButton('New ${state.kind}', onPressed: state.canAdd ? state.add : null),
    AddButton('Duplicate', icon: Icons.control_point_duplicate, onPressed: state.canAdd && state.chosen != null ? state.duplicate : null),
    QuietButton('Delete', Icons.delete_outline, state.chosen == null ? null : state.delete),
    const ToolGap(),
    SizedBox(
      width: 170,
      child: TextFormField(
        key: ValueKey((t.key, state.unfiltered)),
        initialValue: state.filter,
        style: Type.body,
        decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Filter'),
        onChanged: state.search,
      ),
    ),
    const Spacer(),
    Text(['${numbers.length}${state.canAdd ? '' : ', the most there can be'}', if (added > 0) '$added added', if (changed > 0) '$changed changed'].join(', '), style: Type.small),
    if (own)
      QuietButton('Reset table', Icons.settings_backup_restore, (_) => resetTable(context, t)),
  ];
}

class DatabaseInspector extends StatelessWidget {
  final DbState state;
  const DatabaseInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final t = state.table;
    final i = state.chosen;
    if (i == null) return Nothing('The filter hides the ${state.kind} that was chosen');
    final own = p.isOwnRecord(t.key, i);
    final hasOriginal = !p.isAdded(t.key, i);
    final r = recordsOf(t.key, p.table(t.key))[i] as Json;
    return Column(key: ValueKey(i), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(
        t.nameOf(p, i),
        detail: own ? (hasOriginal ? 'Changed by this campaign' : 'Added by this campaign') : 'As in the original',
        leading: t.picture == null ? null : CutBox(t.picture!(context.assets, r, i), size: 32),
        actions: [
          if (t.in3D case final in3D? when hasOriginal) in3D(r, i),
          if (own && hasOriginal) IconAction(Icons.settings_backup_restore, 'Reset to the original', () => p.resetRecord(t.key, i), size: 15),
          IconAction(Icons.control_point_duplicate, 'Duplicate', state.canAdd ? state.duplicate : null, size: 15),
          if (state.canDelete) IconAction(Icons.delete_outline, 'Delete', () => state.delete(context), size: 15),
        ],
      ),
      Expanded(
        child: InspectorBody(children: [
          t.form(Rec.table(p, t.key, i, inner: t.inner), i),
          UsedBy(t.key, i),
        ]),
      ),
    ]);
  }
}

/// The places that use a record; a click leads there.
class UsedBy extends StatelessWidget {
  final String table;
  final int index;
  const UsedBy(this.table, this.index, {super.key});

  static const int _most = 14;

  @override
  Widget build(BuildContext context) {
    final uses = context.project.usesOfRecord(table, index);
    final words = switch (table) { 'items' => 'Where it is found', 'enemy_equipment_names' => 'Carried by', 'start_armies' => 'Appears in', _ => 'Used by' };
    return Section(words, summary: '${uses.length}', children: [
      if (uses.isEmpty) Note(table == 'items' ? 'Nowhere yet. Items & loot shows every chest, drop and reward.' : 'Nothing yet'),
      for (final u in uses.take(_most)) ListRow(u.text, icon: Icons.subdirectory_arrow_right, onTap: () => context.workspace.goTo(u.spot)),
      if (uses.length > _most) Note('and ${uses.length - _most} more'),
    ]);
  }
}
