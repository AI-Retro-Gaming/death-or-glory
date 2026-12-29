import 'package:flutter/material.dart';
import 'fields.dart';
import 'theme.dart';

/// Shows what cannot come along from the campaign [from] as it is, and lets the user decide. [work] is what the
/// transfer does. Returns the answers for it, at once when there is nothing to decide or to know; null when the user
/// leaves everything as it is.
Future<Map<String, String>?> reviewTransfer(BuildContext context, CampaignFile from, String title, void Function(Transfer t) work, {String action = 'Import'}) async {
  final studio = Studio.of(context);
  if (from == studio.project.file || !studio.project.planTransfer(from, work).needsReview) return const {};
  return showDialog<Map<String, String>>(context: context, builder: (_) => studio.around(_TransferDialog(from, title, work, action)));
}

/// "2 dialogues, 1 picture": what a transfer brought.
String broughtBy(Transfer t) => t.brought.entries.map((e) {
      final n = e.value.length;
      return '$n ${n == 1 ? e.key : switch (e.key) { 'hero' => 'heroes', 'class' => 'classes', 'terrain' => 'terrains', 'text about a leader' => 'texts about leaders', 'piece of equipment' => 'pieces of equipment', _ => '${e.key}s' }}';
    }).join(', ');

class _TransferDialog extends StatefulWidget {
  final CampaignFile from;
  final String title;
  final void Function(Transfer t) work;
  final String action;
  const _TransferDialog(this.from, this.title, this.work, this.action);

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  final Map<String, String> _answers = {};

  @override
  Widget build(BuildContext context) {
    final plan = context.project.planTransfer(widget.from, widget.work, answers: _answers);
    final open = plan.choices.values.where((c) => c.answer == null).length;
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 620,
        child: SingleChildScrollView(
          child: FormScope(
            labelWidth: 250,
            child: Rows([
              Note('${widget.action == 'Add' ? 'Into' : 'From "${widget.from.name}" into'} "${context.project.file.name}".${plan.brought.isEmpty ? '' : ' Comes along: ${broughtBy(plan)}.'}'),
              if (plan.choices.isNotEmpty) ...[
                const Text('To decide', style: Type.strong),
                for (final c in plan.choices.values)
                  Row(crossAxisAlignment: CrossAxisAlignment.start, spacing: 12, children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(c.what, style: Type.strong),
                        Text(c.why, style: Type.small),
                      ]),
                    ),
                    SizedBox(
                      width: 270,
                      child: ChoiceFace(
                        c.options.where((o) => o.$1 == c.answer).firstOrNull?.$2 ?? 'Choose',
                        onPressed: (anchor) async {
                          final i = await pickFrom(anchor, [for (final o in c.options) (o.$1, o.$2)], now: c.options.indexWhere((o) => o.$1 == c.answer));
                          if (i != null) setState(() => _answers[c.key] = c.options[i].$1);
                        },
                      ),
                    ),
                  ]),
              ],
              if (plan.notes.isNotEmpty) ...[
                const Text('Different here', style: Type.strong),
                for (final n in plan.notes) Note(n),
              ],
            ]),
          ),
        ),
      ),
      actions: [
        if (open > 0) Text(open == 1 ? 'One choice is open' : '$open choices are open', style: Type.small.copyWith(color: Tone.warn)),
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: open > 0 ? null : () => Navigator.pop(context, _answers), child: Text(widget.action)),
      ],
    );
  }
}
