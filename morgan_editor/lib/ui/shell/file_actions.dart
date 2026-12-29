import 'package:flutter/material.dart';
import '../../models/test_party.dart';
import '../../services/studio_storage.dart';
import '../fields.dart';
import 'test_play_dialog.dart';

/// What the window does with campaigns, their files and the game.
class FileActions {
  final Workspace workspace;
  final StudioSettings Function() settings;
  const FileActions(this.workspace, this.settings);

  StudioProject get p => workspace.project;

  /// Runs something that works on files and says how it went.
  Future<void> _run(BuildContext context, Future<String> Function() work) async {
    workspace.flush();
    String result;
    try {
      result = await work();
    } on Object catch (e) {
      result = 'This failed: ${e is FormatException ? e.message : e}';
    }
    if (context.mounted && result.isNotEmpty) say(context, result);
  }

  /// A browser that only downloads does not say how it ended.
  Future<bool> _arrived(BuildContext context, String name) async =>
      context.mounted &&
      await confirm(context, 'The browser was given "$name" to download. Is it there?', action: 'It is there');

  Future<void> save(BuildContext context) => _run(context, () => StudioStorage.save(p));

  Future<void> toFile(BuildContext context, {bool other = false}) =>
      _run(context, () => StudioStorage.toFile(p, other: other, arrived: (name) => _arrived(context, name)));

  Future<void> toParts(BuildContext context) => _run(context, () => StudioStorage.toParts(p));

  Future<void> open(BuildContext context) => _run(context, () async => (await StudioStorage.openCampaigns(p)).join('\n'));

  Future<void> create(BuildContext context, {CampaignFile? from}) async {
    workspace.flush();
    final name = await askText(context, from == null ? 'New campaign' : 'Editable copy of "${from.name}"',
        initial: from == null ? '' : '${from.name} 2', action: 'Create');
    if (name != null && name.isNotEmpty) p.addCampaign(name, from: from);
  }

  Future<void> delete(BuildContext context) async {
    workspace.flush();
    final f = p.file;
    final what = !StudioStorage.inBrowser
        ? 'Its last saved state stays in data/campaigns/.backup.'
        : f.savedAs.isEmpty
            ? 'It is in no file: it will be gone.'
            : f.dirty
                ? 'The file ${f.savedAs} stays, without the changes made since.'
                : 'The file ${f.savedAs} stays.';
    if (!await confirm(context, 'Delete the campaign "${f.name}"${StudioStorage.inBrowser ? ' from this browser' : ''}? $what', action: 'Delete') || !context.mounted) return;
    await _run(context, () async {
      if (!p.files.contains(f)) return '';
      // Another campaign can be open by now.
      await StudioStorage.deleteFile(p, f);
      p.closeId(f.id);
      return '';
    });
  }

  /// Plays [Workspace.playMission] with the active one of its parties. The parties are shown first when the user wants to
  /// change them ([ask]), and when the active one names something the campaign no longer has.
  Future<void> play(BuildContext context, {bool ask = false}) async {
    final main = workspace.playMission;
    if (main == null) return;
    var parties = workspace.partiesOf(main);
    if (ask || TestParties.missing(p, parties.active.party).isNotEmpty) {
      final (chosen, play) = await askTestPlay(context, parties) ?? (parties, false);
      workspace.keepParties(parties = chosen);
      if (!play || !context.mounted) return;
    }
    final hear = workspace.startTrace();
    await _run(context, () => StudioStorage.testPlay(p, settings(), {...parties.active.party, 'level': intOf(main['level']), 'run': workspace.trace!.run}, hear));
  }
}
