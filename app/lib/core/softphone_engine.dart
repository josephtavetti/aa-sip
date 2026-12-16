import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart' show ThemeMode;
import 'package:path_provider/path_provider.dart';

import '../models/account.dart';
import '../models/call.dart';
import 'account_store.dart';
import 'app_log.dart';
import 'avetti_answer.dart';
import 'phone_number.dart';
import 'sp_bindings.dart';

enum RegState { off, registering, registered, failed }

class RegStatus {
  const RegStatus(this.state, [this.detail = '']);
  final RegState state;
  final String detail;
}

/// App-wide state: owns the native core, accounts, live calls and history.
typedef CallerLookup = Future<CallLookupResult?> Function({
  String? avettiCallId,
  String? twilioCallSid,
  String? from,
  String? sipUser,
});

class SoftphoneEngine extends ChangeNotifier {
  SoftphoneEngine({AccountStore? store}) : _store = store ?? AccountStore();

  final AccountStore _store;
  SpBindings get _sp => SpBindings.instance;

  NativeCallable<SpEventCallbackNative>? _callback;
  bool _running = false;
  String? startError;

  final List<SipAccount> accounts = [];
  final Map<String, RegStatus> registration = {}; // by core AOR
  final Map<String, String> _coreAor = {}; // account id -> AOR from the core

  /// The AOR the core uses for [a] (may include a port, e.g. sip:u@host:5080).
  String aorOf(SipAccount a) => _coreAor[a.id] ?? a.aor;

  RegStatus? registrationOf(SipAccount a) => registration[aorOf(a)];
  final Map<String, ActiveCall> calls = {}; // by Call-ID

  /// SIP message capture; on by default so problems are always logged.
  bool sipTrace = true;
  final List<CallRecord> history = [];
  bool dnd = false;

  /// Light / dark / follow the system; chosen in the ⋯ menu.
  ThemeMode themeMode = ThemeMode.system;

  /// Most recent call needing the user's attention (incoming or current).
  ActiveCall? get focusedCall {
    final ringing = calls.values.where((c) => c.state == CallState.incoming);
    if (ringing.isNotEmpty) return ringing.first;
    final live = calls.values.where((c) => c.state != CallState.closed);
    return live.isEmpty ? null : live.last;
  }

  bool get running => _running;
  String get coreVersion => _sp.version().toDartString();

  // ---------------------------------------------------------------- lifecycle

  /// Light/dark choice, needed before sign-in (the engine starts after it).
  Future<void> loadAppearance() async {
    themeMode = ThemeMode.values.asNameMap()[await _store.loadTheme()] ?? ThemeMode.system;
    notifyListeners();
  }

  Future<void> start() async {
    if (_running) return;

    accounts
      ..clear()
      ..addAll(await _store.loadAccounts());
    history
      ..clear()
      ..addAll(await _store.loadHistory());
    dnd = await _store.loadDnd();
    themeMode = ThemeMode.values.asNameMap()[await _store.loadTheme()] ?? ThemeMode.system;

    try {
      // Throws if the native library is missing (see docs/PLATFORM_SETUP.md).
      SpBindings.instance;
    } catch (e) {
      startError = 'native core not found ($e)';
      _log(startError!);
      notifyListeners();
      return;
    }

    _callback = NativeCallable<SpEventCallbackNative>.listener(_onNativeEvent);

    final cfg = await _buildConfig();
    final rc = using((arena) => _sp.start(
          cfg.toNativeUtf8(allocator: arena),
          'AvettiTalk/0.1 (${Platform.operatingSystem})'
              .toNativeUtf8(allocator: arena),
          _callback!.nativeFunction,
        ));
    if (rc != 0) {
      startError = SpException('start', rc).toString();
      _log('SIP engine FAILED to start: $startError');
      _callback?.close();
      _callback = null;
      notifyListeners();
      return;
    }
    _running = true;
    _log('SIP engine started (core ${_sp.version().toDartString()}), '
        '${accounts.length} account(s), DND ${dnd ? 'on' : 'off'}');
    if (sipTrace) _sp.setSipTrace(1);
    if (dnd) _sp.setDnd(1);

    for (final a in accounts.where((a) => a.enabled)) {
      await _addToCore(a);
    }
    notifyListeners();
  }

  void shutdown() {
    if (!_running) return;
    _sp.stop();
    _callback?.close();
    _callback = null;
    _running = false;
  }

  Future<String> _buildConfig() async {
    final p = _sp.defaultConfig();
    var cfg = p.toDartString();
    _sp.freeString(p);

    // TLS server verification needs a CA store that OpenSSL can read.
    if (Platform.isAndroid) {
      final ca = await _androidCaBundle();
      if (ca != null) cfg += 'sip_cafile\t\t$ca\n';
    }
    // iOS, macOS and Windows: the core verifies TLS servers with the OS
    // trust store itself (core/src/sp_trust.c), so no CA file is needed.
    return cfg;
  }

  /// Android keeps system CAs as one PEM file per cert, named with the *old*
  /// OpenSSL hash, which OpenSSL 3 can't use as a capath. Concatenate them
  /// into one file instead. Android 14+ keeps them in the Conscrypt APEX.
  Future<String?> _androidCaBundle() async {
    const dirs = ['/apex/com.android.conscrypt/cacerts', '/system/etc/security/cacerts'];
    for (final d in dirs) {
      final dir = Directory(d);
      if (!dir.existsSync()) continue;
      final pem = StringBuffer();
      for (final f in dir.listSync().whereType<File>()) {
        try {
          pem.writeln(f.readAsStringSync());
        } catch (_) {/* unreadable entry: skip */}
      }
      if (pem.isEmpty) continue;
      final out = File('${(await getApplicationSupportDirectory()).path}/cacerts.pem');
      await out.writeAsString(pem.toString(), flush: true);
      return out.path;
    }
    return null;
  }

  // ---------------------------------------------------------------- accounts

  Future<void> saveAccount(SipAccount account, {String? password}) async {
    _log('Save account ${account.aor} (${account.transport.name}'
        '${account.port != null ? ':${account.port}' : ''}, new password: '
        '${password == null ? 'no (keep stored)' : password.isEmpty ? 'EMPTY' : 'yes, ${password.length} chars${_pwNotes(password)}'})');
    // Save the password first: if the keychain fails, nothing else changes.
    if (password != null) await _store.savePassword(account.id, password);
    final i = accounts.indexWhere((a) => a.id == account.id);
    if (i >= 0) {
      // re-create in the core so changed settings take effect
      _removeFromCore(accounts[i]);
      accounts[i] = account;
    } else {
      accounts.add(account);
    }
    await _store.saveAccounts(accounts);
    if (account.enabled) await _addToCore(account);
    notifyListeners();
  }

  Future<void> deleteAccount(SipAccount account) async {
    _log('Delete account ${aorOf(account)}');
    _removeFromCore(account);
    accounts.removeWhere((a) => a.id == account.id);
    await _store.deletePassword(account.id);
    await _store.saveAccounts(accounts);
    notifyListeners();
  }

  Future<void> _addToCore(SipAccount a) async {
    if (!_running) return;
    final pw = await _store.loadPassword(a.id) ?? '';
    final out = calloc<Uint8>(512).cast<Utf8>();
    var rc = -1;
    try {
      rc = using((arena) => _sp.accountAdd(
            a.toAorLine().toNativeUtf8(allocator: arena),
            pw.toNativeUtf8(allocator: arena),
            out,
            512,
          ));
      if (rc == 0) _coreAor[a.id] = out.toDartString();
    } finally {
      calloc.free(out);
    }
    // Diagnostics without revealing the password: only whether one is set.
    _log('Account ${aorOf(a)} added (rc=$rc), transport '
        '${a.transport.name}, proxy "${a.outboundProxy}", '
        'password ${pw.isEmpty ? "EMPTY" : "set (${pw.length} chars)"}');
    registration[aorOf(a)] = rc == 0
        ? RegStatus(a.registerIntervalSec > 0 ? RegState.registering : RegState.off)
        : RegStatus(RegState.failed, SpException('add account', rc).reason);
  }

  void _removeFromCore(SipAccount a) {
    final aor = aorOf(a);
    registration.remove(aor);
    _coreAor.remove(a.id);
    if (!_running) return;
    using((arena) => _sp.accountRemove(aor.toNativeUtf8(allocator: arena)));
  }

  void reRegister(SipAccount a) {
    if (!_running) return;
    using((arena) => _sp.accountRegister(aorOf(a).toNativeUtf8(allocator: arena)));
  }

  void setSipTrace(bool value) {
    sipTrace = value;
    if (_running) _sp.setSipTrace(value ? 1 : 0);
    _log('SIP message capture ${value ? 'ON' : 'OFF'}');
    notifyListeners();
  }

  void _log(String msg) => AppLog.instance.add(msg);

  /// Non-revealing password diagnostics (never the password itself).
  static String _pwNotes(String pw) => [
        if (pw != pw.trim()) ' WARNING: leading/trailing whitespace',
        if (pw.runes.any((r) => r > 127)) ' contains non-ASCII characters',
      ].join(',');

  /// The phone switched networks: register again on the new one right away.
  void networkChanged() {
    if (!_running) return;
    _log('Network changed: reconnecting to the SIP server');
    final rc = _sp.networkChanged();
    if (rc != 0) _log('Network change: reconnect returned $rc (will retry on the next keep-alive)');
  }

  Future<void> setDnd(bool value) async {
    dnd = value;
    if (_running) _sp.setDnd(value ? 1 : 0);
    await _store.saveDnd(value);
    notifyListeners();
  }

  Future<void> setThemeMode(ThemeMode mode) async {
    themeMode = mode;
    notifyListeners();
    _log('Appearance: ${mode.name}');
    await _store.saveTheme(mode.name);
  }

  // ---------------------------------------------------------------- calls

  /// Returns null on success, otherwise an error message for the UI.
  /// See [normalizeDialString]; kept as a static for tests and callers.
  static String normalizeTarget(String input, {String countryCode = ''}) =>
      normalizeDialString(input, defaultCountryCode: countryCode);

  String? dial(SipAccount account, String target) {
    final typed = target;
    target = normalizeTarget(target, countryCode: account.dialCountryCode);
    if (target != typed.trim()) _log('Dial: normalized "$typed" -> "$target"');
    if (target.isEmpty) return 'Enter a number or SIP address';
    final id = calloc<Uint8>(256).cast<Utf8>();
    try {
      final rc = using((arena) => _sp.call(
            aorOf(account).toNativeUtf8(allocator: arena),
            target.toNativeUtf8(allocator: arena),
            id,
            256,
          ));
      if (rc != 0) {
        _log('Dial "$target" from ${aorOf(account)} FAILED: '
            '${SpException('call', rc).reason}');
        return SpException('call', rc).toString();
      }
      final callId = id.toDartString();
      _log('Dial "$target" from ${aorOf(account)} -> call $callId');
      calls.putIfAbsent(
          callId,
          () => ActiveCall(
                id: callId,
                accountAor: aorOf(account),
                peerUri: target,
                direction: CallDirection.outgoing,
                state: CallState.outgoing,
              ));
      notifyListeners();
      return null;
    } finally {
      calloc.free(id);
    }
  }

  void answer(ActiveCall c) =>
      _act('Answer', c, () => _withId(c.id, (p) => _sp.answer(p)));

  /// Hang up, or reject (486 Busy Here) when the call is still ringing in.
  void hangup(ActiveCall c) => _act(
      c.state == CallState.incoming ? 'Decline' : 'Hang up',
      c,
      () => _withId(
          c.id, (p) => _sp.hangup(p, c.state == CallState.incoming ? 486 : 0)));

  void toggleMute(ActiveCall c) {
    c.muted = !c.muted;
    _act(c.muted ? 'Mute' : 'Unmute', c,
        () => _withId(c.id, (p) => _sp.mute(p, c.muted ? 1 : 0)));
    notifyListeners();
  }

  void toggleHold(ActiveCall c) {
    c.localHold = !c.localHold;
    _act(c.localHold ? 'Hold' : 'Resume', c,
        () => _withId(c.id, (p) => _sp.hold(p, c.localHold ? 1 : 0)));
    c.state = c.localHold ? CallState.onHold : CallState.established;
    notifyListeners();
  }

  void sendDtmf(ActiveCall c, String digit) => _act('DTMF $digit', c,
      () => _withId(c.id, (p) => _sp.dtmf(p, digit.codeUnitAt(0))));

  String? transfer(ActiveCall c, String target) {
    final acc = accounts.where((a) => aorOf(a) == c.accountAor);
    target = normalizeTarget(target,
        countryCode: acc.isEmpty ? '' : acc.first.dialCountryCode);
    final rc = using((arena) => _sp.transfer(
        c.id.toNativeUtf8(allocator: arena),
        target.toNativeUtf8(allocator: arena)));
    _log('Transfer call ${c.id} to "$target": '
        '${rc == 0 ? 'sent' : SpException('transfer', rc).reason}');
    return rc == 0 ? null : SpException('transfer', rc).toString();
  }

  int _withId(String id, int Function(Pointer<Utf8>) f) =>
      using((arena) => f(id.toNativeUtf8(allocator: arena)));

  /// Runs a call action and logs it with its result.
  void _act(String what, ActiveCall c, int Function() f) {
    final rc = f();
    _log('$what (call ${c.id}): ${rc == 0 ? 'ok' : SpException(what, rc).reason}');
  }

  // ---------------------------------------------------------------- events

  void _onNativeEvent(Pointer<Utf8> json) {
    var s = '';
    try {
      s = json.toDartString();
    } finally {
      _sp.freeString(json);
    }
    try {
      handleEvent(jsonDecode(s) as Map<String, dynamic>);
    } catch (e) {
      debugPrint('softphone: bad event $s ($e)');
    }
  }

  /// Applies one core event. Public for unit tests.
  @visibleForTesting
  void handleEvent(Map<String, dynamic> e) {
    final type = e['type'] as String? ?? '';
    if (type == 'LOG' || type == 'SIP') {
      _log((e['text'] as String? ?? '').trimRight());
      return; // no full UI rebuild for log lines
    }
    final aor = e['aor'] as String? ?? '';
    final id = e['call_id'] as String? ?? '';
    final text = e['text'] as String? ?? '';

    switch (type) {
      case 'REGISTERING':
        registration[aor] = const RegStatus(RegState.registering);
      case 'REGISTER_OK':
        registration[aor] = const RegStatus(RegState.registered);
      case 'REGISTER_FAIL':
        registration[aor] = RegStatus(RegState.failed, text);
      case 'UNREGISTERING':
        registration[aor] = const RegStatus(RegState.off);

      case 'CALL_INCOMING':
      case 'CALL_OUTGOING':
        final incoming = type == 'CALL_INCOMING';
        final newCall = calls.putIfAbsent(
            id,
            () => ActiveCall(
                  id: id,
                  accountAor: aor,
                  peerUri: e['peer_uri'] as String? ?? '',
                  peerName: e['peer_name'] as String? ?? '',
                  direction:
                      incoming ? CallDirection.incoming : CallDirection.outgoing,
                  state: incoming ? CallState.incoming : CallState.outgoing,
                ));
        if ((e['peer_name'] as String? ?? '').isNotEmpty) {
          newCall.peerName = e['peer_name'] as String;
        }
        if (incoming && newCall.caller.lookup == LookupState.none && !newCall.caller.canLookup) {
          final x = e['xhdr'];
          newCall.caller = CallerInfo.fromHeaders(x is Map ? x.cast<String, dynamic>() : null);
          _lookupCaller(newCall);
        }

      case 'CALL_RINGING':
      case 'CALL_PROGRESS':
        calls[id]?.state = CallState.ringing;

      case 'CALL_ESTABLISHED':
        final est = calls[id];
        if (est != null) {
          est.state = CallState.established;
          est.connectedAt ??= DateTime.now();
        }

      case 'CALL_HOLD':
        calls[id]?.remoteHold = true;
      case 'CALL_RESUME':
        calls[id]?.remoteHold = false;

      case 'CALL_CLOSED':
        final closed = calls.remove(id);
        if (closed != null) {
          closed
            ..state = CallState.closed
            ..closeReason = text
            ..closeCode = (e['scode'] as num?)?.toInt() ?? 0;
          _recordHistory(closed);
        }

      default:
        return; // nothing the UI cares about
    }
    final peer = e['peer_uri'] as String? ?? '';
    final scode = (e['scode'] as num?)?.toInt() ?? 0;
    _log([
      'EVENT $type',
      if (aor.isNotEmpty) aor,
      if (id.isNotEmpty) 'call $id',
      if (peer.isNotEmpty) 'peer $peer',
      if (scode != 0) 'code $scode',
      if (text.isNotEmpty) '"$text"',
    ].join(' | '));
    notifyListeners();
  }

  /// Set by the app: asks Avetti Answer who is calling (see AvettiAuth).
  CallerLookup? callerLookup;

  static String? _userPart(String uri) => RegExp(r'^sips?:([^@;>]+)').firstMatch(uri)?.group(1);

  /// On the first ring: show what the SIP headers say right away, then ask
  /// Avetti Answer for the full details. Caller data is personal, so the log
  /// only says which fields arrived.
  Future<void> _lookupCaller(ActiveCall call) async {
    final c = call.caller;
    String have(CallerInfo i) => [
          if (i.name != null) 'name',
          if (i.number != null) 'number',
          if (i.reason != null) 'reason',
        ].join(', ');
    if (c.canLookup || c.hasDetails) {
      _log('Caller headers on call ${call.id}: '
          '${c.avettiCallId != null ? 'Avetti call ID' : 'no Avetti call ID'}'
          '${c.twilioCallSid != null ? ', Twilio CallSid' : ''}'
          '${c.hasDetails ? ', ${have(c)}' : ''}');
    }
    final lookup = callerLookup;
    if (lookup == null || !c.canLookup) return;
    c.lookup = LookupState.loading;
    final watch = Stopwatch()..start();
    final r = await lookup(
      avettiCallId: c.avettiCallId,
      twilioCallSid: c.twilioCallSid,
      from: _userPart(call.peerUri),
      sipUser: _userPart(call.accountAor),
    );
    final ms = watch.elapsedMilliseconds;
    if (r == null) {
      c.lookup = LookupState.none;
      _log('Caller lookup skipped: not signed in to Avetti Answer');
    } else if (r.ok) {
      c
        ..name = r.name ?? c.name
        ..number = r.number ?? c.number
        ..reason = r.reason ?? c.reason
        ..company = r.company ?? c.company
        ..lookup = LookupState.found;
      _log('Caller lookup for call ${call.id}: found in $ms ms (${have(c).isEmpty ? 'no details' : have(c)})');
    } else {
      c.lookup = r.error == LookupError.notFound ? LookupState.notFound : LookupState.failed;
      _log('Caller lookup for call ${call.id}: ${r.error!.name} after $ms ms'
          '${r.detail != null ? ' (${r.detail})' : ''}');
    }
    notifyListeners();
  }

  void _recordHistory(ActiveCall c) {
    final CallOutcome outcome;
    if (c.connectedAt != null) {
      outcome = CallOutcome.answered;
    } else if (c.direction == CallDirection.incoming) {
      outcome = c.closeReason.contains('Rejected') ? CallOutcome.rejected : CallOutcome.missed;
    } else if (c.closeCode >= 400) {
      outcome = CallOutcome.failed;
    } else {
      outcome = CallOutcome.cancelled;
    }
    history.insert(0, CallRecord.fromCall(c, outcome));
    _store.saveHistory(history);
  }

  Future<void> clearHistory() async {
    history.clear();
    await _store.saveHistory(history);
    notifyListeners();
  }
}
