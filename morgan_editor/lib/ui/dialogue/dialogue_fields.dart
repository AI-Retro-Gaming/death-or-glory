import 'package:flutter/material.dart';
import '../fields.dart';
import '../pictures.dart';

Options dialogueOptions(StudioProject p) => [
      if (mapOf(p.doc['dialogues']).isNotEmpty) (kGroup, 'Of this campaign'),
      for (final key in mapOf(p.doc['dialogues']).keys) (key, p.dialogueLabel(key)),
      (kGroup, 'Of the original'),
      for (final key in p.originals.dialogueKeys)
        if (!mapOf(p.doc['dialogues']).containsKey(key)) (key, p.dialogueLabel(key)),
    ];

/// The dialogues that are shown one after the other.
class DialogueList extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  const DialogueList(this.rec, this.field, this.label, {super.key});

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    final keys = rec.list(field);
    final options = dialogueOptions(p);
    return PropRow(
      label,
      id: '${rec.path}/$field',
      child: Rows([
        for (final (i, _) in keys.indexed)
          Row(children: [
            Expanded(child: _DialogueFace(value: '${keys[i]}', options: options, onChanged: (v) => rec.change((r) => (r[field] as List)[i] = v))),
            IconAction(Icons.close, 'Remove', () => rec.removeAt(field, i), size: 13),
          ]),
        AddMenu('Add a dialogue', options: options, onSelected: (v) => rec.add(field, v)),
      ]),
    );
  }
}

/// One dialogue.
class DialogueBox extends StatelessWidget {
  final Rec rec;
  final String field;
  const DialogueBox(this.rec, this.field, {super.key});

  @override
  Widget build(BuildContext context) {
    final key = '${rec[field]}';
    final pages = rec.project.dialogueKeys.contains(key) ? rec.project.dialoguePages(key).cast<Json>() : const <Json>[];
    return Rows([
      PropRow('Dialogue', id: '${rec.path}/$field', child: _DialogueFace(value: key, options: dialogueOptions(rec.project), onChanged: (v) => rec.set(field, v))),
      for (final page in pages) WindowPreview((english, scale) => speechWindow(rec.project, page, english, scale)),
    ]);
  }
}

class _DialogueFace extends StatelessWidget {
  final String value;
  final Options options;
  final ValueChanged<Object?> onChanged;
  const _DialogueFace({required this.value, required this.options, required this.onChanged});

  @override
  Widget build(BuildContext context) => Row(children: [
        Expanded(
          child: ChoiceFace(
            options.where((o) => o.$1 == value).firstOrNull?.$2 ?? value,
            onPressed: (face) async {
              final i = await pickFrom(face, options, now: options.indexWhere((o) => o.$1 == value));
              if (i != null) onChanged(options[i].$1);
            },
          ),
        ),
        IconAction(Icons.open_in_new, 'Open this dialogue', () => context.workspace.goTo(Spot(Area.dialogues, list: 'dialogues', key: value)), size: 14),
      ]);
}

/// The portrait a page shows: its own, or that of the speaker.
String portraitOf(StudioProject p, Json page) {
  if (page['portrait'] != null) return '${page['portrait']}';
  final speaker = '${page['speaker'] ?? ''}';
  if (speaker.startsWith('hero:')) return '${p.hero(speaker.substring(5))['portrait'] ?? ''}';
  if (speaker.startsWith('slot:')) return '${p.leader(int.parse(speaker.substring(5)))?['portrait'] ?? ''}';
  return '';
}

String pageText(Json page, bool english) {
  String get(String key) => '${(english ? page['${key}_en'] : null) ?? page[key] ?? ''}';
  return speechText(get('name'), get('text'));
}

GameWindow speechWindow(StudioProject p, Json page, bool english, double scale) =>
    GameWindow.speech(portrait: portraitOf(p, page), text: pageText(page, english), english: english, scale: scale);

/// Who can speak a page.
Options speakerOptions(StudioProject p) => [
      for (final key in p.heroKeys) ('hero:$key', p.whoName('hero:$key')),
      for (var i = 0; i < kEnemySlots; i++) ('slot:$i', p.slotName(i)),
    ];

/// A page of a dialogue: who speaks, and what he says in both languages.
class PageForm extends StatelessWidget {
  final Rec page;

  /// Pages of the ending have a portrait and a text only.
  final bool ending;
  const PageForm(this.page, {super.key, this.ending = false});

  @override
  Widget build(BuildContext context) => Rows([
        if (!ending)
          ChoiceBox(page, 'speaker', 'Speaker', speakerOptions(page.project),
              none: 'Nobody on the map', help: 'The map goes to him; if he has fallen, the page is left out'),
        PortraitBox(page, none: ending ? 'None' : 'His own'),
        if (!ending) TextPair(page, 'name', 'Shown name'),
        TextPair(page, 'text', 'Text', lines: 4, room: ending ? null : TextRoom.dialogue),
      ]);
}

/// The pages of a dialogue, the list [field] of a record, each with its window beside it.
class PagesForm extends StatelessWidget {
  final Rec rec;
  final String field;
  final bool ending;
  const PagesForm(this.rec, this.field, {super.key, this.ending = false});

  @override
  Widget build(BuildContext context) {
    final p = rec.project;
    return Rows([
      for (final (i, page) in rec.list(field).cast<Json>().indexed)
        EntryCard.of(rec, field, i, title: 'Page ${i + 1}', children: [
          LayoutBuilder(builder: (context, room) {
            final form = PageForm(rec.at(field, i), ending: ending);
            final preview = WindowPreview((english, scale) => speechWindow(p, page, english, scale));
            return room.maxWidth < 620
                ? Rows([form, preview])
                : Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 14, children: [Expanded(child: form), SizedBox(width: 324, child: preview)]);
          }),
        ]),
      AddButton('Page', onPressed: () => rec.add(field, ending ? <String, dynamic>{'portrait': 'rav', 'text': ''} : context.project.newPage(), name: 'Add page')),
    ]);
  }
}
