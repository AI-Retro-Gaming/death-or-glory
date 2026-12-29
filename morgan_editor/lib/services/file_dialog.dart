import 'dart:convert';
import 'dart:io';

/// The file dialogs of the desktop, without a plugin: each system brings a program that shows them.
abstract class FileDialog {
  /// Paths of the chosen files, empty when the dialog was left.
  static Future<List<String>> open(String what, List<String> endings, {bool many = false}) async {
    final patterns = endings.map((e) => '*.$e');
    final out = Platform.isWindows
        ? await _powerShell("\$d = New-Object System.Windows.Forms.OpenFileDialog; \$d.Multiselect = \$$many; "
            "\$d.Filter = '${forPowerShell('$what (${patterns.join(', ')})|${patterns.join(';')}|All files|*.*')}'")
        : Platform.isMacOS
            ? await _run('osascript', ['-e', 'set out to ""', '-e', 'repeat with f in (choose file with prompt "Open: $what" with multiple selections allowed)', '-e', 'set out to out & POSIX path of f & linefeed', '-e', 'end repeat', '-e', 'out'])
            : await _run('zenity', ['--file-selection', '--title=Open: $what', if (many) '--multiple', '--separator=\n', '--file-filter=$what | ${patterns.join(' ')}']);
    return many ? out : out.take(1).toList();
  }

  /// The path to write to, null when the dialog was left. An ending the user leaves out is that of [name].
  static Future<String?> save(String what, String name) async {
    final ending = name.split('.').last;
    final out = Platform.isWindows
        ? await _powerShell("\$d = New-Object System.Windows.Forms.SaveFileDialog; \$d.FileName = '${forPowerShell(name)}'; \$d.DefaultExt = '$ending'; "
            "\$d.Filter = '${forPowerShell('$what (*.$ending)|*.$ending|All files|*.*')}'")
        : Platform.isMacOS
            ? await _run('osascript', ['-e', 'on run a', '-e', 'POSIX path of (choose file name with prompt "Save: $what" default name (item 1 of a))', '-e', 'end run', name])
            : await _run('zenity', ['--file-selection', '--save', '--confirm-overwrite', '--title=Save: $what', '--filename=$name']);
    final path = out.firstOrNull;
    return path == null || path.split(RegExp(r'[/\\]')).last.contains('.') ? path : '$path.$ending';
  }

  /// A folder, null when the dialog was left.
  static Future<String?> folder(String what) async {
    final out = Platform.isWindows
        ? await _powerShell("\$d = New-Object System.Windows.Forms.FolderBrowserDialog; \$d.Description = '${forPowerShell(what)}'", result: 'SelectedPath')
        : Platform.isMacOS
            ? await _run('osascript', ['-e', 'on run a', '-e', 'POSIX path of (choose folder with prompt (item 1 of a))', '-e', 'end run', what])
            : await _run('zenity', ['--file-selection', '--directory', '--title=$what']);
    return out.firstOrNull;
  }

  static Future<List<String>> _powerShell(String dialog, {String result = 'FileNames'}) => _run('powershell', [
        '-NoProfile',
        '-STA',
        '-Command',
        // The dialog belongs to a window of its own that stays on top, or it would open behind the editor.
        '[Console]::OutputEncoding = [Text.Encoding]::UTF8; Add-Type -AssemblyName System.Windows.Forms; $dialog; '
            r'$w = New-Object System.Windows.Forms.Form -Property @{TopMost = $true}; if ($d.ShowDialog($w) -eq "OK") { $d.' '$result }',
      ]);

  static Future<List<String>> _run(String program, List<String> arguments) async {
    final result = await Process.run(program, arguments, stdoutEncoding: utf8, stderrEncoding: utf8);
    return const LineSplitter().convert('${result.stdout}').where((l) => l.trim().isNotEmpty).toList();
  }
}

/// A text for single quotes of PowerShell, which takes the typographic ones for quotes as well.
String forPowerShell(String text) => text.replaceAllMapped(RegExp("['\u2018-\u201B]"), (m) => m[0]! * 2);
