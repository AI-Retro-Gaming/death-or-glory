import 'package:flutter/material.dart';
import '../audio/audio_page.dart';
import '../books/book_page.dart';
import '../campaign/campaign_page.dart';
import '../database/database_grid.dart';
import '../database/database_page.dart';
import '../dialogue/dialogues_page.dart';
import '../fields.dart';
import '../loot/loot_page.dart';
import '../mission/cell_fields.dart';
import '../mission/events_view.dart';
import '../mission/light_section.dart';
import '../mission/map_inspector.dart';
import '../mission/map_scene.dart';
import '../mission/mission_outline.dart';
import '../mission/settings_view.dart';
import '../mission/story_view.dart';
import '../pictures/picture_browser.dart';
import '../pictures/picture_page.dart';
import '../texts/texts_page.dart';
import '../view3d/models_page.dart';

/// The parts of a document around the window: what stands above it, itself, its content at the left and its
/// properties at the right.
class DocParts {
  final List<Widget> Function(BuildContext context) toolbar;
  final Widget body;
  final Widget? outline;
  final String outlineTitle;
  final Widget? inspector;
  const DocParts({required this.toolbar, required this.body, this.outline, this.outlineTitle = '', this.inspector});
}

extension Documents on Workspace {
  MissionState missionAt(int level) => state(DocRef.mission(level), () => MissionState(this, level));
  DbState tableAt(String key) => state(DocRef.table(key), () => DbState(this, DbTable.of(key)));
  LootState get loot => state(DocRef.loot, () => LootState(this));
  DialoguesState get dialogues => state(DocRef.dialogues, () => DialoguesState(this));
  TextsState get texts => state(DocRef.texts, () => TextsState(this));
  BookState bookAt(String key) => state(DocRef.book(key), () => BookState(this, key));
  CampaignState get campaign => state(DocRef.campaign, () => CampaignState(this));
  AudioState get audio => state(DocRef.audio, () => AudioState(this));
  PicturesState get pictures => state(DocRef.pictures, () => PicturesState(this));
  ModelsState get models => state(DocRef.models, ModelsState.new);
  PictureState pictureAt(String id) => state(DocRef.picture(id), () => PictureState(this, PictureId.parse(id)!));

  DocState stateOf(DocRef ref) => switch (ref.kind) {
        DocKind.campaign => campaign,
        DocKind.mission => missionAt(ref.level),
        DocKind.loot => loot,
        DocKind.database => tableAt(ref.key),
        DocKind.dialogues => dialogues,
        DocKind.texts => texts,
        DocKind.book => bookAt(ref.key),
        DocKind.pictures => pictures,
        DocKind.picture => pictureAt(ref.key),
        DocKind.audio => audio,
        DocKind.models => models,
      };

  String titleOf(DocRef ref) => switch (ref.kind) {
        DocKind.campaign => 'Campaign',
        DocKind.mission => project.missionOf(ref.level) == null ? 'Mission' : project.missionLabel(project.missionOf(ref.level)!),
        DocKind.loot => 'Items & loot',
        DocKind.database => DbTable.of(ref.key).label,
        DocKind.dialogues => 'Dialogues & texts',
        DocKind.texts => 'Find & translate',
        DocKind.book => '${mapOf(mapOf(project.doc['books'])[ref.key])['title'] ?? ref.key}',
        DocKind.pictures => 'Pictures',
        DocKind.picture => PictureId.parse(ref.key)?.label ?? ref.key,
        DocKind.audio => 'Sounds & music',
        DocKind.models => '3D models',
      };

  static IconData iconOf(DocRef ref) => switch (ref.kind) {
        DocKind.campaign => Icons.flag_outlined,
        DocKind.mission => Icons.map_outlined,
        DocKind.loot => Icons.redeem_outlined,
        DocKind.database => DbTable.of(ref.key).icon,
        DocKind.dialogues => Icons.forum_outlined,
        DocKind.texts => Icons.translate,
        DocKind.book => Icons.auto_stories_outlined,
        DocKind.pictures => Icons.photo_library_outlined,
        DocKind.picture => Icons.image_outlined,
        DocKind.audio => Icons.library_music_outlined,
        DocKind.models => Icons.view_in_ar,
      };

  DocParts partsOf(DocRef ref) {
    switch (ref.kind) {
      case DocKind.campaign:
        final s = campaign;
        return DocParts(
          toolbar: (c) => campaignToolbar(c, s),
          body: CampaignBody(s),
          inspector: s.view == CampaignView.overview ? CampaignInspector(s) : null,
        );
      case DocKind.mission:
        final s = missionAt(ref.level);
        final (body, inspector) = switch (s.view) {
          MissionView.map => (MapScene(s), MapInspector(s)),
          MissionView.events => (EventsView(s), EventInspector(s)),
          MissionView.story => (StoryView(s), null),
          MissionView.settings => (SettingsView(s), null),
          MissionView.view3d => (MissionIn3D(s), LightInspector(s)),
        };
        return DocParts(
          toolbar: (c) => [
            Segments(options: [for (final v in MissionView.values) (v, v.label)], value: s.view, onChanged: (v) => s.turnTo(v! as MissionView)),
            const SizedBox(width: 8),
            if (s.view == MissionView.map) ...mapToolbar(c, s),
            if (s.view == MissionView.events) ...eventsToolbar(c, s),
          ],
          body: body,
          outline: MissionOutline(s),
          outlineTitle: s.view == MissionView.events ? 'Rules of the mission' : 'On the map',
          inspector: inspector,
        );
      case DocKind.loot:
        final s = loot;
        return DocParts(toolbar: (c) => lootToolbar(c, s), body: LootBody(s), inspector: LootInspector(s));
      case DocKind.database:
        final s = tableAt(ref.key);
        return DocParts(toolbar: (c) => databaseToolbar(c, s), body: DatabaseGrid(s), inspector: DatabaseInspector(s));
      case DocKind.dialogues:
        final s = dialogues;
        return DocParts(
          toolbar: (c) => dialoguesToolbar(c, s),
          body: DialoguesBody(s),
          outline: DialoguesOutline(s),
          outlineTitle: 'Texts',
          inspector: s.kind == TextKind.names ? null : DialoguesInspector(s),
        );
      case DocKind.texts:
        final s = texts;
        return DocParts(toolbar: (c) => textsToolbar(c, s), body: TextsBody(s));
      case DocKind.book:
        final s = bookAt(ref.key);
        return DocParts(toolbar: (c) => bookToolbar(c, s), body: BookBody(s), outline: BookOutline(s), outlineTitle: 'Chapters', inspector: BookInspector(s));
      case DocKind.pictures:
        final s = pictures;
        return DocParts(
          toolbar: (c) => picturesToolbar(c, s),
          body: PicturesBody(s),
          outline: PicturesOutline(s),
          outlineTitle: 'Kinds',
          inspector: PicturesInspector(s),
        );
      case DocKind.audio:
        final s = audio;
        return DocParts(toolbar: (c) => audioToolbar(c, s), body: AudioBody(s), inspector: AudioInspector(s));
      case DocKind.models:
        return DocParts(toolbar: (_) => const [], body: ModelsBody(models));
      case DocKind.picture:
        final s = pictureAt(ref.key);
        return DocParts(
          toolbar: (c) => pictureToolbar(c, s),
          body: PicturePage(s),
          outline: PictureOutline(s),
          outlineTitle: s.id.kind == PictureKind.tile ? 'Set ${s.id.group}' : s.id.kind.label,
          inspector: PictureInspector(s),
        );
    }
  }

  /// Opens an exact place: the document, its view, what is chosen in it, and the field.
  void showSpot(Spot spot) {
    _openPlace(spot);
    spotlight.show(spot.field, reveal: () => showRight ? null : arrange(() => showRight = true));
  }

  void _openPlace(Spot spot) {
    final level = spot.level;
    switch (spot.area) {
      case Area.campaign:
        campaign.view = switch (spot.list) {
          'opening' || 'ending' || 'intro' => CampaignView.story,
          'music' || 'sounds' || 'name' => CampaignView.settings,
          _ => CampaignView.overview,
        };
        open(DocRef.campaign);
      case Area.tables:
        final key = kTables.any((t) => t.key == spot.list) ? spot.list : kTables.first.key;
        open(DocRef.table(key));
        tableAt(key).reveal(spot.index ?? 0);
      case Area.dialogues:
        open(DocRef.dialogues);
        dialogues.open(switch (spot.list) { 'texts' => TextKind.texts, 'translations' => TextKind.names, _ => TextKind.dialogues }, spot.key ?? '',
            page: spot.index ?? 0);
      case Area.books:
        final ref = DocRef.book(spot.key ?? '');
        if (!mapOf(project.doc['books']).containsKey(ref.key)) return open(DocRef.campaign);
        open(ref);
        final book = bookAt(ref.key);
        final part = RegExp(r'^parts/(\d+)').firstMatch(spot.field);
        if (spot.index != null) book.show(spot.index!, part: int.parse(part?[1] ?? '0'));
        if (spot.field.isNotEmpty) {
          book.update(() => book
            ..view = BookView.write
            ..shown = BookText.both);
        }
      case Area.pictures:
        final id = PictureId.parse(spot.key ?? '');
        open(id == null ? DocRef.pictures : DocRef.picture('$id'));
      case Area.audio:
        open(DocRef.audio);
        if (spot.key != null) audio.show(spot.key);
      case Area.map || Area.mission || Area.army || Area.events:
        if (level == null || project.missionOf(level) == null) return open(DocRef.campaign);
        open(DocRef.mission(level));
        _showInMission(missionAt(level), spot);
    }
  }

  void _showInMission(MissionState s, Spot spot) {
    if (spot.cell case (final int x, final int y)) return s.showCell(x, y);
    final place = switch (spot.list) {
      'army' => sel('slot', spot.index ?? 0),
      'reserve' || 'speakers' || 'floods' => sel(spot.list, 0, spot.key ?? ''),
      'waypoint' => sel('waypoint'),
      'own_heroes' || 'initial_enemies' || 'chests' => sel(spot.list, spot.index ?? 0),
      _ when kRuleLists.contains(spot.list) && spot.index != null => sel(spot.list, spot.index!, spot.action == null ? spot.condition : 'do/${spot.action}'),
      _ => null,
    };
    if (place != null && project.isThere(s.mission, place)) return s.show(place);
    if (place != null && kRuleLists.contains(place.kind) && project.isThere(s.mission, sel(place.kind, place.index))) return s.show(sel(place.kind, place.index));
    const story = {'briefing', 'story', 'start_dialogues', 'title', 'card'};
    s.update(() => s.view = switch (spot.area) {
          Area.events => MissionView.events,
          Area.mission => story.contains(spot.list) ? MissionView.story : MissionView.settings,
          _ => MissionView.map,
        });
  }
}
