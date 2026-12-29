import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import '../../models/dialogue_uses.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';
import 'dialogue_fields.dart';

enum TextKind { dialogues, texts, names }

/// The texts as they are open: the kind, the chosen one, its page.
class DialoguesState extends DocState {
  final Workspace workspace;
  TextKind kind = TextKind.dialogues;
  String key = '';
  int page = 0;
  String filter = '';

  /// Names that had an own translation since the document was opened: the line of an emptied one stays.
  final Set<String> names = {};

  DialoguesState(this.workspace);

  StudioProject get p => workspace.project;

  void update(VoidCallback change) {
    change();
    refresh();
  }

  void open(TextKind k, String at, {int page = 0}) => update(() {
        kind = k;
        key = at;
        this.page = page;
      });

  /// The chosen dialogue, the first one until another is.
  String get dialogue => p.dialogueKeys.contains(key) ? key : (mapOf(p.doc['dialogues']).keys.firstOrNull ?? p.originals.dialogueKeys.firstOrNull ?? '');
  bool isOwn(String k) => mapOf(p.doc['dialogues']).containsKey(k);

  String? get text {
    final all = mapOf(p.doc['texts']);
    return all.containsKey(key) ? key : all.keys.firstOrNull;
  }

  void add() => open(TextKind.dialogues, p.addDialogue());

  @override
  List<Command> commands(BuildContext context) => [
        Command('Edit', 'New dialogue', add, icon: Icons.add, group: 2),
        Command('Edit', 'Duplicate dialogue', kind != TextKind.dialogues ? null : () => open(TextKind.dialogues, p.addDialogue(copyOf: dialogue)),
            icon: Icons.control_point_duplicate, key: const SingleActivator(LogicalKeyboardKey.keyD, control: true), group: 2),
      ];
}

List<Widget> dialoguesToolbar(BuildContext context, DialoguesState state) => [
      Segments(
          options: const [(TextKind.dialogues, 'Dialogues'), (TextKind.texts, 'About leaders'), (TextKind.names, 'English names')],
          value: state.kind,
          onChanged: (v) => state.open(v! as TextKind, '')),
      const Spacer(),
      if (state.kind == TextKind.dialogues) AddButton('New dialogue', onPressed: state.add),
      if (state.kind == TextKind.texts)
        AddButton('New text', onPressed: () {
          var id = 0;
          context.project.edit(() => id = context.project.addText(<String, dynamic>{'info': ''}), rebuild: true, name: 'Add text');
          state.open(TextKind.texts, '$id');
        }),
    ];

/// The list of texts, below the project.
class DialoguesOutline extends StatelessWidget {
  final DialoguesState state;
  const DialoguesOutline(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final words = state.filter.toLowerCase();
    if (state.kind == TextKind.names) return const Nothing('Names of leaders, units, items, spells and terrain. They are entered beside the German ones as well.');
    final own = mapOf(p.doc['dialogues']).keys.toList();
    final original = p.originals.dialogueKeys.where((k) => !own.contains(k)).toList();
    bool fits(String key) => p.dialogueLabel(key).toLowerCase().contains(words);
    Widget row(String key) {
      final label = p.dialogueLabel(key);
      return ListRow(label.split('  ').first,
          detail: label.substring(label.split('  ').first.length).trim(),
          lines: 2,
          height: 38,
          selected: key == state.dialogue,
          onTap: () => state.open(TextKind.dialogues, key),
          menu: () => [
                if (state.isOwn(key))
                  MenuEntry('Delete', icon: Icons.delete_outline, run: () => _delete(context, key))
                else
                  MenuEntry('Customise', icon: Icons.edit_outlined, run: () => p.ownDialogue(key)),
                MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: () => state.open(TextKind.dialogues, p.addDialogue(copyOf: key))),
              ]);
    }

    return Column(children: [
      Padding(
        padding: const EdgeInsets.all(6),
        child: TextFormField(
          initialValue: state.filter,
          style: Type.body,
          decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Filter by key or words'),
          onChanged: (v) => state.update(() => state.filter = v),
        ),
      ),
      Expanded(
        child: state.kind == TextKind.texts
            ? ListView(children: [
                for (final e in mapOf(p.doc['texts']).entries)
                  ListRow('Text ${e.key}',
                      detail: '${e.value['name'] ?? e.value['info'] ?? e.value['last_words'] ?? ''}'.replaceAll('\n', ' '),
                      lines: 2,
                      height: 38,
                      selected: e.key == state.text,
                      onTap: () => state.open(TextKind.texts, e.key)),
              ])
            : CustomScrollView(slivers: [
                SliverToBoxAdapter(child: GroupTitle('Of this campaign', count: own.length)),
                SliverList.list(children: [for (final k in own.where(fits)) row(k)]),
                SliverToBoxAdapter(child: GroupTitle('Of the original', count: original.length)),
                SliverList.builder(itemCount: original.where(fits).length, itemBuilder: (context, i) => row(original.where(fits).elementAt(i))),
              ]),
      ),
    ]);
  }

  Future<void> _delete(BuildContext context, String key) async {
    final uses = state.p.usesOfDialogue(key).length;
    final original = state.p.originals.dialogueKeys.contains(key);
    final what = original ? 'The original one is shown again.' : (uses == 0 ? 'Nothing shows it.' : '$uses places show it and need another one.');
    if (await confirm(context, 'Delete the dialogue "$key"? $what')) {
      Rec.campaign(state.p).child('dialogues').change((r) => r.remove(key), rebuild: true, name: 'Delete dialogue');
    }
  }
}

class DialoguesBody extends StatelessWidget {
  final DialoguesState state;
  const DialoguesBody(this.state, {super.key});

  @override
  Widget build(BuildContext context) => switch (state.kind) {
        TextKind.dialogues => _dialogue(context),
        TextKind.texts => _text(context),
        TextKind.names => _names(context),
      };

  Widget _dialogue(BuildContext context) {
    final p = context.project;
    final key = state.dialogue;
    final own = state.isOwn(key);
    final pages = p.dialoguePages(key).cast<Json>();
    final rec = Rec.campaign(p).child('dialogues').child(key, prune: false);
    return ListView(key: ValueKey(key), padding: const EdgeInsets.all(14), children: [
      ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 900),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
          if (!own)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(color: Tone.card, borderRadius: BorderRadius.circular(4)),
              child: Row(children: [
                Expanded(child: Text(Originals.isUnused(key) ? 'A dialogue the original game never shows.' : 'A dialogue of the original.', style: Type.label)),
                AddButton('Customise', icon: Icons.edit_outlined, onPressed: () => p.ownDialogue(key)),
              ]),
            ),
          for (final (i, page) in pages.indexed) _card(context, rec, page, i, pages.length, own),
          if (own)
            AddButton('Page', onPressed: () {
              rec.add('pages', context.project.newPage(), name: 'Add page');
              state.update(() => state.page = pages.length);
            }),
        ]),
      ),
    ]);
  }

  Widget _card(BuildContext context, Rec rec, Json page, int i, int count, bool own) {
    final p = context.project;
    final chosen = i == state.page.clamp(0, count - 1);
    final at = own ? rec.at('pages', i) : null;
    final who = '${page['speaker'] ?? ''}'.isEmpty ? 'Nobody on the map' : p.whoName('${page['speaker']}');
    return Listener(
      onPointerDown: (_) => chosen ? null : state.update(() => state.page = i),
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
            color: Tone.card, borderRadius: BorderRadius.circular(5), border: Border.all(color: chosen ? Tone.sky.withAlpha(140) : Tone.line)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
          CutView(context.assets.portrait(portraitOf(p, page)), scale: 1),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 5, children: [
              Row(children: [
                Text('${i + 1}', style: Type.small),
                const SizedBox(width: 8),
                Expanded(child: Text(who, style: Type.strong)),
                if (own) ...[
                  IconAction(Icons.arrow_upward, 'Move up', i == 0 ? null : () => _move(rec, i, i - 1), size: 13),
                  IconAction(Icons.arrow_downward, 'Move down', i == count - 1 ? null : () => _move(rec, i, i + 1), size: 13),
                  IconAction(Icons.close, 'Delete page', () => rec.removeAt('pages', i, name: 'Delete page'), size: 13),
                ],
              ]),
              Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 8, children: [
                for (final (field, tag) in const [('text', 'DE'), ('text_en', 'EN')])
                  Expanded(
                    child: at == null
                        ? SelectableText('${page[field] ?? page['text'] ?? ''}', style: Type.body)
                        : TextBox(at, field, 'Text', lines: 4, room: TextRoom.dialogue, tag: tag, hint: tag == 'EN' ? 'As in German' : null),
                  ),
              ]),
            ]),
          ),
        ]),
      ),
    );
  }

  void _move(Rec rec, int from, int to) {
    rec.move('pages', from, to);
    state.update(() => state.page = to);
  }

  Widget _text(BuildContext context) {
    final id = state.text;
    if (id == null) return const Nothing('No custom texts. The information and last words of a leader are chosen in his properties; "Write a custom text" there makes one.');
    final text = Rec.campaign(context.project).child('texts').child(id, prune: false);
    return PageBody(key: ValueKey(id), labelWidth: 120, children: [
      Section('Text $id', children: [
        TextPair(text, 'info', 'Information', lines: 5, room: TextRoom.dialogue),
        TextPair(text, 'last_words', 'Last words', lines: 5, room: TextRoom.dialogue),
        TextPair(text, 'name', 'Name', help: 'Shown before the last words'),
      ]),
    ]);
  }

  Widget _names(BuildContext context) {
    final p = context.project;
    final own = Rec.campaign(p).child('translations');
    state.names.addAll(own.json.keys);
    if (state.names.isEmpty) return const Nothing('No custom names yet. Those of the original have their English form already.');
    return PageBody(labelWidth: 260, children: [
      Section('English names', children: [for (final german in state.names) TextBox(own, german, german, shown: false)]),
    ]);
  }
}

class DialoguesInspector extends StatelessWidget {
  final DialoguesState state;
  const DialoguesInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    if (state.kind == TextKind.names) return const SizedBox();
    if (state.kind == TextKind.texts) {
      final id = state.text;
      if (id == null) return const SizedBox();
      final text = Rec.campaign(p).child('texts').child(id, prune: false);
      String get(String key, bool en) => '${(en ? text['${key}_en'] : null) ?? text[key] ?? ''}';
      return InspectorBody(children: [
        Section('In the game', children: [
          if (text.has('info')) WindowPreview((en, scale) => GameWindow.speech(portrait: '', text: get('info', en), english: en, scale: scale)),
          if (text.has('last_words'))
            WindowPreview((en, scale) => GameWindow.speech(portrait: '', text: speechText(get('name', en), get('last_words', en)), english: en, scale: scale)),
        ]),
        UseList(p.usesOfText(int.parse(id))),
      ]);
    }
    final key = state.dialogue;
    final pages = p.dialoguePages(key).cast<Json>();
    if (pages.isEmpty) return const SizedBox();
    final i = state.page.clamp(0, pages.length - 1);
    final own = state.isOwn(key);
    return InspectorBody(key: ValueKey('$key/$i'), children: [
      Section('Page ${i + 1} in the game', children: [WindowPreview((en, scale) => speechWindow(p, pages[i], en, scale))]),
      if (own) Section('Speaker', children: [_Speaker(Rec.campaign(p).child('dialogues').child(key, prune: false).at('pages', i))]),
      UseList(p.usesOfDialogue(key)),
    ]);
  }
}

class _Speaker extends StatelessWidget {
  final Rec page;
  const _Speaker(this.page);

  @override
  Widget build(BuildContext context) => Rows([
        ChoiceBox(page, 'speaker', 'Speaker', speakerOptions(page.project),
            none: 'Nobody on the map', help: 'The map goes to him; if he has fallen, the page is left out'),
        PortraitBox(page, none: 'His own'),
        TextPair(page, 'name', 'Name', help: 'Shown before the text'),
      ]);
}

/// The places something is used at; a click opens one.
class UseList extends StatelessWidget {
  final List<Use> uses;

  /// The game itself shows it as well.
  final bool byGame;
  const UseList(this.uses, {super.key, this.byGame = false});

  @override
  Widget build(BuildContext context) => Section('Used by', summary: '${uses.length}', children: [
        if (byGame) const Note('The windows of the game') else if (uses.isEmpty) const Note('Nothing in this campaign'),
        for (final u in uses.take(60)) ListRow(u.text, icon: Icons.subdirectory_arrow_right, onTap: () => context.workspace.goTo(u.spot)),
        if (uses.length > 60) Note('and ${uses.length - 60} more'),
      ]);
}
