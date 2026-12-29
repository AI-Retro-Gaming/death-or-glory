import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';
import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/compact_codec.dart';
import 'game_data.dart';

/// The samples the game wrote (morgan_godot/tests/data); the game's tests read the ones written here.
void main() {
  final codec = CampaignCodec(CampaignCodec.wordsOf(readData('campaign_words.json')));
  final dir = '$game/tests/data';
  Uint8List bytes(String name) => File('$dir/$name').readAsBytesSync();
  Object? json(String name) => jsonDecode(File('$dir/$name').readAsStringSync());
  Uint8List inflate(Uint8List file) => const ZLibDecoder().decodeBytes(file.sublist(5));

  for (final sample in ['campaign_sample', 'codec_values']) {
    group(sample, () {
      test('the file of the game reads as its JSON', () {
        expect(codec.decode(bytes('$sample.dogcampaign')), equals(json('$sample.json')));
      });

      test('the same value gives the same bytes as in the game', () {
        final mine = codec.encode(json('$sample.json') as Map<String, dynamic>);
        expect(mine.sublist(0, 5), bytes('$sample.dogcampaign').sublist(0, 5));
        expect(inflate(mine), inflate(bytes('$sample.dogcampaign')));
        expect(codec.decode(mine), equals(json('$sample.json')));
        // For the tests of the game.
        File('$dir/${sample}_studio.dogcampaign').writeAsBytesSync(mine);
      });
    });
  }

  test('a campaign file is much smaller than its JSON', () {
    final text = File('$dir/campaign_sample.json').readAsBytesSync();
    expect(bytes('campaign_sample.dogcampaign').length * 10, lessThan(text.length));
  });

  test('both forms of a campaign file are read', () {
    final doc = json('campaign_sample.json');
    expect(codec.read(bytes('campaign_sample.dogcampaign')), equals(doc));
    expect(codec.read(File('$dir/campaign_sample.json').readAsBytesSync()), equals(doc));
    expect(codec.read([1, 2, 3]), isNull);
  });

  test('pictures and sounds that are kept from one time to the next are written as before', () async {
    final random = Random(3);
    String sound(int length) => base64Encode([for (var i = 0; i < length; i++) random.nextInt(256)]);
    final (first, second) = (sound(9000), sound(9000));
    // The same length and the same middle, but another text.
    final like = '${first.substring(0, 100)}${first[100] == 'A' ? 'B' : 'A'}${first.substring(101)}';
    final broken = '${first.substring(0, 200)}*${first.substring(201)}';
    final doc = {
      'audio': {for (final (i, data) in [first, second, first, like, broken].indexed) 'sound/$i': {'data': data}},
      'pictures': {'screen/a': {'pixel': second, 'name': broken}},
    };
    final plain = codec.encodeRaw(doc);
    await Base64Bytes.prepare(doc);
    expect(codec.encodeRaw(doc), plain);
    expect(codec.decode(codec.encode(doc)), equals(doc));
  });

  test('numbers keep their value', () {
    final value = {
      'n': [0, 127, 128, 1 << 40, 1000000000000000, -1, -(1 << 40), 0.5, -2.25, 1e16, 3.0],
    };
    final back = codec.decode(codec.encode(value)) as Map;
    expect(back['n'], [0, 127, 128, 1 << 40, 1000000000000000, -1, -(1 << 40), 0.5, -2.25, 1e16, 3]);
  });

  test('damaged files are refused without an error', () {
    final good = bytes('campaign_sample.dogcampaign');
    final damaged = <List<int>>[
      [],
      ascii.encode('DOGC'),
      [...ascii.encode('DOGC'), 2, ...good.sublist(5)],
      [...ascii.encode('DOGS'), ...good.sublist(4)],
      good.sublist(0, good.length ~/ 2),
    ];
    for (final d in damaged) {
      expect(codec.decode(d), isNull, reason: '${d.length} bytes');
    }
    final raw = inflate(good);
    final random = Random(1);
    for (var i = 0; i < 300; i++) {
      final broken = Uint8List.fromList(raw);
      for (var j = 0; j < 3; j++) {
        broken[random.nextInt(broken.length)] = random.nextInt(256);
      }
      final file = [...good.sublist(0, 5), ...const ZLibEncoder().encodeBytes(broken)];
      // Either refused or some campaign: no exception.
      codec.decode(file);
    }
    for (var i = 0; i < 100; i++) {
      final noise = [...ascii.encode('DOGC'), 1, for (var j = 0; j < 200; j++) random.nextInt(256)];
      expect(codec.decode(noise), isNull);
    }
  });
}
