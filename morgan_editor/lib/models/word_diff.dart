/// A piece of a text: [differs] says that the other one does not have it.
typedef WordPiece = ({String text, bool differs});

/// Two texts beside each other, with the words marked that only one of them has.
(List<WordPiece>, List<WordPiece>) wordDiff(String before, String now) {
  List<String> wordsOf(String text) => [for (final m in RegExp(r'\s+|[\p{L}\p{N}]+|[^\s\p{L}\p{N}]', unicode: true).allMatches(text)) m[0]!];
  final (a, b) = (wordsOf(before), wordsOf(now));
  var start = 0;
  while (start < a.length && start < b.length && a[start] == b[start]) {
    start++;
  }
  var end = 0;
  while (end < a.length - start && end < b.length - start && a[a.length - 1 - end] == b[b.length - 1 - end]) {
    end++;
  }
  final (n, m) = (a.length - start - end, b.length - start - end);
  final (keptA, keptB) = (List.filled(n, false), List.filled(m, false));
  // Two texts that are both long and quite different are marked as a whole.
  if (n * m <= 4000000) {
    // The longest row of words both have, from the back.
    final rows = [for (var i = 0; i <= n; i++) List.filled(m + 1, 0)];
    for (var i = n - 1; i >= 0; i--) {
      for (var k = m - 1; k >= 0; k--) {
        rows[i][k] = a[start + i] == b[start + k] ? rows[i + 1][k + 1] + 1 : (rows[i + 1][k] > rows[i][k + 1] ? rows[i + 1][k] : rows[i][k + 1]);
      }
    }
    var (i, k) = (0, 0);
    while (i < n && k < m) {
      if (a[start + i] == b[start + k]) {
        keptA[i++] = true;
        keptB[k++] = true;
      } else {
        rows[i + 1][k] >= rows[i][k + 1] ? i++ : k++;
      }
    }
  }
  List<WordPiece> pieces(List<String> words, List<bool> kept) {
    final out = <WordPiece>[];
    for (final (i, word) in words.indexed) {
      final inside = i >= start && i < start + kept.length;
      final differs = inside && !kept[i - start];
      if (out.isNotEmpty && out.last.differs == differs) {
        out.last = (text: out.last.text + word, differs: differs);
      } else {
        out.add((text: word, differs: differs));
      }
    }
    return out;
  }

  return (pieces(a, keptA), pieces(b, keptB));
}
