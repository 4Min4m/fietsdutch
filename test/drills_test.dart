import 'dart:io';

import 'package:fietsdutch/data/drills_repository.dart';
import 'package:fietsdutch/data/lessons_repository.dart';
import 'package:fietsdutch/ride/earcons.dart';
import 'package:fietsdutch/ride/steps.dart';
import 'package:fietsdutch/speech/answer_check.dart';
import 'package:fietsdutch/srs/scheduler.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final drills = Drill.parse(File('assets/data/drills.json').readAsStringSync());
  final lessons = LessonsRepository.parse(File('assets/data/lessons.json').readAsStringSync());

  test('drills.json is well formed', () {
    expect(drills, isNotEmpty);
    expect(drills.map((d) => d.id).toSet().length, drills.length, reason: 'unique ids');
    for (final d in drills) {
      expect(d.unlockAfterLesson, inInclusiveRange(1, lessons.length), reason: d.id);
      expect(['substitution', 'transform', 'qa', 'translate'], contains(d.type), reason: d.id);
      for (final t in [d.baseNl, d.cueNl, d.answerNl, d.fa]) {
        expect(t.trim(), isNotEmpty, reason: d.id);
      }
      expect(d.accept, contains(d.answerNl), reason: d.id);
      expect(d.answerNl, isNot(d.baseNl), reason: '${d.id}: answer must differ from base');
    }
  });

  test('the model answer passes the speech check', () {
    for (final d in drills) {
      expect(verdictFor(similarity(d.answerNl, d.answerNl.toLowerCase())), Verdict.correct);
    }
  });

  test('drill step: gap, base, gap, cue, tick, pause, answer, tick, pause; one drill card', () {
    final d = drills.first;
    final s = Step.drill(d);
    expect(s.segments.map((x) => x.runtimeType).toList(),
        [GapSeg, TtsSeg, GapSeg, TtsSeg, EarconSeg, PauseSeg, TtsSeg, EarconSeg, PauseSeg]);
    expect((s.segments[1] as TtsSeg).text, d.baseNl);
    expect((s.segments[3] as TtsSeg).text, d.cueNl);
    expect((s.segments[6] as TtsSeg).text, d.answerNl);
    expect(s.phases.length, s.segments.length);
    expect(s.cardKeyOrNull, cardKey(d.id, CardDir.drill));
    expect(s.expected, d.accept);
  });

  test('every speaking pause is preceded by the "your turn" tick', () {
    final row = LessonRow(id: 'x', fa: 'fa', nl: 'nl', lesson: 1, index: 0);
    for (final s in [Step.learn(row), Step.recall(row), Step.drill(drills.first)]) {
      final segs = s.segments;
      for (var i = 0; i < segs.length; i++) {
        if (segs[i] is PauseSeg) {
          expect(segs[i - 1], isA<EarconSeg>().having((e) => e.earcon, 'earcon', Earcon.turn));
        }
      }
      expect(segs.first, isA<GapSeg>());
    }
    // Listen: think, don't speak — no tick.
    expect(Step.listen(row).segments.whereType<EarconSeg>(), isEmpty);
  });
}
