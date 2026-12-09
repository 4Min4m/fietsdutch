import 'dart:async';

import 'package:audio_service/audio_service.dart';
import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

import '../data/audio_cache.dart';
import '../data/db.dart';
import '../data/lessons_repository.dart';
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
    SrsScheduler? srs,
  }) : srs = srs ?? SrsScheduler() {
    _clicks = ClickCounter(_onClicks);
    playbackState.add(PlaybackState());
  }

  final LessonsRepository repo;
  final AudioCache audio;
  final AppDb db;
  final SrsScheduler srs;

  final _player = AudioPlayer();
  final _fx = AudioPlayer();
  final _probe = AudioPlayer();
  final _nlDurations = <String, Duration>{};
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

  Future<void> startRide(Duration length) async {
    if (_running) return;
    final now = DateTime.now();
    _settings = await db.loadSettings();
    _cards = await db.loadCards();
    final introduced = await db.introducedToday(now);
    _composer = SessionComposer(
      lessons: repo.lessons,
      cards: _cards,
      isAvailable: audio.hasLesson,
      newAllowance: (_settings.newPerDay - introduced).clamp(0, 1 << 30),
      clock: DateTime.now,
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
        await _playStep(run.step, token);
      } catch (e) {
        if (!identical(token, _token)) continue; // interrupted by a press
        debugPrint('Ride: skipping ${run.step}: $e');
        _current = null;
        continue;
      }
      if (!identical(token, _token)) continue; // a press changed the plan
      _current = null;
      await _complete(run, Grade.good);
    }
  }

  Future<void> _playStep(Step step, Object token) async {
    final row = step.row;
    final nl = row == null ? Duration.zero : await _nlDuration(row.id);
    final pause = computePause(nl, multiplier: _settings.pauseMultiplier);
    final sources = [
      for (final seg in step.segments)
        switch (seg) {
          ClipSeg(:final lang) => AudioSource.file(audio.file(lang, row!.id).path),
          GapSeg(:final duration) => SilenceAudioSource(duration: duration),
          PauseSeg() => SilenceAudioSource(duration: pause),
          EarconSeg(:final earcon) => AudioSource.asset(earcon.asset),
        },
    ];
    if (!identical(token, _token)) return;
    await _player.setAudioSources(sources);
    if (!identical(token, _token)) return;
    unawaited(_player.play());
    await _player.processingStateStream.firstWhere(
        (s) => s == ProcessingState.completed || s == ProcessingState.idle);
  }

  Future<Duration> _nlDuration(String id) async {
    final known = _nlDurations[id];
    if (known != null) return known;
    final d = await _probe.setFilePath(audio.file(AudioLang.nl, id).path) ?? Duration.zero;
    return _nlDurations[id] = d;
  }

  /// Applies [grade] to a finished or pressed step (Learn: creates the cards).
  Future<void> _complete(_Run run, Grade grade) async {
    final step = run.step;
    final row = step.row;
    if (row == null) return;
    final now = DateTime.now();
    if (step.kind == StepKind.learn) {
      for (final dir in CardDir.values) {
        final key = cardKey(row.id, dir);
        if (_cards.containsKey(key)) continue;
        final c = _cards[key] = srs.newCard(row.id, dir, now);
        await db.saveCard(c);
      }
      return;
    }
    if (run.graded) return;
    run.graded = true;
    final key = step.cardKeyOrNull!;
    final card = srs.review(_cards[key] ?? srs.newCard(row.id, step.dir!, now), grade, now);
    _cards[key] = card;
    _composer?.onGraded(step, grade);
    await db.saveCard(card);
    await db.logReview(key, grade, now);
  }

  Future<void> _finish() async {
    _token = Object();
    try {
      await _player.setAudioSource(AudioSource.asset(Earcon.end.asset));
      unawaited(_player.play());
      await _player.processingStateStream.firstWhere(
          (s) => s == ProcessingState.completed || s == ProcessingState.idle);
    } catch (_) {}
    await stop();
  }

  void _interrupt() {
    _token = null;
    unawaited(_player.stop());
  }

  void _earcon(Earcon e) {
    unawaited(() async {
      try {
        await _fx.setAsset(e.asset);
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
    _earcon(Earcon.pause);
    _setState(playing: false);
  }

  /// Single press while paused: resume (the current step starts again).
  @override
  Future<void> play() async {
    if (!_running || !_paused) return;
    _paused = false;
    _active.start();
    _earcon(Earcon.resume);
    _setState(playing: true);
    _resume.complete();
  }

  /// Double press: easy / skip.
  @override
  Future<void> skipToNext() async {
    final run = _current;
    if (!_running || _paused || run == null) return;
    _earcon(Earcon.easy);
    _current = null;
    _interrupt();
    await _complete(run, Grade.easy);
  }

  /// Triple press: wrong → grade Again and replay the item now.
  @override
  Future<void> skipToPrevious() async {
    final run = _current;
    if (!_running || _paused || run == null) return;
    _earcon(Earcon.again);
    _interrupt(); // the loop replays _current
    await _complete(run, Grade.again);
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
      id: row?.id ?? step.kind.name,
      title: row == null ? 'FietsDutch' : 'Les ${row.lesson} · ${step.kind.name}',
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
