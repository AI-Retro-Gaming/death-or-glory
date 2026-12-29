import 'package:flutter/material.dart';

/// Asks before something is lost.
Future<bool> confirm(BuildContext context, String question, {String action = 'Delete'}) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: SizedBox(width: 400, child: Text(question)),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          FilledButton(autofocus: true, onPressed: () => Navigator.pop(context, true), child: Text(action)),
        ],
      ),
    ) ??
    false;

/// Says something that should not pass by unread.
Future<void> tell(BuildContext context, String title, String text) => showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: SizedBox(width: 560, child: SingleChildScrollView(child: SelectableText(text))),
        actions: [FilledButton(autofocus: true, onPressed: () => Navigator.pop(context), child: const Text('OK'))],
      ),
    );

/// Asks for one line of text; null when it was left.
Future<String?> askText(BuildContext context, String title, {String initial = '', String label = 'Name', String? help, String action = 'OK'}) {
  final text = TextEditingController(text: initial)..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: TextField(
          controller: text,
          autofocus: true,
          decoration: InputDecoration(hintText: label, helperText: help),
          onSubmitted: (v) => Navigator.pop(context, v.trim()),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(onPressed: () => Navigator.pop(context, text.text.trim()), child: Text(action)),
      ],
    ),
  );
}

void say(BuildContext context, String text) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(text), width: 560, duration: Duration(seconds: 4 + text.length ~/ 30)));
