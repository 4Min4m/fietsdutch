import 'dart:math';

import 'package:fietsdutch/data/lessons_repository.dart';
import 'package:fietsdutch/ride/earcons.dart';
import 'package:fietsdutch/ride/session_composer.dart';
import 'package:fietsdutch/ride/steps.dart';
import 'package:fietsdutch/srs/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

final now = DateTime.utc(2026, 3, 1, 7);
final srs = SrsScheduler();

List<Lesson> makeLessons(int n) => [
      for (var l = 1; l <= n; l++)
        Lesson(
          number: l,
          titleFa: 'fa$l',
          titleNl: 'nl$l',
          rows: [
            for (var i = 0; i < 18; i++)
              LessonRow(id: 'L$l-$i', fa: 'fa', nl: 'nl', lesson: l, index: i),
          ],
        ),
    ];

SessionComposer composer({
  required List<Lesson> lessons,
  Map<String, SrsCard>? cards,
  int newAllowance = 18,
  bool Function(Lesson)? available,
  Map<String, int> mistakes = const {},
  int seed = 1,
}) =>
    SessionComposer(
      lessons: lessons,
      cards: cards ?? {},
      isAvailable: available ?? (_) => true,
      newAllowance: newAllowance,
      clock: () => now,
      mistakes: mistakes,
      random: Random(seed),
    );

/// Simulates the player: a Learn step creates both cards, graded steps are
/// reviewed with [grade].
void play(SessionComposer c, Step s, {Grade grade = Grade.good}) {
  final row = s.row;
  if (row == null) return;
  if (s.kind == StepKind.learn) {
    for (final d in CardDir.values) {
      c.cards[cardKey(row.id, d)] ??= srs.newCard(row.id, d, now);
    }
  } else {
    c.cards[s.cardKeyOrNull!] = srs.review(c.cards[s.cardKeyOrNull!]!, grade, now);
    c.onGraded(s, grade);
  }
}

List<Step> take(SessionComposer c, int n) => [
      for (var i = 0; i < n; i++) ?c.next(),
    ];

void main() {
  test('first session: lesson chime, then triplets of Learn followed by Recall', () {
    final c = composer(lessons: makeLessons(2));
    final steps = take(c, 1 + 18 * 2);
    expect(steps.first.kind, StepKind.announce);
    expect(steps.first.earcon, Earcon.lesson);
    final body = steps.skip(1).toList();
    for (var t = 0; t < 6; t++) {
      final block = body.sublist(t * 6, t * 6 + 6);
      final ids = {for (var i = 0; i < 3; i++) 'L1-${t * 3 + i}'};
      expect(block.take(3).map((s) => s.kind), everyElement(StepKind.learn));
      expect(block.take(3).map((s) => s.row!.id).toList(), ids.toList()); // in order
      expect(block.skip(3).map((s) => s.kind), everyElement(StepKind.recall));
      expect(block.skip(3).map((s) => s.row!.id).toSet(), ids);
    }
    expect(c.newLeft, 0);
  });

  test('never more than the daily allowance of new rows', () {
    final c = composer(lessons: makeLessons(3), newAllowance: 5);
    final steps = <Step>[];
    for (var i = 0; i < 200; i++) {
      final s = c.next();
      if (s == null) break;
      steps.add(s);
      play(c, s);
    }
    expect(steps.where((s) => s.kind == StepKind.learn).length, 5);
    // A partial last triplet still gets its Recall steps.
    expect(steps.where((s) => s.kind == StepKind.recall && s.row!.id == 'L1-4'), isNotEmpty);
  });

  test('continues with the first lesson that has unlearned rows', () {
    final lessons = makeLessons(2);
    final cards = {
      for (final r in lessons[0].rows) cardKey(r.id, CardDir.production): srs.review(
          srs.newCard(r.id, CardDir.production, now), Grade.easy, now),
    };
    final c = composer(lessons: lessons, cards: cards);
    final learn = take(c, 10).where((s) => s.kind == StepKind.learn);
    expect(learn.first.row!.id, 'L2-0');
  });

  test('warm-up plays due reviews first, as Recall (production) and Listen (recognition)', () {
    final lessons = makeLessons(2);
    final cards = <String, SrsCard>{};
    for (final r in lessons[0].rows.take(4)) {
      for (final d in CardDir.values) {
        final card = srs.newCard(r.id, d, now.subtract(const Duration(days: 3)));
        cards[card.key] = card;
      }
    }
    final c = composer(lessons: lessons, cards: cards);
    final steps = take(c, 9);
    expect(steps.first.earcon, Earcon.review);
    final reviews = steps.skip(1);
    expect(reviews.where((s) => s.kind == StepKind.recall).length, 4);
    expect(reviews.where((s) => s.kind == StepKind.listen).length, 4);
    // Then new material.
    expect(c.next()!.earcon, Earcon.lesson);
  });

  test('warm-up is capped at about 10 minutes', () {
    final lessons = makeLessons(10);
    final cards = <String, SrsCard>{
      for (final l in lessons)
        for (final r in l.rows) cardKey(r.id, CardDir.production): srs.newCard(r.id, CardDir.production, now),
    };
    final c = composer(lessons: lessons, cards: cards);
    c.next(); // review chime
    // 10 min / 12 s per Recall step.
    expect(c.queue.length, 50);
  });

  test('items graded Again return 3–6 steps later', () {
    for (var seed = 0; seed < 20; seed++) {
      final c = composer(lessons: makeLessons(1), seed: seed);
      c.next(); // chime
      final steps = <Step>[];
      Step? failed;
      while (steps.length < 30) {
        final s = c.next();
        if (s == null) break;
        steps.add(s);
        if (failed == null && s.kind == StepKind.recall) {
          failed = s;
          play(c, s, grade: Grade.again);
        } else {
          play(c, s);
        }
      }
      final first = steps.indexOf(failed!);
      final again = steps.indexWhere(
          (s) => s.kind == StepKind.recall && s.row!.id == failed!.row!.id, first + 1);
      expect(again - first, inInclusiveRange(4, 7), reason: 'seed $seed');
    }
  });

  test('after new material, interleaved review mixes Recall and Listen of today\'s rows', () {
    final c = composer(lessons: makeLessons(2));
    for (var i = 0; i < 1 + 36; i++) {
      play(c, c.next()!);
    }
    final block = take(c, 16);
    expect(block.first.earcon, Earcon.review);
    final kinds = block.skip(1).map((s) => s.kind).toSet();
    expect(kinds, containsAll([StepKind.recall, StepKind.listen]));
    expect(block.skip(1).every((s) => s.row!.lesson == 1), isTrue);
  });

  test('session keeps going (extra practice) when nothing is due', () {
    final c = composer(lessons: makeLessons(1));
    var count = 0;
    for (var i = 0; i < 500; i++) {
      final s = c.next();
      expect(s, isNotNull);
      play(c, s!);
      count++;
    }
    expect(count, 500);
  });

  test('no steps for lessons whose audio is not downloaded', () {
    final lessons = makeLessons(2);
    final c = composer(lessons: lessons, available: (l) => false);
    expect(c.next(), isNull);

    final cards = {
      cardKey('L2-0', CardDir.production): srs.newCard('L2-0', CardDir.production, now),
    };
    final c2 = composer(
        lessons: lessons, cards: cards, newAllowance: 0, available: (l) => l.number == 1);
    expect(c2.next(), isNull);
  });

  test('weak items (2+ recent mistakes) get their own block after the warm-up', () {
    final lessons = makeLessons(2);
    final cards = <String, SrsCard>{
      // Not due: reviewed with Easy just now.
      for (final r in lessons[0].rows)
        cardKey(r.id, CardDir.production):
            srs.review(srs.newCard(r.id, CardDir.production, now), Grade.easy, now),
    };
    // One due card for the warm-up.
    cards[cardKey('L1-0', CardDir.recognition)] =
        srs.newCard('L1-0', CardDir.recognition, now.subtract(const Duration(days: 1)));
    final c = composer(lessons: lessons, cards: cards, mistakes: {
      cardKey('L1-5', CardDir.production): 2,
      cardKey('L1-7', CardDir.production): 4,
      cardKey('L1-9', CardDir.production): 1, // only one mistake: not weak
      cardKey('L2-0', CardDir.production): 3, // no card: ignored
    });
    final steps = take(c, 6);
    expect(steps[0].earcon, Earcon.review);
    expect(steps[1].kind, StepKind.listen);
    expect(steps[2].earcon, Earcon.weak);
    expect(steps.sublist(3, 5).map((s) => s.row!.id).toList(), ['L1-7', 'L1-5']);
    expect(steps.sublist(3, 5).map((s) => s.kind), everyElement(StepKind.recall));
    expect(steps[5].earcon, Earcon.lesson);
  });

  test('no weak block without repeated mistakes', () {
    final c = composer(lessons: makeLessons(1), mistakes: {'L1-0:p': 1});
    expect(c.next()!.earcon, Earcon.lesson);
  });
}
