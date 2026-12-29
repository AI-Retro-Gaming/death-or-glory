import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';
import 'package:flutter/material.dart';
import '../models/audio.dart';
import '../models/bitmap_font.dart';
import '../models/picture_edits.dart';
import '../models/window_layout.dart';
import '../services/studio_storage.dart';
import 'fields.dart';
import 'theme.dart';

export '../models/picture_edits.dart';
export '../models/window_layout.dart';

/// The size of a preview [across] pixels wide in some [room]: pixels of the game are whole ones of the screen, unless there is
/// less room than for one each.
double previewScale(BuildContext context, double room, double across, {double most = 2}) {
  final dense = MediaQuery.devicePixelRatioOf(context);
  final fit = room / across * dense;
  return (fit >= 1 ? fit.floorToDouble() / dense : fit / dense).clamp(0.1, most);
}

void paintCut(Canvas canvas, Cut cut, Rect dst, {Color? tint, bool smooth = false}) {
  if (!cut.exists) return;
  canvas.drawImageRect(
      cut.image!,
      cut.rect,
      dst,
      Paint()
        ..isAntiAlias = false
        // Pixels stay pixels; a modern picture that is made smaller is smoothed.
        ..filterQuality = cut.rect.size == cut.size && !smooth ? FilterQuality.none : FilterQuality.medium
        ..colorFilter = tint == null ? null : ColorFilter.mode(tint, BlendMode.modulate));
}

class _CutPainter extends CustomPainter {
  final Cut cut;
  const _CutPainter(this.cut);

  @override
  void paint(Canvas canvas, Size size) => paintCut(canvas, cut, Offset.zero & size);

  @override
  bool shouldRepaint(_CutPainter old) => old.cut.image != cut.image || old.cut.rect != cut.rect;
}

/// A picture of the game, [scale] screen pixels per pixel.
class CutView extends StatelessWidget {
  final Cut cut;
  final double scale;
  const CutView(this.cut, {super.key, this.scale = 2});

  @override
  Widget build(BuildContext context) => CustomPaint(size: cut.size * scale, painter: _CutPainter(cut));
}

/// A picture in a box of a fixed size, as large as whole pixels allow.
class CutBox extends StatelessWidget {
  final Cut cut;
  final double size;
  const CutBox(this.cut, {super.key, this.size = 24});

  @override
  Widget build(BuildContext context) {
    final fit = size / (cut.size.longestSide == 0 ? 1 : cut.size.longestSide);
    return SizedBox(width: size, height: size, child: Center(child: CutView(cut, scale: fit >= 1 ? fit.floorToDouble() : fit)));
  }
}

/// One entry of a picture picker.
typedef PictureChoice = ({Object? value, String label, Cut cut, PictureId id});

/// Shows pictures to choose from; null when none was chosen. The pencil opens one in the picture editor.
Future<PictureChoice?> pickPicture(BuildContext context, String title, List<PictureChoice> choices, {Object? now, double cell = 84}) {
  final workspace = context.workspace;
  var filter = '';
  return showDialog<PictureChoice>(
    context: context,
    builder: (context) => StatefulBuilder(builder: (context, refresh) {
      final shown = choices.where((c) => c.label.toLowerCase().contains(filter)).toList();
      return Dialog(
        child: SizedBox(
          width: 820,
          height: 600,
          child: Column(children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 10, 8),
              child: Row(children: [
                Expanded(child: Text(title, style: Type.title)),
                SizedBox(
                  width: 180,
                  child: TextField(
                    autofocus: true,
                    style: Type.body,
                    decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Filter'),
                    onChanged: (v) => refresh(() => filter = v.toLowerCase()),
                    onSubmitted: (_) => shown.isEmpty ? null : Navigator.pop(context, shown.first),
                  ),
                ),
                const SizedBox(width: 8),
                IconAction(Icons.close, 'Close', () => Navigator.pop(context)),
              ]),
            ),
            const Divider(),
            Expanded(
              child: GridView.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(maxCrossAxisExtent: cell, mainAxisExtent: cell * 0.72 + 22),
                padding: const EdgeInsets.all(10),
                itemCount: shown.length,
                itemBuilder: (context, i) {
                  final c = shown[i];
                  return Tooltip(
                    message: '${c.id.label}\nRight click: edit the picture',
                    child: InkWell(
                      borderRadius: BorderRadius.circular(4),
                      onTap: () => Navigator.pop(context, c),
                      onSecondaryTap: () {
                        Navigator.pop(context);
                        workspace.open(DocRef.picture('${c.id}'));
                      },
                      child: Container(
                        decoration: BoxDecoration(color: c.value == now ? Tone.chosen : null, borderRadius: BorderRadius.circular(4)),
                        padding: const EdgeInsets.all(3),
                        child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
                          Expanded(child: LayoutBuilder(builder: (context, room) => Center(child: _fitted(c.cut, room.biggest)))),
                          Text(c.label, style: Type.small, overflow: TextOverflow.ellipsis),
                        ]),
                      ),
                    ),
                  );
                },
              ),
            ),
          ]),
        ),
      );
    }),
  );
}

Widget _fitted(Cut cut, Size room) {
  if (cut.size.isEmpty) return const SizedBox();
  final fit = [room.width / cut.size.width, room.height / cut.size.height].reduce((a, b) => a < b ? a : b);
  return CutView(cut, scale: fit >= 1 ? fit.floorToDouble().clamp(1, 3) : fit);
}

/// A value that is chosen by its picture.
class PictureBox extends StatelessWidget {
  final String label;
  final Object? value;
  final List<PictureChoice> Function() choices;
  final ValueChanged<Object?> onChanged;

  /// What an empty value means; with it the value can be taken away.
  final String? none;
  final double cell;
  final String? help;

  /// The place of the value in the campaign, for the spotlight.
  final String? id;

  const PictureBox({
    super.key,
    this.id,
    required this.label,
    required this.value,
    required this.choices,
    required this.onChanged,
    this.none,
    this.cell = 84,
    this.help,
  });

  @override
  Widget build(BuildContext context) {
    final now = choices().where((c) => c.value == value).firstOrNull;
    return PropRow(
      label,
      id: id,
      help: help,
      child: Row(children: [
        Expanded(
          child: ChoiceFace(
            now?.label ?? (value == null ? none ?? '' : '$value'),
            leading: now == null ? null : ConstrainedBox(constraints: const BoxConstraints(maxHeight: 40, maxWidth: 72), child: FittedBox(child: CutView(now.cut))),
            onPressed: (_) async {
              final chosen = await pickPicture(context, label, choices(), now: value, cell: cell);
              if (chosen != null) onChanged(chosen.value);
            },
          ),
        ),
        if (now != null) IconAction(Icons.edit_outlined, 'Open in the picture editor', () => context.workspace.open(DocRef.picture('${now.id}')), size: 14),
        if (none != null && value != null) IconAction(Icons.close, none!, () => onChanged(null), size: 14),
      ]),
    );
  }
}

/// Pictures a field can offer: the original ones and those of the campaign.
extension PictureChoices on BuildContext {
  PictureChoice _choice(Object? value, String label, PictureId id, [int frame = 0]) => (value: value, label: label, cut: assets.cut(id, frame), id: id);

  String _named(PictureId id, String otherwise) => '${project.picture(id)['name'] ?? otherwise}';

  List<PictureChoice> get portraitChoices => [
        for (final name in project.pictureNames(PictureKind.portrait))
          _choice(name, _named(PictureId.portrait(name), name == 'magie' ? '$name (unused)' : name), PictureId.portrait(name)),
      ];

  List<PictureChoice> figureChoices(String sheet, {int offset = 0}) => [
        for (final i in project.pictureNumbers(PictureKind.figure, sheet))
          _choice(i + offset, _named(PictureId.figure(sheet, i), '${i + offset}'), PictureId.figure(sheet, i)),
      ];

  List<PictureChoice> get screenChoices => [
        for (final id in project.pictureNames(PictureKind.screen).map(PictureId.screen))
          if (!id.isEnglish) _choice(id.name, _named(id, kBackgrounds.where((b) => b.$1 == id.name).firstOrNull?.$2 ?? id.known ?? id.name), id),
      ];

  List<PictureChoice> get battleChoices => _numbered(PictureKind.battle, PictureId.battle);
  List<PictureChoice> get groundChoices => _numbered(PictureKind.ground, PictureId.ground);
  List<PictureChoice> get iconChoices => _numbered(PictureKind.item, PictureId.item);
  List<PictureChoice> get spellChoices => _numbered(PictureKind.spell, PictureId.spell, frame: 1);

  List<PictureChoice> _numbered(PictureKind kind, PictureId Function(int n) id, {int frame = 0}) => [
        for (final i in project.pictureNumbers(kind)) _choice(i, _named(id(i), '$i'), id(i), frame),
      ];

  /// The tiles of a set, those of the campaign behind the original ones.
  List<PictureChoice> tileChoices(int set) => [
        for (final i in project.pictureNumbers(PictureKind.tile, '$set')) _choice(i, _named(PictureId.tile(set, i), '$i'), PictureId.tile(set, i)),
      ];
}

/// The portrait of a leader, speaker or briefing.
class PortraitBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final String? none;
  const PortraitBox(this.rec, {super.key, this.field = 'portrait', this.label = 'Portrait', this.none});

  @override
  Widget build(BuildContext context) =>
      PictureBox(id: '${rec.path}/$field', label: label, value: rec[field], none: none, choices: () => context.portraitChoices, onChanged: (v) => rec.set(field, v));
}

/// A background of a window.
class ScreenBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String none;
  const ScreenBox(this.rec, this.field, {super.key, required this.none});

  @override
  Widget build(BuildContext context) => PictureBox(
      id: '${rec.path}/$field', label: 'Background', value: rec[field], none: none, cell: 180, choices: () => context.screenChoices, onChanged: (v) => rec.set(field, v));
}

/// One tile picture of a tile set.
class TileBox extends StatelessWidget {
  final String label;
  final int set;
  final int? value;
  final ValueChanged<int?> onChanged;
  final String? none;
  final String? help;
  const TileBox({super.key, required this.label, required this.set, required this.value, required this.onChanged, this.none, this.help});

  @override
  Widget build(BuildContext context) => PictureBox(
      label: label, value: value, none: none, help: help, cell: 64, choices: () => context.tileChoices(set), onChanged: (v) => onChanged(v as int?));
}

/// Several tile pictures of a set.
class TilesBox extends StatelessWidget {
  final String label;
  final int set;
  final List<int> values;
  final ValueChanged<List<int>> onChanged;
  final String? help;
  final int max;

  /// The place of the values in the campaign, for the spotlight.
  final String? id;
  const TilesBox({super.key, this.id, required this.label, required this.set, required this.values, required this.onChanged, this.help, this.max = kTileNumbers});

  @override
  Widget build(BuildContext context) {
    return PropRow(
      label,
      id: id,
      help: help,
      child: Wrap(spacing: 4, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
        for (final t in values)
          Tag('$t',
              leading: CutView(context.assets.tilePicture(set, t), scale: 0.75), onRemove: () => onChanged(values.where((v) => v != t).toList())),
        if (values.length < max)
          AddButton('Add', onPressed: () async {
            final chosen = await pickPicture(context, label, context.tileChoices(set), cell: 64);
            if (chosen != null && !values.contains(chosen.value)) onChanged([...values, chosen.value as int]);
          }),
      ]),
    );
  }
}

// ----------------------------------------------------------------- sound

/// Plays a file of the game; a second click stops it.
class PlayButton extends StatefulWidget {
  /// "music/NUMBER" or "sound/NAME", null for none.
  final String? id;
  const PlayButton(this.id, {super.key});

  @override
  State<PlayButton> createState() => _PlayButtonState();
}

class _PlayButtonState extends State<PlayButton> {
  static final ValueNotifier<Object?> _playing = ValueNotifier(null);

  static Timer? _end;

  Future<void> _press(bool stop) async {
    _end?.cancel();
    _playing.value = stop ? null : this;
    if (stop) return StudioStorage.stopSound();
    final p = context.project;
    final file = CampaignAudio.originalFile(widget.id!);
    final asset = p.audioBytes(widget.id!) ?? (file == null ? null : await StudioStorage.asset(p, file));
    final bytes = asset == null ? null : Uint8List.fromList(asset);
    final sound = bytes == null ? null : AudioFile.read(bytes);
    if (_playing.value != this) return;
    if (sound == null) {
      _playing.value = null;
      return;
    }
    _end = Timer(Duration(milliseconds: (sound.seconds * 1000).ceil() + 300), () => _playing.value = null);
    await StudioStorage.playSound(bytes!, sound.format, volume: p.loudness(widget.id!), seconds: sound.seconds);
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder(
        valueListenable: _playing,
        builder: (context, now, _) => IconAction(
            now == this ? Icons.stop : Icons.play_arrow, now == this ? 'Stop' : 'Play', widget.id == null ? null : () => unawaited(_press(now == this))),
      );
}

/// A sound of the game, or none.
class SoundBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final String? none;
  const SoundBox(this.rec, this.field, this.label, {super.key, this.none = 'Silent, as in the original'});

  @override
  Widget build(BuildContext context) => ChoiceBox(
        rec,
        field,
        label,
        context.project.soundOptions,
        none: none,
        trailing: PlayButton(rec[field] == null ? null : 'sound/${rec[field]}'),
      );
}

/// A piece of music.
class MusicBox extends StatelessWidget {
  final Rec rec;
  final String field;
  final String label;
  final int? fallback;
  final String? none;
  const MusicBox(this.rec, this.field, this.label, {super.key, this.fallback, this.none});

  @override
  Widget build(BuildContext context) {
    final piece = rec[field] ?? fallback;
    return ChoiceBox(rec, field, label, context.project.musicOptions,
        fallback: fallback, none: none, trailing: PlayButton(piece == null ? null : 'music/$piece'));
  }
}

// -------------------------------------------------------- windows of the game

/// A line in the font of the game, from [x] on or around it; [ink] is one of its colours ("blue", "red", "ink").
void paintLine(Canvas canvas, GameAssets assets, String line, double x, double y,
    {bool centred = false, String ink = 'blue', bool smooth = false}) {
  final sheet = assets.image('dos/font/gothic1_$ink.png');
  if (centred) x -= assets.font.width(line) / 2;
  for (final rune in line.runes) {
    final g = assets.font.glyph(rune == 39 ? 44 : rune);
    if (g != null && rune != 32) {
      final glyph = Rect.fromLTWH(intOf(g['x']).toDouble(), intOf(g['y']).toDouble(), intOf(g['w']).toDouble(), intOf(g['h']).toDouble());
      // The apostrophe is a raised comma.
      paintCut(canvas, Cut(sheet, glyph), Offset(x.roundToDouble(), y - (rune == 39 ? 5 : 0)) & glyph.size, smooth: smooth);
    }
    x += assets.font.advance(rune);
  }
}

/// A window of the game as the player sees it, in the 320 x 240 pixels of the original.
class GameWindow extends StatelessWidget {
  final String background;
  final String portrait;
  final WindowLayout Function(BitmapFont font) layout;
  final bool english;
  final double scale;

  const GameWindow({super.key, this.background = 'rab', this.portrait = '', required this.layout, this.english = false, this.scale = 1.5});

  /// A page of a dialogue.
  GameWindow.speech({Key? key, required String portrait, required String text, bool english = false, double scale = 1.5})
      : this(
            key: key,
            portrait: portrait,
            english: english,
            scale: scale,
            layout: (_) => WindowLayout([(text: text, x: 120, y: 30, width: TextRoom.dialogue.width, centred: false)]));

  /// A page of the story after a victory.
  GameWindow.story({Key? key, required String text, String background = 'skelett', bool english = false, double scale = 1.5})
      : this(
            key: key,
            background: background,
            english: english,
            scale: scale,
            layout: (font) => WindowLayout.story(font, background, text));

  @override
  Widget build(BuildContext context) => Container(
        decoration: BoxDecoration(border: Border.all(color: Tone.line)),
        child: CustomPaint(size: Size(320 * scale, 240 * scale), painter: _WindowPainter(this, context.assets)),
      );
}

class _WindowPainter extends CustomPainter {
  final GameWindow window;
  final GameAssets assets;
  _WindowPainter(this.window, this.assets);

  @override
  void paint(Canvas canvas, Size size) {
    canvas.clipRect(Offset.zero & size);
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    canvas.scale(size.width / 320, size.height / 240);
    final smooth = size.width < 320;
    paintCut(canvas, assets.screen(window.background, english: window.english), const Rect.fromLTWH(0, 0, 320, 240), smooth: smooth);
    final layout = window.layout(assets.font);
    for (final s in layout.shades) {
      canvas.drawRect(Rect.fromLTWH(s.x, s.y, s.width, s.height), Paint()..color = Colors.black.withValues(alpha: s.dark));
    }
    paintCut(canvas, assets.portrait(window.portrait), const Rect.fromLTWH(32, 31, 64, 63), smooth: smooth);
    for (final t in layout.texts) {
      var y = t.y;
      for (final line in assets.font.wrap(t.text, t.width)) {
        paintLine(canvas, assets, line, t.x, y, centred: t.centred, smooth: smooth);
        y += BitmapFont.lineHeight;
      }
    }
  }

  @override
  bool shouldRepaint(_WindowPainter old) => true;
}

/// A window of the game in the language of the previews, in whole pixels: as large as the room allows, or with [sizes]
/// as large as the user wants it. It can be shown over the whole editor.
class WindowPreview extends StatelessWidget {
  final GameWindow Function(bool english, double scale) window;
  final bool sizes;
  const WindowPreview(this.window, {super.key, this.sizes = false});

  /// The room a window takes at twice its size, with what is around it.
  static const double wide = 670;

  static Widget _language(Workspace w) => Segments(
      options: const [(false, 'German'), (true, 'English')], value: w.english, onChanged: (v) => w.update(() => w.english = v! as bool));

  @override
  Widget build(BuildContext context) {
    final workspace = context.workspace;
    return ListenableBuilder(
      listenable: workspace,
      builder: (context, _) => LayoutBuilder(builder: (context, room) {
        final fit = previewScale(context, room.maxWidth - 2, 320);
        final chosen = sizes ? workspace.previewSize : null;
        return Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
          Row(mainAxisSize: MainAxisSize.min, spacing: 8, children: [
            _language(workspace),
            if (sizes)
              Segments(options: const [(null, 'Fit'), (1.0, '1×'), (2.0, '2×')], value: chosen, onChanged: (v) => workspace.update(() => workspace.previewSize = v as double?)),
            IconAction(Icons.open_in_full, 'Enlarge', () => _enlarge(context), size: 14),
          ]),
          window(workspace.english, chosen == null || chosen > fit ? fit : chosen),
        ]);
      }),
    );
  }

  void _enlarge(BuildContext context) {
    final studio = Studio.of(context);
    showDialog<void>(
      context: context,
      builder: (_) => studio.around(ListenableBuilder(
        listenable: studio.workspace,
        builder: (context, _) {
          final screen = MediaQuery.sizeOf(context);
          final scale = math.min(previewScale(context, screen.width - 120, 320, most: 6), previewScale(context, screen.height - 160, 240, most: 6));
          return Dialog(
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(mainAxisSize: MainAxisSize.min, spacing: 10, children: [
                SizedBox(
                  width: 320 * scale,
                  child: Row(children: [_language(studio.workspace), const Spacer(), IconAction(Icons.close, 'Close', () => Navigator.pop(context), size: 16)]),
                ),
                window(studio.workspace.english, scale),
              ]),
            ),
          );
        },
      )),
    );
  }
}

/// The animation of a spell.
class SpellAnimation extends StatefulWidget {
  final int animation;
  final List<int> frames;

  /// The healing of everybody is shown twice as fast (TurnReplay.gd).
  final bool fast;
  const SpellAnimation({super.key, required this.animation, required this.frames, this.fast = false});

  @override
  State<SpellAnimation> createState() => _SpellAnimationState();
}

class _SpellAnimationState extends State<SpellAnimation> {
  Timer? _timer;
  int _step = 0;

  @override
  void initState() {
    super.initState();
    _start();
  }

  @override
  void didUpdateWidget(SpellAnimation old) {
    super.didUpdateWidget(old);
    if (old.fast != widget.fast) _start();
  }

  /// 70 ticks are a second, a picture stands for 8 or 4 of them.
  void _start() {
    _timer?.cancel();
    _timer = Timer.periodic(Duration(milliseconds: (widget.fast ? 4 : 8) * 1000 ~/ 70), (_) => setState(() => _step++));
  }

  @override
  void dispose() {
    _timer?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final frames = widget.frames.isEmpty ? const [0] : widget.frames;
    return Container(
      padding: const EdgeInsets.all(8),
      alignment: Alignment.center,
      color: Colors.black,
      child: CutView(context.assets.spellFrame(widget.animation, frames[_step % frames.length]), scale: 3),
    );
  }
}
