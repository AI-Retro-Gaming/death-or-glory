import 'package:flutter/material.dart';
import '../fields.dart';
import '../pictures.dart';
import '../transfer_dialog.dart';

/// Asks for title, size and ground of a new map and adds it, as a second map of the mission [secondOf] if given; it
/// is opened then.
Future<void> newMission(BuildContext context, {int? secondOf}) async {
  final studio = Studio.of(context);
  final p = studio.project;
  var title = secondOf == null ? 'Neue Mission' : 'Zweite Karte';
  var width = 30;
  var height = 40;
  var tileSet = 1;
  var ground = p.usualGround(tileSet);
  final wrong = <String>{};
  final ok = await showDialog<bool>(
    context: context,
    builder: (context) => studio.around(StatefulBuilder(builder: (context, refresh) {
      Widget size(String label, int value, int max, ValueChanged<int> take) => NumberBox.of(
          id: 'new/$label',
          label: label,
          value: value,
          min: kMinSize,
          max: max,
          onChanged: (v) => take(v!),
          onWrong: (now) => refresh(() => now ? wrong.add(label) : wrong.remove(label)));
      return AlertDialog(
        title: Text(secondOf == null ? 'New mission' : 'Second map'),
        content: SizedBox(
          width: 400,
          child: Rows([
            BoundText(id: 'new/title', label: 'Title', value: title, onChanged: (v) => title = v),
            size('Columns', width, kMaxWidth, (v) => width = v),
            size('Rows', height, kMaxHeight, (v) => height = v),
            ChoiceBox.of(
                label: 'Tile set',
                value: tileSet,
                options: [for (var i = 1; i <= kTileSets; i++) (i, 'Set $i')],
                onChanged: (v) => refresh(() {
                      tileSet = v as int;
                      ground = p.usualGround(tileSet);
                    })),
            TileBox(label: 'Ground', set: tileSet, value: ground, onChanged: (v) => refresh(() => ground = v ?? 0)),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(onPressed: wrong.isEmpty ? () => Navigator.pop(context, true) : null, child: const Text('Create')),
        ],
      );
    })),
  );
  if (ok != true) return;
  p.addMission(title: title, width: width, height: height, tileSet: tileSet, ground: ground, secondOf: secondOf);
  studio.workspace.open(DocRef.mission(p.level));
}

/// Lets the user take missions out of the other open campaigns, with everything they need.
Future<void> copyMissions(BuildContext context) async {
  final studio = Studio.of(context);
  final p = studio.project;
  final options = <(Object?, String)>[
    for (final f in p.files)
      if (f != p.file) ...[
        (kGroup, f.name),
        for (final m in f.listed) ((f, m), '${f.missions.indexOf(m) + 1}  ${m['title']}'),
      ],
  ];
  final chosen = await showDialog<(CampaignFile, Json)>(
    context: context,
    builder: (context) => SimpleDialog(title: const Text('Copy a mission of another campaign'), children: [
      for (final (value, label) in options)
        value == kGroup
            ? Padding(padding: const EdgeInsets.fromLTRB(24, 10, 24, 2), child: Text(label, style: Theme.of(context).textTheme.bodySmall))
            : SimpleDialogOption(onPressed: () => Navigator.pop(context, value), child: Text(label)),
    ]),
  );
  if (chosen == null || !context.mounted) return;
  takeMission(context, chosen.$1, chosen.$2);
}

/// Copies a mission into the open campaign and opens it, after a look at what has no place there.
Future<void> takeMission(BuildContext context, CampaignFile from, Json mission) async {
  final p = context.project;
  final workspace = context.workspace;
  final answers = await reviewTransfer(context, from, 'Copy "${mission['title']}"', (t) => t.mission(mission));
  if (answers == null) return;
  final done = p.copyMission(from, mission, answers: answers);
  workspace.open(DocRef.mission(p.level));
  if (context.mounted) say(context, ['Copied "${mission['title']}".', if (done.brought.isNotEmpty) 'With it came ${broughtBy(done)}.'].join('\n'));
}

Future<void> deleteMission(BuildContext context, Json mission) async {
  final p = context.project;
  final second = mission.containsKey('second_map_of');
  if (await confirm(context, second ? 'Delete the second map "${mission['title']}"?' : 'Delete the mission "${mission['title']}" with its maps and events?')) {
    p.removeMission(intOf(mission['level']));
  }
}

Future<void> missionAsCampaign(BuildContext context, Json mission) async {
  final name = await askText(context, 'A campaign of its own with "${mission['title']}"', initial: '${mission['title']}', action: 'Create');
  if (name == null || name.isEmpty || !context.mounted) return;
  final done = context.project.missionAsCampaign(name, mission);
  if (!done.needsReview) return;
  await tell(context, 'What is different in "$name"', [
    for (final c in done.choices.values) '${c.what}: ${c.options.firstWhere((o) => o.$1 == c.answer).$2.toLowerCase()}. ${c.why}.',
    ...done.notes,
  ].join('\n\n'));
}
