import '../data/audio_cache.dart';
import '../data/lessons_repository.dart';
import '../srs/scheduler.dart';
import 'earcons.dart';

/// Silence after a Dutch clip: clamp(1.4 × nl + 1.0 s, 2 s, 8 s) × multiplier.
Duration computePause(Duration nl, {double multiplier = 1.0}) {
  final secs = (1.4 * nl.inMilliseconds / 1000 + 1.0).clamp(2.0, 8.0) * multiplier;
  return Duration(milliseconds: (secs * 1000).round());
}

/// Short fixed gap between FA and NL in a Learn step.
const learnGap = Duration(milliseconds: 600);

/// Listen steps end with the FA answer; this short window lets a press
/// still grade the item.
const listenGradingWindow = Duration(milliseconds: 1500);

sealed class Segment {
  const Segment();
}

/// Plays the row's audio in [lang].
class ClipSeg extends Segment {
  const ClipSeg(this.lang);
  final AudioLang lang;
}

/// Fixed silence.
class GapSeg extends Segment {
  const GapSeg(this.duration);
  final Duration duration;
}

/// Silence computed from the Dutch clip length (see [computePause]).
class PauseSeg extends Segment {
  const PauseSeg();
}

class EarconSeg extends Segment {
  const EarconSeg(this.earcon);
  final Earcon earcon;
}

enum StepKind { learn, recall, listen, announce }

class Step {
  const Step.learn(LessonRow this.row)
      : kind = StepKind.learn,
        earcon = null;
  const Step.recall(LessonRow this.row)
      : kind = StepKind.recall,
        earcon = null;
  const Step.listen(LessonRow this.row)
      : kind = StepKind.listen,
        earcon = null;
  const Step.announce(Earcon this.earcon)
      : kind = StepKind.announce,
        row = null;

  final StepKind kind;
  final LessonRow? row;
  final Earcon? earcon;

  /// The card this step reviews, or null for Learn / announce steps.
  CardDir? get dir => switch (kind) {
        StepKind.recall => CardDir.production,
        StepKind.listen => CardDir.recognition,
        _ => null,
      };

  String? get cardKeyOrNull => dir == null ? null : cardKey(row!.id, dir!);

  List<Segment> get segments => switch (kind) {
        // FA → gap → NL → pause (shadow) → NL → pause (shadow)
        StepKind.learn => const [
            ClipSeg(AudioLang.fa),
            GapSeg(learnGap),
            ClipSeg(AudioLang.nl),
            PauseSeg(),
            ClipSeg(AudioLang.nl),
            PauseSeg(),
          ],
        // FA → pause (say it) → NL → pause (repeat = grading window)
        StepKind.recall => const [
            ClipSeg(AudioLang.fa),
            PauseSeg(),
            ClipSeg(AudioLang.nl),
            PauseSeg(),
          ],
        // NL → pause (think of meaning) → FA → short grading window
        StepKind.listen => const [
            ClipSeg(AudioLang.nl),
            PauseSeg(),
            ClipSeg(AudioLang.fa),
            GapSeg(listenGradingWindow),
          ],
        StepKind.announce => [EarconSeg(earcon!)],
      };

  @override
  String toString() => '${kind.name}(${row?.id ?? earcon?.name})';
}
