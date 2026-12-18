import '../data/audio_cache.dart';
import '../data/drills_repository.dart';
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

/// Silence before every item, so items never run into each other.
const stepGap = Duration(milliseconds: 800);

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

/// Dutch TTS audio of [text] (drills).
class TtsSeg extends Segment {
  const TtsSeg(this.text);
  final String text;
}

class EarconSeg extends Segment {
  const EarconSeg(this.earcon);
  final Earcon earcon;
}

enum StepKind { learn, recall, listen, drill, announce }

class Step {
  const Step.learn(LessonRow this.row)
      : kind = StepKind.learn,
        earcon = null,
        drill = null,
        say = null;
  const Step.recall(LessonRow this.row)
      : kind = StepKind.recall,
        earcon = null,
        drill = null,
        say = null;
  const Step.listen(LessonRow this.row)
      : kind = StepKind.listen,
        earcon = null,
        drill = null,
        say = null;
  const Step.drill(Drill this.drill)
      : kind = StepKind.drill,
        row = null,
        earcon = null,
        say = null;
  /// A block announcement: an earcon, or the spoken Dutch cue [say]
  /// (e.g. "Les 2") when its TTS audio exists.
  const Step.announce(Earcon this.earcon, {this.say})
      : kind = StepKind.announce,
        row = null,
        drill = null;

  final StepKind kind;
  final LessonRow? row;
  final Drill? drill;
  final Earcon? earcon;
  final String? say;

  /// Row id or drill id.
  String? get itemId => row?.id ?? drill?.id;

  /// Answers the speech check compares with (empty: no speech check).
  List<String> get expected => switch (kind) {
        StepKind.recall => [row!.nl],
        StepKind.drill => drill!.accept,
        _ => const [],
      };

  /// The card this step reviews, or null for Learn / announce steps.
  CardDir? get dir => switch (kind) {
        StepKind.recall => CardDir.production,
        StepKind.listen => CardDir.recognition,
        StepKind.drill => CardDir.drill,
        _ => null,
      };

  String? get cardKeyOrNull => dir == null ? null : cardKey(itemId!, dir!);

  List<Segment> get segments => [for (final (seg, _) in _plan) seg];

  /// What the rider should be doing during each segment (shown on screen);
  /// null keeps the previous label.
  List<String?> get phases => [for (final (_, label) in _plan) label];

  static const _turn = EarconSeg(Earcon.turn);

  List<(Segment, String?)> get _plan => switch (kind) {
        // gap → FA → gap → NL → tick, pause (shadow) → NL → tick, pause (shadow)
        StepKind.learn => const [
            (GapSeg(stepGap), 'New sentence'),
            (ClipSeg(AudioLang.fa), 'Persian meaning'),
            (GapSeg(learnGap), null),
            (ClipSeg(AudioLang.nl), 'Listen: Dutch'),
            (_turn, 'Your turn: repeat it'),
            (PauseSeg(), null),
            (ClipSeg(AudioLang.nl), 'Listen again'),
            (_turn, 'Your turn: repeat it'),
            (PauseSeg(), null),
          ],
        // gap → FA → tick, pause (say it) → NL → tick, pause (repeat)
        StepKind.recall => const [
            (GapSeg(stepGap), 'Recall'),
            (ClipSeg(AudioLang.fa), 'Persian: how do you say it?'),
            (_turn, 'Your turn: say it in Dutch'),
            (PauseSeg(), null),
            (ClipSeg(AudioLang.nl), 'Correct answer'),
            (_turn, 'Your turn: repeat it'),
            (PauseSeg(), null),
          ],
        // gap → NL → pause (think of meaning) → FA → short grading window
        StepKind.listen => const [
            (GapSeg(stepGap), 'Listen'),
            (ClipSeg(AudioLang.nl), 'Dutch: what does it mean?'),
            (PauseSeg(), 'Think of the meaning'),
            (ClipSeg(AudioLang.fa), 'Meaning in Persian'),
            (GapSeg(listenGradingWindow), null),
          ],
        // gap → NL base → gap → NL cue → tick, pause (say the new sentence)
        // → NL answer → tick, pause (repeat). Pauses follow the answer length.
        StepKind.drill => [
            const (GapSeg(stepGap), 'Drill'),
            (TtsSeg(drill!.baseNl), 'Base sentence'),
            const (GapSeg(learnGap), null),
            (TtsSeg(drill!.cueNl), 'Change word'),
            const (_turn, 'Your turn: say the new sentence'),
            const (PauseSeg(), null),
            (TtsSeg(drill!.answerNl), 'Correct answer'),
            const (_turn, 'Your turn: repeat it'),
            const (PauseSeg(), null),
          ],
        StepKind.announce => [(EarconSeg(earcon!), say ?? earcon!.spoken ?? earcon!.name)],
      };

  @override
  String toString() => '${kind.name}(${itemId ?? earcon?.name})';
}
