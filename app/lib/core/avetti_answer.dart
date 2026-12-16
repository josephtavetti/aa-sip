import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'app_log.dart';

/// Sign-in to an Avetti Answer server (dev or prod) with an API key.
///
/// The server address and the key are checked by the backend's
/// `GET /api/softphone/v1/ping`; the app stays on the sign-in screen until
/// that answers 200. The key itself is kept only in the Keychain / Keystore
/// and is never logged (only its first 12 characters).

// ------------------------------------------------------------------ input

/// Turns what the user typed into `host[:port]`, or throws [FormatException]
/// with a message for the user. Accepts "app.example.com",
/// "https://app.example.com/", "https://app.example.com/some/page".
String normalizeServer(String input) {
  var s = input.trim();
  if (s.isEmpty) throw const FormatException('Enter the server address.');
  final lower = s.toLowerCase();
  if (lower.startsWith('http://')) {
    throw const FormatException('The server must use https://.');
  }
  if (!lower.startsWith('https://')) s = 'https://$s';
  final Uri uri;
  try {
    uri = Uri.parse(s);
  } on FormatException {
    throw const FormatException('That doesn\'t look like a server address.');
  }
  final host = uri.host.toLowerCase();
  final validHost = RegExp(r'^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)*$');
  if (host.isEmpty || !validHost.hasMatch(host) || uri.userInfo.isNotEmpty) {
    throw const FormatException('That doesn\'t look like a server address.');
  }
  return uri.hasPort && uri.port != 443 ? '$host:${uri.port}' : host;
}

/// Removes spaces and line breaks picked up when copying, or throws
/// [FormatException]. Keys look like `avt_live_…` / `avt_test_…`.
String normalizeApiKey(String input) {
  final k = input.replaceAll(RegExp(r'\s'), '');
  if (k.isEmpty) throw const FormatException('Enter your API key.');
  if (!k.startsWith('avt_') || k.length < 20) {
    throw const FormatException(
        'That isn\'t an Avetti Answer API key. Keys start with avt_.');
  }
  return k;
}

/// What may appear in logs instead of the key.
String keyPrefix(String key) =>
    key.length <= 12 ? '${key.substring(0, key.length < 4 ? key.length : 4)}…' : '${key.substring(0, 12)}…';

// ------------------------------------------------------------------ client

enum PingError { invalidKey, rateLimited, notAnAvettiServer, serverError, network, tls, timeout }

class PingResult {
  const PingResult.ok({this.userName, this.orgName, this.keyLabel}) : error = null, detail = null;
  const PingResult.failed(this.error, [this.detail])
      : userName = null,
        orgName = null,
        keyLabel = null;

  final PingError? error;
  final String? detail; // for the log only
  final String? userName;
  final String? orgName;
  final String? keyLabel;

  bool get ok => error == null;

  /// Message for the sign-in screen, with what the server sent back.
  String get message => switch (error) {
        PingError.notAnAvettiServer || PingError.serverError when detail != null =>
          '$_base\n\nServer reply: $detail',
        _ => _base,
      };

  String get _base => switch (error) {
        null => 'Connected',
        PingError.invalidKey =>
          'This API key isn\'t valid for this server. Check that it was created on the same server and hasn\'t been revoked.',
        PingError.rateLimited => 'Too many attempts. Wait a minute and try again.',
        PingError.notAnAvettiServer =>
          'The server answered, but not with the softphone API. Check the address, and that /api/softphone/v1/ping is deployed on this server.',
        PingError.serverError => 'The server had a problem. Try again in a moment.',
        PingError.network => 'Can\'t reach the server. Check the address and your internet connection.',
        PingError.tls => 'The server\'s security certificate isn\'t valid, so Avetti Talk won\'t connect to it.',
        PingError.timeout => 'The server took too long to answer. Try again.',
      };
}

class AvettiAnswerClient {
  AvettiAnswerClient({this.timeout = const Duration(seconds: 10), @visibleForTesting this.insecureForTesting = false});

  final Duration timeout;

  /// Tests talk to a local plain-HTTP server; the app always uses HTTPS.
  final bool insecureForTesting;

  Uri _uri(String server, String path) =>
      Uri.parse('${insecureForTesting ? 'http' : 'https'}://$server$path');

  /// `GET /api/softphone/v1/ping` with the key in the Authorization header.
  Future<PingResult> ping(String server, String key) async {
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      final req = await client.getUrl(_uri(server, '/api/softphone/v1/ping')).timeout(timeout);
      req.followRedirects = false; // never send the key on to another host
      req.headers
        ..set(HttpHeaders.authorizationHeader, 'Bearer $key')
        ..set(HttpHeaders.acceptHeader, 'application/json')
        ..set(HttpHeaders.userAgentHeader, 'AvettiTalk/0.1 (${Platform.operatingSystem})');
      final res = await req.close().timeout(timeout);
      final body = await res.transform(utf8.decoder).join().timeout(timeout);
      switch (res.statusCode) {
        case 200:
          final ctype = res.headers.contentType?.mimeType ?? '';
          final Object? j;
          try {
            j = jsonDecode(body);
          } catch (_) {
            return PingResult.failed(PingError.notAnAvettiServer,
                'HTTP 200 but not JSON (${ctype.isEmpty ? 'no content type' : ctype}): ${_snippet(body)}');
          }
          // Only "200 + JSON" is required; names are shown when present.
          String? name(Object? o) => o is Map && o['name'] is String ? o['name'] as String : null;
          final m = j is Map ? j : const {};
          return PingResult.ok(
              userName: name(m['user']),
              orgName: name(m['org']),
              keyLabel: m['key_label'] is String ? m['key_label'] as String : null);
        case 401:
        case 403:
          return PingResult.failed(PingError.invalidKey, 'HTTP ${res.statusCode}');
        case 429:
          return const PingResult.failed(PingError.rateLimited, 'HTTP 429');
        default:
          if (res.statusCode >= 500) {
            return PingResult.failed(
                PingError.serverError, 'HTTP ${res.statusCode}: ${_snippet(body)}');
          }
          final loc = res.headers.value(HttpHeaders.locationHeader);
          return PingResult.failed(PingError.notAnAvettiServer,
              'HTTP ${res.statusCode}${loc != null ? ' redirect to $loc' : ''}: ${_snippet(body)}');
      }
    } on TimeoutException {
      return const PingResult.failed(PingError.timeout);
    } on HandshakeException catch (e) {
      return PingResult.failed(PingError.tls, '$e');
    } on TlsException catch (e) {
      return PingResult.failed(PingError.tls, '$e');
    } on SocketException catch (e) {
      return PingResult.failed(PingError.network, '$e');
    } on HttpException catch (e) {
      return PingResult.failed(PingError.network, '$e');
    } finally {
      client.close(force: true);
    }
  }
}

String _snippet(String body) {
  final one = body.replaceAll(RegExp(r'\s+'), ' ').trim();
  return one.isEmpty ? '(empty body)' : (one.length > 160 ? '${one.substring(0, 160)}…' : one);
}

// ------------------------------------------------------------------ lookup

enum LookupError { notFound, invalidKey, forbidden, rateLimited, badResponse, serverError, network, timeout }

class CallLookupResult {
  const CallLookupResult.found({this.name, this.number, this.reason, this.company})
      : error = null,
        detail = null;
  const CallLookupResult.failed(this.error, [this.detail])
      : name = null,
        number = null,
        reason = null,
        company = null;

  final LookupError? error;
  final String? detail; // for the log; never contains caller data
  final String? name;
  final String? number;
  final String? reason;
  final String? company;

  bool get ok => error == null;
}

extension CallLookup on AvettiAnswerClient {
  /// `GET /api/softphone/v1/calls/lookup` while the call is ringing. Short
  /// timeout: if Avetti Answer is slow the call just shows the number.
  Future<CallLookupResult> lookupCall(
    String server,
    String key, {
    String? avettiCallId,
    String? twilioCallSid,
    String? from,
    String? sipUser,
    Duration timeout = const Duration(seconds: 4),
  }) async {
    final q = <String, String>{
      if (avettiCallId != null) 'avetti_call_id': avettiCallId,
      if (twilioCallSid != null) 'twilio_call_sid': twilioCallSid,
      if (from != null && from.isNotEmpty) 'from': from,
      if (sipUser != null && sipUser.isNotEmpty) 'sip_user': sipUser,
    };
    final uri = _uri(server, '/api/softphone/v1/calls/lookup').replace(queryParameters: q);
    final client = HttpClient()..connectionTimeout = timeout;
    try {
      return await _lookup(client, uri, key).timeout(timeout);
    } on TimeoutException {
      return const CallLookupResult.failed(LookupError.timeout);
    } on SocketException catch (e) {
      return CallLookupResult.failed(LookupError.network, '$e');
    } on HttpException catch (e) {
      return CallLookupResult.failed(LookupError.network, '$e');
    } on TlsException catch (e) {
      return CallLookupResult.failed(LookupError.network, '$e');
    } finally {
      client.close(force: true);
    }
  }

  Future<CallLookupResult> _lookup(HttpClient client, Uri uri, String key) async {
    final req = await client.getUrl(uri);
    req.followRedirects = false;
    req.headers
      ..set(HttpHeaders.authorizationHeader, 'Bearer $key')
      ..set(HttpHeaders.acceptHeader, 'application/json')
      ..set(HttpHeaders.userAgentHeader, 'AvettiTalk/0.1 (${Platform.operatingSystem})');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    switch (res.statusCode) {
      case 200:
        final Object? j;
        try {
          j = jsonDecode(body);
        } catch (_) {
          return CallLookupResult.failed(LookupError.badResponse, 'HTTP 200 but not JSON');
        }
        if (j is! Map) return const CallLookupResult.failed(LookupError.badResponse, 'not an object');
        String? str(Object? o) => o is String && o.trim().isNotEmpty ? o.trim() : null;
        final c = j['caller'] is Map ? j['caller'] as Map : const {};
        return CallLookupResult.found(
          name: str(c['name']),
          number: str(c['number']),
          company: str(c['company']),
          reason: str(j['reason']),
        );
      case 404:
        return const CallLookupResult.failed(LookupError.notFound, 'HTTP 404');
      case 401:
        return const CallLookupResult.failed(LookupError.invalidKey, 'HTTP 401');
      case 403:
        return const CallLookupResult.failed(LookupError.forbidden, 'HTTP 403');
      case 429:
        return const CallLookupResult.failed(LookupError.rateLimited, 'HTTP 429');
      default:
        return CallLookupResult.failed(
            res.statusCode >= 500 ? LookupError.serverError : LookupError.badResponse,
            'HTTP ${res.statusCode}');
    }
  }
}

// ------------------------------------------------------------------ storage

/// Server in preferences, key in the Keychain / Keystore.
class AvettiAnswerStore {
  static const _kServer = 'avetti_answer_server_v1';
  static const _kUser = 'avetti_answer_user_v1';
  static const _kSignedOut = 'avetti_answer_signed_out_v1';
  static const _kKey = 'avetti_answer_api_key';

  final _secure = const FlutterSecureStorage(
    mOptions: MacOsOptions(useDataProtectionKeyChain: false),
  );

  Future<({String? server, String? key, String? user, bool signedOut})> load() async {
    final p = await SharedPreferences.getInstance();
    String? key;
    try {
      key = await _secure.read(key: _kKey);
    } catch (e) {
      AppLog.instance.add('Avetti Answer: could not read the saved API key ($e)');
    }
    return (
      server: p.getString(_kServer),
      key: key,
      user: p.getString(_kUser),
      signedOut: p.getBool(_kSignedOut) ?? false,
    );
  }

  Future<void> save(String server, String key, String? user) async {
    await _secure.write(key: _kKey, value: key);
    final p = await SharedPreferences.getInstance();
    await p.setString(_kServer, server);
    await p.remove(_kSignedOut);
    if (user == null) {
      await p.remove(_kUser);
    } else {
      await p.setString(_kUser, user);
    }
  }

  /// Signing out keeps the server and the key on this device, so signing in
  /// again is one tap. [forgetKey] deletes the key (used when the server
  /// says it was revoked).
  Future<void> markSignedOut({bool forgetKey = false}) async {
    final p = await SharedPreferences.getInstance();
    await p.setBool(_kSignedOut, true);
    await p.remove(_kUser);
    if (forgetKey) await _secure.delete(key: _kKey);
  }
}

// ------------------------------------------------------------------ state

class AvettiAuth extends ChangeNotifier {
  AvettiAuth({AvettiAnswerClient? client, AvettiAnswerStore? store})
      : _client = client ?? AvettiAnswerClient(),
        _store = store ?? AvettiAnswerStore();

  final AvettiAnswerClient _client;
  final AvettiAnswerStore _store;

  bool loaded = false;
  String? server; // host[:port]
  String? _key;
  String? displayName; // "Joseph Torres · Avetti", from the last good ping

  /// Set when the server rejected a saved key, so the sign-in screen can say why.
  String? signedOutReason;

  bool _signedOut = false;

  bool get signedIn => server != null && _key != null && !_signedOut;

  /// The key kept from the last sign-in, to fill in the sign-in screen.
  String? get savedKey => _key;

  void _log(String m) => AppLog.instance.add('Avetti Answer: $m');

  /// Reads the saved sign-in. A user who signed in before gets in straight
  /// away (calls must work even when the server is briefly unreachable);
  /// the key is checked again in the background by [recheck].
  Future<void> load() async {
    final s = await _store.load();
    server = s.server;
    _key = s.key;
    displayName = s.user;
    _signedOut = s.signedOut;
    loaded = true;
    _log(signedIn
        ? 'signed in to $server with key ${keyPrefix(_key!)}'
        : 'not signed in${server != null ? ' (last server $server)' : ''}');
    notifyListeners();
  }

  /// Checks the server and key; on success saves them and unlocks the app.
  Future<PingResult> signIn(String serverInput, String keyInput) async {
    final host = normalizeServer(serverInput);
    final key = normalizeApiKey(keyInput);
    _log('checking key ${keyPrefix(key)} with $host');
    final r = await _client.ping(host, key);
    if (!r.ok) {
      _log('sign-in failed: ${r.error!.name}${r.detail != null ? ' (${r.detail})' : ''}');
      return r;
    }
    final who = [r.userName, r.orgName].whereType<String>().join(' · ');
    await _store.save(host, key, who.isEmpty ? null : who);
    server = host;
    _key = key;
    displayName = who.isEmpty ? null : who;
    signedOutReason = null;
    _signedOut = false;
    _log('signed in to $host as ${who.isEmpty ? '(no name returned)' : who}'
        '${r.keyLabel != null ? ', key "${r.keyLabel}"' : ''}');
    notifyListeners();
    return r;
  }

  /// Background check at start-up / when the app comes back. Only a definite
  /// "key not valid" signs out; network problems keep the user signed in.
  Future<void> recheck() async {
    if (!signedIn) return;
    final r = await _client.ping(server!, _key!);
    if (r.ok) {
      final who = [r.userName, r.orgName].whereType<String>().join(' · ');
      if (who.isNotEmpty && who != displayName) {
        displayName = who;
        await _store.save(server!, _key!, who);
        notifyListeners();
      }
      return;
    }
    if (r.error == PingError.invalidKey) {
      _log('server rejected the saved key ${keyPrefix(_key!)}; signing out');
      await signOut(
          reason: 'Your API key is no longer valid. Sign in with a new key.', forgetKey: true);
    } else {
      _log('could not re-check the key (${r.error!.name}); staying signed in');
    }
  }

  /// Caller details for a ringing call, or null when not signed in.
  Future<CallLookupResult?> lookupCall({
    String? avettiCallId,
    String? twilioCallSid,
    String? from,
    String? sipUser,
  }) async {
    if (!signedIn) return null;
    return _client.lookupCall(server!, _key!,
        avettiCallId: avettiCallId, twilioCallSid: twilioCallSid, from: from, sipUser: sipUser);
  }

  Future<void> signOut({String? reason, bool forgetKey = false}) async {
    _log('signed out${forgetKey ? ' and removed the saved key' : ' (key kept on this device)'}'
        '${reason != null ? ': $reason' : ''}');
    await _store.markSignedOut(forgetKey: forgetKey);
    if (forgetKey) _key = null;
    _signedOut = true;
    displayName = null;
    signedOutReason = reason;
    notifyListeners();
  }
}
