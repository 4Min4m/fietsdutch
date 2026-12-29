import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:speech_to_text/speech_to_text.dart';

/// Listens to the learner's Dutch answer with Android's speech recognizer.
///
/// With the screen off Android only allows the microphone while a
/// foreground service of type "microphone" runs (MicService.kt), which has
/// to be started while the app is on screen: [start] does that.
class SpeechCheck {
  /// [bluetooth]: record through a Bluetooth headset's mic. Android's
  /// recognizer is set up once per app run, so a change takes effect after
  /// the app is restarted.
  SpeechCheck({this.bluetooth = true});

  final bool bluetooth;
  final _stt = SpeechToText();
  static const _mic = MethodChannel('fietsdutch/mic');

  /// SpeechToText is a singleton that keeps the callbacks of its first
  /// initialize: they go to the instance that is listening now.
  static SpeechCheck? _active;

  /// The recognizer's error code of the last listen (e.g. error_audio_error),
  /// or null.
  String? lastError;

  String? _locale;
  Completer<List<String>>? _pending;
  List<String> _heard = const [];
  Timer? _timeout;

  /// Asks for the microphone permission if needed. False when speech
  /// recognition is not available or the permission was refused.
  Future<bool> init() async {
    if (bluetooth) {
      try {
        // Before initialize: the recognizer checks it there (Bluetooth mic).
        await _mic.invokeMethod<bool>('requestBluetooth');
      } catch (e) {
        debugPrint('SpeechCheck: Bluetooth permission: $e');
      }
    }
    try {
      if (!await _stt.initialize(
        onError: (e) => _active?._onError(e.errorMsg),
        onStatus: (s) => _active?._onStatus(s),
        options: [if (!bluetooth) SpeechToText.androidNoBluetooth],
      )) {
        return false;
      }
      final locales = await _stt.locales();
      _locale = locales
              .map((l) => l.localeId)
              .where((id) => id.toLowerCase().replaceAll('-', '_') == 'nl_nl')
              .firstOrNull ??
          locales.map((l) => l.localeId).where((id) => id.toLowerCase().startsWith('nl')).firstOrNull ??
          'nl_NL';
      return true;
    } catch (e) {
      debugPrint('SpeechCheck.init: $e');
      return false;
    }
  }

  /// Initializes and starts the microphone service. Call from the UI.
  Future<bool> start() async {
    if (!await init()) return false;
    try {
      await _mic.invokeMethod<void>('start');
      return true;
    } catch (e) {
      debugPrint('SpeechCheck.start: $e');
      return false;
    }
  }

  Future<void> stop() async {
    cancel();
    try {
      await _mic.invokeMethod<void>('stop');
    } catch (_) {}
  }

  /// Listens for up to [max]; returns the recognizer's alternatives
  /// (empty when nothing was heard).
  Future<List<String>> listen(Duration max) async {
    _finish();
    _active = this;
    lastError = null;
    final c = _pending = Completer<List<String>>();
    _heard = const [];
    _timeout = Timer(max + const Duration(seconds: 2), _finish);
    try {
      await _stt.listen(
        onResult: (r) {
          _heard = [for (final w in r.alternates) w.recognizedWords];
          if (r.finalResult) _finish();
        },
        listenOptions: SpeechListenOptions(
          localeId: _locale,
          listenFor: max,
          pauseFor: const Duration(milliseconds: 2500),
          partialResults: true,
          cancelOnError: true,
          listenMode: ListenMode.dictation,
        ),
      );
    } catch (e) {
      debugPrint('SpeechCheck.listen: $e');
      lastError = '$e';
      _finish();
    }
    return c.future;
  }

  /// Stops listening at once (a headset press interrupted the step).
  void cancel() {
    if (_stt.isListening) unawaited(_stt.cancel());
    _finish();
  }

  void _onError(String code) {
    debugPrint('SpeechCheck: $code');
    lastError = code;
    _finish();
  }

  void _onStatus(String status) {
    if (status == SpeechToText.doneStatus) _finish();
  }

  void _finish() {
    _timeout?.cancel();
    final c = _pending;
    _pending = null;
    if (c != null && !c.isCompleted) c.complete(_heard);
  }
}
