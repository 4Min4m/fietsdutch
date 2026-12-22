import 'dart:math';

import 'package:fietsdutch/data/drills_repository.dart';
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
  List<Drill> drills = const [],
  bool Function(Drill)? drillReady,
  int seed = 1,
  DateTime Function()? clock,
}) =>
    SessionComposer(
      lessons: lessons,
      cards: cards ?? {},
      isAvailable: available ?? (_) => true,
      newAllowance: newAllowance,
      clock: clock ?? () => now,
      mistakes: mistakes,
      drills: drills,
      drillReady: drillReady,
      random: Random(seed),
    );

/// Simulates the player: a Learn step creates both cards, graded steps are
/// reviewed with [grade].
void play(SessionComposer c, Step s, {Grade grade = Grade.good}) {
  final row = s.row;
  if (row == null && s.drill == null) return;
  if (s.kind == StepKind.drill) {
    final key = s.cardKeyOrNull!;
    c.cards[key] = srs.review(c.cards[key] ?? srs.newCard(s.drill!.id, CardDir.drill, now), grade, now);
    c.onGraded(s, grade);
    return;
  }
  if (row == null) return;
  if (s.kind == StepKind.learn) {
    for (final card in srs.introduce(row.id, c.clock())) {
      c.cards[card.key] ??= card;
    }
  } else {
    c.cards[s.cardKeyOrNull!] = srs.review(c.cards[s.cardKeyOrNull!]!, grade, c.clock());
    c.onGraded(s, grade);
  }
}

List<Step> take(SessionComposer c, int n) => [
      for (var i = 0; i < n; i++) ?c.next(),
    ];

void main() {
  test('first session: new rows in chunks of 6, triplets of Learn followed by Recall', () {
    final c = composer(lessons: makeLessons(2));
    final steps = take(c, 3 * 13);
    for (var chunk = 0; chunk < 3; chunk++) {
      final announce = steps[chunk * 13];
      expect(announce.earcon, Earcon.lesson);
      expect(announce.say, chunk == 0 ? 'Les 1' : 'Nieuwe zinnen');
      final body = steps.sublist(chunk * 13 + 1, chunk * 13 + 13);
      for (var t = 0; t < 2; t++) {
        final block = body.sublist(t * 6, t * 6 + 6);
        final first = chunk * 6 + t * 3;
        final ids = [for (var i = 0; i < 3; i++) 'L1-${first + i}'];
        expect(block.take(3).map((s) => s.kind), everyElement(StepKind.learn));
        expect(block.take(3).map((s) => s.row!.id).toList(), ids); // in order
        expect(block.skip(3).map((s) => s.kind), everyElement(StepKind.recall));
        expect(block.skip(3).map((s) => s.row!.id).toSet(), ids.toSet());
      }
    }
    expect(c.newLeft, 0);
  });

  /// Plays [n] steps with Good, 10 s per step.
  List<Step> ride(SessionComposer Function(DateTime Function() clock) make, int n) {
    var t = now;
    final c = make(() => t);
    final steps = <Step>[];
    for (var i = 0; i < n; i++) {
      final s = c.next();
      if (s == null) break;
      steps.add(s);
      play(c, s);
      t = t.add(const Duration(seconds: 10));
    }
    return steps;
  }

  test('a new sentence returns once in the ride (~10 min later); Listen waits a day', () {
    final steps = ride((clock) => composer(lessons: makeLessons(10), clock: clock), 200);
    for (final id in ['L1-0', 'L1-5', 'L1-11']) {
      final kinds = steps.where((s) => s.row?.id == id).map((s) => s.kind).toList();
      expect(kinds, [StepKind.learn, StepKind.recall, StepKind.recall], reason: id);
    }
    expect(steps.where((s) => s.kind == StepKind.listen), isEmpty);
  });

  test('past the daily allowance, new rows keep coming when nothing is due', () {
    final steps = ride(
        (clock) => composer(lessons: makeLessons(3), newAllowance: 5, clock: clock), 200);
    expect(steps.where((s) => s.kind == StepKind.learn).length, greaterThan(5));
    // A partial last triplet still gets its Recall steps right away.
    final firstFive = steps.takeWhile((s) => s.row?.id != 'L1-5');
    expect(firstFive.where((s) => s.kind == StepKind.recall && s.row!.id == 'L1-4'), isNotEmpty);
  });

  test('no new rows at all with an allowance of 0', () {
    final lessons = makeLessons(1);
    final cards = {
      cardKey('L1-0', CardDir.production):
          srs.review(srs.newCard('L1-0', CardDir.production, now), Grade.easy, now),
    };
    final c = composer(lessons: lessons, cards: cards, newAllowance: 0);
    final steps = take(c, 30);
    expect(steps.where((s) => s.kind == StepKind.learn), isEmpty);
    expect(steps.where((s) => s.kind == StepKind.recall), isNotEmpty); // extra practice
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

  test('warm-up plays due reviews first, one card per sentence; the other direction later', () {
    final lessons = makeLessons(2);
    final cards = <String, SrsCard>{};
    for (final r in lessons[0].rows.take(4)) {
      for (final d in [CardDir.production, CardDir.recognition]) {
        final card = srs.newCard(r.id, d, now.subtract(const Duration(days: 3)));
        cards[card.key] = card;
      }
    }
    final c = composer(lessons: lessons, cards: cards);
    final warmup = take(c, 5);
    for (final s in warmup) {
      play(c, s);
    }
    expect(warmup.first.earcon, Earcon.review);
    expect(warmup.skip(1).map((s) => s.row!.id).toSet().length, 4);
    // Then new material (first step of the rest below).
    // The 4 remaining cards come in a later review block.
    final rest = <Step>[];
    for (var i = 0; i < 40; i++) {
      final s = c.next()!;
      rest.add(s);
      play(c, s);
    }
    final later = rest.where((s) => s.row?.lesson == 1 && s.row!.index < 4 && s.dir != null);
    final keys = {...warmup.skip(1).map((s) => s.cardKeyOrNull), ...later.map((s) => s.cardKeyOrNull)};
    expect(rest.first.earcon, Earcon.lesson);
    expect(keys.length, 8);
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

  test('review: due cards only, one per sentence', () {
    final lessons = makeLessons(1);
    final past = now.subtract(const Duration(days: 2));
    final cards = <String, SrsCard>{
      for (final r in lessons[0].rows.take(5))
        for (final d in [CardDir.production, CardDir.recognition])
          cardKey(r.id, d): srs.newCard(r.id, d, past),
    };
    final c = composer(lessons: lessons, cards: cards, newAllowance: 0);
    final steps = take(c, 6);
    expect(steps.first.earcon, Earcon.review);
    final ids = steps.skip(1).map((s) => s.row!.id).toList();
    expect(ids.toSet().length, 5); // no sentence twice in one block
  });

  test('a triple press (replayed at once) does not also come back a few steps later', () {
    final c = composer(lessons: makeLessons(1));
    c.next(); // chime
    final steps = <Step>[];
    Step? failed;
    for (var i = 0; i < 12; i++) {
      final s = c.next()!;
      steps.add(s);
      if (failed == null && s.kind == StepKind.recall) {
        failed = s;
        c.cards[s.cardKeyOrNull!] = srs.review(c.cards[s.cardKeyOrNull!]!, Grade.again, now);
        c.onGraded(s, Grade.again, replayed: true);
      } else {
        play(c, s);
      }
    }
    expect(steps.where((s) => identical(s, failed)).length, 1);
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

  List<Drill> makeDrills() => [
        for (final (l, n) in [(1, 3), (2, 2)])
          for (var i = 0; i < n; i++)
            Drill(
              id: 'd$l-$i',
              unlockAfterLesson: l,
              type: 'substitution',
              baseNl: 'base $l $i',
              cueNl: 'cue',
              answerNl: 'answer $l $i',
              fa: 'fa',
              accept: ['answer $l $i'],
            ),
      ];

  test('drills unlock only after their lesson is fully introduced', () {
    final c = composer(lessons: makeLessons(3), drills: makeDrills());
    final seen = <Step>[];
    for (var i = 0; i < 80; i++) {
      final s = c.next()!;
      seen.add(s);
      play(c, s);
    }
    final firstDrill = seen.indexWhere((s) => s.kind == StepKind.drill);
    expect(firstDrill, greaterThan(0));
    // All 18 rows of lesson 1 were learned before the first drill.
    expect(seen.take(firstDrill).where((s) => s.kind == StepKind.learn).length, 18);
    expect(seen[firstDrill - 1].earcon, Earcon.drill);
    final drillIds = seen.where((s) => s.kind == StepKind.drill).map((s) => s.drill!.id).toSet();
    expect(drillIds, {'d1-0', 'd1-1', 'd1-2'}); // lesson 2 is not complete
  });

  test('drills without audio are skipped', () {
    final lessons = makeLessons(1);
    final cards = {
      for (final r in lessons[0].rows)
        cardKey(r.id, CardDir.production):
            srs.review(srs.newCard(r.id, CardDir.production, now), Grade.easy, now),
    };
    final c = composer(
        lessons: lessons,
        cards: cards,
        drills: makeDrills(),
        drillReady: (d) => d.id != 'd1-1');
    final steps = take(c, 40);
    final ids = steps.where((s) => s.kind == StepKind.drill).map((s) => s.drill!.id).toSet();
    expect(ids, {'d1-0', 'd1-2'});
  });

  test('a due drill card comes back as a drill step', () {
    final lessons = makeLessons(1);
    final drills = makeDrills();
    final cards = {
      cardKey('d1-0', CardDir.drill):
          srs.newCard('d1-0', CardDir.drill, now.subtract(const Duration(days: 2))),
    };
    final c = composer(lessons: lessons, cards: cards, drills: drills, newAllowance: 0);
    final steps = take(c, 2);
    expect(steps[0].earcon, Earcon.review); // warm-up
    expect(steps[1].kind, StepKind.drill);
    expect(steps[1].drill!.id, 'd1-0');
  });
}
