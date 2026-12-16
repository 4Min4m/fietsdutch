import 'dart:math';

import '../data/drills_repository.dart';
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
/// 4. Drills (Phase 3): due drills + new drills of completed lessons.
/// 5. Repeat 2–4 until the session ends.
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
    this.drills = const [],
    bool Function(Drill)? drillReady,
    Random? random,
  })  : _newLeft = newAllowance,
        drillReady = drillReady ?? ((_) => true),
        _rnd = random ?? Random();

  final List<Lesson> lessons;

  /// Live card states by key; updated by the caller after each review.
  final Map<String, SrsCard> cards;

  /// Whether the audio of a lesson is on the device.
  final bool Function(Lesson) isAvailable;
  final DateTime Function() clock;

  /// Recent mistakes (grade Again) per card key, for the weak-items block.
  final Map<String, int> mistakes;

  /// All drills; a drill is used once lessons 1..unlockAfterLesson are
  /// fully introduced and [drillReady] (its TTS audio exists).
  final List<Drill> drills;
  final bool Function(Drill) drillReady;
  final Random _rnd;

  int _newLeft;
  bool _warmupDone = false;
  bool _weakDone = false;
  /// Rotation over the repeating blocks: new, interleaved, drills.
  int _turn = 0;
  final Set<String> _emittedDrills = {};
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
  static const drillNewPerBlock = 4;
  static const drillDuePerBlock = 4;

  int get newLeft => _newLeft;
  List<Step> get queue => List.unmodifiable(_queue);

  /// The next step, or null when there is nothing left to practise.
  Step? next() {
    if (_queue.isEmpty) _refill();
    if (_queue.isEmpty) return null;
    final s = _queue.removeAt(0);
    final key = s.cardKeyOrNull ?? (s.kind == StepKind.learn ? s.itemId : null);
    if (key != null) {
      _recent.add(key);
      if (_recent.length > _recentWindow) _recent.removeAt(0);
    }
    return s;
  }

  /// Called after a Recall/Listen/Drill step was graded. Again → the same step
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
    // Rotate new material → interleaved review → drills, skipping empty ones.
    final blocks = [_newBlock, _interleaved, _drillBlock];
    for (var i = 0; i < blocks.length; i++) {
      final t = (_turn + i) % blocks.length;
      final block = blocks[t]();
      if (block.isNotEmpty) {
        _turn = t + 1;
        _queue.addAll(block);
        return;
      }
    }
  }

  late final Map<String, Drill> _drills = {for (final d in drills) d.id: d};

  /// The step that reviews [c], or null when its audio is not available.
  Step? _stepFor(SrsCard c) {
    if (c.dir == CardDir.drill) {
      final d = _drills[c.rowId];
      return d != null && drillReady(d) ? Step.drill(d) : null;
    }
    final r = _rows[c.rowId];
    if (r == null || !isAvailable(_lessonByNo[r.lesson]!)) return null;
    return c.dir == CardDir.production ? Step.recall(r) : Step.listen(r);
  }

  bool _playable(SrsCard c) => _stepFor(c) != null;

  late final Map<String, LessonRow> _rows = {
    for (final l in lessons)
      for (final r in l.rows) r.id: r,
  };
  late final Map<int, Lesson> _lessonByNo = {for (final l in lessons) l.number: l};

  List<Step> _warmup() {
    final now = clock();
    final due = cards.values.where((c) => c.isDue(now) && _playable(c)).toList()
      ..sort((a, b) => a.due.compareTo(b.due));
    final steps = <Step>[];
    var budget = Duration.zero;
    for (final c in due) {
      final est = c.dir == CardDir.recognition ? _estListen : _estRecall;
      if (budget + est > warmupBudget) break;
      budget += est;
      steps.add(_stepFor(c)!);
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
            _playable(cards[e.key]!))
        .toList()
      ..sort((a, b) => b.value.compareTo(a.value));
    final steps = [
      for (final e in keys.take(weakBlockSize))
        _stepFor(cards[e.key]!)!,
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
        _playable(c);

    final picked = <String, Step>{};
    void pick(SrsCard c) => picked[c.key] = _stepFor(c)!;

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

  /// Highest lesson number such that lessons 1..n are fully introduced.
  int _completedLessons() {
    var n = 0;
    for (final l in lessons) {
      if (!l.rows.every((r) => cards.containsKey(cardKey(r.id, CardDir.production)))) break;
      n = l.number;
    }
    return n;
  }

  /// Due drills and a few new ones from completed lessons.
  List<Step> _drillBlock() {
    if (drills.isEmpty) return const [];
    final now = clock();
    final queued = _queue.map((s) => s.cardKeyOrNull).toSet();
    final due = [
      for (final c in cards.values)
        if (c.dir == CardDir.drill &&
            c.isDue(now) &&
            !queued.contains(c.key) &&
            !_recent.contains(c.key) &&
            _playable(c))
          c,
    ]..sort((a, b) => a.due.compareTo(b.due));
    final done = _completedLessons();
    final fresh = drills
        .where((d) =>
            d.unlockAfterLesson <= done &&
            !cards.containsKey(cardKey(d.id, CardDir.drill)) &&
            !_emittedDrills.contains(d.id) &&
            drillReady(d))
        .take(drillNewPerBlock)
        .toList();
    _emittedDrills.addAll(fresh.map((d) => d.id));
    final steps = [
      ...due.take(drillDuePerBlock).map((c) => _stepFor(c)!),
      ...fresh.map(Step.drill),
    ]..shuffle(_rnd);
    if (steps.isEmpty) return steps;
    return [const Step.announce(Earcon.drill), ...steps];
  }
}
