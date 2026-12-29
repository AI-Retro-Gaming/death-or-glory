import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/audio.dart';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/campaign_parts.dart';
import 'package:morgan_editor/models/checker.dart';
import 'package:morgan_editor/models/table_records.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'game_data.dart';

/// Sounds and music of a campaign's own.
void main() {
  final tones = jsonDecode(File('$game/tests/tones.json').readAsStringSync()) as Json;
  final font = BitmapFont(mapOf(mapOf(readAsset('dos/font/gothic1.json'))['glyphs']));
  late StudioProject p;
  setUp(() {
    p = openProject();
    p.addMission(title: 'Probe', width: 20, height: 20, tileSet: 1, ground: 0);
  });

  List<String> errors() => [for (final f in Checker.run(p, font)) if (f.error) f.text];

  test('the kinds of files the game plays, and how long they are', () {
    for (final (format, seconds) in [('ogg', 0.5), ('mp3', 0.4), ('wav', 0.1)]) {
      final r = AudioFile.read(base64Decode('${tones[format]}'))!;
      expect(r.format, format);
      expect(r.seconds, closeTo(seconds, 0.12), reason: format);
    }
    expect(AudioFile.read(utf8.encode('OggS${'x' * 200}')), isNull);
    expect(AudioFile.read(utf8.encode('RIFF${'x' * 200}')), isNull);
    expect(AudioFile.read(utf8.encode('x' * 200)), isNull);
    expect(AudioFile.read(base64Decode('${tones['ogg']}').sublist(0, 60)), isNull);
  });

  test('music gets the next number, a sound a key of its name, a replacement the place of the original', () {
    final ogg = base64Decode('${tones['ogg']}');
    expect(p.putAudio(AudioKind.music, 'Fluss', ogg), 'music/6');
    expect(p.putAudio(AudioKind.music, 'Fähre', ogg), 'music/7');
    expect(p.putAudio(AudioKind.sound, 'Große Glocke!', ogg), 'sound/grosse-glocke');
    expect(p.putAudio(AudioKind.sound, 'Große Glocke', ogg), 'sound/grosse-glocke-2');
    expect(p.putAudio(AudioKind.sound, 'Schirm', ogg, id: 'sound/arrow'), 'sound/arrow');
    expect(p.musicOptions.map((o) => o.$1), containsAllInOrder(<Object>[0, 5, 6, 7]));
    expect(p.musicOptions.last.$2, '7: Fähre');
    expect(p.soundOptions.first, ('arrow', 'Schirm'));
    expect(p.recordingOf('music/6')!.format, 'ogg');
    p.edit(() => p.ownAudio['music/6']['volume'] = 3);
    expect(p.loudness('music/6'), closeTo(0.447, 0.01));
    expect(p.originals.schema.faults(p.doc), isEmpty);
    expect(campaignProblem(deepCopy(p.doc), p.originals), '');
    p.removeAudio('sound/arrow');
    expect(p.audioName('sound/arrow'), 'Shot');
    while (p.putAudio(AudioKind.music, 'Mehr', ogg) != null) {}
    expect(p.audioIds(AudioKind.music).length, kMostPieces);
  });

  test('where they are heard, and what is missing', () {
    p.putAudio(AudioKind.sound, 'Glocke', base64Decode('${tones['wav']}'));
    p.edit(() {
      final m = p.mission!;
      m['music'] = <String, dynamic>{'player': 9, 'computer': 1};
      m['events'] = <dynamic>[
        <String, dynamic>{'id': 'e', 'at': 'move', 'do': <dynamic>[<String, dynamic>{'type': 'sound', 'sound': 'glocke'}, <String, dynamic>{'type': 'music', 'player': 1, 'computer': 40}]},
      ];
      p.doc['sounds'] = <String, dynamic>{'victory': 'glocke', 'defeat': 'nichts'};
    });
    expect(p.usesOfAudio('sound/glocke').length, 2);
    expect(p.usesOfAudio('music/1').length, 2);
    expect(p.missingAudio.length, 3);
    final found = errors().join('\n');
    expect(found, contains('there is no piece "9"'));
    expect(found, contains('there is no piece "40"'));
    expect(found, contains('there is no sound "nichts"'));
    p.edit(() => p.doc['audio']['sound/kaputt'] = <String, dynamic>{'data': base64Encode(utf8.encode('x' * 300))});
    expect(errors().join('\n'), contains('"kaputt" is no recording'));
  });

  test('separate files hold a recording as it is, the compact file as its bytes', () {
    for (final (i, format) in ['ogg', 'mp3', 'wav'].indexed) {
      p.putAudio(i == 0 ? AudioKind.music : AudioKind.sound, format, base64Decode('${tones[format]}'));
    }
    final files = CampaignParts.split(p.doc);
    expect(files['audio/music-6.ogg'], base64Decode('${tones['ogg']}'));
    expect(files.keys, containsAll(['audio/sound-mp3.mp3', 'audio/sound-wav.wav', 'audio/music-6.json']));
    expect(sameJson(CampaignParts.join((path) => files[path]), p.doc), isTrue);
    expect(CampaignParts.named((path) => files[path]), {...files.keys}..remove('campaign.json'));
    expect(sameJson(p.originals.codec.read(p.originals.codec.encode(p.doc)), p.doc), isTrue);
  });

  test('a mission taken over brings its music, its sounds and its added heroes along', () {
    final source = p.file;
    final at = p.addRecord('start_armies', name: 'Bertram');
    p.putAudio(AudioKind.music, 'Fremd', base64Decode('${tones['ogg']}'));
    p.putAudio(AudioKind.sound, 'Schirm', base64Decode('${tones['wav']}'), id: 'sound/arrow');
    p.edit(() {
      p.mission!['music'] = <String, dynamic>{'player': 6, 'computer': 1};
      p.mission!['own_heroes'] = <dynamic>[<String, dynamic>{'hero': kHeroKeys[at], 'x': 3, 'y': 3}];
      p.mission!['events'] = <dynamic>[
        <String, dynamic>{'id': 'e', 'at': 'move', 'do': <dynamic>[<String, dynamic>{'type': 'sound', 'sound': 'arrow'}]},
      ];
    });
    final mission = p.mission!;
    p.addCampaign('Ziel');
    p.addRecord('start_armies', name: 'Schon da');
    p.putAudio(AudioKind.music, 'Eigen', base64Decode('${tones['mp3']}'));
    expect(p.copyMission(source, mission).needsReview, isFalse);
    final copy = p.mission!;
    expect(copy['music'], {'player': 7, 'computer': 1});
    expect(copy['events'][0]['do'][0]['sound'], 'arrow-2');
    expect(p.ownAudio['sound/arrow-2']['name'], 'Schirm');
    expect(copy['own_heroes'][0]['hero'], 'Hero10');
    expect(p.whoName('hero:Hero10'), 'Bertram');
    expect(p.missingHeroes, isEmpty);
    expect(p.missingAudio, isEmpty);
  });

  test('a hero who is not there is found', () {
    p.edit(() => p.mission!['own_heroes'] = <dynamic>[<String, dynamic>{'hero': 'Hero12', 'x': 3, 'y': 3}]);
    expect(errors().join('\n'), contains('there is no hero Hero12'));
  });
}
