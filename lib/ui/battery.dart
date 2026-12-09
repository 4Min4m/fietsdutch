import 'package:flutter/services.dart';

/// Asks Android to exclude the app from battery optimisation, so a long ride
/// with the screen off is not stopped (see MainActivity.kt).
class Battery {
  static const _ch = MethodChannel('fietsdutch/battery');

  static Future<bool> isIgnoringOptimizations() async {
    try {
      return await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? true;
    } on MissingPluginException {
      return true;
    }
  }

  static Future<void> requestIgnoreOptimizations() =>
      _ch.invokeMethod<void>('requestIgnoreBatteryOptimizations');

  /// Android's list of battery-optimisation exceptions (to change it later).
  static Future<void> openSettings() => _ch.invokeMethod<void>('openBatterySettings');
}
