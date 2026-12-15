import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/avetti_answer.dart';
import 'package:softphone/screens/sign_in_screen.dart';
import 'package:softphone/theme/brand.dart';

const goodKey = 'avt_live_8fK2abcdefghijklmnopqrstuvwxyz0123456789ABCD';

class MemoryStore extends AvettiAnswerStore {
  String? server, key, user;
  bool signedOut = false;
  @override
  Future<({String? server, String? key, String? user, bool signedOut})> load() async =>
      (server: server, key: key, user: user, signedOut: signedOut);
  @override
  Future<void> save(String s, String k, String? u) async {
    server = s;
    key = k;
    user = u;
    signedOut = false;
  }

  @override
  Future<void> markSignedOut({bool forgetKey = false}) async {
    signedOut = true;
    user = null;
    if (forgetKey) key = null;
  }
}

class FakeClient extends AvettiAnswerClient {
  FakeClient(this.result);
  PingResult result;
  final calls = <(String, String)>[];
  @override
  Future<PingResult> ping(String server, String key) async {
    calls.add((server, key));
    return result;
  }
}

void main() {
  group('normalizeServer', () {
    test('accepts host, https URL, trailing slash and path', () {
      expect(normalizeServer(' dev.example.com '), 'dev.example.com');
      expect(normalizeServer('https://App.Example.com/'), 'app.example.com');
      expect(normalizeServer('https://app.example.com/calls/1'), 'app.example.com');
      expect(normalizeServer('app.example.com:8443'), 'app.example.com:8443');
      expect(normalizeServer('https://app.example.com:443'), 'app.example.com');
    });
    test('rejects empty, http and junk', () {
      for (final bad in ['', '   ', 'http://app.example.com', 'not a host', 'https://', 'a@b.com']) {
        expect(() => normalizeServer(bad), throwsFormatException, reason: bad);
      }
    });
  });

  group('normalizeApiKey', () {
    test('strips whitespace from copy and paste', () {
      expect(normalizeApiKey(' ${goodKey.substring(0, 20)}\n${goodKey.substring(20)} '), goodKey);
    });
    test('rejects empty and non-Avetti keys', () {
      expect(() => normalizeApiKey(''), throwsFormatException);
      expect(() => normalizeApiKey('sk_live_1234567890abcdefghij'), throwsFormatException);
      expect(() => normalizeApiKey('avt_short'), throwsFormatException);
    });
    test('log prefix never shows the whole key', () {
      expect(keyPrefix(goodKey), 'avt_live_8fK…');
      expect(keyPrefix(goodKey).contains(goodKey.substring(12)), isFalse);
    });
  });

  group('AvettiAnswerClient.ping against a local server', () {
    late HttpServer server;
    late String host;
    int status = 200;
    String body = '';
    Duration delay = Duration.zero;
    final seen = <HttpHeaders>[];
    final paths = <String>[];

    setUp(() async {
      // Screen tests in this file make flutter_test replace HttpClient with a
      // fake that answers 400; these tests need the real one.
      HttpOverrides.global = null;
      status = 200;
      body = jsonEncode({
        'user': {'id': 'u_1', 'name': 'Joseph Torres'},
        'org': {'id': 'o_9', 'name': 'Avetti'},
        'key_label': "Joseph's Mac",
      });
      delay = Duration.zero;
      seen.clear();
      paths.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      host = '127.0.0.1:${server.port}';
      server.listen((req) async {
        seen.add(req.headers);
        paths.add(req.uri.toString());
        await Future<void>.delayed(delay);
        req.response.statusCode = status;
        req.response.write(body);
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    AvettiAnswerClient client() =>
        AvettiAnswerClient(insecureForTesting: true, timeout: const Duration(seconds: 2));

    test('200 returns user, org and key label; key sent only as Bearer header', () async {
      final r = await client().ping(host, goodKey);
      expect(r.ok, isTrue);
      expect(r.userName, 'Joseph Torres');
      expect(r.orgName, 'Avetti');
      expect(r.keyLabel, "Joseph's Mac");
      expect(paths.single, '/api/softphone/v1/ping');
      expect(seen.single.value('authorization'), 'Bearer $goodKey');
    });
    test('401 is an invalid key', () async {
      status = 401;
      body = '{"error":"invalid_api_key"}';
      expect((await client().ping(host, goodKey)).error, PingError.invalidKey);
    });
    test('429 and 500', () async {
      status = 429;
      expect((await client().ping(host, goodKey)).error, PingError.rateLimited);
      status = 503;
      expect((await client().ping(host, goodKey)).error, PingError.serverError);
    });
    test('any JSON 200 is accepted; names are optional', () async {
      body = '{"ok": true}';
      final r = await client().ping(host, goodKey);
      expect(r.ok, isTrue);
      expect(r.userName, isNull);
    });
    test('a web page instead of the API is not an Avetti server, and says what came back', () async {
      body = '<html><title>My App</title></html>';
      final r = await client().ping(host, goodKey);
      expect(r.error, PingError.notAnAvettiServer);
      expect(r.message, contains('<title>My App</title>'));
      status = 404;
      expect((await client().ping(host, goodKey)).error, PingError.notAnAvettiServer);
    });
    test('redirects are not followed (the key must not go to another host)', () async {
      status = 302;
      expect((await client().ping(host, goodKey)).ok, isFalse);
      expect(paths.length, 1);
    });
    test('slow server times out', () async {
      delay = const Duration(seconds: 4);
      expect((await client().ping(host, goodKey)).error, PingError.timeout);
    });
    test('nothing listening is a network error', () async {
      final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
      final port = free.port;
      await free.close();
      expect((await client().ping('127.0.0.1:$port', goodKey)).error, PingError.network);
    });
  });

  group('AvettiAuth', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('sign-in saves server and key only when the server accepts it', () async {
      final store = MemoryStore();
      final c = FakeClient(const PingResult.failed(PingError.invalidKey));
      final auth = AvettiAuth(client: c, store: store);
      await auth.load();
      expect(auth.signedIn, isFalse);

      final bad = await auth.signIn('https://dev.example.com/', goodKey);
      expect(bad.ok, isFalse);
      expect(auth.signedIn, isFalse);
      expect(store.key, isNull);

      c.result = const PingResult.ok(userName: 'Joseph Torres', orgName: 'Avetti');
      final ok = await auth.signIn('https://dev.example.com/', ' $goodKey ');
      expect(ok.ok, isTrue);
      expect(c.calls.last, ('dev.example.com', goodKey));
      expect(auth.signedIn, isTrue);
      expect(auth.displayName, 'Joseph Torres · Avetti');
      expect((store.server, store.key), ('dev.example.com', goodKey));
    });

    test('saved sign-in lets the user in; only a rejected key signs out', () async {
      final store = MemoryStore()
        ..server = 'app.example.com'
        ..key = goodKey;
      final c = FakeClient(const PingResult.failed(PingError.network));
      final auth = AvettiAuth(client: c, store: store);
      await auth.load();
      expect(auth.signedIn, isTrue);

      await auth.recheck(); // offline: stay signed in
      expect(auth.signedIn, isTrue);

      c.result = const PingResult.failed(PingError.invalidKey);
      await auth.recheck(); // revoked: back to sign-in, server remembered
      expect(auth.signedIn, isFalse);
      expect(auth.server, 'app.example.com');
      expect(auth.signedOutReason, isNotNull);
      expect(store.key, isNull); // a revoked key is not kept
      expect(auth.savedKey, isNull);
    });

    test('sign out keeps server and key, so signing in again is one tap', () async {
      final store = MemoryStore()
        ..server = 'app.example.com'
        ..key = goodKey;
      final auth = AvettiAuth(client: FakeClient(const PingResult.ok()), store: store);
      await auth.load();
      await auth.signOut();
      expect(auth.signedIn, isFalse);
      expect(store.key, goodKey);
      expect(auth.savedKey, goodKey);

      // still signed out after a restart, key still there
      final again = AvettiAuth(client: FakeClient(const PingResult.ok()), store: store);
      await again.load();
      expect(again.signedIn, isFalse);
      expect(again.savedKey, goodKey);
      expect((await again.signIn(again.server!, again.savedKey!)).ok, isTrue);
      expect(again.signedIn, isTrue);
    });
  });

  group('SignInScreen', () {
    Future<(AvettiAuth, FakeClient)> pump(WidgetTester t, PingResult result) async {
      final c = FakeClient(result);
      final auth = AvettiAuth(client: c, store: MemoryStore());
      await auth.load();
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(theme: Brand.light(), home: const SignInScreen()),
      ));
      return (auth, c);
    }

    for (final size in [const Size(390, 844), const Size(360, 640), const Size(1100, 720)]) {
      testWidgets('lays out at ${size.width.toInt()}x${size.height.toInt()}', (t) async {
        t.view.devicePixelRatio = 1;
        t.view.physicalSize = size;
        addTearDown(t.view.reset);
        await pump(t, const PingResult.ok());
        expect(find.text('Sign in'), findsNWidgets(2));
        expect(t.takeException(), isNull);
      });
    }

    testWidgets('checks the fields before calling the server', (t) async {
      final (_, c) = await pump(t, const PingResult.ok());
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pump();
      expect(find.text('Enter the server address.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('signin-server')), 'http://dev.example.com');
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pump();
      expect(find.text('The server must use https://.'), findsOneWidget);

      await t.enterText(find.byKey(const Key('signin-server')), 'dev.example.com');
      await t.enterText(find.byKey(const Key('signin-key')), 'hello');
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pump();
      expect(find.textContaining('Keys start with avt_'), findsOneWidget);
      expect(c.calls, isEmpty);
    });

    testWidgets('shows the server\'s answer when the key is rejected', (t) async {
      final (auth, _) = await pump(t, const PingResult.failed(PingError.invalidKey));
      await t.enterText(find.byKey(const Key('signin-server')), 'dev.example.com');
      await t.enterText(find.byKey(const Key('signin-key')), goodKey);
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('signin-error')), findsOneWidget);
      expect(auth.signedIn, isFalse);
    });

    testWidgets('after sign-out the saved server and key are filled in', (t) async {
      final c = FakeClient(const PingResult.ok());
      final store = MemoryStore()
        ..server = 'dev.example.com'
        ..key = goodKey
        ..signedOut = true;
      final auth = AvettiAuth(client: c, store: store);
      await auth.load();
      await t.pumpWidget(ChangeNotifierProvider.value(
        value: auth,
        child: MaterialApp(theme: Brand.light(), home: const SignInScreen()),
      ));
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pumpAndSettle();
      expect(c.calls.single, ('dev.example.com', goodKey));
      expect(auth.signedIn, isTrue);
    });

    testWidgets('signs in when the server accepts the key', (t) async {
      final (auth, _) = await pump(t, const PingResult.ok(userName: 'Joseph Torres'));
      await t.enterText(find.byKey(const Key('signin-server')), 'dev.example.com');
      await t.enterText(find.byKey(const Key('signin-key')), goodKey);
      await t.tap(find.byKey(const Key('signin-submit')));
      await t.pumpAndSettle();
      expect(auth.signedIn, isTrue);
      expect(find.byKey(const Key('signin-error')), findsNothing);
    });
  });
}
