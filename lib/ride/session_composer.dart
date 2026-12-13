import 'dart:math';

import '../data/lessons_repository.dart';
import '../srs/scheduler.dart';
import 'earcons.dart';
import 'steps.dart';

/// Builds a ride session block by block (SPEC §3.1):
///
/// 1. Warm-up: due reviews (max ~10 min).
/// 2. New material: next unlearned rows (up to the daily allowance) as Learn
///    steps in triplets, each triplet followed by Recall steps of that triplet.
/// 1b. Weak items: cards with repeated mistakes in the last weeks (Phase 2).
/// 3. Interleaved review: due items + today's new items (Recall and Listen).
/// 4. Repeat 2–3 until the session ends.
///
/// The composer is re-planned on the fly: each block is built only when the
/// previous one is used up, from the live [cards] map (which the player
/// updates after every grade).
class SessionComposer {
  SessionComposer({
    required this.lessons,
    required this.cards,
    required this.isAvailable,
    required int newAllowance,
    required this.clock,
    this.mistakes = const {},
    Random? random,
  })  : _newLeft = newAllowance,
        _rnd = random ?? Random();

  final List<Lesson> lessons;

  /// Live card states by key; updated by the caller after each review.
  final Map<String, SrsCard> cards;

  /// Whether the audio of a lesson is on the device.
  final bool Function(Lesson) isAvailable;
  final DateTime Function() clock;

  /// Recent mistakes (grade Again) per card key, for the weak-items block.
  final Map<String, int> mistakes;
  final Random _rnd;

  int _newLeft;
  bool _warmupDone = false;
  bool _weakDone = false;
  bool _lastWasNew = false;
  final List<Step> _queue = [];
  final List<LessonRow> _sessionNew = [];
  final Set<String> _emittedNew = {};
  final List<String> _recent = [];

  /// Rough step lengths for the warm-up budget.
  static const warmupBudget = Duration(minutes: 10);
  static const _estRecall = Duration(seconds: 12);
  static const _estListen = Duration(seconds: 8);
  static const interleavedSize = 15;
  static const _recentWindow = 6;
  static const weakMinMistakes = 2;
  static const weakBlockSize = 8;

  int get newLeft => _newLeft;
  List<Step> get queue => List.unmodifiable(_queue);

  /// The next step, or null when there is nothing left to practise.
  Step? next() {
    if (_queue.isEmpty) _refill();
    if (_queue.isEmpty) return null;
    final s = _queue.removeAt(0);
    final key = s.cardKeyOrNull ?? (s.kind == StepKind.learn ? s.row!.id : null);
    if (key != null) {
      _recent.add(key);
      if (_recent.length > _recentWindow) _recent.removeAt(0);
    }
    return s;
  }

  /// Called after a Recall/Listen step was graded. Again → the same step
  /// returns 3–6 steps later.
  void onGraded(Step step, Grade grade) {
    if (grade != Grade.again || step.dir == null) return;
    final pos = min(3 + _rnd.nextInt(4), _queue.length);
    _queue.insert(pos, step);
  }

  void _refill() {
    if (!_warmupDone) {
      _warmupDone = true;
      final w = _warmup();
      if (w.isNotEmpty) {
        _queue.addAll(w);
        return;
      }
    }
    if (!_weakDone) {
      _weakDone = true;
      final w = _weak();
      if (w.isNotEmpty) {
        _queue.addAll(w);
        return;
      }
    }
    // Alternate new material and interleaved review; fall back to the other.
    for (final isNew in _lastWasNew ? [false, true] : [true, false]) {
      final block = isNew ? _newBlock() : _interleaved();
      if (block.isNotEmpty) {
        _lastWasNew = isNew;
        _queue.addAll(block);
        return;
      }
    }
  }

  Step _stepFor(SrsCard c, LessonRow row) =>
      c.dir == CardDir.production ? Step.recall(row) : Step.listen(row);

  late final Map<String, LessonRow> _rows = {
    for (final l in lessons)
      for (final r in l.rows) r.id: r,
  };
  late final Map<int, Lesson> _lessonByNo = {for (final l in lessons) l.number: l};

  bool _playable(String rowId) {
    final r = _rows[rowId];
    return r != null && isAvailable(_lessonByNo[r.lesson]!);
  }

  List<Step> _warmup() {
    final now = clock();
    final due = cards.values.where((c) => c.isDue(now) && _playable(c.rowId)).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    final steps = <Step>[];
    var budget = Duration.zero;
    for (final c in due) {
      final est = c.dir == CardDir.production ? _estRecall : _estListen;
      if (budget + est > warmupBudget) break;
      budget += est;
      steps.add(_stepFor(c, _rows[c.rowId]!));
    }
    if (steps.isEmpty) return steps;
    steps.shuffle(_rnd);
    return [const Step.announce(Earcon.review), ...steps];
  }

  /// Cards with at least [weakMinMistakes] recent mistakes, most first.
  List<Step> _weak() {
    final queued = _queue.map((s) => s.cardKeyOrNull).toSet();
    final keys = mistakes.entries
        .where((e) =>
            e.value >= weakMinMistakes &&
            !queued.contains(e.key) &&
            !_recent.contains(e.key) &&
            cards[e.key] != null &&
            _playable(cards[e.key]!.rowId))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final steps = [
      for (final e in keys.take(weakBlockSize))
        _stepFor(cards[e.key]!, _rows[cards[e.key]!.rowId]!),
    ];
    if (steps.isEmpty) return steps;
    return [const Step.announce(Earcon.weak), ...steps];
  }

  /// Next unlearned rows of the first lesson that still has any, limited by
  /// the daily allowance. Empty when that lesson's audio is not downloaded.
  List<Step> _newBlock() {
    if (_newLeft <= 0) return const [];
    bool learned(LessonRow r) =>
        cards.containsKey(cardKey(r.id, CardDir.production)) || _emittedNew.contains(r.id);
    final lesson = lessons.where((l) => l.rows.any((r) => !learned(r))).firstOrNull;
    if (lesson == null || !isAvailable(lesson)) return const [];
    final rows = lesson.rows.where((r) => !learned(r)).take(_newLeft).toList();
    _newLeft -= rows.length;
    _emittedNew.addAll(rows.map((r) => r.id));
    _sessionNew.addAll(rows);

    final steps = <Step>[const Step.announce(Earcon.lesson)];
    for (var i = 0; i < rows.length;) {
      final t = rows[i].triplet;
      final group = rows.skip(i).takeWhile((r) => r.triplet == t).toList();
      i += group.length;
      steps.addAll(group.map(Step.learn));
      steps.addAll((group.toList()..shuffle(_rnd)).map(Step.recall));
    }
    return steps;
  }

  List<Step> _interleaved() {
    final now = clock();
    final queued = _queue.map((s) => s.cardKeyOrNull).toSet();
    bool ok(SrsCard c, {bool allowRecent = false}) =>
        !queued.contains(c.key) &&
        (allowRecent || !_recent.contains(c.key)) &&
        _playable(c.rowId);

    final picked = <String, Step>{};
    void pick(SrsCard c) => picked[c.key] = _stepFor(c, _rows[c.rowId]!);

    // Due items first.
    final due = cards.values.where((c) => c.isDue(now) && ok(c)).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    due.take(interleavedSize - 5).forEach(pick);

    // Today's new rows again, as Recall or Listen.
    final fresh = [
      for (final r in _sessionNew)
        for (final dir in CardDir.values)
          if (cards[cardKey(r.id, dir)] case final c? when ok(c) && !picked.containsKey(c.key)) c,
    ]..shuffle(_rnd);
    fresh.take(interleavedSize - picked.length).forEach(pick);

    // Nothing due and nothing new: extra practice on the weakest known items.
    if (picked.length < 5) {
      for (final allowRecent in [false, true]) {
        final pool = cards.values
            .where((c) => ok(c, allowRecent: allowRecent) && !picked.containsKey(c.key))
            .toList()
          ..sort((a, b) => a.stability.compareTo(b.stability));
        final weakest = pool.take(30).toList()..shuffle(_rnd);
        weakest.take(10 - picked.length).forEach(pick);
        if (picked.isNotEmpty) break;
      }
    }
    if (picked.isEmpty) return const [];
    final steps = picked.values.toList()..shuffle(_rnd);
    return [const Step.announce(Earcon.review), ...steps];
  }
}
