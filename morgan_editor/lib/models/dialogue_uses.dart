import 'picture_edits.dart';
import 'scene.dart';
import 'spot.dart';
import 'studio_project.dart';

export 'picture_edits.dart' show Use;
export 'spot.dart';

extension DialogueUses on StudioProject {
  /// Where missions show a dialogue.
  List<Use> usesOfDialogue(String key) => [
        for (final m in file.missions) ...[
          if (listOf(m['start_dialogues']).contains(key)) (text: '${missionLabel(m)}: at the start', spot: Spot(Area.mission, level: intOf(m['level']))),
          for (final list in kRuleLists)
            for (final (i, e) in listOf(m[list]).indexed) ...[
              if (listOf(e['dialogues']).contains(key))
                (text: '${missionLabel(m)}: ${nameOf(m, sel(list, i))}', spot: Spot(Area.events, level: intOf(m['level']), list: list, index: i)),
              for (final (k, a) in listOf(e['do']).indexed)
                if (a['type'] == 'dialogue' && a['dialogue'] == key)
                  (text: '${missionLabel(m)}: ${nameOf(m, sel(list, i))}', spot: Spot(Area.events, level: intOf(m['level']), list: list, index: i, action: k)),
            ],
        ],
      ];

  /// The leaders who have an own text about them.
  List<Use> usesOfText(int id) => [
        for (final m in file.missions) ...[
          for (final (i, l) in listOf(m['army']).indexed)
            if (l is Json && (l['info_text'] == id || l['death_text'] == id))
              (text: '${l['name']}, ${missionLabel(m)}', spot: Spot(Area.army, level: intOf(m['level']), list: 'army', index: i)),
          for (final e in mapOf(m['reserve']).entries)
            if (e.value['info_text'] == id || e.value['death_text'] == id)
              (text: '${e.value['name']}, ${missionLabel(m)}', spot: Spot(Area.army, level: intOf(m['level']), list: 'reserve', key: e.key)),
        ],
      ];
}
