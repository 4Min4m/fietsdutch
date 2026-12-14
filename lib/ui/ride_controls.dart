import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart' hide Step;

import '../ride/audio_handler.dart';
import '../ride/steps.dart';

/// Big on-screen buttons for a running ride, for use without a headset.
/// They do the same as the headset presses (and the lock-screen
/// notification buttons ⏮ ⏯ ⏭).
class RideControls extends StatelessWidget {
  const RideControls({super.key, required this.ride});

  final RideHandler ride;

  static const _labels = {
    StepKind.learn: 'New: listen and repeat',
    StepKind.recall: 'Say it in Dutch',
    StepKind.listen: 'What does it mean?',
    StepKind.drill: 'Drill: change the sentence',
    StepKind.announce: '',
  };

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        ValueListenableBuilder<Step?>(
          valueListenable: ride.current,
          builder: (context, step, _) {
            final row = step?.row;
            final drill = step?.drill;
            if (step != null && drill != null) {
              return SizedBox(
                height: 56,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(_labels[step.kind]!, style: Theme.of(context).textTheme.labelLarge),
                    Text('${drill.baseNl}  →  ${drill.cueNl}',
                        style: Theme.of(context).textTheme.titleMedium),
                  ],
                ),
              );
            }
            if (step == null || row == null) return const SizedBox(height: 56);
            return SizedBox(
              height: 56,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text('Les ${row.lesson} · ${_labels[step.kind]}',
                      style: Theme.of(context).textTheme.labelLarge),
                  // Only the Persian prompt: the Dutch answer stays a surprise.
                  Text(row.fa,
                      textDirection: TextDirection.rtl,
                      style: Theme.of(context).textTheme.titleMedium),
                ],
              ),
            );
          },
        ),
        const SizedBox(height: 8),
        StreamBuilder<PlaybackState>(
          stream: ride.playbackState,
          builder: (context, snap) {
            final playing = snap.data?.playing ?? true;
            return Row(
              children: [
                _big(context, Icons.replay, 'Wrong', Colors.red.shade400, ride.skipToPrevious),
                const SizedBox(width: 8),
                _big(context, playing ? Icons.pause : Icons.play_arrow,
                    playing ? 'Pause' : 'Resume', null, playing ? ride.pause : ride.play),
                const SizedBox(width: 8),
                _big(context, Icons.check, 'Easy', Colors.green.shade600, ride.skipToNext),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _big(BuildContext context, IconData icon, String label, Color? color,
      Future<void> Function() onTap) {
    return Expanded(
      child: SizedBox(
        height: 96,
        child: FilledButton.tonal(
          style: FilledButton.styleFrom(
            foregroundColor: color,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          ),
          onPressed: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [Icon(icon, size: 40), Text(label)],
          ),
        ),
      ),
    );
  }
}
