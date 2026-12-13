/// Compares what the speech recognizer heard with the expected Dutch
/// sentence (SPEC §3.1, speech check).
enum Verdict { correct, almost, wrong }

/// Lower case, punctuation removed, single spaces.
String normalize(String s) => s
    .toLowerCase()
    .replaceAll(RegExp(r"[^\p{L}\p{N}\s']", unicode: true), ' ')
    .replaceAll("'", '')
    .trim()
    .split(RegExp(r'\s+'))
    .where((w) => w.isNotEmpty)
    .join(' ');

/// Word-level similarity in 0..1: 1 − editDistance / max(word counts).
double similarity(String expected, String heard) {
  final a = normalize(expected).split(' ').where((w) => w.isNotEmpty).toList();
  final b = normalize(heard).split(' ').where((w) => w.isNotEmpty).toList();
  if (a.isEmpty || b.isEmpty) return 0;
  var prev = List<int>.generate(b.length + 1, (j) => j);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  final longest = a.length > b.length ? a.length : b.length;
  return 1 - prev[b.length] / longest;
}

/// Best similarity over the recognizer's alternatives.
double bestSimilarity(String expected, Iterable<String> heard) =>
    heard.fold(0.0, (best, h) {
      final s = similarity(expected, h);
      return s > best ? s : best;
    });

Verdict verdictFor(double score) => score >= 0.9
    ? Verdict.correct
    : score >= 0.6
        ? Verdict.almost
        : Verdict.wrong;
