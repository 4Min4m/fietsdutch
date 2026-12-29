import 'dart:async';
import 'dart:math';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/audio_cache.dart';
import '../data/db.dart';
import '../data/drills_repository.dart';
import '../data/lessons_repository.dart';
import '../data/tts_cache.dart';
import '../speech/answer_check.dart';
import '../speech/speech_check.dart';
import '../srs/scheduler.dart';
import 'click_counter.dart';
import 'earcons.dart';
import 'session_composer.dart';
import 'steps.dart';

/// A step being played; [graded] is set once a press graded it, so the
/// default "good" is not applied on top.
class _Run {
  _Run(this.step);
  final Step step;
  bool graded = false;

  /// Grade from the speech check (replaces the default "good").
  Grade? auto;
  String? heard;
  double? score;
}

/// Ride mode player. Runs inside audio_service's foreground service so it
/// keeps going with the screen off.
///
/// Headset: single press = pause/resume, double = easy/skip,
/// triple = again (replay now). No press = good.
class RideHandler extends BaseAudioHandler {
  RideHandler({
    required this.repo,
    required this.audio,
    required this.db,
    required this.tts,
    this.drills = const [],
    SrsScheduler? srs,
  }) : srs = srs ?? SrsScheduler() {
    _clicks = ClickCounter(_onClicks);
    playbackState.add(PlaybackState());
    _player.playerStateStream.listen(_watchStall);
    _player.currentIndexStream.listen((i) {
      final label = i == null || i >= _labels.length ? null : _labels[i];
      if (label != null) phase.value = label;
    });
  }

  final LessonsRepository repo;
  final AudioCache audio;
  final AppDb db;
  final TtsCache tts;
  final List<Drill> drills;
  final SrsScheduler srs;

  final _player = AudioPlayer();
  final _fx = AudioPlayer();
  final _probe = AudioPlayer();
  final _durations = <String, Duration>{};
  late final ClickCounter _clicks;

  SessionComposer? _composer;
  Map<String, SrsCard> _cards = {};
  Settings _settings = const Settings();
  final _active = Stopwatch();
  Duration _length = Duration.zero;

  bool _running = false;
  int _session = 0;
  bool _paused = false;
  _Run? _current;
  Object? _token;
  Completer<void> _resume = Completer<void>();

  /// True while a ride session is in progress (also when paused).
  final running = ValueNotifier<bool>(false);

  /// The step being played, for the on-screen ride controls.
  final current = ValueNotifier<Step?>(null);

  /// What the rider should be doing right now ("Your turn: say it in Dutch").
  final phase = ValueNotifier<String>('');

  /// The last button action and when, so the screen can confirm it.
  final lastAction = ValueNotifier<(String, DateTime)?>(null);

  /// Whether the speech check is on for this ride.
  bool get speechOn => _speech != null;

  /// Phase labels of the sources being played, by playlist index.
  List<String?> _labels = const [];

  /// Speech check for Recall steps, or null when off / not available.
  SpeechCheck? _speech;

  /// [speech]: an already started [SpeechCheck] (it must be started while
  /// the app is on screen), or null to ride without it.
  Future<void> startRide(Duration length, {SpeechCheck? speech}) async {
    if (_running) return;
    final now = DateTime.now();
    _speech = speech;
    _settings = await db.loadSettings();
    _cards = await db.loadCards();
    final introduced = await db.introducedToday(now);
    _composer = SessionComposer(
      lessons: repo.lessons,
      cards: _cards,
      isAvailable: audio.hasLesson,
      newAllowance: (_settings.newPerDay - introduced).clamp(0, 1 << 30),
      clock: DateTime.now,
      mistakes: await db.mistakeCounts(now.subtract(const Duration(days: 14))),
      drills: drills,
      drillReady: (d) => tts.hasAll(d.texts),
    );
    _length = length;
    _active
      ..reset()
      ..start();
    _running = true;
    _paused = false;
    _current = null;
    _resume = Completer<void>();
    running.value = true;
    _setState(playing: true);
    unawaited(_loop(++_session));
  }

  Future<void> _loop(int session) async {
    // A stopped session's loop must not continue into a new ride.
    while (_running && session == _session) {
      if (_paused) {
        await _resume.future;
        continue;
      }
      if (_current == null) {
        final next = _active.elapsed >= _length ? null : _composer!.next();
        if (next == null) {
          await _finish();
          return;
        }
        _current = _Run(next);
      }
      final run = _current!;
      final token = _token = Object();
      _show(run.step);
      try {
        await _playStep(run, token);
      } catch (e) {
        if (!identical(token, _token)) continue; // interrupted by a press
        debugPrint('Ride: skipping ${run.step}: $e');
        _current = null;
        continue;
      }
      if (!identical(token, _token)) continue; // a press changed the plan
      _current = null;
      await _complete(run, run.auto ?? Grade.good);
    }
  }

  Future<void> _playStep(_Run run, Object token) async {
    final step = run.step;
    final row = step.row;
    final drill = step.drill;
    // Pauses follow the length of the Dutch answer.
    final answer = row != null
        ? audio.file(AudioLang.nl, row.id)
        : drill != null
            ? tts.file(drill.answerNl)
            : null;
    final nl = answer == null ? Duration.zero : await _duration(answer.path);
    final pause = computePause(nl, multiplier: _settings.pauseMultiplier);
    AudioSource source(Segment seg) => switch (seg) {
          ClipSeg(:final lang) => AudioSource.file(audio.file(lang, row!.id).path),
          TtsSeg(:final text) => AudioSource.file(tts.file(text).path),
          GapSeg(:final duration) => SilenceAudioSource(duration: duration),
          PauseSeg() => SilenceAudioSource(duration: pause),
          EarconSeg(:final earcon) => _cue(earcon, say: step.say),
        };
    final segments = step.segments;
    final phases = step.phases;
    final speech = _speech;
    final expected = step.expected;
    final listenAt = segments.indexWhere((s) => s is PauseSeg);
    if (speech == null || expected.isEmpty || listenAt < 0) {
      await _playSources(segments.map(source).toList(), token, phases);
      return;
    }
    // Speech check: prompt → listen (instead of the first silent pause) →
    // result earcon → Dutch answer → repeat pause.
    await _playSources(
        segments.take(listenAt).map(source).toList(), token, phases.take(listenAt).toList());
    if (!identical(token, _token)) return;
    phase.value = 'Listening… say it in Dutch';
    // Give time to start speaking. Android's recognizer may stop early on
    // silence: then listen once more while time is left.
    final window = Duration(milliseconds: max(pause.inMilliseconds, 4000) + 2000);
    final clock = Stopwatch()..start();
    var heard = await speech.listen(window);
    if (heard.isEmpty && identical(token, _token) && window - clock.elapsed > const Duration(seconds: 3)) {
      // A recognizer that fails at once is often just not ready yet.
      if (speech.lastError != null) await Future<void>.delayed(const Duration(milliseconds: 800));
      if (identical(token, _token)) heard = await speech.listen(window - clock.elapsed);
    }
    _micEndedAt = DateTime.now();
    if (!identical(token, _token)) return;
    if (heard.isEmpty) {
      // Nothing recognised: no grade from the mic (the rider's presses still
      // count); keep the rest of the speaking pause, then the answer.
      final error = speech.lastError;
      phase.value = error == null ? 'Nothing heard – not graded' : 'Mic error ($error) – not graded';
      final left = pause - clock.elapsed;
      await _playSources([
        if (left > Duration.zero) SilenceAudioSource(duration: left),
        ...segments.skip(listenAt + 1).map(source),
      ], token, [
        if (left > Duration.zero) null,
        ...phases.skip(listenAt + 1),
      ]);
      return;
    }
    final score = expected.map((e) => bestSimilarity(e, heard)).reduce(max);
    final verdict = verdictFor(score);
    run
      ..heard = heard.firstOrNull
      ..score = score
      ..auto = switch (verdict) {
        Verdict.correct => Grade.good,
        Verdict.almost => Grade.hard,
        Verdict.wrong => Grade.again,
      };
    final result = switch (verdict) {
      Verdict.correct => '✓ Correct',
      Verdict.almost => '≈ Almost',
      Verdict.wrong => '✗ Not quite (comes back soon)',
    };
    phase.value = '$result · heard: "${run.heard ?? '—'}"';
    final rest = segments.skip(listenAt + 1).toList();
    final restPhases = phases.skip(listenAt + 1).toList();
    final cue = switch (verdict) {
      Verdict.correct => Earcon.correct,
      Verdict.almost => Earcon.almost,
      Verdict.wrong => null,
    };
    await _playSources([
      if (cue != null) _cue(cue),
      ...rest.map(source),
    ], token, [
      if (cue != null) null,
      ...restPhases,
    ]);
  }

  Future<void> _playSources(
      List<AudioSource> sources, Object token, List<String?> labels) async {
    if (!identical(token, _token)) return;
    _labels = labels;
    await _player.setAudioSources(sources);
    if (!identical(token, _token)) return;
    unawaited(_player.play());
    await _player.processingStateStream.firstWhere(
        (s) => s == ProcessingState.completed || s == ProcessingState.idle);
  }

  /// When the microphone last stopped (speech check).
  DateTime? _micEndedAt;

  /// The recognizer (and a Bluetooth headset switching between call and
  /// music mode) takes audio focus; when it gives it back late, the player
  /// can stay paused and the ride hangs. Shortly after listening, resume a
  /// player that stopped on its own.
  void _watchStall(PlayerState s) {
    bool stalled() =>
        _running &&
        !_paused &&
        _token != null &&
        !_player.playing &&
        _player.processingState == ProcessingState.ready;
    final mic = _micEndedAt;
    if (mic == null || DateTime.now().difference(mic) > const Duration(seconds: 15)) return;
    if (!stalled()) return;
    final token = _token;
    Future<void>.delayed(const Duration(milliseconds: 800), () {
      if (identical(token, _token) && stalled()) {
        debugPrint('Ride: player stalled after the mic, resuming');
        unawaited(_player.play());
      }
    });
  }

  Future<Duration> _duration(String path) async {
    final known = _durations[path];
    if (known != null) return known;
    final d = await _probe.setFilePath(path) ?? Duration.zero;
    return _durations[path] = d;
  }

  /// Applies [grade] to a finished or pressed step (Learn: creates the cards).
  /// [replayed]: the item is played again right now (triple press), so the
  /// composer need not bring it back a few steps later as well.
  Future<void> _complete(_Run run, Grade grade, {bool replayed = false}) async {
    final step = run.step;
    final id = step.itemId;
    if (id == null) return;
    final now = DateTime.now();
    if (step.kind == StepKind.learn) {
      for (final c in srs.introduce(step.row!.id, now)) {
        if (_cards.containsKey(c.key)) continue;
        _cards[c.key] = c;
        await db.saveCard(c);
      }
      return;
    }
    if (run.graded) return;
    run.graded = true;
    final key = step.cardKeyOrNull!;
    final card = srs.review(_cards[key] ?? srs.newCard(id, step.dir!, now), grade, now);
    _cards[key] = card;
    _composer?.onGraded(step, grade, replayed: replayed);
    await db.saveCard(card);
    await db.logReview(key, grade, now, heard: run.heard, score: run.score);
  }

  Future<void> _finish() async {
    _token = Object();
    try {
      phase.value = 'Ride finished';
      await _player.setAudioSource(_cue(Earcon.end));
      unawaited(_player.play());
      await _player.processingStateStream.firstWhere(
          (s) => s == ProcessingState.completed || s == ProcessingState.idle);
    } catch (_) {}
    await stop();
  }

  void _interrupt() {
    _token = null;
    _speech?.cancel();
    unawaited(_player.stop());
  }

  /// The spoken Dutch cue ([say] or [Earcon.spoken]) when its TTS audio is
  /// on the device, else the beep.
  AudioSource _cue(Earcon e, {String? say}) {
    final text = say ?? e.spoken;
    if (text != null && tts.has(text)) return AudioSource.file(tts.file(text).path);
    return AudioSource.asset(e.asset);
  }

  /// Press feedback: a cue on the second player, and a line on screen.
  void _earcon(Earcon e, String action) {
    lastAction.value = (action, DateTime.now());
    unawaited(() async {
      try {
        await _fx.setAudioSource(_cue(e));
        await _fx.play();
      } catch (_) {}
    }());
  }

  // ---- Media buttons -------------------------------------------------------

  @override
  Future<void> click([MediaButton button = MediaButton.media]) async {
    switch (button) {
      case MediaButton.media:
        _clicks.press();
      case MediaButton.next:
        await skipToNext();
      case MediaButton.previous:
        await skipToPrevious();
    }
  }

  void _onClicks(int n) {
    switch (n) {
      case 1:
        unawaited(_paused ? play() : pause());
      case 2:
        unawaited(skipToNext());
      default:
        unawaited(skipToPrevious());
    }
  }

  /// Single press: pause.
  @override
  Future<void> pause() async {
    if (!_running || _paused) return;
    _paused = true;
    _resume = Completer<void>();
    _active.stop();
    _interrupt();
    _earcon(Earcon.pause, '⏸ Paused – press once to continue');
    phase.value = 'Paused';
    _setState(playing: false);
  }

  /// Single press while paused: resume (the current step starts again).
  @override
  Future<void> play() async {
    if (!_running || !_paused) return;
    _paused = false;
    _active.start();
    _earcon(Earcon.resume, '▶ Continue – the item starts again');
    _setState(playing: true);
    _resume.complete();
  }

  /// Double press: easy / skip.
  @override
  Future<void> skipToNext() async {
    final run = _current;
    if (!_running || _paused || run == null) return;
    _earcon(Earcon.easy, '✓ Easy – skipped, comes back much later');
    _current = null;
    _interrupt();
    await _complete(run, Grade.easy);
  }

  /// Triple press: wrong → grade Again and replay the item now.
  @override
  Future<void> skipToPrevious() async {
    final run = _current;
    if (!_running || _paused || run == null) return;
    _earcon(Earcon.again, '✗ Again – replaying now, comes back soon');
    _interrupt(); // the loop replays _current
    await _complete(run, Grade.again, replayed: true);
  }

  @override
  Future<void> stop() async {
    _running = false;
    _paused = false;
    _current = null;
    _active.stop();
    _interrupt();
    if (!_resume.isCompleted) _resume.complete();
    running.value = false;
    current.value = null;
    phase.value = '';
    lastAction.value = null;
    unawaited(_speech?.stop());
    _speech = null;
    playbackState.add(playbackState.value.copyWith(
      playing: false,
      processingState: AudioProcessingState.idle,
    ));
    await super.stop();
  }

  // ---- Notification / lock screen -------------------------------------------

  void _show(Step step) {
    current.value = step;
    final row = step.row;
    final left = _length - _active.elapsed;
    mediaItem.add(MediaItem(
      id: step.itemId ?? step.kind.name,
      // New sentences show their Dutch spelling, also on the lock screen.
      title: row != null
          ? step.kind == StepKind.learn
              ? row.nl
              : 'Les ${row.lesson} · ${step.kind.name}'
          : step.drill != null
              ? 'Drill · les ${step.drill!.unlockAfterLesson}'
              : 'FietsDutch',
      artist: '${left.inMinutes.clamp(0, 999)} min left',
    ));
  }

  void _setState({required bool playing}) {
    playbackState.add(PlaybackState(
      controls: [
        MediaControl.skipToPrevious,
        playing ? MediaControl.pause : MediaControl.play,
        MediaControl.skipToNext,
        MediaControl.stop,
      ],
      androidCompactActionIndices: const [0, 1, 2],
      processingState: AudioProcessingState.ready,
      playing: playing,
    ));
  }
}
