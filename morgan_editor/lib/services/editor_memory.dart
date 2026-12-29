import 'dart:async';

/// What the editor remembers by itself from one run to the next, beside the campaigns and never part of one: the parties
/// of test plays, the sizes of the panels, own templates. Each key is stored alone, so two windows do not undo what
/// the other one has stored under another key.
class EditorMemory {
  static const Duration _delay = Duration(milliseconds: 600);

  final Map<String, Object?> _values;
  final Future<void> Function(String key, Object? value)? _write;
  final Set<String> _changed = {};
  Timer? _timer;

  /// Without [write] nothing outlives this run.
  EditorMemory([Map<String, Object?>? values, this._write]) : _values = values ?? {};

  Object? operator [](String key) => _values[key];

  /// Keeps a value that JSON can hold; null forgets the key.
  void operator []=(String key, Object? value) {
    value == null ? _values.remove(key) : _values[key] = value;
    if (_write == null) return;
    _changed.add(key);
    _timer?.cancel();
    _timer = Timer(_delay, flush);
  }

  /// Stores what has changed, at once.
  Future<void> flush() async {
    _timer?.cancel();
    final keys = [..._changed];
    _changed.clear();
    for (final key in keys) {
      await _write!(key, _values[key]);
    }
  }
}
