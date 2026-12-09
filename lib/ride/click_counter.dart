import 'dart:async';

/// Counts headset presses that arrive close together and reports the total
/// (1 = single, 2 = double, 3 = triple) once no further press follows.
///
/// Wired headsets send one "media" event per press; audio_service forwards
/// them unchanged, so multi-press detection happens here. (Bluetooth headsets
/// usually send next / previous themselves, which skips this counter.)
class ClickCounter {
  ClickCounter(this.onClicks, {this.window = const Duration(milliseconds: 450)});

  final void Function(int count) onClicks;
  final Duration window;
  int _count = 0;
  Timer? _timer;

  void press() {
    _count++;
    _timer?.cancel();
    if (_count >= 3) {
      _fire();
    } else {
      _timer = Timer(window, _fire);
    }
  }

  void _fire() {
    _timer?.cancel();
    final n = _count;
    _count = 0;
    if (n > 0) onClicks(n);
  }

  void dispose() => _timer?.cancel();
}
