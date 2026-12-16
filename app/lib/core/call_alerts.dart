import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:local_notifier/local_notifier.dart';
import 'package:window_manager/window_manager.dart';

import '../models/call.dart';
import 'app_log.dart';
import 'softphone_engine.dart';

/// Tells the user about incoming calls while the app is in the background
/// or minimized: a system notification with Answer / Decline, and on
/// Mac/Windows the window is brought back up. The ringtone itself is played
/// by the native core, so it works in the foreground too.
///
/// - Android: our own small notification module in MainActivity (channel
///   "avetti/call_alerts", added by scripts/setup_platforms.py), shown as a
///   call notification that can open full screen over the lock screen.
/// - macOS / Windows: local_notifier (MIT) + window_manager (MIT).
class CallAlerts {
  CallAlerts(this.engine);

  final SoftphoneEngine engine;

  static const _android = MethodChannel('avetti/call_alerts');

  /// Set by the app from its lifecycle state.
  bool _foreground = true;

  /// Calls we already alerted about (Call-ID -> desktop notification).
  final Map<String, LocalNotification?> _alerted = {};

  static bool get _desktop => Platform.isMacOS || Platform.isWindows;

  void _log(String m) => AppLog.instance.add('Alerts: $m');

  Future<void> init() async {
    try {
      if (_desktop) {
        await windowManager.ensureInitialized();
        await localNotifier.setup(
          appName: 'Avetti Talk',
          shortcutPolicy: ShortcutPolicy.requireCreate, // Windows toasts need it
        );
      }
      if (Platform.isAndroid) {
        _android.setMethodCallHandler((call) async {
          if (call.method == 'action') _onAndroidAction(call.arguments);
          return null;
        });
        // an action tapped while the app was starting
        final pending = await _android.invokeMethod<Object?>('takePendingAction');
        if (pending != null) _onAndroidAction(pending);
      }
    } catch (e) {
      _log('setup failed: $e');
    }
    engine.addListener(_sync);
  }

  void setForeground(bool value) {
    if (_foreground == value) return;
    _foreground = value;
    if (value) {
      // the call screen is visible now: the notification isn't needed
      for (final id in _alerted.keys.toList()) {
        _close(id, forget: false);
      }
    } else {
      _sync();
    }
  }

  void _sync() {
    final ringing = {
      for (final c in engine.calls.values)
        if (c.state == CallState.incoming) c.id: c
    };

    // calls that stopped ringing (answered, declined, cancelled)
    for (final id in _alerted.keys.toList()) {
      if (!ringing.containsKey(id)) _close(id, forget: true);
    }

    if (_foreground) return;
    for (final c in ringing.values) {
      if (!_alerted.containsKey(c.id)) {
        _show(c);
      } else if (_shownText[c.id] != _text(c)) {
        _update(c); // caller details arrived after the notification went up
      }
    }
  }

  final _shownText = <String, String>{};

  /// Notification text: who is calling, and why when Avetti Answer said.
  String _text(ActiveCall c) {
    final i = c.caller;
    if (!i.fromAvetti) return c.displayName;
    return [
      c.displayName,
      'Caller Name: ${i.name ?? 'not provided'}',
      "Caller's Number: ${i.number ?? 'not provided'}",
      if (i.reason != null) 'Reason: ${i.reason}',
    ].join('\n');
  }

  Future<void> _update(ActiveCall c) async {
    _log('caller details arrived: updating the notification');
    if (Platform.isAndroid) {
      _shownText[c.id] = _text(c);
      try {
        await _android.invokeMethod('show', {'callId': c.id, 'title': 'Incoming call', 'body': _text(c)});
      } catch (e) {
        _log('could not update notification: $e');
      }
    } else {
      await _close(c.id, forget: true);
      await _show(c);
    }
  }

  Future<void> _show(ActiveCall c) async {
    _alerted[c.id] = null;
    _shownText[c.id] = _text(c);
    final who = _text(c);
    _log('incoming call while in background: notifying');
    try {
      if (Platform.isAndroid) {
        await _android.invokeMethod('show', {
          'callId': c.id,
          'title': 'Incoming call',
          'body': who,
        });
      } else if (_desktop) {
        final n = LocalNotification(
          identifier: 'call-${c.id}',
          title: 'Incoming call',
          body: who,
          silent: true, // the app is already ringing
          actions: [
            LocalNotificationAction(text: 'Answer'),
            LocalNotificationAction(text: 'Decline'),
          ],
        );
        n.onClick = () => _bringToFront();
        n.onClickAction = (index) {
          if (index == 0) {
            _answer(c.id);
          } else {
            _decline(c.id);
          }
        };
        _alerted[c.id] = n;
        await n.show();
        // a minimized window comes back up so the call screen is visible
        if (await windowManager.isMinimized()) {
          await windowManager.restore();
        }
      }
    } catch (e) {
      _log('could not show notification: $e');
    }
  }

  Future<void> _close(String callId, {required bool forget}) async {
    final n = _alerted[callId];
    if (forget) {
      _alerted.remove(callId);
      _shownText.remove(callId);
    }
    try {
      if (Platform.isAndroid) {
        await _android.invokeMethod('cancel', {'callId': callId});
      } else if (n != null) {
        await n.close();
      }
    } catch (_) {}
  }

  void _onAndroidAction(Object? args) {
    if (args is! Map) return;
    final action = args['action'] as String?;
    final callId = args['callId'] as String?;
    if (callId == null) return;
    _log('notification action "$action"');
    if (action == 'answer') _answer(callId);
    if (action == 'decline') _decline(callId);
  }

  void _answer(String callId) {
    _bringToFront();
    final c = engine.calls[callId];
    if (c != null && c.state == CallState.incoming) engine.answer(c);
  }

  void _decline(String callId) {
    final c = engine.calls[callId];
    if (c != null && c.state == CallState.incoming) engine.hangup(c);
  }

  Future<void> _bringToFront() async {
    if (!_desktop) return;
    try {
      if (await windowManager.isMinimized()) await windowManager.restore();
      await windowManager.show();
      await windowManager.focus();
    } catch (_) {}
  }
}
