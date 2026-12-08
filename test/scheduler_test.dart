import 'package:fietsdutch/srs/scheduler.dart';
import 'package:fsrs/fsrs.dart' as fsrs;
import 'package:flutter_test/flutter_test.dart';

void main() {
  final now = DateTime.utc(2026, 1, 1, 8);
  // No fuzzing, so intervals are deterministic.
  final s = SrsScheduler(scheduler: fsrs.Scheduler(enableFuzzing: false));

  test('new card is due immediately', () {
    final c = s.newCard('0003', CardDir.production, now);
    expect(c.isDue(now), isTrue);
    expect(c.key, '0003:p');
    expect(cardKey('0003', CardDir.recognition), '0003:r');
  });

  test('good pushes the due date into the future, again less far than good', () {
    final c = s.newCard('0003', CardDir.production, now);
    final good = s.review(c, Grade.good, now);
    final again = s.review(c, Grade.again, now);
    expect(good.due.isAfter(now), isTrue);
    expect(good.isDue(now), isFalse);
    expect(again.due.isBefore(good.due), isTrue);
    expect(good.lastReview, now);
  });

  test('easy schedules at least a day ahead', () {
    final c = s.review(s.newCard('0003', CardDir.production, now), Grade.easy, now);
    expect(c.due.difference(now), greaterThanOrEqualTo(const Duration(days: 1)));
  });

  test('again after a mature review brings the card back the same day', () {
    var c = s.review(s.newCard('0003', CardDir.production, now), Grade.easy, now);
    final later = c.due;
    c = s.review(c, Grade.again, later);
    expect(c.due.difference(later), lessThan(const Duration(days: 1)));
  });

  test('review keeps identity and intro time', () {
    final c = s.newCard('0042', CardDir.recognition, now);
    final r = s.review(c, Grade.good, now.add(const Duration(minutes: 1)));
    expect(r.rowId, '0042');
    expect(r.dir, CardDir.recognition);
    expect(r.introducedAt, now);
  });

  test('database row round trip', () {
    final c = s.review(s.newCard('0003', CardDir.production, now), Grade.good, now);
    final back = SrsCard.fromDbRow(c.toDbRow());
    expect(back.key, c.key);
    expect(back.due, c.due);
    expect(back.lastReview, c.lastReview);
    expect(back.stability, c.stability);
    expect(back.card.state, c.card.state);
    expect(back.card.step, c.card.step);
    expect(back.introducedAt, c.introducedAt);
    // Reviewing the restored card gives the same result as the original.
    final t = now.add(const Duration(hours: 1));
    expect(s.review(back, Grade.good, t).due, s.review(c, Grade.good, t).due);
  });
}
