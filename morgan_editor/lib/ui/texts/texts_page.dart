import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/campaign_texts.dart';
import '../../models/text_table.dart';
import '../../services/studio_storage.dart';
import '../books/book_files.dart';
import '../books/translation_dialog.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';

/// The texts the list shows.
enum TextFilter {
  all('All texts'),
  german('No English'),
  outdated('Outdated'),
  long('Too long');

  final String label;
  const TextFilter(this.label);
}

enum TextScope {
  both('Both', [false, true]),
  german('German', [false]),
  english('English', [true]);

  final String label;
  final List<bool> languages;
  const TextScope(this.label, this.languages);
}

/// All texts of the campaign beside their English ones: to look for words, to replace them, and to translate.
class TextsState extends DocState {
  final Workspace workspace;
  TextsState(this.workspace);

  StudioProject get p => workspace.project;

  TextFilter _filter = TextFilter.all;
  TextFilter get filter => _filter;
  set filter(TextFilter to) => update(() {
        _filter = to;
        _edited.clear();
      });

  String query = '';
  String by = '';
  bool replacing = false;
  bool matchCase = false;
  bool wholeWord = false;
  TextScope scope = TextScope.both;

  /// Texts that stay as they are when words are replaced.
  final Set<String> spared = {};

  /// The cell that is written in, and the texts written in since the filter was set: they stay in the list.
  (String, bool)? editing;
  final Set<String> _edited = {};

  /// The search field takes the keyboard when this changes.
  final FocusNode searchFocus = FocusNode();
  final ScrollController scroll = ScrollController();

  @override
  void dispose() {
    searchFocus.dispose();
    scroll.dispose();
    super.dispose();
  }

  void update(VoidCallback change) {
    change();
    refresh();
  }

  TextSearch get search => TextSearch(query, matchCase: matchCase, wholeWord: wholeWord);

  List<CampaignText> _all = const [];
  int _stamp = -1;
  final Map<String, (int, int)> _over = {};

  List<CampaignText> get all {
    if (_stamp == p.file.stamp) return _all;
    _stamp = p.file.stamp;
    _over.clear();
    return _all = p.allTexts;
  }

  /// The lines a text has too many of, in German and in English.
  (int, int) over(CampaignText t) {
    final font = workspace.assets.font;
    return _over[t.id] ??= (t.linesOver(font, english: false), t.linesOver(font, english: true));
  }

  bool fits(CampaignText t, TextFilter filter) => switch (filter) {
        TextFilter.all => true,
        TextFilter.german => !t.isTranslated,
        TextFilter.outdated => workspace.isOutdated(t),
        TextFilter.long => over(t) != (0, 0),
      };

  List<CampaignText> get shown {
    final words = search;
    return [
      for (final t in all)
        if ((fits(t, filter) || _edited.contains(t.id)) && (words.isEmpty || _edited.contains(t.id) || scope.languages.any((en) => words.find(t.of(en)).isNotEmpty))) t,
    ];
  }

  /// The texts the words are replaced in.
  List<CampaignText> get chosen {
    final words = search;
    return replacing && !words.isEmpty ? [for (final t in shown) if (!spared.contains(t.id) && scope.languages.any((en) => words.find(t.of(en)).isNotEmpty)) t] : const [];
  }

  void replaceAll() {
    final (words, texts) = (search, chosen);
    p.edit(() {
      for (final t in texts) {
        for (final en in scope.languages) {
          if (words.find(t.of(en)).isNotEmpty) p.changeText(t, english: en, to: words.replace(t.of(en), by));
        }
      }
    }, rebuild: true, name: 'Replace "$query"');
    spared.clear();
    refresh();
  }

  /// The texts with the same German words that have no English ones either.
  List<CampaignText> alike(CampaignText t) => [for (final x in all) if (x.german == t.german && x.english.isEmpty) x];

  /// A name that is the same in English: here and wherever else it stands.
  void keepGerman(CampaignText t) => p.edit(() {
        for (final x in alike(t)) {
          _edited.add(x.id);
          p.changeText(x, english: true, to: x.german);
        }
      }, name: 'Same in English');

  void write(CampaignText t, bool english, String to) {
    _edited.add(t.id);
    p.changeText(t, english: english, to: to, merge: 'text/${t.id}/$english');
  }

  /// Goes on writing in the same language of the next text.
  void step(int by) {
    final now = editing;
    final list = shown;
    final at = list.indexWhere((t) => t.id == now?.$1);
    if (now == null || at < 0 || at + by < 0 || at + by >= list.length) return;
    update(() => editing = (list[at + by].id, now.$2));
  }

  /// Opens the list at the search, with a filter if there is one.
  void find({TextFilter filter = TextFilter.all}) {
    this.filter = filter;
    WidgetsBinding.instance.addPostFrameCallback((_) => searchFocus.requestFocus());
  }
}

List<Widget> textsToolbar(BuildContext context, TextsState state) {
  int count(TextFilter f) => state.all.where((t) => state.fits(t, f)).length;
  return [
    Segments(options: [
      for (final f in TextFilter.values) (f, f == TextFilter.all ? f.label : '${f.label}  ${count(f)}'),
    ], value: state.filter, onChanged: (v) => state.filter = v! as TextFilter),
    const Spacer(),
    Text(coverage(state.all), style: Type.small),
    const SizedBox(width: 6),
    AddButton('Export for a translator', icon: Icons.save_alt, onPressed: () => _tableToFile(context, state)),
    AddButton('Import translation', icon: Icons.file_open_outlined, onPressed: () => _tableFromFile(context, state)),
  ];
}

const String _table = 'Table of texts';

Future<void> _tableToFile(BuildContext context, TextsState state) async {
  final name = await StudioStorage.put('texts.csv', utf8.encode(TextTable.of(state.all)), what: _table);
  if (name != null && context.mounted) say(context, 'Written: $name. Its last column takes the English texts.');
}

Future<void> _tableFromFile(BuildContext context, TextsState state) async {
  final file = await readText(context, what: _table, endings: const ['csv', 'txt']);
  if (file == null || !context.mounted) return;
  final plan = TextTable.read(file.text, state.all);
  if (plan == null) return say(context, '${file.name} is no table of texts as the export writes it');
  if (plan.matches.isEmpty && plan.unmatched.isEmpty) return say(context, 'The campaign has all English texts of ${file.name} already');
  final chosen = await reviewTranslation(context, file.name, plan);
  if (chosen == null || chosen.isEmpty) return;
  state.p.takeTranslations(chosen);
  if (context.mounted) say(context, '${chosen.length} English ${chosen.length == 1 ? 'text' : 'texts'} taken over');
}

/// "120 of 134 texts in English, 90%"
String coverage(List<CampaignText> texts) {
  final (all, done) = (texts.length, texts.where((t) => t.isTranslated).length);
  return all == 0 ? '' : '$done of $all texts in English, ${done * 100 ~/ all}%';
}

class TextsBody extends StatelessWidget {
  final TextsState state;
  const TextsBody(this.state, {super.key});

  static const double _place = 230;
  static const double _marks = 64;

  @override
  Widget build(BuildContext context) {
    context.project;
    final shown = state.shown;
    // A heading above the first text of each group.
    final rows = <Object>[];
    for (final (i, t) in shown.indexed) {
      if (i == 0 || shown[i - 1].group != t.group) rows.add(t.group);
      rows.add(t);
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      _searchBar(context),
      const Divider(height: 1),
      Container(
        height: Dense.row,
        color: Tone.card,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: const Row(children: [
          SizedBox(width: _place, child: Text('Where', style: Type.small)),
          // As far in as the text in the fields below.
          Expanded(child: Padding(padding: EdgeInsets.only(left: 8), child: Text('German', style: Type.small))),
          SizedBox(width: 14),
          Expanded(child: Padding(padding: EdgeInsets.only(left: 8), child: Text('English', style: Type.small))),
          SizedBox(width: _marks),
        ]),
      ),
      const Divider(height: 1),
      Expanded(
        child: rows.isEmpty
            ? Nothing(switch (state.filter) {
                _ when state.all.isEmpty => 'The campaign has no texts of its own yet',
                _ when state.query.isNotEmpty => 'Nothing found',
                TextFilter.german => 'Every text has its English one',
                TextFilter.outdated => 'No German text has changed since its translation',
                _ => 'Every text fits its window',
              })
            : ListView.builder(
                controller: state.scroll,
                itemCount: rows.length,
                itemBuilder: (context, i) => switch (rows[i]) {
                  final CampaignText t => _TextRow(state, t, key: ValueKey(t.id)),
                  final group => Container(
                      height: Dense.header,
                      padding: const EdgeInsets.symmetric(horizontal: 10),
                      alignment: Alignment.centerLeft,
                      child: Text('$group', style: Type.strong),
                    ),
                },
              ),
      ),
    ]);
  }

  Widget _searchBar(BuildContext context) {
    final chosen = state.chosen.length;
    return Padding(
      padding: const EdgeInsets.fromLTRB(10, 6, 10, 6),
      child: Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
        SizedBox(
          width: 240,
          child: TextFormField(
            focusNode: state.searchFocus,
            initialValue: state.query,
            style: Type.body,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Find in all texts'),
            onChanged: (v) => state.update(() {
              state
                ..query = v
                ..editing = null
                ..spared.clear();
              state._edited.clear();
            }),
          ),
        ),
        IconAction(Icons.text_fields, 'Match case', () => state.update(() => state.matchCase = !state.matchCase), active: state.matchCase, size: 15),
        IconAction(Icons.format_color_text, 'Whole words only', () => state.update(() => state.wholeWord = !state.wholeWord), active: state.wholeWord, size: 15),
        Segments(options: [for (final s in TextScope.values) (s, s.label)], value: state.scope, onChanged: (v) => state.update(() => state.scope = v! as TextScope)),
        const SizedBox(width: 4),
        IconAction(Icons.find_replace, 'Replace', () => state.update(() => state.replacing = !state.replacing), active: state.replacing, size: 15),
        if (state.replacing) ...[
          SizedBox(
            width: 200,
            child: TextFormField(
              initialValue: state.by,
              style: Type.body,
              decoration: const InputDecoration(hintText: 'Replace with'),
              onChanged: (v) => state.update(() => state.by = v),
            ),
          ),
          FilledButton(onPressed: chosen == 0 ? null : state.replaceAll, child: Text(chosen == 0 ? 'Replace' : '${state.by.isEmpty ? 'Remove from' : 'Replace in'} $chosen ${chosen == 1 ? 'text' : 'texts'}')),
        ],
      ]),
    );
  }
}

class _TextRow extends StatelessWidget {
  final TextsState state;
  final CampaignText t;
  const _TextRow(this.state, this.t, {super.key});

  @override
  Widget build(BuildContext context) {
    final w = context.workspace;
    final words = state.search;
    final found = state.replacing && !words.isEmpty && state.scope.languages.any((en) => words.find(t.of(en)).isNotEmpty);
    final (german, english) = state.over(t);
    final outdated = w.isOutdated(t);
    return Container(
      decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Tone.line, width: 0.5))),
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        SizedBox(
          width: TextsBody._place,
          child: Row(children: [
            if (found)
              SizedBox(
                width: 26,
                child: Checkbox(
                    value: !state.spared.contains(t.id), onChanged: (v) => state.update(() => v! ? state.spared.remove(t.id) : state.spared.add(t.id))),
              )
            else
              const SizedBox(width: 14),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 5),
                child: Text(t.label, style: Type.label, maxLines: 2, overflow: TextOverflow.ellipsis),
              ),
            ),
          ]),
        ),
        Expanded(child: _Cell(state, t, false, found, german)),
        const SizedBox(width: 14),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            _Cell(state, t, true, found, english),
            if (t.isCopy) const Problem('The same as the German text') else if (outdated)
              Row(children: [
                const Expanded(child: Problem('The German text has changed since')),
                AddButton('Still right', icon: Icons.check, onPressed: () => w.confirmTranslation(t)),
              ]),
          ]),
        ),
        SizedBox(
          width: TextsBody._marks,
          child: Row(mainAxisAlignment: MainAxisAlignment.end, crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (t.english.isEmpty && t.canStay)
              IconAction(Icons.drag_handle, state.alike(t).length == 1 ? 'The same in English' : 'The same in English, in all ${state.alike(t).length} places', () => state.keepGerman(t), size: 14),
            IconAction(Icons.arrow_forward, 'Go to its place', () => w.goTo(t.spot), size: 14),
          ]),
        ),
      ]),
    );
  }
}

/// One language of a text; a click writes in it.
class _Cell extends StatelessWidget {
  final TextsState state;
  final CampaignText t;
  final bool english;

  /// The replaced words are shown.
  final bool replaced;
  final int over;
  const _Cell(this.state, this.t, this.english, this.replaced, this.over);

  @override
  Widget build(BuildContext context) {
    final text = t.of(english);
    final Widget face;
    if (state.editing == (t.id, english)) {
      face = _Writing(state, t, english, key: ValueKey((context.project.revision, t.id, english)));
    } else {
      face = InkWell(
        canRequestFocus: false,
        borderRadius: BorderRadius.circular(3),
        onTap: () => state.update(() => state.editing = (t.id, english)),
        child: Container(
          constraints: const BoxConstraints(minHeight: Dense.row),
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          child: text.isEmpty
              ? Text(english ? (t.isName ? 'As in German' : 'No English: the player sees the German text') : 'No German', style: Type.small.copyWith(fontStyle: FontStyle.italic))
              : Text.rich(_marked(text), style: Type.body, maxLines: 12, overflow: TextOverflow.ellipsis),
        ),
      );
    }
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      face,
      if (over > 0) Problem('$over ${over == 1 ? 'line' : 'lines'} too many for its window', indent: 8),
    ]);
  }

  /// The text with what was found, and with [replaced] also what will stand there.
  TextSpan _marked(String text) {
    final spans = <TextSpan>[];
    var at = 0;
    for (final (:start, :end) in state.scope.languages.contains(english) ? state.search.find(text) : const <({int start, int end})>[]) {
      spans.add(TextSpan(text: text.substring(at, start)));
      final sure = replaced && !state.spared.contains(t.id);
      spans.add(TextSpan(
          text: text.substring(start, end),
          style: sure
              ? const TextStyle(color: Tone.bad, decoration: TextDecoration.lineThrough, decorationColor: Tone.bad)
              : TextStyle(backgroundColor: Tone.sky.withAlpha(70))));
      if (sure) spans.add(TextSpan(text: state.search.inPlaceOf(text.substring(start, end), state.by), style: const TextStyle(color: Tone.leafText, fontWeight: FontWeight.w500)));
      at = end;
    }
    return TextSpan(children: [...spans, TextSpan(text: text.substring(at))]);
  }
}

class _Writing extends StatefulWidget {
  final TextsState state;
  final CampaignText t;
  final bool english;
  const _Writing(this.state, this.t, this.english, {super.key});

  @override
  State<_Writing> createState() => _WritingState();
}

class _WritingState extends State<_Writing> {
  late final TextEditingController _text = TextEditingController(text: widget.t.of(widget.english));
  final FocusNode _focus = FocusNode();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      _focus.requestFocus();
      Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtEnd);
      Scrollable.ensureVisible(context, alignmentPolicy: ScrollPositionAlignmentPolicy.keepVisibleAtStart);
    });
  }

  @override
  void dispose() {
    _text.dispose();
    _focus.dispose();
    super.dispose();
  }

  KeyEventResult _key(FocusNode _, KeyEvent e) {
    if (e is KeyUpEvent) return KeyEventResult.ignored;
    if (e.logicalKey == LogicalKeyboardKey.tab) {
      widget.state.step(HardwareKeyboard.instance.isShiftPressed ? -1 : 1);
      return KeyEventResult.handled;
    }
    if (e.logicalKey != LogicalKeyboardKey.escape) return KeyEventResult.ignored;
    widget.state.update(() => widget.state.editing = null);
    return KeyEventResult.handled;
  }

  @override
  Widget build(BuildContext context) {
    final problem = textProblem(context, _text.text);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onKeyEvent: _key,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        TextField(
          controller: _text,
          focusNode: _focus,
          minLines: 1,
          maxLines: null,
          style: Type.body,
          onChanged: (v) => widget.state.write(widget.t, widget.english, v),
          decoration: InputDecoration(hintText: widget.english ? 'As in German' : null, contentPadding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6)),
        ),
        if (problem.isNotEmpty) Problem(problem, indent: 8),
      ]),
    );
  }
}
