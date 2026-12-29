import 'package:flutter/material.dart';
import 'fields.dart';
import 'pictures.dart';
import 'rows.dart';
import 'theme.dart';

/// Lets the user take a new leader or a copy of one of any open campaign, with the campaign he is from.
Future<(Json, CampaignFile)?> pickLeader(BuildContext context) {
  final studio = Studio.of(context);
  return showDialog<(Json, CampaignFile)>(context: context, builder: (_) => studio.around(const _LeaderPicker()));
}

class _LeaderPicker extends StatefulWidget {
  const _LeaderPicker();

  @override
  State<_LeaderPicker> createState() => _LeaderPickerState();
}

class _LeaderPickerState extends State<_LeaderPicker> {
  String _filter = '';

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final rows = [
      for (final f in p.files)
        for (final m in f.missions)
          for (final l in [...listOf(m['army']), ...mapOf(m['reserve']).values])
            if (l != null && '${l['name']} ${l['squad']?['name']} ${m['title']}'.toLowerCase().contains(_filter)) (f, m, l as Json),
    ];
    return AlertDialog(
      title: const Text('Add a leader'),
      content: SizedBox(
        width: 640,
        height: 480,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          TextField(
            autofocus: true,
            style: Type.body,
            decoration: const InputDecoration(prefixIcon: Icon(Icons.search, size: 15), hintText: 'Copy one: name, squad or mission'),
            onChanged: (v) => setState(() => _filter = v.toLowerCase()),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: ListView.builder(
              itemCount: rows.length,
              itemExtent: 38,
              itemBuilder: (context, i) {
                final (f, m, l) = rows[i];
                return ListRow(
                  '${l['name']}, ${l['squad']?['name']}',
                  detail: '${m['title']}${f == p.file ? '' : '  (${f.name})'}    AP ${l['ap']}  VP ${l['vp']}  BW ${l['bw']}',
                  lines: 2,
                  height: 38,
                  leading: CutBox(context.assets.figure('el', intOf(l['portrait_id'], 100) - 100)),
                  onTap: () => Navigator.pop(context, (l, f)),
                );
              },
            ),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, (CampaignEdits.newLeader(), p.file)), child: const Text('New leader')),
      ],
    );
  }
}
