import 'campaign_texts.dart';
import 'manuscript.dart';
import 'studio_project.dart';

/// An English text of a table and the text of the campaign it belongs to.
class TextMatch extends TranslationMatch {
  final CampaignText text;
  TextMatch(this.text, String now, {required super.kind, super.candidates}) : super(label: '${text.group}: ${text.label}', german: text.german, before: text.english, now: now);

  @override
  String get place => text.id;
}

/// All texts of a campaign as a table for a translator: CSV, as every spreadsheet opens and writes it. The first column
/// says which text a row is; the translator fills the last one.
abstract final class TextTable {
  static const List<String> _head = ['Place', 'Where', 'German', 'English'];

  static String of(Iterable<CampaignText> texts) {
    String cell(String text) => '"${text.replaceAll('"', '""')}"';
    final rows = [
      _head,
      for (final t in texts) [t.id, '${t.group}: ${t.label}', t.german, t.english],
    ];
    // The mark in front tells a spreadsheet that the text is UTF-8.
    return '\uFEFF${rows.map((r) => r.map(cell).join(',')).join('\r\n')}\r\n';
  }

  /// Finds the texts the rows of a table belong to: by their place while the German text is the same, by the German text
  /// where the campaign has changed around it, by the place alone where the German text has changed. Null when it is no
  /// such table.
  static Translation<TextMatch>? read(String table, List<CampaignText> texts) {
    final rows = _rows(table);
    final head = rows.isEmpty ? const <String>[] : [for (final cell in rows.first) cell.trim()];
    final [place, _, german, english] = [for (final name in _head) head.indexOf(name)];
    if (place < 0 || german < 0 || english < 0) return null;
    final plan = Translation<TextMatch>();
    final open = {for (final t in texts) t.id: t};
    final byGerman = <String, List<CampaignText>>{};
    for (final t in texts) {
      (byGerman[_plain(t.german)] ??= []).add(t);
    }

    bool put(CampaignText? t, String now, MatchKind kind, {List<CampaignText> candidates = const []}) {
      if (t == null || open.remove(t.id) == null) return false;
      if (now.isNotEmpty && _plain(now) != _plain(t.english)) {
        plan.matches.add(TextMatch(t, now, kind: kind, candidates: [for (final c in candidates) TextMatch(c, now, kind: kind)]));
      }
      return true;
    }

    final all = <(String, String, String)>[];
    final repeated = <String, Repeated>{};
    for (final row in rows.skip(1)) {
      String at(int column) => column < row.length ? row[column].replaceAll('\r\n', '\n') : '';
      final (id, before, now) = (at(place).trim(), _plain(at(german)), at(english).trim());
      if (id.isEmpty && now.isEmpty) continue;
      all.add((id, before, now));
      (repeated[before] ??= Repeated([for (final t in byGerman[before] ?? const <CampaignText>[]) t.id])).add(id, now);
    }
    bool putSame(CampaignText t, String before, String now) =>
        repeated[before]!.isSure ? put(t, now, MatchKind.exact) : put(t, now, MatchKind.ambiguous, candidates: byGerman[before]!);
    final late = <(String, String, String)>[];
    for (final (id, before, now) in all) {
      final here = open[id];
      if (here == null || _plain(here.german) != before || !putSame(here, before, now)) late.add((id, before, now));
    }
    // First all whose German text is there, then what is left by its place alone.
    final changed = <(String, String)>[];
    for (final (id, before, now) in late) {
      final same = byGerman[before]?.where((t) => open.containsKey(t.id)).firstOrNull;
      same == null ? changed.add((id, now)) : putSame(same, before, now);
    }
    for (final (id, now) in changed) {
      if (!put(open[id], now, MatchKind.position) && now.isNotEmpty) plan.unmatched.add(now);
    }
    final order = {for (final (i, t) in texts.indexed) t.id: i};
    plan.matches.sort((a, b) => order[a.text.id]! - order[b.text.id]!);
    final filled = {for (final m in plan.matches) m.text.id};
    plan.missing.addAll([for (final t in texts) if (!t.isTranslated && !filled.contains(t.id)) '${t.group}: ${t.label}']);
    return plan;
  }

  /// Spreadsheets change the ends of lines, and people the spaces at the end.
  static String _plain(String text) => text.replaceAll('\r\n', '\n').trim();

  /// The cells of a CSV text. A spreadsheet separates them by a comma, a semicolon or a tab, as its language wants it.
  static List<List<String>> _rows(String text) {
    final start = text.startsWith('\uFEFF') ? 1 : 0;
    final line = text.substring(start, text.contains('\n') ? text.indexOf('\n') : text.length);
    final separator = [',', ';', '\t'].reduce((a, b) => b.allMatches(line).length > a.allMatches(line).length ? b : a);
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var quoted = false;
    void endCell() {
      row.add(cell.toString());
      cell.clear();
    }

    void endRow() {
      endCell();
      if (row.any((c) => c.isNotEmpty)) rows.add(row);
      row = [];
    }

    for (var i = start; i < text.length; i++) {
      final c = text[i];
      if (quoted) {
        if (c != '"') {
          cell.write(c);
        } else if (i + 1 < text.length && text[i + 1] == '"') {
          cell.write(c);
          i++;
        } else {
          quoted = false;
        }
      } else if (c == '"' && cell.isEmpty) {
        quoted = true;
      } else if (c == separator) {
        endCell();
      } else if (c == '\n') {
        endRow();
      } else if (c != '\r') {
        cell.write(c);
      }
    }
    endRow();
    return rows;
  }
}

extension TextTableEdits on StudioProject {
  /// Puts the chosen English texts of a table beside the German ones, as one step.
  void takeTranslations(List<TextMatch> chosen) => edit(() {
        for (final m in chosen) {
          changeText(m.text, english: true, to: m.now);
        }
      }, rebuild: true, name: 'English texts');
}
