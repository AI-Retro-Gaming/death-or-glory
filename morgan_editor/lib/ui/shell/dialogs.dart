import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import '../../models/contract.dart';
import '../../services/studio_storage.dart';
import '../theme.dart';

/// Asks for the settings; null when the dialog was left.
Future<StudioSettings?> askSettings(BuildContext context, StudioSettings now) => showDialog<StudioSettings>(context: context, builder: (_) => _Settings(now));

class _Settings extends StatefulWidget {
  final StudioSettings now;
  const _Settings(this.now);

  @override
  State<_Settings> createState() => _SettingsState();
}

class _SettingsState extends State<_Settings> {
  late final _root = TextEditingController(text: widget.now.dataRoot);
  late final _godot = TextEditingController(text: widget.now.godotPath);
  late bool _api = widget.now.apiEnabled;

  @override
  void dispose() {
    _root.dispose();
    _godot.dispose();
    super.dispose();
  }

  Widget _path(String label, String help, TextEditingController text) => Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 4, children: [
        Text(label, style: Type.strong),
        TextField(controller: text, style: Type.body, decoration: InputDecoration(helperText: help)),
      ]);

  @override
  Widget build(BuildContext context) => AlertDialog(
        title: const Text('Settings'),
        content: SizedBox(
          width: 560,
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, spacing: 16, children: [
            _path('Data folder of the game', 'morgan_godot/data. Empty: MORGAN_DATA_ROOT, or looked for above the editor', _root),
            _path('Godot, for playing a mission', 'Empty: GODOT_BIN, or "godot" on the path', _godot),
            InkWell(
              onTap: kDebugMode ? null : () => setState(() => _api = !_api),
              child: Row(children: [
                Checkbox(value: _api || kDebugMode, onChanged: kDebugMode ? null : (v) => setState(() => _api = v!)),
                const SizedBox(width: 8),
                const Expanded(
                  child: Text('Editor API on 127.0.0.1:$kEditorApiPort${kDebugMode ? ', always on in debug builds' : ': scripts on this computer can read and change the open campaign'}'),
                ),
              ]),
            ),
          ]),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(context, StudioSettings(dataRoot: _root.text.trim(), godotPath: _godot.text.trim(), apiEnabled: _api)),
            child: const Text('OK'),
          ),
        ],
      );
}
