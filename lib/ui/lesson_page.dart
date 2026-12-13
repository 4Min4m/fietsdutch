import 'package:just_audio/just_audio.dart';
import 'package:flutter/foundation.dart' show ValueListenable;
import 'package:material_ui/material_ui.dart';

import '../data/audio_cache.dart';
import '../data/lessons_repository.dart';

/// All rows of a lesson, with tap-to-play for the Dutch and Persian audio.
class LessonPage extends StatefulWidget {
  const LessonPage({
    super.key,
    required this.lesson,
    required this.audio,
    required this.learned,
    required this.rideRunning,
    this.mistakes = const {},
  });

  final Lesson lesson;
  final AudioCache audio;

  /// Row ids already introduced in Ride mode.
  final Set<String> learned;
  final ValueListenable<bool> rideRunning;

  /// Mistakes per row id (Recall graded Again).
  final Map<String, int> mistakes;

  @override
  State<LessonPage> createState() => _LessonPageState();
}

class _LessonPageState extends State<LessonPage> {
  final _player = AudioPlayer();

  @override
  void dispose() {
    _player.dispose();
    super.dispose();
  }

  Future<void> _play(AudioLang lang, String id) async {
    if (widget.rideRunning.value) {
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Stop the ride to play single sentences.')));
      return;
    }
    await _player.setFilePath(widget.audio.file(lang, id).path);
    await _player.play();
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.lesson;
    final downloaded = widget.audio.hasLesson(l);
    return Scaffold(
      appBar: AppBar(title: Text('${l.number} · ${l.titleNl}')),
      body: ListView.separated(
        itemCount: l.rows.length + 1,
        separatorBuilder: (_, i) =>
            // A thicker line between the triplets used in Ride mode.
            Divider(height: 1, thickness: i % 3 == 0 ? 2 : 0.5),
        itemBuilder: (context, i) {
          if (i == 0) {
            return ListTile(
              title: Text(l.titleFa, textDirection: TextDirection.rtl),
              subtitle: downloaded ? null : const Text('Download the lesson to play the audio.'),
            );
          }
          final r = l.rows[i - 1];
          return ListTile(
            leading: Badge(
              label: Text('${widget.mistakes[r.id] ?? 0}'),
              isLabelVisible: (widget.mistakes[r.id] ?? 0) > 0,
              child: Icon(
                widget.learned.contains(r.id) ? Icons.check_circle : Icons.circle_outlined,
                color: widget.learned.contains(r.id) ? Colors.green : Colors.grey,
              ),
            ),
            title: Text(r.nl, style: const TextStyle(fontWeight: FontWeight.w600)),
            subtitle: Text(r.fa, textDirection: TextDirection.rtl, textAlign: TextAlign.left),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextButton(
                  onPressed: downloaded ? () => _play(AudioLang.nl, r.id) : null,
                  child: const Text('NL'),
                ),
                TextButton(
                  onPressed: downloaded ? () => _play(AudioLang.fa, r.id) : null,
                  child: const Text('FA'),
                ),
              ],
            ),
            onTap: downloaded ? () => _play(AudioLang.nl, r.id) : null,
          );
        },
      ),
    );
  }
}
