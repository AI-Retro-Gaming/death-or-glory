import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';
import 'spot.dart';
import 'studio_project.dart';
import 'table_records.dart';

/// The two kinds of recordings; an id is "music/NUMBER" or "sound/NAME".
enum AudioKind { music, sound }

/// What a recording is: a file the game can play, and how long it goes on.
typedef Recording = ({String format, double seconds});

/// Reads what is needed of Ogg Vorbis, MP3 and WAV files.
abstract class AudioFile {
  static const List<String> endings = ['ogg', 'mp3', 'wav'];

  /// Null when it is none the game plays.
  static Recording? read(Uint8List b) {
    if (b.length < 100) return null;
    String text(int at, int n) => at + n > b.length ? '' : String.fromCharCodes(b, at, at + n);
    final d = ByteData.sublistView(b);
    final (format, seconds) = switch (text(0, 4)) {
      'OggS' when text(29, 6) == 'vorbis' => ('ogg', _ogg(b, d)),
      'RIFF' when text(8, 4) == 'WAVE' => ('wav', _wav(d, text)),
      final mark when mark.startsWith('ID3') || b[0] == 0xff && b[1] & 0xe6 == 0xe2 => ('mp3', _mp3(b, mark.startsWith('ID3'))),
      _ => ('', 0.0),
    };
    return seconds > 0 ? (format: format, seconds: seconds) : null;
  }

  static double _ogg(Uint8List b, ByteData d) {
    final rate = d.getUint32(40, Endian.little);
    for (var i = b.length - 14; i > 0; i--) {
      if (b[i] == 0x4f && b[i + 1] == 0x67 && b[i + 2] == 0x67 && b[i + 3] == 0x53) {
        final samples = d.getUint32(i + 6, Endian.little) + d.getUint32(i + 10, Endian.little) * 4294967296.0;
        return rate == 0 || samples > 1e15 ? 0 : samples / rate;
      }
    }
    return 0;
  }

  static double _wav(ByteData d, String Function(int at, int n) text) {
    var perSecond = 0;
    for (var at = 12; at + 8 <= d.lengthInBytes;) {
      final (name, size) = (text(at, 4), d.getUint32(at + 4, Endian.little));
      if (name == 'fmt ' && at + 20 <= d.lengthInBytes) perSecond = d.getUint32(at + 16, Endian.little);
      if (name == 'data') return perSecond == 0 ? 0 : min(size, d.lengthInBytes - at - 8) / perSecond;
      at += 8 + size + size % 2;
    }
    return 0;
  }

  /// Goes from frame to frame: each says how long it is.
  static double _mp3(Uint8List b, bool tagged) {
    const v1 = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320, 0];
    const v2 = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160, 0];
    var at = tagged ? 10 + (b[6] << 21 | b[7] << 14 | b[8] << 7 | b[9]) : 0;
    var seconds = 0.0;
    while (at + 4 <= b.length && b[at] == 0xff && b[at + 1] & 0xe6 == 0xe2) {
      final version = b[at + 1] >> 3 & 3;
      final full = version == 3;
      final rates = [44100, 48000, 32000, 0][b[at + 2] >> 2 & 3] ~/ (full ? 1 : (version == 2 ? 2 : 4));
      final kbit = (full ? v1 : v2)[b[at + 2] >> 4];
      if (rates == 0 || kbit == 0) break;
      final samples = full ? 1152 : 576;
      seconds += samples / rates;
      at += samples ~/ 8 * kbit * 1000 ~/ rates + (b[at + 2] >> 1 & 1);
    }
    return seconds;
  }
}

/// Sounds and music of the campaign: those of the original, and its own under "audio", which stand in for an original
/// one of the same name or are added to them.
extension CampaignAudio on StudioProject {
  Json get ownAudio => mapOf(doc['audio']);

  static final Expando<({String data, Uint8List bytes, Recording? recording})> _read = Expando();

  ({String data, Uint8List bytes, Recording? recording})? _own(String id) {
    final record = ownAudio[id];
    if (record is! Json || record['data'] is! String) return null;
    final data = record['data'] as String;
    final known = _read[record];
    if (known != null && identical(known.data, data)) return known;
    Uint8List bytes;
    try {
      bytes = base64Decode(data);
    } on FormatException {
      bytes = Uint8List(0);
    }
    return _read[record] = (data: data, bytes: bytes, recording: AudioFile.read(bytes));
  }

  /// The own recording's file, null for one of the original.
  Uint8List? audioBytes(String id) => _own(id)?.bytes;
  Recording? recordingOf(String id) => _own(id)?.recording;

  static AudioKind kindOf(String id) => id.startsWith('music/') ? AudioKind.music : AudioKind.sound;

  /// The file of the original below assets/, null when it has none of this name.
  static String? originalFile(String id) {
    final name = id.substring(6);
    if (kindOf(id) == AudioKind.sound) return kSounds[name]?.$2;
    final piece = int.tryParse(name) ?? -1;
    return piece < 0 || piece >= kMusic.length ? null : 'dos/audio/music_${piece == 3 ? 2 : piece}.wav';
  }

  /// How loud the game plays it, 0 to 1.
  double loudness(String id) {
    final base = kindOf(id) == AudioKind.music ? kMusicVolume : (kSounds[id.substring(6)]?.$3 ?? kOwnSoundVolume);
    return min(1, pow(10, (base + intOf(mapOf(ownAudio[id])['volume'])) / 20).toDouble());
  }

  /// All there are, the original's first.
  List<String> audioIds(AudioKind kind) => switch (kind) {
        AudioKind.music => [
            for (final n in {for (final (n, _) in kMusic) intOf(n), for (final id in ownAudio.keys) if (id.startsWith('music/')) intOf(int.tryParse(id.substring(6)), -1)}.toList()..sort())
              if (n >= 0) 'music/$n',
          ],
        AudioKind.sound => [
            for (final name in kSounds.keys) 'sound/$name',
            for (final id in ownAudio.keys)
              if (id.startsWith('sound/') && originalFile(id) == null) id,
          ],
      };

  bool hasAudio(String id) => originalFile(id) != null || ownAudio.containsKey(id);

  /// The name the user gave it, else that of the original.
  String audioName(String id) {
    final own = '${mapOf(ownAudio[id])['name'] ?? ''}';
    if (own.isNotEmpty) return own;
    final name = id.substring(6);
    return kindOf(id) == AudioKind.sound ? kSounds[name]?.$1 ?? name : kMusic.where((m) => '${m.$1}' == name).firstOrNull?.$2 ?? 'Piece $name';
  }

  List<(Object?, String)> get musicOptions => [
        for (final id in audioIds(AudioKind.music))
          (int.parse(id.substring(6)), '${mapOf(ownAudio[id])['name'] ?? ''}'.isEmpty ? audioName(id) : '${id.substring(6)}: ${audioName(id)}'),
      ];
  List<(Object?, String)> get soundOptions => [for (final id in audioIds(AudioKind.sound)) (id.substring(6), audioName(id))];

  /// Puts a recording in the place of [id], or adds it as a new one, and returns its id; null when no number is free.
  String? putAudio(AudioKind kind, String name, Uint8List bytes, {String? id}) {
    final to = id ?? freeAudio(kind, name);
    if (to == null) return null;
    edit(() {
      final audio = doc.putIfAbsent('audio', () => <String, dynamic>{}) as Json;
      final before = mapOf(audio[to]);
      audio[to] = <String, dynamic>{...before, 'name': before['name'] ?? name, 'data': base64Encode(bytes)};
    }, rebuild: true, name: id == null ? 'Add ${kind.name}' : 'Replace ${kind.name}');
    return to;
  }

  /// An id nothing has yet, null when no number is left.
  String? freeAudio(AudioKind kind, String name) => kind == AudioKind.music ? _freePiece : _freeSound(name);

  String? get _freePiece {
    for (var n = kMusic.length; n < kMostPieces; n++) {
      if (!ownAudio.containsKey('music/$n')) return 'music/$n';
    }
    return null;
  }

  String _freeSound(String name) {
    const letters = {'ä': 'ae', 'ö': 'oe', 'ü': 'ue', 'ß': 'ss'};
    var base = name.toLowerCase().replaceAllMapped(RegExp('[äöüß]'), (m) => letters[m[0]]!).replaceAll(RegExp('[^a-z0-9]+'), '-').replaceAll(RegExp(r'^-+|-+$'), '');
    if (base.isEmpty) base = 'sound';
    if (base.length > 34) base = base.substring(0, 34);
    var id = 'sound/$base';
    for (var n = 2; hasAudio(id); n++) {
      id = 'sound/$base-$n';
    }
    return id;
  }

  /// Takes an own recording out: an original one sounds again in its place.
  void removeAudio(String id) => edit(() {
        final audio = doc['audio'] as Json..remove(id);
        if (audio.isEmpty) doc.remove('audio');
      }, rebuild: true, name: originalFile(id) == null ? 'Delete ${kindOf(id).name}' : 'Take back ${kindOf(id).name}');

  /// Every place that names a sound or a piece, with its id and the mission it belongs to ('' for none). What the original plays by itself is not among them.
  Iterable<({String id, String text, String mission, Spot spot})> get _audioUses sync* {
    Iterable<({String id, String text, String mission, Spot spot})> of(Object? values, String prefix, Map<String, String> words, String where, Spot spot, {String mission = ''}) sync* {
      for (final MapEntry(:key, value: label) in words.entries) {
        final v = mapOf(values)[key];
        if (v is String || v is num) yield (id: '$prefix/${v is num ? v.toInt() : v}', text: '$where: $label', mission: mission, spot: spot);
      }
    }

    const rounds = {'player': 'the player\'s round', 'computer': 'the computer\'s round', 'after': 'after the victory', 'defeat': 'the defeat'};
    const fight = {'shot': 'shot', 'clash': 'clash', 'cry': 'cry'};
    yield* of(doc['music'], 'music', const {'title': 'title and opening', 'ending': 'ending'}, 'The campaign', const Spot(Area.campaign, list: 'music'));
    yield* of(doc['sounds'], 'sound', const {'victory': 'victory', 'defeat': 'defeat', 'treasure': 'found treasure', 'reward': 'reward for a leader', 'promotion': 'promotion'},
        'The campaign', const Spot(Area.campaign, list: 'sounds'));
    for (final (i, s) in spells.indexed) {
      yield* of(s, 'sound', const {'sound': 'its sound'}, 'Spell ${s['name']}', Spot(Area.tables, list: 'spells', index: i));
    }
    for (final (i, u) in recordsOf('recruit_units', table('recruit_units')).indexed) {
      yield* of(mapOf(u)['sounds'], 'sound', fight, 'Unit ${mapOf(u)['name']}', Spot(Area.tables, list: 'recruit_units', index: i));
    }
    for (final m in file.missions) {
      final here = missionLabel(m);
      for (final (r, spot, name) in placesOf(m)) {
        if (identical(r, m)) {
          yield* of(m['music'], 'music', rounds, 'Music', Spot(Area.mission, level: intOf(m['level']), list: 'music'), mission: here);
          continue;
        }
        yield* of(r, 'sound', const {'sound': 'its sound'}, name, spot, mission: here);
        for (final sounds in [r['sounds'], mapOf(r['squad'])['sounds']]) {
          yield* of(sounds, 'sound', fight, name, spot, mission: here);
        }
        if (r['type'] == 'music') yield* of(r, 'music', rounds, name, spot, mission: here);
      }
    }
  }

  List<Use> usesOfAudio(String id) => [for (final u in _audioUses) if (u.id == id) (text: u.mission.isEmpty ? u.text : '${u.text}, ${u.mission}', spot: u.spot)];
  Map<String, int> get audioCounts {
    final counts = <String, int>{};
    for (final u in _audioUses) {
      counts.update(u.id, (n) => n + 1, ifAbsent: () => 1);
    }
    return counts;
  }

  /// Where a sound or piece is named that there is not.
  List<(String, Use)> get missingAudio => [
        for (final u in _audioUses)
          if (!hasAudio(u.id)) (u.id, (text: '${u.text}: there is no ${u.id.startsWith('music/') ? 'piece' : 'sound'} "${u.id.substring(6)}"', spot: u.spot)),
      ];
}
