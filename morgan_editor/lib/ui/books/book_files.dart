import 'dart:convert';
import 'package:flutter/material.dart';
import '../../graphics/picture_head.dart';
import '../../graphics/raster.dart';
import '../../models/manuscript.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import '../pictures.dart';
import '../pictures/live_image.dart';
import '../pictures/picture_files.dart';
import '../rows.dart';
import '../theme.dart';
import 'book_state.dart';
import 'translation_dialog.dart';

const List<String> _endings = ['md', 'txt'];
const String _what = 'Text';

Future<void> newBook(BuildContext context) async {
  final (p, w) = (context.project, context.workspace);
  final title = await askText(context, 'New book', label: 'Title', action: 'Create');
  if (title != null && title.isNotEmpty) w.open(DocRef.book(p.addBook(title)));
}

/// The text of a chosen file, and its name without the ending; null when none was chosen or it is no text.
Future<({String name, String text})?> readText(BuildContext context, {String what = _what, List<String> endings = _endings}) async {
  final file = (await StudioStorage.choose(what: what, endings: endings)).firstOrNull;
  if (file == null) return null;
  try {
    return (name: file.name.replaceFirst(RegExp(r'\.[^.]*$'), ''), text: utf8.decode(file.bytes));
  } on FormatException {
    if (context.mounted) say(context, '${file.name} is no text the editor can read: save it as UTF-8');
    return null;
  }
}

/// A new book from a text: "# Title" starts a chapter.
Future<void> bookFromFile(BuildContext context) async {
  final (p, w) = (context.project, context.workspace);
  final file = await readText(context);
  if (file == null) return;
  final chapters = Manuscript.chapters(file.text);
  w.open(DocRef.book(p.addBook(file.name, chapters: chapters)));
  if (context.mounted) say(context, '${chapters.length} ${chapters.length == 1 ? 'chapter' : 'chapters'} from ${file.name}. A line that starts with # begins one.');
}

Future<void> chaptersFromFile(BuildContext context, BookState state) async {
  final file = await readText(context);
  if (file == null) return;
  final chapters = Manuscript.chapters(file.text);
  if (chapters.isEmpty) return context.mounted ? say(context, '${file.name} is empty') : null;
  state.p.addChapters(state.key, chapters);
  state.show(state.chapters.length - chapters.length);
}

/// Puts an English text beside the German one, as [bookToFile] wrote it for the translation. The user sees before what
/// goes where.
Future<void> englishFromFile(BuildContext context, BookState state) async {
  final file = await readText(context);
  if (file == null || !context.mounted) return;
  final plan = Manuscript.translation(state.p.book(state.key), file.text);
  if (plan.matches.isEmpty && plan.unmatched.isEmpty) return say(context, 'The book has all English texts of ${file.name} already');
  final chosen = await reviewTranslation(context, file.name, plan);
  if (chosen == null || chosen.isEmpty) return;
  state.p.edit(() => BookTranslation.apply(state.p.book(state.key), chosen), rebuild: true, name: 'English text of the book');
  if (context.mounted) say(context, '${chosen.length} English ${chosen.length == 1 ? 'text stands' : 'texts stand'} beside the German ones');
}

Future<void> bookToFile(BuildContext context, Json book, String key, {required bool english}) async {
  final name = await StudioStorage.put('$key${english ? '-en' : ''}.md', utf8.encode(Manuscript.of(book, english: english)), what: _what);
  if (name != null && context.mounted) say(context, 'Written: $name');
}

Future<void> deleteBook(BuildContext context, String key) async {
  final p = context.project;
  final uses = p.usesOfBook(key).length;
  if (await confirm(context, 'Delete the book "${p.book(key)['title']}"?${uses == 0 ? '' : ' $uses events open it and need another one.'}')) p.removeBook(key);
}

List<MenuEntry?> bookMenu(BuildContext context, String key) {
  final (p, w) = (context.project, context.workspace);
  return [
    MenuEntry('Open', icon: Icons.auto_stories_outlined, run: () => w.open(DocRef.book(key))),
    MenuEntry('Duplicate', icon: Icons.control_point_duplicate, run: () => w.open(DocRef.book(p.copyBook(key)))),
    MenuEntry('Text as a file', icon: Icons.save_alt, more: [
      MenuEntry('German...', run: () => bookToFile(context, p.book(key), key, english: false)),
      MenuEntry('English...', run: () => bookToFile(context, p.book(key), key, english: true)),
    ]),
    null,
    MenuEntry('Delete', icon: Icons.delete_outline, run: () => deleteBook(context, key)),
  ];
}

// ----------------------------------------------------------- illustrations

Future<void> chooseIllustration(BuildContext context, BookState state) async {
  final chosen = await pickPicture(context, 'Illustration', context.screenChoices, cell: 180);
  if (chosen != null) state.addPicture('${chosen.value}');
}

/// Brings a picture in as a new screen of the campaign and puts it at the cursor.
Future<void> importIllustration(BuildContext context, BookState state) async {
  final file = (await StudioStorage.choose(what: 'Picture', endings: kPictureEndings)).firstOrNull;
  if (file == null) return;
  final raster = await readPicture(file.bytes);
  if (!context.mounted) return;
  if (raster == null) return say(context, '${file.name} is no picture the editor can read');
  final studio = Studio.of(context);
  final whole = await showDialog<bool>(context: context, builder: (_) => studio.around(_Fit(file.name, raster)));
  if (whole == null) return;
  final p = state.p;
  final base = CampaignEdits.keyOf(file.name.replaceFirst(RegExp(r'\.[^.]*$'), ''), 'picture');
  final name = CampaignEdits.free(base.substring(0, base.length.clamp(0, 36)), p.pictureNames(PictureKind.screen).contains);
  final id = PictureId.screen(name);
  // The picture and its place in the book are one step.
  p.edit(() {
    p.putRaster(id, Look.pixel, illustration(raster, Look.pixel, whole: whole));
    final head = pictureHead(file.bytes);
    if (head != null && head.webp && head.width == id.width * kModernScale && head.height == id.height * kModernScale) {
      // A painting in the right size stays the small file it is.
      p.putPictureFile(id, Look.modern, file.bytes);
    } else if (raster.width > id.width * 2) {
      p.putRaster(id, Look.modern, illustration(raster, Look.modern, whole: whole));
    }
    state.addPicture(name);
  }, rebuild: true, name: 'Import ${file.name}');
}

/// A picture in the size of a page: with its edges cut off, or [whole] on black.
Raster illustration(Raster from, Look look, {required bool whole}) {
  final (w, h) = (PictureKind.screen.width * look.scale, PictureKind.screen.height * look.scale);
  final (across, down) = (w / from.width, h / from.height);
  final fit = whole == across < down ? across : down;
  final (cw, ch) = ((w / fit).round().clamp(1, from.width), (h / fit).round().clamp(1, from.height));
  final cut = from.crop(PixelRect((from.width - cw) ~/ 2, (from.height - ch) ~/ 2, cw, ch));
  final (sw, sh) = whole ? ((cw * fit).round().clamp(1, w), (ch * fit).round().clamp(1, h)) : (w, h);
  final page = Raster(w, h);
  page.pixels.fillRange(0, page.pixels.length, rgba(0, 0, 0));
  return page..draw(cut.scaledSoft(sw, sh), (w - sw) ~/ 2, (h - sh) ~/ 2);
}

class _Fit extends StatefulWidget {
  final String name;
  final Raster raster;
  const _Fit(this.name, this.raster);

  @override
  State<_Fit> createState() => _FitState();
}

class _FitState extends State<_Fit> {
  bool _whole = false;

  @override
  Widget build(BuildContext context) {
    final r = widget.raster;
    return AlertDialog(
      title: Text('Illustration from ${widget.name}'),
      content: SizedBox(
        width: 620,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, spacing: Dense.gap, children: [
          BeforeAfter(before: r, after: illustration(r, Look.pixel, whole: _whole), beforeLabel: 'The file, ${r.width} x ${r.height}', afterLabel: 'The page, 320 x 240'),
          const SizedBox(height: 8),
          ChoiceBox.of(
              label: 'Shape', value: _whole, options: const [(false, 'Fill the page, cut at the edges'), (true, 'Fit the whole picture, on black')], onChanged: (v) => setState(() => _whole = v! as bool)),
          Note(r.width > 640
              ? 'It is also kept in four times the resolution, for the modern look of the game. Both can be changed in the picture editor.'
              : 'It can be changed in the picture editor.'),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, _whole), child: const Text('Import')),
      ],
    );
  }
}
