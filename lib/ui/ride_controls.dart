import 'package:audio_service/audio_service.dart';
import 'package:material_ui/material_ui.dart' hide Step;

import '../ride/audio_handler.dart';
import '../ride/steps.dart';

/// Big on-screen buttons for a running ride, for use without a headset.
/// They do the same as the headset presses (and the lock-screen
/// notification buttons ⏮ ⏯ ⏭). Above them: what is happening now and
/// what the last press did.
class RideControls extends StatelessWidget {
  const RideControls({super.key, required this.ride});

  final RideHandler ride;

  static const _labels = {
    StepKind.learn: 'New sentence',
    StepKind.recall: 'Recall',
    StepKind.listen: 'Listen',
    StepKind.drill: 'Drill',
    StepKind.announce: '',
  };

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      children: [
        Text(
          ride.speechOn
              ? '🎤 Speech check on: the app listens after the tick'
              : 'Speech check off: nobody listens – grade yourself with the buttons',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 4),
        ValueListenableBuilder<Step?>(
          valueListenable: ride.current,
          builder: (context, step, _) {
            final row = step?.row;
            final drill = step?.drill;
            final (title, prompt) = step == null
                ? ('', '')
                : drill != null
                    ? (_labels[step.kind]!, '${drill.baseNl}  →  ${drill.cueNl}')
                    : row != null
                        ? ('Les ${row.lesson} · ${_labels[step.kind]}', row.fa)
                        : ('', '');
            // New sentences: show the Dutch spelling (Persian below). Other
            // steps: only the prompt, so the answer stays a surprise.
            final learn = step?.kind == StepKind.learn && row != null;
            return SizedBox(
              height: 76,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Text(title, style: theme.textTheme.labelLarge),
                  if (learn) ...[
                    Text(row.nl,
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.bold)),
                    Text(row.fa, textDirection: TextDirection.rtl, style: theme.textTheme.bodySmall),
                  ] else
                    Text(prompt,
                        textAlign: TextAlign.center,
                        textDirection: row != null ? TextDirection.rtl : null,
                        style: theme.textTheme.titleMedium),
                ],
              ),
            );
          },
        ),
        // What to do right now.
        ValueListenableBuilder<String>(
          valueListenable: ride.phase,
          builder: (context, phase, _) {
            final yourTurn = phase.startsWith('Your turn') || phase.startsWith('Listening');
            return Container(
              width: double.infinity,
              height: 44,
              alignment: Alignment.center,
              decoration: BoxDecoration(
                color: yourTurn ? theme.colorScheme.primaryContainer : null,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(phase,
                  style: theme.textTheme.titleMedium
                      ?.copyWith(fontWeight: yourTurn ? FontWeight.bold : null)),
            );
          },
        ),
        // What the last press did.
        ValueListenableBuilder<(String, DateTime)?>(
          valueListenable: ride.lastAction,
          builder: (context, last, _) => SizedBox(
            height: 24,
            child: Text(last?.$1 ?? 'Headset: 1× pause · 2× easy · 3× again',
                style: theme.textTheme.bodySmall),
          ),
        ),
        const SizedBox(height: 4),
        StreamBuilder<PlaybackState>(
          stream: ride.playbackState,
          builder: (context, snap) {
            final playing = snap.data?.playing ?? true;
            return Row(
              children: [
                _big(context, Icons.replay, 'Again (3×)', Colors.red.shade400, ride.skipToPrevious),
                const SizedBox(width: 8),
                _big(context, playing ? Icons.pause : Icons.play_arrow,
                    playing ? 'Pause (1×)' : 'Resume (1×)', null, playing ? ride.pause : ride.play),
                const SizedBox(width: 8),
                _big(context, Icons.check, 'Easy (2×)', Colors.green.shade600, ride.skipToNext),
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
