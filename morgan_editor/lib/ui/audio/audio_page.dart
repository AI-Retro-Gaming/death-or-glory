import 'package:flutter/material.dart';
import '../../models/audio.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import '../pictures.dart';
import '../rows.dart';
import '../theme.dart';

/// The list of sounds and music, and which one is chosen.
class AudioState extends DocState {
  final Workspace workspace;
  String? _id;
  bool onlyOwn = false;

  AudioState(this.workspace);

  String? get id => _id != null && workspace.project.hasAudio(_id!) ? _id : null;

  void show(String? id) {
    _id = id;
    refresh();
  }

  void toggleOwn(bool on) {
    onlyOwn = on;
    refresh();
  }

  @override
  List<Command> commands(BuildContext context) {
    final id = this.id;
    return [
      Command('Edit', 'New music...', () => bringAudio(context, this, AudioKind.music), icon: Icons.library_music_outlined, group: 5),
      Command('Edit', 'New sound...', () => bringAudio(context, this, AudioKind.sound), icon: Icons.graphic_eq, group: 5),
      if (id != null) Command('Edit', 'Replace "${workspace.project.audioName(id)}"...', () => bringAudio(context, this, CampaignAudio.kindOf(id), id: id), icon: Icons.swap_horiz, group: 5),
    ];
  }
}

List<Widget> audioToolbar(BuildContext context, AudioState state) => [
      Segments(options: const [(false, 'All'), (true, 'Custom')], value: state.onlyOwn, onChanged: (v) => state.toggleOwn(v == true)),
      const Spacer(),
      AddButton('Music...', icon: Icons.library_music_outlined, onPressed: () => bringAudio(context, state, AudioKind.music)),
      AddButton('Sound...', icon: Icons.graphic_eq, onPressed: () => bringAudio(context, state, AudioKind.sound)),
    ];

/// Lets the user choose recordings and adds them, or puts one in the place of [id].
Future<void> bringAudio(BuildContext context, AudioState state, AudioKind kind, {String? id}) async {
  final p = context.project;
  final files = await StudioStorage.choose(what: kind == AudioKind.music ? 'Music' : 'Sound', endings: AudioFile.endings, many: id == null);
  final said = <String>[];
  String? last;
  for (final f in files) {
    if (AudioFile.read(f.bytes) == null) {
      said.add('${f.name} is no Ogg Vorbis, MP3 or WAV file the game can play');
    } else if (f.bytes.length > kMostAudio) {
      said.add('${f.name} is too large: at most ${kMostAudio >> 20} MB. Music as Ogg Vorbis takes about 1 MB a minute');
    } else {
      last = p.putAudio(kind, _title(f.name), f.bytes, id: id) ?? last;
      if (last == null) said.add('There is no number left for ${f.name}');
    }
  }
  if (last != null) state.show(last);
  if (said.isNotEmpty && context.mounted) say(context, said.join('\n'));
}

String _title(String file) {
  final name = file.replaceFirst(RegExp(r'\.[^.]*$'), '').replaceAll(RegExp(r'[_\s]+'), ' ').trim();
  return name.length > 60 ? name.substring(0, 60) : name;
}

String _length(double seconds) => seconds < 10 ? '${seconds.toStringAsFixed(1)} s' : '${seconds.round() ~/ 60}:${'${seconds.round() % 60}'.padLeft(2, '0')}';

/// Every piece and sound in its line.
class AudioBody extends StatelessWidget {
  final AudioState state;
  const AudioBody(this.state, {super.key});

  static const List<(String, double)> _columns = [('', 34), ('Origin', 90), ('Length', 64), ('Size', 72), ('Used', 48)];

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final counts = p.audioCounts;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: const BoxDecoration(color: Tone.bar, border: Border(bottom: BorderSide(color: Tone.line))),
        child: _cells(const [Text(''), Text('Name', style: Type.small), Text('Origin', style: Type.small), Text('Length', style: Type.small), Text('Size', style: Type.small), Text('Used', style: Type.small)]),
      ),
      Expanded(
        child: ListView(key: const PageStorageKey('audio'), children: [
          for (final kind in AudioKind.values) ...[
            GroupTitle(kind == AudioKind.music ? 'Music' : 'Sounds',
                count: p.audioIds(kind).length, actions: [IconAction(Icons.add, 'Add from a file', () => bringAudio(context, state, kind), size: 14)]),
            for (final id in p.audioIds(kind))
              if (!state.onlyOwn || p.ownAudio.containsKey(id)) _line(context, id, counts[id] ?? 0),
            if (state.onlyOwn && !p.ownAudio.keys.any((id) => CampaignAudio.kindOf(id) == kind)) Note('No custom ${kind.name} yet'),
          ],
        ]),
      ),
    ]);
  }

  Widget _cells(List<Widget> cells) => Row(children: [
        SizedBox(width: _columns[0].$2, child: Align(alignment: Alignment.centerLeft, child: cells[0])),
        Expanded(child: cells[1]),
        for (var i = 1; i < _columns.length; i++) SizedBox(width: _columns[i].$2, child: cells[i + 1]),
      ]);

  Widget _line(BuildContext context, String id, int uses) {
    final p = context.project;
    final own = p.ownAudio.containsKey(id);
    final file = p.recordingOf(id);
    final name = p.audioName(id);
    final number = id.startsWith('music/') && !name.startsWith('Piece') ? '  ${id.substring(6)}' : '';
    return Material(
      color: state.id == id ? Tone.chosen : Colors.transparent,
      child: InkWell(
        onTap: () => state.show(id),
        child: Container(
          height: 32,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Color(0xFF222527)))),
          child: _cells([
            PlayButton(id),
            Text.rich(TextSpan(text: name, children: [TextSpan(text: number, style: Type.small)]), style: own ? Type.strong : Type.body, overflow: TextOverflow.ellipsis),
            Text(own ? (CampaignAudio.originalFile(id) == null ? 'Added' : 'Replaced') : 'Original', style: Type.small.copyWith(color: own ? Tone.sky : null)),
            Text(file == null ? '' : _length(file.seconds), style: Type.small),
            Text(own ? sizeOf(p.audioBytes(id)?.length ?? 0) : '', style: Type.small),
            Text(uses == 0 ? '' : '$uses', style: Type.small),
          ]),
        ),
      ),
    );
  }
}

/// The chosen piece or sound: its name, how loud it is, and where it is heard.
class AudioInspector extends StatelessWidget {
  final AudioState state;
  const AudioInspector(this.state, {super.key});

  @override
  Widget build(BuildContext context) {
    final id = state.id;
    if (id == null) return const Nothing('Choose a piece or a sound');
    final p = context.project;
    final own = p.ownAudio.containsKey(id);
    final original = CampaignAudio.originalFile(id) != null;
    final kind = CampaignAudio.kindOf(id);
    final uses = p.usesOfAudio(id);
    final rec = Rec.campaign(p).child('audio').child(id);
    void remove() {
      if (!original && uses.isNotEmpty) return say(context, '"${p.audioName(id)}" is still used: ${uses.first.text}${uses.length > 1 ? ' and ${uses.length - 1} more' : ''}');
      p.removeAudio(id);
    }

    return Column(key: ValueKey(id), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      InspectorHead(
        p.audioName(id),
        detail: own ? (original ? 'Replaces the original' : 'Added by this campaign') : 'As in the original',
        leading: PlayButton(id),
        actions: [
          IconAction(Icons.swap_horiz, original && !own ? 'Replace with a file...' : 'Replace the file...', () => bringAudio(context, state, kind, id: id), size: 15),
          if (own) IconAction(Icons.download, 'Save as a file...', () => _export(context, id), size: 15),
          if (own) IconAction(original ? Icons.settings_backup_restore : Icons.delete_outline, original ? 'Back to the original' : 'Delete', remove, size: 15),
        ],
      ),
      Expanded(
        child: InspectorBody(children: [
          Section(kind == AudioKind.music ? 'Piece' : 'Sound', children: [
            if (own) ...[
              TextBox(rec, 'name', 'Name', shown: false),
              NumberBox(rec, 'volume', 'Gain (dB)', min: -40, max: 20, help: '6 is twice as strong, -6 half'),
            ] else
              const Note('Replace it with a file of your own, and the campaign plays that wherever the original plays this one.'),
            PropRow(kind == AudioKind.music ? 'Number' : 'Key', child: Container(height: Dense.row, alignment: Alignment.centerLeft, child: SelectableText(id.substring(6), style: Type.label))),
          ]),
          Section('Heard at', summary: '${uses.length}', children: [
            if (_usual(id) case final usual?) Note(usual),
            for (final u in uses.take(20)) ListRow(u.text, icon: Icons.subdirectory_arrow_right, onTap: () => context.workspace.goTo(u.spot)),
            if (uses.length > 20) Note('and ${uses.length - 20} more'),
            if (uses.isEmpty && _usual(id) == null)
              Note(kind == AudioKind.music ? 'Nowhere yet. A mission has its music under Settings, the title under Campaign; the event action "Music" changes it.' : 'Nowhere yet. Spells, units, leaders, chests and the event action "Sound" can play it.'),
          ]),
        ]),
      ),
    ]);
  }

  /// Where the game plays it by itself.
  static String? _usual(String id) => switch (id) {
        'music/0' => 'The title, the opening and the ending, unless the campaign says otherwise',
        'music/2' => 'The player\'s rounds in every second mission without music of its own',
        'music/1' => 'The computer\'s rounds in every second mission without music of its own',
        'music/4' => 'The player\'s rounds in the other missions without music of their own',
        'music/3' => 'The computer\'s rounds in the other missions without music of their own',
        'sound/arrow' => 'Shots, unless units have a sound of their own',
        'sound/sword' => 'Hand-to-hand fights, unless units have a sound of their own',
        'sound/death' => 'A unit falls, unless it has a sound of its own',
        'sound/click' => 'Buttons',
        'sound/page' => 'Turning a page',
        'sound/recruit' => 'Buying units',
        _ => null,
      };

  Future<void> _export(BuildContext context, String id) async {
    final p = context.project;
    final file = p.recordingOf(id);
    final bytes = p.audioBytes(id);
    if (bytes == null) return;
    final name = await StudioStorage.put('${p.audioName(id)}.${file?.format ?? 'ogg'}', bytes, what: 'Recording');
    if (name != null && context.mounted) say(context, 'Written: $name');
  }
}
