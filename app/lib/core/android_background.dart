import 'dart:io';

import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_log.dart';

/// Android only: keeps Avetti Talk reachable while it is in the background.
///
/// * a foreground service ("Avetti Talk is ready for calls") so Android does
///   not pause or freeze the app and its SIP connection stays open;
/// * a one-time request to exempt the app from battery optimisation;
/// * a "network changed" signal (Wi-Fi <-> mobile data) so the app reconnects
///   to the SIP server right away instead of waiting for a keep-alive to fail.
///
/// Native side: scripts/android/MainActivity.kt and KeepAliveService.kt.
class AndroidBackground {
  AndroidBackground({required this.onNetworkChanged}) {
    if (Platform.isAndroid) _ch.setMethodCallHandler(_onCall);
  }

  final void Function() onNetworkChanged;
  static const _ch = MethodChannel('avetti/background');
  static const _kAskedBattery = 'android_battery_asked_v1';
  bool _running = false;

  void _log(String m) => AppLog.instance.add('Background: $m');

  Future<dynamic> _onCall(MethodCall call) async {
    if (call.method == 'networkChanged') {
      _log('phone switched networks');
      onNetworkChanged();
    }
  }

  /// Call when SIP is running (signed in).
  Future<void> start() async {
    if (!Platform.isAndroid || _running) return;
    try {
      final ok = await _ch.invokeMethod<bool>('startService') ?? false;
      _running = ok;
      _log(ok ? 'service started: staying reachable in the background' : 'could not start the service');
    } on PlatformException catch (e) {
      _log('could not start the service (${e.message})');
    } on MissingPluginException {
      // tests / other platforms
    }
    await _askBatteryOnce();
  }

  /// Call after signing out: nothing to keep alive.
  Future<void> stop() async {
    if (!Platform.isAndroid || !_running) return;
    _running = false;
    try {
      await _ch.invokeMethod('stopService');
      _log('service stopped');
    } on PlatformException catch (_) {
    } on MissingPluginException {
      // ignore
    }
  }

  /// Shows Android's "let Avetti Talk always run in the background?" prompt
  /// once. Users can change it later under Settings > Apps > Avetti Talk >
  /// Battery.
  Future<void> _askBatteryOnce() async {
    try {
      final ignoring = await _ch.invokeMethod<bool>('isIgnoringBatteryOptimizations') ?? false;
      _log('battery optimisation ${ignoring ? 'off (unrestricted)' : 'on'}');
      if (ignoring) return;
      final p = await SharedPreferences.getInstance();
      if (p.getBool(_kAskedBattery) ?? false) return;
      await p.setBool(_kAskedBattery, true);
      _log('asking to run unrestricted in the background');
      await _ch.invokeMethod('requestIgnoreBatteryOptimizations');
    } on PlatformException catch (e) {
      _log('battery check failed (${e.message})');
    } on MissingPluginException {
      // ignore
    }
  }
}
