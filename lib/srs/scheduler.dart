import 'package:fsrs/fsrs.dart' as fsrs;

/// Grades used in Ride mode. Silence = good, double press = easy,
/// triple press = again; the speech check gives hard for "almost".
/// (Order is stored in the review log: only append.)
enum Grade { again, good, easy, hard }

/// Each sentence has two cards: production (fa→nl, Recall steps) and
/// recognition (nl→fa, Listen steps). Drills have one card each (the id is
/// then the drill id). Order is stored in the database: only append.
enum CardDir { production, recognition, drill }

String cardKey(String rowId, CardDir dir) => '$rowId:${switch (dir) {
      CardDir.production => 'p',
      CardDir.recognition => 'r',
      CardDir.drill => 'd',
    }}';

class SrsCard {
  SrsCard({
    required this.rowId,
    required this.dir,
    required this.card,
    required this.introducedAt,
  });

  final String rowId;
  final CardDir dir;
  final fsrs.Card card;
  final DateTime introducedAt;

  String get key => cardKey(rowId, dir);
  DateTime get due => card.due;
  DateTime? get lastReview => card.lastReview;
  double get stability => card.stability ?? 0;

  bool isDue(DateTime now) => !card.due.isAfter(now.toUtc());

  Map<String, Object?> toDbRow() => {
        'key': key,
        'row_id': rowId,
        'dir': dir.index,
        'state': card.state.value,
        'step': card.step,
        'stability': card.stability,
        'difficulty': card.difficulty,
        'due': card.due.millisecondsSinceEpoch,
        'last_review': card.lastReview?.millisecondsSinceEpoch,
        'introduced_at': introducedAt.millisecondsSinceEpoch,
      };

  static SrsCard fromDbRow(Map<String, Object?> m) {
    DateTime? ms(Object? v) =>
        v == null ? null : DateTime.fromMillisecondsSinceEpoch(v as int, isUtc: true);
    return SrsCard(
      rowId: m['row_id'] as String,
      dir: CardDir.values[m['dir'] as int],
      introducedAt: ms(m['introduced_at'])!,
      card: fsrs.Card(
        cardId: 0,
        state: fsrs.State.fromValue(m['state'] as int),
        step: m['step'] as int?,
        stability: (m['stability'] as num?)?.toDouble(),
        difficulty: (m['difficulty'] as num?)?.toDouble(),
        due: ms(m['due']),
        lastReview: ms(m['last_review']),
      ),
    );
  }
}

/// Thin wrapper around the FSRS scheduler (desired retention 0.9).
class SrsScheduler {
  SrsScheduler({fsrs.Scheduler? scheduler})
      : _s = scheduler ?? fsrs.Scheduler(desiredRetention: 0.9);

  final fsrs.Scheduler _s;

  /// A fresh card, due immediately unless [due] is given.
  SrsCard newCard(String rowId, CardDir dir, DateTime now, {DateTime? due}) => SrsCard(
        rowId: rowId,
        dir: dir,
        introducedAt: now.toUtc(),
        card: fsrs.Card(cardId: 0, due: (due ?? now).toUtc()),
      );

  /// The two cards a Learn step creates. Production is practised right away
  /// (Recall after the triplet, then FSRS's learning steps); recognition
  /// (Listen) waits until the next day, so a new sentence does not come back
  /// over and over in the same ride.
  List<SrsCard> introduce(String rowId, DateTime now) => [
        newCard(rowId, CardDir.production, now),
        newCard(rowId, CardDir.recognition, now, due: now.add(recognitionDelay)),
      ];

  static const recognitionDelay = Duration(hours: 20);

  SrsCard review(SrsCard c, Grade grade, DateTime now) {
    final r = _s.reviewCard(c.card, _rating(grade), reviewDateTime: now.toUtc());
    return SrsCard(rowId: c.rowId, dir: c.dir, introducedAt: c.introducedAt, card: r.card);
  }

  double retrievability(SrsCard c, DateTime now) =>
      _s.getCardRetrievability(c.card, currentDateTime: now.toUtc());

  static fsrs.Rating _rating(Grade g) => switch (g) {
        Grade.again => fsrs.Rating.again,
        Grade.hard => fsrs.Rating.hard,
        Grade.good => fsrs.Rating.good,
        Grade.easy => fsrs.Rating.easy,
      };
}
