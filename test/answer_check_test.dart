import 'package:fietsdutch/speech/answer_check.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('normalize ignores case, punctuation and extra spaces', () {
    expect(normalize('Ik woon in  Amsterdam.'), 'ik woon in amsterdam');
    expect(normalize('Hoe gaat het?'), 'hoe gaat het');
    expect(normalize("Zo'n café, één!"), 'zon café één');
  });

  test('identical sentences score 1', () {
    expect(similarity('Ik woon in Amsterdam.', 'ik woon in amsterdam'), 1.0);
  });

  test('one wrong word out of four', () {
    expect(similarity('Ik woon in Amsterdam.', 'ik woon in Rotterdam'), 0.75);
  });

  test('missing and extra words count as edits', () {
    expect(similarity('ik en jij', 'ik jij'), closeTo(2 / 3, 1e-9));
    expect(similarity('ik', 'ik ik ik'), closeTo(1 / 3, 1e-9));
  });

  test('nothing heard scores 0', () {
    expect(similarity('ik', ''), 0);
    expect(bestSimilarity('ik', const []), 0);
  });

  test('best alternative wins', () {
    expect(bestSimilarity('wij beiden', ['wij bijden', 'wij beiden']), 1.0);
  });

  test('verdict thresholds: ≥90% correct, 60–90% almost, below wrong', () {
    expect(verdictFor(1.0), Verdict.correct);
    expect(verdictFor(0.9), Verdict.correct);
    expect(verdictFor(0.89), Verdict.almost);
    expect(verdictFor(0.6), Verdict.almost);
    expect(verdictFor(0.59), Verdict.wrong);
    expect(verdictFor(0), Verdict.wrong);
  });

  test('pronouns a Persian prompt cannot tell apart count as the same', () {
    expect(similarity('Zij woont in Amsterdam.', 'hij woont in Amsterdam'), 1);
    expect(similarity('Dat is haar moeder.', 'dat is zijn moeder'), 1);
    expect(similarity('Waar wonen jullie?', 'waar wonen u'), 1);
    expect(similarity('Hij woont in Amsterdam.', 'ik woon in Amsterdam'), lessThan(0.9));
  });
}
