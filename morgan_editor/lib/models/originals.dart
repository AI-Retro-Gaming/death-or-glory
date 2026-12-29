import 'campaign_schema.dart';
import 'compact_codec.dart';
import 'contract.dart';

export 'campaign_schema.dart';
export 'compact_codec.dart';

/// Tables an own campaign can have values of its own for (DogData.CAMPAIGN_TABLES).
const List<String> kCampaignTables = [
  'tile_table', 'spells', 'items', 'enemy_equipment_names', 'recruit_units', 'classes', 'start_armies',
];

/// Files of dog_extracted/ the editor reads.
const List<String> kOriginalFiles = [
  ...kCampaignTables, 'lfc_tables', 'dos_texts', 'dos_texts_en', 'translations_en',
];

/// Dialogues no original mission plays.
const List<int> kUnusedDialogues = [6, 7, 12, 25, 29, 34, 56, 66, 67, 68];

/// The data of the original game: read, never written. [campaign] holds its missions in the form of own ones.
class Originals {
  final Map<String, dynamic> tables;
  Json campaign;
  final List<String> portraits;
  final CampaignSchema schema;

  /// Reads and writes campaign files in their compact form (data/campaign_words.json).
  final CampaignCodec codec;

  /// [equipmentWorth] are the AP and VP of each piece of the enemies' equipment, of which the game's file has the names.
  Originals(Map<String, dynamic> tables, this.campaign,
      {Object? equipmentWorth, this.portraits = const [], this.schema = const CampaignSchema({}), this.codec = const CampaignCodec([])})
      : tables = {
          ...tables,
          if (tables['enemy_equipment_names'] case final List<dynamic> names)
            'enemy_equipment_names': <dynamic>[
              for (final (i, name) in names.indexed)
                name is Json ? name : <String, dynamic>{'name': name, 'ap': intOf(_worth(equipmentWorth, i, 0)), 'vp': intOf(_worth(equipmentWorth, i, 1))},
            ],
        } {
    schema
      ..learn(campaign)
      ..learn({for (final name in kCampaignTables) name: this.tables[name]}, type: 'tables');
  }

  static Object? _worth(Object? list, int piece, int which) => listOf(listOf(list).elementAtOrNull(piece)).elementAtOrNull(which);


  List<String> get dialogueKeys {
    final keys = mapOf(mapOf(tables['dos_texts'])['stseqs']).keys.toList();
    return keys..sort((a, b) => _number(a).compareTo(_number(b)));
  }

  static int _number(String key) => int.tryParse(key.replaceAll(RegExp(r'\D'), '')) ?? 0;

  static bool isUnused(String dialogue) => kUnusedDialogues.contains(_number(dialogue));

  /// Pages {speaker, portrait, text} of an original dialogue.
  List<Json> dialogue(String key, {required bool english}) {
    final pages = listOf(mapOf(mapOf(tables['dos_texts'])['stseqs'])[key]);
    final speeches = english ? listOf(mapOf(mapOf(tables['dos_texts_en'])['stseqs'])[key]) : const [];
    return [
      for (var i = 0; i < pages.length; i++)
        {
          'unit_id': pages[i]['unit_id'],
          'portrait': pages[i]['portrait'],
          'text': i < speeches.length ? speechText('${speeches[i][0]}', '${speeches[i][1]}') : listOf(pages[i]['lines']).join('\n'),
        },
    ];
  }

  /// Number and first words of the original texts about leaders ("infos") or last words ("deaths").
  List<(int, String)> texts(String section) {
    final all = mapOf(mapOf(tables['dos_texts'])[section]);
    return [
      for (final e in all.entries)
        if (listOf(e.value).isNotEmpty) (_number(e.key), listOf(e.value).join(' ')),
    ]..sort((a, b) => a.$1.compareTo(b.$1));
  }

  /// English name of a German one, '' when the original has none.
  String english(String german) {
    for (final section in mapOf(tables['translations_en']).values) {
      if (section is Map && section.containsKey(german)) return '${section[german]}';
    }
    return '';
  }
}

/// A speech as the game shows it.
String speechText(String name, String text) => name.isEmpty ? '"$text"' : '($name)\n"$text"';
