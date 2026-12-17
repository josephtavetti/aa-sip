// Renders every screen at phone and desktop sizes, light and dark, and fails
// on any layout error (overflow etc.). Uses fake engine state, no native core.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/contact_book.dart';
import 'package:softphone/core/softphone_engine.dart';
import 'package:softphone/models/contact.dart';
import 'package:softphone/models/account.dart';
import 'package:softphone/models/call.dart';
import 'package:softphone/screens/about_screen.dart';
import 'package:softphone/screens/call_screen.dart';
import 'package:softphone/screens/home_screen.dart';
import 'package:softphone/theme/brand.dart';

SoftphoneEngine _engine({bool withData = true}) {
  final e = SoftphoneEngine();
  if (!withData) return e;
  final a = SipAccount(
    id: 'a1',
    username: 'dsopuch-egypt',
    domain: 'avettianswer.sip.twilio.com',
    transport: SipTransport.tls,
    mediaEncryption: MediaEncryption.srtpMandatory,
  );
  final b = SipAccount(
      id: 'a2', username: 'jtorres', domain: 'avettianswer.sip.twilio.com',
      transport: SipTransport.tls);
  e.accounts.addAll([a, b]);
  e.registration[e.aorOf(a)] = const RegStatus(RegState.registered);
  e.registration[e.aorOf(b)] = const RegStatus(RegState.failed, '403 Forbidden');
  final now = DateTime.now();
  e.history.addAll([
    CallRecord(peerUri: 'sip:+16472155895@avettianswer.sip.twilio.com', peerName: 'Maria Santos',
        accountAor: e.aorOf(a), direction: CallDirection.outgoing, outcome: CallOutcome.answered,
        startedAt: now.subtract(const Duration(minutes: 30)), duration: const Duration(seconds: 151)),
    CallRecord(peerUri: 'sip:+12494448270@avettianswer.sip.twilio.com', peerName: '',
        accountAor: e.aorOf(a), direction: CallDirection.incoming, outcome: CallOutcome.missed,
        startedAt: now.subtract(const Duration(hours: 1)), duration: Duration.zero),
    CallRecord(peerUri: 'sip:jtorres@avettianswer.sip.twilio.com', peerName: '',
        accountAor: e.aorOf(a), direction: CallDirection.incoming, outcome: CallOutcome.answered,
        startedAt: now.subtract(const Duration(days: 1)), duration: const Duration(minutes: 5)),
    CallRecord(peerUri: 'sip:+639171234567@avettianswer.sip.twilio.com', peerName: '',
        accountAor: e.aorOf(a), direction: CallDirection.outgoing, outcome: CallOutcome.failed,
        startedAt: now.subtract(const Duration(days: 9)), duration: Duration.zero),
  ]);
  return e;
}


ContactBook _contacts({bool empty = false}) => ContactBook()
  ..seed(empty
      ? []
      : [
          Contact(id: 'c1', name: 'Ana Reyes', entries: [
            ContactEntry(kind: ContactKind.sip, value: 'ana.reyes'),
            ContactEntry(kind: ContactKind.phone, value: '+63 917 123 4567', label: 'Mobile'),
          ]),
          Contact(id: 'c2', name: 'David Sopuch', entries: [
            ContactEntry(kind: ContactKind.sip, value: 'dsopuch4'),
          ]),
          Contact(id: 'c3', name: 'Jane Doe', company: 'Acme Inc.', notes: 'Billing contact at Acme', entries: [
            ContactEntry(kind: ContactKind.sip, value: 'janedoe'),
            ContactEntry(kind: ContactKind.phone, value: '+1 647 555 1234', label: 'Mobile'),
            ContactEntry(kind: ContactKind.phone, value: '+1 416 555 0199', label: 'Work'),
          ]),
          Contact(id: 'c4', name: 'Maria Santos', entries: [
            ContactEntry(kind: ContactKind.phone, value: '+1 647 215 5895', label: 'Mobile'),
          ]),
        ]);

Widget _app(SoftphoneEngine e, Widget home, {bool dark = false, ContactBook? contacts}) =>
    MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: e),
        ChangeNotifierProvider.value(value: contacts ?? _contacts()),
      ],
      child: MaterialApp(
        theme: Brand.light(),
        darkTheme: Brand.dark(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: home,
      ),
    );

Future<void> _size(WidgetTester t, Size s) async {
  t.view.devicePixelRatio = 1;
  t.view.physicalSize = s;
  addTearDown(t.view.reset);
}

const _phone = Size(390, 844);
const _small = Size(360, 640);
const _desktop = Size(1100, 720);

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final size in [_phone, _small, _desktop]) {
    for (final dark in [false, true]) {
      testWidgets('home tabs at ${size.width.toInt()}x${size.height.toInt()} dark=$dark',
          (t) async {
        await _size(t, size);
        await t.pumpWidget(_app(_engine(), const HomeScreen(), dark: dark));
        await t.pump();
        expect(find.text('dsopuch-egypt'), findsWidgets);
        for (final tab in ['Recents', 'Contacts', 'Accounts', 'Keypad']) {
          await t.tap(find.text(tab).last);
          await t.pump(const Duration(milliseconds: 300));
        }
        // type a number on the keypad
        await t.tap(find.text('6').first);
        await t.tap(find.text('4').first);
        await t.pump();
      });
    }

    testWidgets('empty state at ${size.width.toInt()}', (t) async {
      await _size(t, size);
      await t.pumpWidget(_app(_engine(withData: false), const HomeScreen()));
      await t.pump();
      expect(find.text('Set up your SIP account'), findsOneWidget);
    });

    for (final state in [CallState.incoming, CallState.established, CallState.outgoing]) {
      testWidgets('call screen $state at ${size.width.toInt()}', (t) async {
        await _size(t, size);
        final e = _engine();
        final call = ActiveCall(
          id: 'c1',
          accountAor: e.aorOf(e.accounts.first),
          peerUri: 'sip:+16472155895@avettianswer.sip.twilio.com',
          direction: state == CallState.incoming ? CallDirection.incoming : CallDirection.outgoing,
          state: state,
        );
        if (state == CallState.established) {
          call.connectedAt = DateTime.now().subtract(const Duration(seconds: 151));
        }
        e.calls[call.id] = call;
        await t.pumpWidget(_app(e, CallScreen(call: call)));
        await t.pump(const Duration(milliseconds: 500));
        expect(find.text('Secure call'), findsOneWidget);
        if (state == CallState.established) {
          await t.tap(find.byIcon(Icons.dialpad_rounded));
          await t.pump(const Duration(milliseconds: 300));
          expect(find.text('Hide'), findsOneWidget);
        }
        await t.pumpWidget(const SizedBox()); // dispose timers/animations
      });
    }
  }

  for (final size in [const Size(390, 844), const Size(360, 640), const Size(1100, 720)]) {
    testWidgets('keypad ABC/123 toggle at ${size.width.toInt()}', (t) async {
      await _size(t, size);
      await t.pumpWidget(_app(_engine(), const HomeScreen()));
      await t.pumpAndSettle();
      expect(find.text('5'), findsOneWidget); // dialpad shown by default
      await t.tap(find.byKey(const Key('keypad-mode')));
      await t.pumpAndSettle();
      expect(find.byKey(const Key('typing-hint')), findsOneWidget);
      expect(find.text('5'), findsNothing);
      expect(find.text('123'), findsOneWidget);
      await t.enterText(find.byType(TextField).first, 'jtorres');
      await t.pump();
      expect(find.text('jtorres'), findsWidgets);
      await t.tap(find.byKey(const Key('keypad-mode')));
      await t.pumpAndSettle();
      expect(find.text('5'), findsOneWidget);
      expect(find.text('ABC'), findsWidgets);
      expect(t.takeException(), isNull);
    });
  }

  testWidgets('appearance menu switches to dark mode', (t) async {
    await _size(t, _phone);
    final e = _engine();
    await t.pumpWidget(ChangeNotifierProvider.value(
      value: e,
      child: Builder(
        builder: (context) => MaterialApp(
          theme: Brand.light(),
          darkTheme: Brand.dark(),
          themeMode: context.watch<SoftphoneEngine>().themeMode,
          home: const HomeScreen(),
        ),
      ),
    ));
    await t.pump();
    await t.tap(find.byTooltip('More'));
    await t.pumpAndSettle();
    expect(find.text('APPEARANCE'), findsOneWidget);
    await t.tap(find.text('Dark'));
    await t.pumpAndSettle();
    expect(e.themeMode, ThemeMode.dark);
    final ctx = t.element(find.byType(HomeScreen));
    expect(Theme.of(ctx).brightness, Brightness.dark);
  });

  testWidgets('about and open-source license screens', (t) async {
    await _size(t, _phone);
    await t.pumpWidget(_app(_engine(), const AboutScreen(coreVersion: '0.1.0')));
    await t.pumpAndSettle();
    await t.tap(find.text('Open-source licenses'));
    await t.pumpAndSettle();
    for (final name in ['baresip', 'libre', 'Opus audio codec', 'OpenSSL']) {
      expect(find.text(name), findsOneWidget);
    }
    await t.tap(find.text('baresip'));
    await t.pumpAndSettle();
    expect(find.textContaining('Redistribution and use'), findsOneWidget);
  });
}
