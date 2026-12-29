import 'package:material_ui/material_ui.dart';

import '../data/audio_cache.dart';
import '../data/db.dart';
import '../data/drills_repository.dart';
import '../data/lessons_repository.dart';
import '../data/tts_cache.dart';
import '../ride/audio_handler.dart';
import '../ride/earcons.dart';
import '../speech/speech_check.dart';
import '../srs/scheduler.dart';
import 'battery.dart';
import 'help_page.dart';
import 'lesson_page.dart';
import 'ride_controls.dart';
import 'settings_page.dart';

class HomePage extends StatefulWidget {
  const HomePage({
    super.key,
    required this.repo,
    required this.audio,
    required this.db,
    required this.ride,
    required this.tts,
    required this.drills,
  });

  final LessonsRepository repo;
  final AudioCache audio;
  final AppDb db;
  final RideHandler ride;
  final TtsCache tts;
  final List<Drill> drills;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  Settings _settings = const Settings();
  Map<String, SrsCard> _cards = {};

  /// All-time mistakes (grade Again) per card key.
  Map<String, int> _mistakes = {};

  /// Lesson number → download progress (0..1) while downloading.
  final Map<int, double> _downloading = {};
  bool _downloadingAll = false;
  bool _preparingDrills = false;
  bool _noDutchVoiceShown = false;

  @override
  void initState() {
    super.initState();
    widget.ride.running.addListener(_reload);
    _reload();
  }

  @override
  void dispose() {
    widget.ride.running.removeListener(_reload);
    super.dispose();
  }

  Future<void> _reload() async {
    final s = await widget.db.loadSettings();
    final c = await widget.db.loadCards();
    final m = await widget.db.mistakeCounts(DateTime(2000));
    if (mounted) {
      setState(() {
        _settings = s;
        _cards = c;
        _mistakes = m;
      });
      _prepareDrills();
    }
  }

  /// Lessons 1..n fully introduced.
  int get _completedLessons {
    var n = 0;
    for (final l in widget.repo.lessons) {
      if (_learned(l) < l.rows.length) break;
      n = l.number;
    }
    return n;
  }

  /// Drills of completed lessons (and the next one) whose audio is ready.
  Iterable<Drill> get _soonDrills =>
      widget.drills.where((d) => d.unlockAfterLesson <= _completedLessons + 1);

  /// Renders TTS audio for the spoken ride cues and for drills that will
  /// unlock soon, in the background.
  Future<void> _prepareDrills() async {
    if (_preparingDrills || widget.ride.running.value) return;
    final next = _completedLessons;
    final texts = [
      ...cueTexts([for (final l in widget.repo.lessons) if (l.number <= next + 3) l.number]),
      for (final d in _soonDrills) ...d.texts,
    ];
    if (widget.tts.hasAll(texts)) return;
    _preparingDrills = true;
    final ok = await widget.tts.prepare(texts);
    _preparingDrills = false;
    if (!mounted) return;
    setState(() {});
    if (!ok && !_noDutchVoiceShown) {
      _noDutchVoiceShown = true;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          duration: Duration(seconds: 8),
          content: Text('Spoken cues and drills need a Dutch voice: Android settings → Text-to-speech → '
              'install Dutch (Nederlands).')));
    }
  }

  int _learned(Lesson l) =>
      l.rows.where((r) => _cards.containsKey(cardKey(r.id, CardDir.production))).length;

  Future<void> _download(Lesson l) async {
    setState(() => _downloading[l.number] = 0);
    try {
      await widget.audio.downloadLesson(l, onProgress: (d, t) {
        if (mounted) setState(() => _downloading[l.number] = d / t);
      });
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('Lesson ${l.number}: download failed ($e)')));
      }
      rethrow;
    } finally {
      if (mounted) setState(() => _downloading.remove(l.number));
    }
  }

  Future<void> _downloadAll() async {
    setState(() => _downloadingAll = true);
    try {
      for (final l in widget.repo.lessons) {
        if (!mounted || !_downloadingAll) break;
        if (!widget.audio.hasLesson(l)) await _download(l);
      }
    } catch (_) {
      // Already reported per lesson.
    } finally {
      if (mounted) setState(() => _downloadingAll = false);
    }
  }

  Future<void> _startRide() async {
    // Ask once; afterwards it can be changed in Settings.
    if (!_settings.batteryAsked) {
      final s = _settings.copyWith(batteryAsked: true);
      setState(() => _settings = s);
      await widget.db.saveSettings(s);
      if (!await Battery.isIgnoringOptimizations() && mounted) {
        final ok = await showDialog<bool>(
          context: context,
          builder: (c) => AlertDialog(
            title: const Text('Keep running with the screen off'),
            content: const Text(
                'Allow FietsDutch to ignore battery optimisation, so Android does not '
                'stop a long ride while the phone is locked. '
                'You can change this later in Settings.'),
            actions: [
              TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
              FilledButton(onPressed: () => Navigator.pop(c, true), child: const Text('Allow')),
            ],
          ),
        );
        if (ok == true) await Battery.requestIgnoreOptimizations();
      }
    }
    if (!widget.repo.lessons.any(widget.audio.hasLesson)) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(content: Text('Download at least one lesson first.')));
      }
      return;
    }
    // The microphone service must be started while the app is on screen.
    SpeechCheck? speech;
    if (_settings.speechCheck) {
      speech = SpeechCheck(bluetooth: _settings.headsetMic);
      if (!await speech.start()) {
        speech = null;
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
              content: Text('Speech check is not available; riding without it.')));
        }
      }
    }
    await widget.ride.startRide(Duration(minutes: _settings.sessionMinutes), speech: speech);
  }

  Future<void> _setMinutes(int m) async {
    final s = _settings.copyWith(sessionMinutes: m);
    setState(() => _settings = s);
    await widget.db.saveSettings(s);
  }

  @override
  Widget build(BuildContext context) {
    final lessons = widget.repo.lessons;
    final learned = lessons.fold<int>(0, (n, l) => n + _learned(l));
    final total = lessons.fold<int>(0, (n, l) => n + l.rows.length);
    final now = DateTime.now();
    final due = _cards.values.where((c) => c.isDue(now)).length;

    return Scaffold(
      appBar: AppBar(
        title: const Text('FietsDutch'),
        actions: [
          IconButton(
            icon: const Icon(Icons.help_outline),
            tooltip: 'How it works',
            onPressed: () => Navigator.push(
                context, MaterialPageRoute<void>(builder: (_) => HelpPage(tts: widget.tts))),
          ),
          IconButton(
            icon: const Icon(Icons.settings),
            onPressed: () async {
              await Navigator.push(
                context,
                MaterialPageRoute<void>(
                    builder: (_) => SettingsPage(db: widget.db, initial: _settings)),
              );
              _reload();
            },
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              children: [
                ValueListenableBuilder<bool>(
                  valueListenable: widget.ride.running,
                  builder: (context, running, _) => SizedBox(
                    width: double.infinity,
                    height: 72,
                    child: FilledButton.icon(
                      icon: Icon(running ? Icons.stop : Icons.directions_bike, size: 32),
                      label: Text(running ? 'Stop ride' : 'Start ride',
                          style: const TextStyle(fontSize: 24)),
                      onPressed: running ? widget.ride.stop : _startRide,
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ValueListenableBuilder<bool>(
                  valueListenable: widget.ride.running,
                  builder: (context, running, _) => running
                      ? RideControls(ride: widget.ride)
                      : SegmentedButton<int>(
                          segments: const [
                            ButtonSegment(value: 30, label: Text('30 min')),
                            ButtonSegment(value: 60, label: Text('60 min')),
                            ButtonSegment(value: 120, label: Text('120 min')),
                          ],
                          selected: {_settings.sessionMinutes},
                          onSelectionChanged: (s) => _setMinutes(s.first),
                        ),
                ),
                const SizedBox(height: 12),
                Text('Learned $learned / $total rows · $due due now · '
                    '${widget.drills.where((d) => d.unlockAfterLesson <= _completedLessons && widget.tts.hasAll(d.texts)).length} drills'),
                const SizedBox(height: 4),
                const Text(
                  'Headset: 1× pause/resume · 2× easy/skip · 3× wrong (again). '
                  'Lock screen: ⏮ wrong · ⏯ pause · ⏭ easy.',
                  style: TextStyle(fontSize: 12),
                ),
              ],
            ),
          ),
          ListTile(
            title: const Text('Lessons'),
            trailing: TextButton.icon(
              icon: Icon(_downloadingAll ? Icons.close : Icons.download),
              label: Text(_downloadingAll ? 'Stop' : 'Download all'),
              onPressed: _downloadingAll
                  ? () => setState(() => _downloadingAll = false)
                  : _downloadAll,
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.builder(
              itemCount: lessons.length,
              itemBuilder: (context, i) {
                final l = lessons[i];
                final progress = _downloading[l.number];
                final Widget trailing;
                if (progress != null) {
                  trailing = SizedBox(
                      width: 24,
                      height: 24,
                      child: CircularProgressIndicator(value: progress, strokeWidth: 3));
                } else if (widget.audio.hasLesson(l)) {
                  trailing = const Icon(Icons.offline_pin, color: Colors.green);
                } else {
                  trailing = IconButton(
                    icon: const Icon(Icons.download),
                    onPressed: () => _download(l).catchError((_) {}),
                  );
                }
                return ListTile(
                  leading: CircleAvatar(child: Text('${l.number}')),
                  title: Text(l.titleNl),
                  subtitle: Text('${l.titleFa} · ${_learned(l)}/${l.rows.length}',
                      textDirection: TextDirection.rtl, textAlign: TextAlign.left),
                  trailing: trailing,
                  onTap: () => Navigator.push(
                    context,
                    MaterialPageRoute<void>(
                      builder: (_) => LessonPage(
                        lesson: l,
                        audio: widget.audio,
                        rideRunning: widget.ride.running,
                        mistakes: {
                          for (final r in l.rows)
                            r.id: _mistakes[cardKey(r.id, CardDir.production)] ?? 0,
                        },
                        learned: {
                          for (final r in l.rows)
                            if (_cards.containsKey(cardKey(r.id, CardDir.production))) r.id,
                        },
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
