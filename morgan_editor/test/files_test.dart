import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/studio_project.dart';
import 'package:morgan_editor/services/studio_storage.dart';
import 'package:morgan_editor/services/studio_storage_io.dart' show exportCampaign, readCampaign, saveAll;
import 'game_data.dart';

void main() {
  late Directory dir;
  late StudioProject p;
  String file(String name) => '${dir.path}/data/campaigns/$name';

  setUp(() async {
    dir = copyGame();
    p = StudioProject();
    await StudioStorage.load(p, '${dir.path}/data');
  });
  tearDown(() => dir.deleteSync(recursive: true));

  group('files', () {
    test('a campaign is written and read again', () async {
      p.addCampaign('Probe', from: p.files.first);
      p.edit(() => p.ownTable('items'));
      expect(await saveAll(p), ['probe.json']);
      expect(p.dirty, isFalse);
      final again = StudioProject();
      await StudioStorage.load(again, '${dir.path}/data');
      expect(again.files.map((f) => f.id), ['original', 'probe']);
      expect(again.file.missions.length, 17);
      expect(again.doc.containsKey('tables'), isFalse, reason: 'a table like the original one is left out');
      expect(await saveAll(again), isEmpty);
    });

    test('a copy to pass on is compact by default, JSON on request, and both open again', () async {
      p.addCampaign('Probe', from: p.files.first);
      final compact = '${dir.path}/probe.dogcampaign';
      final text = '${dir.path}/probe.json';
      await exportCampaign(p, compact, p.doc);
      await exportCampaign(p, text, p.doc);
      expect(File(compact).readAsBytesSync().sublist(0, 4), 'DOGC'.codeUnits);
      expect(File(compact).lengthSync() * 4, lessThan(File(text).lengthSync()));
      for (final path in [compact, text]) {
        expect(await readCampaign(p, path), equals(p.slim(p.doc)));
      }
      p.edit(() => p.doc['name'] = 'Anders');
      expect(p.importCampaign(await readCampaign(p, compact)), '');
      expect(p.doc['name'], 'Probe');
    });

    test('the state before the session stays in the backup folder', () async {
      p.addCampaign('Probe');
      await saveAll(p);
      final first = File(file('probe.json')).readAsStringSync();
      p.edit(() => p.doc['name'] = 'Anders');
      await saveAll(p);
      expect(File(file('.backup/probe.json')).readAsStringSync(), first);
      expect(File(file('.backup/.gdignore')).existsSync(), isTrue);
      expect(File(file('probe.json')).readAsStringSync(), contains('Anders'));
      final last = File(file('probe.json')).readAsStringSync();
      await StudioStorage.deleteFile(p, p.file);
      expect(File(file('probe.json')).existsSync(), isFalse);
      expect(File(file('.backup/probe.json')).readAsStringSync(), last);
    });

    test('a file that cannot be opened is named, the others are opened', () async {
      p.addCampaign('Probe');
      await saveAll(p);
      final text = File(file('probe.json')).readAsStringSync();
      File(file('bad.json')).writeAsStringSync('{');
      File(file('bytes.json')).writeAsBytesSync([0xff, 0xfe, 0x00]);
      File(file('twin.json')).writeAsStringSync(text);
      File(file('wrong.json')).writeAsStringSync(text.replaceFirst('"missions": [', '"missions": [3'));
      final again = StudioProject();
      final closed = await StudioStorage.load(again, '${dir.path}/data');
      expect(closed.map((c) => c.split(RegExp('[ :]')).first), ['bad.json', 'bytes.json', 'twin.json', 'wrong.json']);
      expect(again.files.map((f) => f.id), ['original', 'probe']);
      expect(File(file('twin.json')).readAsStringSync(), text);
    });

    test('what is changed during a save is still to be saved, and saves do not meet', () async {
      p.addCampaign('Probe');
      final saves = [saveAll(p), saveAll(p), StudioStorage.saveSettings(const StudioSettings())];
      // The first save has taken its state once its file appears.
      while (!File(file('probe.json.tmp')).existsSync() && !File(file('probe.json')).existsSync()) {
        await Future<void>.delayed(Duration.zero);
      }
      p.edit(() => p.doc['name'] = 'Später');
      await saves.first;
      expect(p.dirty || File(file('probe.json')).readAsStringSync().contains('Später'), isTrue);
      await Future.wait(saves);
      await saveAll(p);
      expect(File(file('probe.json')).readAsStringSync(), contains('Später'));
      expect(p.dirty, isFalse);
    });

    test('a change from outside is kept', () async {
      p.addCampaign('Probe');
      await saveAll(p);
      File(file('probe.json')).writeAsStringSync('from outside');
      p.edit(() => p.doc['name'] = 'Anders');
      final said = (await saveAll(p)).single;
      final kept = RegExp(r'\.backup/(probe .+\.json)').firstMatch(said)![1]!;
      expect(File(file('.backup/$kept')).readAsStringSync(), 'from outside');
      p.edit(() => p.doc['name'] = 'Noch anders');
      expect(await saveAll(p), ['probe.json']);
    });

    test('a file with another name than its key gets that of the key', () async {
      p.addCampaign('Probe');
      await saveAll(p);
      File(file('probe.json')).renameSync(file('Kampagne.json'));
      final again = StudioProject();
      await StudioStorage.load(again, '${dir.path}/data');
      again.edit(() => again.doc['name'] = 'Anders');
      await saveAll(again);
      expect(File(file('Kampagne.json')).existsSync(), isFalse);
      expect(File(file('probe.json')).readAsStringSync(), contains('Anders'));
    });
  });
}
