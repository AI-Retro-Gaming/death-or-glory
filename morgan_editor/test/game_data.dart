import 'dart:convert';
import 'dart:io';
import 'package:morgan_editor/models/bitmap_font.dart';
import 'package:morgan_editor/models/campaign_edits.dart';
import 'package:morgan_editor/models/studio_project.dart';

/// The game's folder above the editor.
final String game = '${Directory.current.parent.path}/morgan_godot'.replaceAll('\\', '/');

Object? readData(String path) => jsonDecode(File('$game/data/$path').readAsStringSync());

Object? readAsset(String path) => jsonDecode(File('$game/assets/$path').readAsStringSync());

Originals readOriginals() => Originals(
      {for (final name in kOriginalFiles) name: readData('dog_extracted/$name.json')},
      readData('templates/original_missions.json') as Json,
      equipmentWorth: readData('equipment_values.json'),
      portraits: [
        for (final f in Directory('$game/assets/dos/portraits').listSync())
          if (f.path.endsWith('.png')) f.uri.pathSegments.last.replaceFirst('.png', ''),
      ],
      schema: CampaignSchema.fromJson(readData('campaign_schema.json')),
      codec: CampaignCodec(CampaignCodec.wordsOf(readData('campaign_words.json'))),
    );

/// A project with the original campaign, and an own one that is open.
StudioProject openProject() => StudioProject()
  ..open(readOriginals(), [])
  ..addCampaign('Probe');

/// A copy of the game's data in a folder of its own, and of the few pictures the tests need.
Directory copyGame() {
  final dir = Directory.systemTemp.createTempSync('morgan_editor_test');
  for (final folder in ['data/dog_extracted', 'data/templates', 'assets/dos/font', 'assets/dos/portraits', 'assets/tiles']) {
    final to = Directory('${dir.path}/$folder')..createSync(recursive: true);
    for (final f in Directory('$game/$folder').listSync().whereType<File>()) {
      if (f.path.endsWith('.json') || f.path.endsWith('.png')) f.copySync('${to.path}/${f.uri.pathSegments.last}');
    }
  }
  for (final name in ['campaign_schema.json', 'campaign_words.json', 'equipment_values.json']) {
    File('$game/data/$name').copySync('${dir.path}/data/$name');
  }
  return dir;
}

BitmapFont readFont() => BitmapFont(mapOf(mapOf(readAsset('dos/font/gothic1.json'))['glyphs']));
