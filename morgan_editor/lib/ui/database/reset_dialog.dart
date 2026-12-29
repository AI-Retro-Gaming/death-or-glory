import 'package:flutter/material.dart';
import '../../models/table_records.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';
import 'database_page.dart';

/// Gives a table back to the original, or only its changed records. What the campaign has added goes only when nothing
/// names it any more; the places that do are listed.
Future<void> resetTable(BuildContext context, DbTable table) async {
  final studio = Studio.of(context);
  await showDialog<void>(context: context, builder: (_) => studio.around(_ResetDialog(table)));
}

class _ResetDialog extends StatelessWidget {
  final DbTable table;
  const _ResetDialog(this.table);

  static const int _most = 12;

  @override
  Widget build(BuildContext context) {
    final p = context.project;
    final key = table.key;
    final numbers = p.recordNumbers(key);
    final added = [for (final i in numbers) if (p.isAdded(key, i)) i];
    final changed = [for (final i in numbers) if (!p.isAdded(key, i) && p.isOwnRecord(key, i)) i];
    final used = p.usedAdded(key);
    final uses = [for (final e in used.entries) for (final u in e.value) (table.nameOf(p, e.key), u)];
    String some(List<int> of) => '${of.take(5).map((i) => table.nameOf(p, i)).join(', ')}${of.length > 5 ? ' and ${of.length - 5} more' : ''}';
    void close(VoidCallback run) {
      Navigator.pop(context);
      run();
    }

    return AlertDialog(
      title: Text('Reset ${table.label.toLowerCase()}'),
      content: SizedBox(
        width: 560,
        child: SingleChildScrollView(
          child: Rows([
            if (changed.isNotEmpty) Text('${changed.length} changed: ${some(changed)}. They get their original values back.', style: Type.body),
            if (added.isNotEmpty) Text('${added.length} added: ${some(added)}. A full reset removes them.', style: Type.body),
            if (used.isNotEmpty) ...[
              Problem('${used.length} of the added are still used. Before a full reset, take them out here:'),
              for (final (name, u) in uses.take(_most))
                ListRow(name, detail: u.text, icon: Icons.subdirectory_arrow_right, onTap: () => close(() => context.workspace.goTo(u.spot))),
              if (uses.length > _most) Note('and ${uses.length - _most} more'),
            ],
          ]),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        if (added.isNotEmpty && changed.isNotEmpty) OutlinedButton(onPressed: () => close(() => p.resetRecords(key)), child: const Text('Reset changed records only')),
        FilledButton(onPressed: used.isNotEmpty ? null : () => close(() => p.dropTable(key)), child: Text(added.isEmpty ? 'Reset' : 'Reset and remove the added')),
      ],
    );
  }
}
