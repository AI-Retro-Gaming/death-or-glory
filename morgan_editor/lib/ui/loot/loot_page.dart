import 'package:flutter/material.dart';
import '../../models/event_templates.dart';
import '../../models/loot.dart';
import '../../models/table_records.dart';
import '../fields.dart';
import '../leader_form.dart';
import '../mission/mission_state.dart';
import '../pictures.dart';
import '../rows.dart';
import '../shell/documents.dart';
import '../theme.dart';

/// What can be won, as it is open: the summary, or a list of one kind or item.
class LootState extends DocState {
  final Workspace workspace;
  bool summary = true;
  LootScenario scenario = LootScenario.most;
  LootKind? kind;
  int? item;
  bool _filled = true;
  final ScrollController scroll = ScrollController();

  LootState(this.workspace);

  /// Only leaders and missions that give something.
  bool get onlyFilled => _filled;

  void update(VoidCallback change) {
    change();
    refresh();
  }

  void toggleFilled(bool on) => update(() => _filled = on);

  bool shows(Loot l) =>
      (kind == null || l.kind == kind) &&
      (item == null || l.items.contains(item)) &&
      (!_filled || l.kind != LootKind.fall || l.items.isNotEmpty || l.allGold != 0 || l.allPoints != 0);

  /// Opens the list at a mission.
  void showMission(int level) {
    update(() {
      summary = false;
      kind = null;
      item = null;
    });
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!scroll.hasClients) return;
      var top = 0.0;
      for (final b in LootBody.blocksOf(this)) {
        if (b.mission != null && intOf(b.mission!['level']) == level) break;
        top += b.height;
      }
      scroll.jumpTo(top.clamp(0, scroll.position.maxScrollExtent));
    });
  }

  @override
  void dispose() {
    scroll.dispose();
    super.dispose();
  }
}

List<Widget> lootToolbar(BuildContext context, LootState state) => [
      Segments(
        options: [(#summary, 'Summary'), (null, 'Everything'), for (final k in LootKind.values) (k, k.label)],
        value: state.summary ? #summary : state.kind,
        onChanged: (v) => state.update(() {
          state.summary = v == #summary;
          state.kind = v is LootKind ? v : null;
        }),
      ),
      const SizedBox(width: 8),
      if (state.item != null && !state.summary)
        Tag('${context.project.items.elementAtOrNull(state.item!)?['name'] ?? state.item}', onRemove: () => state.update(() => state.item = null)),
      const Spacer(),
      AddButton('New item', onPressed: () => _newItem(context)),
    ];

void _newItem(BuildContext context) {
  final p = context.project;
  if (p.canAddRecord('items')) context.workspace.goTo(Spot(Area.tables, list: 'items', index: p.addRecord('items')));
}

/// The lines of a mission, or of what the campaign starts with.
class LootBlock {
  final String title;
  final Json? mission;
  final List<Loot> found;

  /// The lines: a [Loot], the group it begins, or null for the gold of the start.
  final List<Object?> lines;
  const LootBlock(this.title, this.found, this.lines, {this.mission});

  double get height => LootBody.head + lines.fold(0.0, (h, l) => h + (l is LootGroup ? LootBody.group : LootBody.row));
}

/// What can be won, by mission. Everything can be changed in its line; the mission whose lines are shown stays named
/// above them.
class LootBody extends StatelessWidget {
  final LootState state;
  const LootBody(this.state, {super.key});

  static const double head = 34;
  static const double group = 24;
  static const double row = 32;
  static const double _number = 62;
  static const double _ways = 62;

  static List<LootBlock> blocksOf(LootState state) {
    final p = state.workspace.project;
    final start = p.startLoot.where(state.shows).toList();
    List<Object?> grouped(List<Loot> found) => [
          for (final (i, l) in found.indexed) ...[if (i == 0 || found[i - 1].group != l.group) l.group, l],
        ];
    return [
      if (state.kind == null || state.kind == LootKind.start) LootBlock('At the start', start, [if (state.item == null) null, ...start]),
      if (state.kind != LootKind.start)
        for (final m in p.file.listed)
          for (final part in p.partsOf(m))
            if (p.lootOf(part).where(state.shows).toList() case final found when found.isNotEmpty || state.item == null)
              LootBlock(p.missionLabel(part), found, grouped(found), mission: part),
    ];
  }

  /// The names and the items share what the numbers leave.
  @override
  Widget build(BuildContext context) => state.summary
      ? LootSummary(state)
      : LayoutBuilder(builder: (context, room) => _table(context, ((room.maxWidth - 50 - 2 * _number - _ways) * 0.45).clamp(100, 210)));

  Widget _table(BuildContext context, double itemWidth) {
    final p = context.project;
    final blocks = blocksOf(state);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 28,
        padding: const EdgeInsets.only(left: 38, right: 12),
        decoration: const BoxDecoration(color: Tone.bar, border: Border(bottom: BorderSide(color: Tone.line))),
        child: Row(children: [
          for (final (label, width, help) in [
            ('Where', 0.0, ''),
            ('Item', itemWidth, 'What a hero can carry from then on'),
            ('Gold', _number, 'For a leader: what he brings himself'),
            ('Points', _number, 'For a leader: what he brings himself'),
            ('', _ways, ''),
          ])
            if (width == 0)
              Expanded(child: Text(label, style: Type.small))
            else
              SizedBox(width: width, child: Tooltip(message: help, child: Padding(padding: const EdgeInsets.only(left: 6), child: Text(label, style: Type.small)))),
        ]),
      ),
      Expanded(
        child: blocks.isEmpty
            ? const Nothing('Nothing of this kind')
            : CustomScrollView(
                key: const PageStorageKey('loot'),
                controller: state.scroll,
                slivers: [
                  for (final b in blocks)
                    SliverMainAxisGroup(slivers: [
                      PinnedHeaderSliver(child: _head(context, b)),
                      SliverList.builder(
                        itemCount: b.lines.length,
                        itemBuilder: (context, i) => switch (b.lines[i]) {
                          final Loot l => _line(context, l, itemWidth),
                          final LootGroup g => _group(g, b.found),
                          _ => _gold(p, itemWidth),
                        },
                      ),
                    ]),
                ],
              ),
      ),
    ]);
  }

  static String worthInWords(Worth w) =>
      [
        if (w.gold != 0) '${w.gold} gold',
        if (w.points != 0) '${w.points} points',
        if (w.items != 0) '${w.items} ${w.items == 1 ? 'item' : 'items'}',
      ].join(', ') +
      (w.more ? ' or more' : '');

  Widget _group(LootGroup g, List<Loot> found) {
    final never = g == LootGroup.never;
    return Tooltip(
      message: never ? 'No start and no event brings them, or the mission has ended before: they do not count' : '',
      child: Container(
        height: group,
        padding: const EdgeInsets.only(left: 12, right: 12, top: 5),
        child: Text.rich(
          TextSpan(text: g.label, children: [
            TextSpan(text: '   ${worthInWords(totalOf(found.where((l) => l.group == g)))}', style: const TextStyle(fontWeight: FontWeight.w400)),
          ]),
          style: Type.small.copyWith(fontWeight: FontWeight.w500, color: never ? Tone.warn : null),
        ),
      ),
    );
  }

  Widget _head(BuildContext context, LootBlock b) {
    final words = worthInWords(totalOf(b.found));
    return Container(
      height: head,
      padding: const EdgeInsets.only(left: 12, right: 12),
      decoration: const BoxDecoration(color: Tone.card, border: Border(bottom: BorderSide(color: Tone.line))),
      child: Row(spacing: 10, children: [
        Expanded(
          child: Tooltip(
            message: b.mission == null ? '' : 'What the player can win at most: with every enemy beaten, their units included, every chest and every event',
            child: Text.rich(
              TextSpan(text: b.title, children: [if (words.isNotEmpty) TextSpan(text: '   ${b.mission == null ? '' : 'Potential loot: '}$words', style: Type.small)]),
              style: Type.strong,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
        if (b.mission case final mission?) ...[
          AddButton('Chest', icon: Icons.inventory_2_outlined, onPressed: () => _place(context, mission)),
          AddButton('Treasure event', icon: Icons.bolt, onPressed: () => _event(context, mission)),
        ],
      ]),
    );
  }

  /// A chest needs its place: the map opens with it in hand.
  void _place(BuildContext context, Json mission) {
    final w = context.workspace;
    final level = intOf(mission['level']);
    w.open(DocRef.mission(level));
    w.missionAt(level).place('chest');
    say(context, 'Click on the map where the chest shall stand.');
  }

  void _event(BuildContext context, Json mission) {
    final w = context.workspace;
    final level = intOf(mission['level']);
    w.open(DocRef.mission(level));
    addFromTemplateTo(w.missionAt(level));
  }

  Widget _gold(StudioProject p, double itemWidth) => _row(
        itemWidth: itemWidth,
        picture: _icon(Icons.paid_outlined),
        name: 'Gold of the player',
        numbers: [NumberBox(Rec.campaign(p), 'starting_gold', 'Gold at the start', max: 999999, fallback: 300, bare: true), null],
      );

  Widget _line(BuildContext context, Loot l, double itemWidth) {
    final p = context.project;
    final rec = _recOf(p, l);
    final worth = l.kind == LootKind.fall ? rec.child('rewards') : rec;
    final (gold, points) = l.kind == LootKind.fall ? ('leader_gold', 'leader_xp') : ('gold', 'xp');
    return _row(
      itemWidth: itemWidth,
      picture: switch (l.kind) {
        LootKind.start => CutBox(context.assets.cut(p.heroFigure(kHeroKeys[l.spot.index!])), size: 20),
        LootKind.fall => CutBox(context.assets.cut(p.leaderFigure(l.record)), size: 20),
        LootKind.chest => _icon(Icons.inventory_2_outlined),
        LootKind.event => _icon(Icons.bolt),
        LootKind.reward => _icon(Icons.emoji_events_outlined),
      },
      name: l.name,
      detail: [l.detail, if (!l.counts) 'not in the sum: another way brings more', if (l.isSaved) 'only his units are in the sum: that he is saved brings more'].where((t) => t.isNotEmpty).join(', '),
      onOpen: () => context.workspace.goTo(l.spot),
      openTip: l.kind == LootKind.chest ? 'Show it on the map' : 'Open',
      onRemove: switch (l.kind) {
        LootKind.chest => () => Rec.ofMission(p, intOf(l.mission!['level'])).removeAt('chests', l.spot.index!, name: 'Delete chest'),
        LootKind.event => () => Rec.ofMission(p, intOf(l.mission!['level'])).at('events', l.spot.index!).removeAt('do', l.spot.action!, name: 'Delete treasure'),
        _ => null,
      },
      item: l.kind == LootKind.start
          ? Row(spacing: 4, children: [
              for (var i = 0; i < 3; i++)
                Expanded(
                  child: _ItemPick(
                    value: intOf(listOf(l.record['equip_slots']).elementAtOrNull(i)),
                    nothing: 0,
                    small: true,
                    tip: const ['Right hand', 'Left hand', 'Storage'][i],
                    onChanged: (v) => rec.set('equip_slots', <dynamic>[for (var k = 0; k < 3; k++) k == i ? v ?? 0 : intOf(listOf(rec['equip_slots']).elementAtOrNull(k))]),
                  ),
                ),
            ])
          : _ItemPick(value: rec[l.itemField] as int?, onChanged: (v) => rec.set(l.itemField, v)),
      numbers: l.hasNumbers
          ? [NumberBox(worth, gold, 'Gold', max: 99999, bare: true), NumberBox(worth, points, 'Points', max: 99999, bare: true)]
          : const [null, null],
    );
  }

  static Rec _recOf(StudioProject p, Loot l) {
    final s = l.spot;
    if (l.kind == LootKind.start) return Rec.table(p, 'start_armies', s.index!, inner: 'leaders');
    final m = Rec.ofMission(p, intOf(l.mission!['level']));
    return switch (l.kind) {
      LootKind.chest => m.at('chests', s.index!),
      LootKind.event => m.at('events', s.index!).at('do', s.action!),
      LootKind.fall => s.list == 'reserve' ? m.child('reserve', prune: false).child(s.key!, prune: false) : m.at('army', s.index!),
      _ => m,
    };
  }

  static Widget _icon(IconData icon) => SizedBox(width: 20, child: Icon(icon, size: 15, color: Tone.quiet));

  Widget _row({
    required double itemWidth,
    required Widget picture,
    required String name,
    String detail = '',
    Widget? item,
    required List<Widget?> numbers,
    VoidCallback? onOpen,
    String openTip = 'Open',
    VoidCallback? onRemove,
  }) =>
      Container(
        height: LootBody.row,
        padding: const EdgeInsets.only(left: 12, right: 12),
        decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222527)))),
        child: Row(children: [
          SizedBox(width: 26, child: Align(alignment: Alignment.centerLeft, child: picture)),
          Expanded(
            child: Text.rich(TextSpan(text: name, children: [if (detail.isNotEmpty) TextSpan(text: '   $detail', style: Type.small)]),
                style: Type.body, maxLines: 1, overflow: TextOverflow.ellipsis),
          ),
          SizedBox(width: itemWidth, child: item),
          for (final n in numbers) SizedBox(width: _number, child: n == null ? null : Padding(padding: const EdgeInsets.only(left: 6), child: n)),
          SizedBox(
            width: _ways,
            child: Row(mainAxisAlignment: MainAxisAlignment.end, children: [
              if (onOpen != null) IconAction(Icons.arrow_forward, openTip, onOpen, size: 14),
              if (onRemove != null) IconAction(Icons.close, 'Delete', onRemove, size: 14),
            ]),
          ),
        ]),
      );
}

/// The missions below each other: what the player can have by then, and what his army costs.
class LootSummary extends StatelessWidget {
  final LootState state;
  const LootSummary(this.state, {super.key});

  static const double _width = 78;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final scenario = state.scenario;
    final w = context.workspace;
    final all = p.economyAs(scenario, played: (m) => w.partiesOf(m).kept['played'] as Json?);
    final played = scenario == LootScenario.played;
    Widget cell(String text, {double width = _width, Color? color, String tip = '', bool strong = false}) => SizedBox(
          width: width,
          child: Tooltip(message: tip, child: Text(text, textAlign: TextAlign.right, style: (strong ? Type.strong : Type.body).copyWith(color: color), maxLines: 1)),
        );
    String number(int n, Worth of) => of.more ? '$n+' : '$n';
    String none(int n, Worth of) => n == 0 ? '-' : number(n, of);
    String again(Worth of) => of.more ? 'Or more: an event brings some of it again and again' : '';
    final heads = [
      ('Heroes', 58.0, 'Heroes who buy units, and the units they have room for'),
      ('Enemies', 72.0, 'Leaders and units that stand on the map or come later'),
      ('Gold', _width, 'What the mission brings'),
      ('Gold before', _width, played ? 'The gold of the party when it came here' : 'What the player has when the mission begins, if he spends nothing'),
      ('Full squads', 104.0, 'Every place filled: with the cheapest units the heroes can buy as they start, and with the dearest ones a promotion opens to them'),
      ('After recruitment', 104.0, 'The gold left after cheap full squads in ${played ? 'this mission' : 'every mission up to this one'}. Red: there is not enough'),
      ('Points', _width, 'What the mission brings, for all heroes together'),
      ('Points before', 84.0, 'What all heroes together have when the mission begins'),
      ('Items', 52.0, played ? 'Items the party had when it came here' : 'Items the mission brings'),
    ];
    final total = all.isEmpty || played ? null : all.last;
    final Worth end = (gold: 0, points: 0, items: 0, more: total != null && (total.before.more || total.here.more));
    return LayoutBuilder(
      builder: (context, room) => SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: SizedBox(
          width: room.maxWidth < 930 ? 930 : room.maxWidth,
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 6, 12, 6),
              child: Row(spacing: 12, children: [
                Segments(options: [for (final s in LootScenario.values) (s, s.label)], value: scenario, onChanged: (v) => state.update(() => state.scenario = v! as LootScenario)),
                Expanded(child: Text('${scenario.help} A click on a mission lists where it comes from.', style: Type.small, maxLines: 2)),
              ]),
            ),
            Container(
              height: 28,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: const BoxDecoration(color: Tone.bar, border: Border(bottom: BorderSide(color: Tone.line))),
              child: Row(children: [
                const Expanded(child: Text('Mission', style: Type.small)),
                for (final (label, width, help) in heads) SizedBox(width: width, child: Tooltip(message: help, child: Text(label, textAlign: TextAlign.right, style: Type.small))),
              ]),
            ),
            Expanded(
              child: all.isEmpty
                  ? const Nothing('The campaign has no mission yet')
                  : ListView(children: [
                      for (final e in all)
                        InkWell(
                          canRequestFocus: false,
                          onTap: () => state.showMission(intOf(e.mission['level'])),
                          child: Container(
                            height: LootBody.row,
                            padding: const EdgeInsets.symmetric(horizontal: 12),
                            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222527)))),
                            child: Row(children: [
                              Expanded(child: CutText(p.missionLabel(e.mission))),
                              cell('${e.heroes}', width: 58, tip: '${e.units} places for units'),
                              cell('${e.enemies} + ${e.enemyUnits}', width: 72),
                              cell(played ? '-' : none(e.here.gold, e.here), tip: again(e.here)),
                              cell(e.isKnown ? number(e.before.gold, e.before) : '-', color: Tone.quiet, tip: again(e.before)),
                              cell(e.units == 0 ? '-' : (e.cheapest == e.dearest ? '${e.cheapest}' : '${e.cheapest} to ${e.dearest}'), width: 104),
                              cell(e.isKnown ? number(e.balance, e.before) : '-', width: 104, tip: again(e.before), color: !e.isKnown ? null : (e.balance < 0 ? Tone.bad : Tone.leafText)),
                              cell(played ? '-' : none(e.here.points, e.here), tip: again(e.here)),
                              cell(e.isKnown ? number(e.before.points, e.before) : '-', width: 84, color: Tone.quiet, tip: again(e.before)),
                              cell(played ? (e.isKnown ? '${e.before.items}' : '-') : none(e.here.items, e.here), width: 52, tip: again(e.here)),
                            ]),
                          ),
                        ),
                      if (total != null)
                        Container(
                          height: LootBody.row,
                          padding: const EdgeInsets.symmetric(horizontal: 12),
                          color: Tone.card,
                          child: Row(children: [
                            const Expanded(child: Text('At the end of the campaign', style: Type.strong)),
                            const SizedBox(width: 58 + 72.0),
                            cell(number(all.fold(0, (n, e) => n + e.here.gold), end), strong: true, tip: again(end)),
                            cell(number(total.before.gold + total.here.gold, end), strong: true, tip: again(end)),
                            cell('${all.fold(0, (n, e) => n + e.cheapest)}', width: 104, strong: true, tip: 'Cheap full squads in every mission'),
                            cell(number(total.balance + total.here.gold, end), width: 104, strong: true, tip: again(end)),
                            cell(number(all.fold(0, (n, e) => n + e.here.points), end), strong: true, tip: again(end)),
                            cell(number(total.before.points + total.here.points, end), width: 84, strong: true, tip: again(end)),
                            cell(number(all.fold(0, (n, e) => n + e.here.items), end), width: 52, strong: true, tip: again(end)),
                          ]),
                        ),
                      if (played && all.skip(1).every((e) => !e.isKnown))
                        const Padding(padding: EdgeInsets.all(12), child: Note('No test play has gone on to another mission yet: win one, and the next one has the party that came out of it.')),
                    ]),
            ),
          ]),
        ),
      ),
    );
  }
}

/// The item of a line with its picture; the choice also makes a new one.
class _ItemPick extends StatelessWidget {
  final int? value;
  final ValueChanged<int?> onChanged;

  /// The number that means no item.
  final int? nothing;

  /// Only the picture, the name when the pointer rests on it.
  final bool small;
  final String tip;
  const _ItemPick({required this.value, required this.onChanged, this.nothing, this.small = false, this.tip = ''});

  static const _fresh = 'new';

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final n = value == nothing ? null : value;
    final item = n == null ? null : p.items.elementAtOrNull(n);
    final name = item == null ? (n == null ? 'Nothing' : 'No. $n is missing') : '${item['name']}';
    final icon = item == null ? null : CutBox(context.assets.itemIcon(intOf(item['icon'], n!)), size: 22);
    Future<void> choose(BuildContext face) async {
      final options = <(Object?, String)>[(null, 'Nothing'), ...itemOptions(p), (_fresh, 'A new item...')];
      final i = await pickFrom(face, options, now: options.indexWhere((o) => o.$1 == n));
      if (i == null) return;
      final chosen = options[i].$1;
      if (chosen != _fresh) return onChanged(chosen as int?);
      if (!context.mounted) return;
      final called = await askText(context, 'New item', action: 'Create');
      if (called == null || called.isEmpty) return;
      p.edit(() => onChanged(p.addRecord('items', name: called)), rebuild: true, name: 'Add item');
    }

    if (!small) return ChoiceFace(name, leading: icon, onPressed: choose);
    return Tooltip(
      message: '$tip: $name',
      child: Builder(
        builder: (face) => Material(
          color: Tone.field,
          borderRadius: BorderRadius.circular(4),
          child: InkWell(
            onTap: () => choose(face),
            child: SizedBox(height: Dense.row, child: Center(child: icon ?? const Icon(Icons.add, size: 13, color: Tone.faint))),
          ),
        ),
      ),
    );
  }
}

/// All items and how often they are found; a click shows only the places of one.
class LootInspector extends StatelessWidget {
  final LootState state;
  const LootInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final counts = p.itemCounts;
    final items = [for (final (i, _) in itemOptions(p)) (i! as int, p.items[i as int])];
    final missing = items.where((e) => !counts.containsKey(e.$1)).length;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead('Items', detail: missing == 0 ? '${items.length}, each can be found' : '${items.length}, $missing are found nowhere'),
      Expanded(
        child: ListView(children: [
          for (final (i, item) in items)
            ListRow(
              '${item['name']}',
              height: 30,
              leading: CutBox(context.assets.itemIcon(intOf(item['icon'], i)), size: 24),
              detail: _worth(item),
              selected: state.item == i,
              onTap: () => state.update(() => state.item = state.item == i ? null : i),
              onDoubleTap: () => context.workspace.goTo(Spot(Area.tables, list: 'items', index: i)),
              trailing: Row(mainAxisSize: MainAxisSize.min, children: [
                Text(switch (counts[i]) { (:final count, :final more) => '$count${more ? '+' : ''}', null => 'nowhere' }, style: Type.small.copyWith(color: counts.containsKey(i) ? null : Tone.warn)),
                IconAction(Icons.edit_outlined, 'Change this item', () => context.workspace.goTo(Spot(Area.tables, list: 'items', index: i)), size: 13),
              ]),
            ),
          Padding(padding: const EdgeInsets.all(8), child: AddButton('New item', onPressed: () => _newItem(context))),
          FilterFalls(state),
        ]),
      ),
    ]);
  }

  static String _worth(Json item) => [
        for (final (key, label) in const [('ap_bonus', 'AP'), ('vp_bonus', 'VP')])
          if (intOf(item[key]) != 0) '$label ${signed(intOf(item[key]))}',
      ].join('  ');
}

class FilterFalls extends StatelessWidget {
  final LootState state;
  const FilterFalls(this.state, {super.key});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: SwitchBox.of(label: 'Hide enemies without rewards', value: state.onlyFilled, onChanged: state.toggleFilled),
      );
}

/// Adds an event that gives a treasure and shows it, for its place to be chosen.
void addFromTemplateTo(MissionState state) {
  state.rec.add('events', eventFrom(state.p, state.mission, 'treasure'), name: 'Add treasure event');
  state.show(sel('events', state.rec.list('events').length - 1));
}
