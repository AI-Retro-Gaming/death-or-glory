import 'package:flutter/material.dart';
import '../../models/manuscript.dart';
import '../fields.dart';
import '../rows.dart';
import '../theme.dart';

/// Shows what a file with English texts would change. Returns the texts the user takes, null when he leaves it.
Future<List<T>?> reviewTranslation<T extends TranslationMatch>(BuildContext context, String file, Translation<T> plan) {
  final studio = Studio.of(context);
  return showDialog<List<T>>(context: context, builder: (_) => studio.around(_Review<T>(file, plan)));
}

class _Review<T extends TranslationMatch> extends StatefulWidget {
  final String file;
  final Translation<T> plan;
  const _Review(this.file, this.plan);

  @override
  State<_Review<T>> createState() => _ReviewState<T>();
}

class _ReviewState<T extends TranslationMatch> extends State<_Review<T>> {
  /// Those that are not sure wait for somebody who has compared them.
  late final Set<T> _taken = {for (final m in widget.plan.matches) if (m.kind == MatchKind.exact) m};

  /// Where each one goes: an ambiguous one can be sent to another of its places.
  late final Map<T, T> _to = {for (final m in widget.plan.matches) m: m};

  /// Those that are shown to their end.
  final Set<T> _open = {};

  T? _candidate(T m, String place) => m.candidates.cast<T>().where((c) => c.place == place).firstOrNull;

  /// Who goes to a place now.
  T? _at(String place) => widget.plan.matches.where((o) => _to[o]!.place == place).firstOrNull;

  /// The places [m] can be sent to: those where nobody goes who cannot take its own one.
  List<T> _choices(T m) => [
        for (final c in m.candidates.cast<T>())
          if (_at(c.place) case final other when other == null || other == m || _candidate(other, _to[m]!.place) != null) c,
      ];

  /// Sends [m] to another place; who had it takes the one [m] leaves.
  void _send(T m, T to) => setState(() {
        final other = _at(to.place);
        if (other != null && other != m) _to[other] = _candidate(other, _to[m]!.place)!;
        _to[m] = to;
        _taken.add(m);
      });

  @override
  Widget build(BuildContext context) {
    final plan = widget.plan;
    final replaced = plan.matches.where((m) => m.before.isNotEmpty).length;
    int count(MatchKind kind) => plan.matches.where((m) => m.kind == kind).length;
    final (ambiguous, position) = (count(MatchKind.ambiguous), count(MatchKind.position));
    return AlertDialog(
      title: Text('English text from "${widget.file}"'),
      content: SizedBox(
        width: 980,
        height: 560,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 6, children: [
          Note([
            '${plan.matches.length} new or changed',
            if (replaced > 0) '$replaced replace an English text',
            if (ambiguous > 0) '$ambiguous whose German text is there several times',
            if (position > 0 && !plan.byOrder) '$position whose German text has changed since the export',
            if (plan.unmatched.isNotEmpty) '${plan.unmatched.length} without a place',
            if (plan.missing.isNotEmpty) '${plan.missing.length} still without English',
          ].join(', ')),
          if (plan.byOrder) const Problem('The file has no marks of an exported book. Its texts are matched by their order alone.'),
          if (ambiguous + position > 0) const Note('What is not sure is not ticked: compare the German and the English text first. A click on a row shows them in full.'),
          Row(children: [
            SizedBox(
              width: 210,
              child: Row(children: [
                Checkbox(
                  tristate: true,
                  value: _taken.isEmpty ? false : (_taken.length == plan.matches.length ? true : null),
                  onChanged: (_) => setState(() => _taken.length == plan.matches.length ? _taken.clear() : _taken.addAll(plan.matches)),
                ),
                const Text('All', style: Type.small),
              ]),
            ),
            const Expanded(child: Text('German', style: Type.small)),
            const SizedBox(width: 12),
            const Expanded(child: Text('English', style: Type.small)),
          ]),
          const Divider(height: 1),
          Expanded(
            child: ListView(children: [
              for (final m in plan.matches) _row(m),
              if (plan.unmatched.isNotEmpty) ...[
                const GroupTitle('Without a place in the campaign: not taken over'),
                for (final text in plan.unmatched) Padding(padding: const EdgeInsets.fromLTRB(10, 2, 10, 4), child: Text(_short(text), style: Type.body, maxLines: 2, overflow: TextOverflow.ellipsis)),
              ],
              if (plan.missing.isNotEmpty) ...[
                const GroupTitle('Still without English'),
                Padding(padding: const EdgeInsets.fromLTRB(10, 0, 10, 4), child: Note(plan.missing.join('   '))),
              ],
            ]),
          ),
        ]),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancel')),
        FilledButton(
          onPressed: _taken.isEmpty ? null : () => Navigator.pop(context, [for (final m in plan.matches) if (_taken.contains(m)) _to[m]!]),
          child: Text('Take over ${_taken.length}'),
        ),
      ],
    );
  }

  static String _short(String text) => text.replaceAll(RegExp(r'\s+'), ' ');

  Widget _text(T m, String text, TextStyle style, int lines) =>
      _open.contains(m) ? Text(text, style: style) : Text(_short(text), style: style, maxLines: lines, overflow: TextOverflow.ellipsis);

  Widget _row(T m) {
    final to = _to[m]!;
    return InkWell(
        onTap: () => setState(() => _open.contains(m) ? _open.remove(m) : _open.add(m)),
        child: Container(
          padding: const EdgeInsets.symmetric(vertical: 5),
          decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: Tone.line))),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            SizedBox(width: 30, child: Checkbox(value: _taken.contains(m), onChanged: (v) => setState(() => v! ? _taken.add(m) : _taken.remove(m)))),
            SizedBox(
              width: 180,
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (m.candidates.length > 1)
                  MenuButton(to.label, entries: () => [for (final c in _choices(m)) MenuItemButton(onPressed: () => _send(m, c), child: Text(c.label))])
                else
                  Text(to.label, style: Type.label),
                switch (m.kind) {
                  MatchKind.exact => const SizedBox(),
                  MatchKind.ambiguous => Problem('This German text is there ${m.candidates.length < 2 ? 'more than once' : '${m.candidates.length} times'}'),
                  MatchKind.position => Problem(widget.plan.byOrder ? 'By its place only' : 'The German text has changed'),
                },
              ]),
            ),
            Expanded(child: _text(m, to.german, Type.body.copyWith(color: Tone.quiet), 3)),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                _text(m, m.now, Type.body, 3),
                if (to.before.isNotEmpty) _text(m, 'Replaces: ${to.before}', Type.small, 2),
              ]),
            ),
          ]),
        ),
      );
  }
}
