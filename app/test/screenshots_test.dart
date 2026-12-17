// Renders every screen to PNG (phone + desktop, light + dark) so the layout
// can be reviewed from CI. Not part of the normal test run:
//   flutter test --tags screenshots --update-goldens test/screenshots_test.dart
@Tags(['screenshots'])
library;

import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/avetti_answer.dart';
import 'package:softphone/core/contact_book.dart';
import 'package:softphone/core/softphone_engine.dart';
import 'package:softphone/models/contact.dart';
import 'package:softphone/screens/contact_detail_screen.dart';
import 'package:softphone/screens/contact_edit_screen.dart';
import 'package:softphone/models/account.dart';
import 'package:softphone/models/call.dart';
import 'package:softphone/screens/about_screen.dart';
import 'package:softphone/screens/account_edit_screen.dart';
import 'package:softphone/screens/call_screen.dart';
import 'package:softphone/screens/home_screen.dart';
import 'package:softphone/screens/log_screen.dart';
import 'package:softphone/screens/sign_in_screen.dart';
import 'package:softphone/theme/brand.dart';

Future<void> _loadFonts() async {
  final root = Platform.environment['FLUTTER_ROOT'] ?? '';
  final dir = Directory('$root/bin/cache/artifacts/material_fonts');
  if (!dir.existsSync()) {
    debugPrint('no material fonts at ${dir.path}');
    return;
  }
  final roboto = FontLoader('Roboto');
  final icons = FontLoader('MaterialIcons');
  for (final f in dir.listSync().whereType<File>()) {
    final name = f.uri.pathSegments.last;
    final data = Future.value(ByteData.view(f.readAsBytesSync().buffer));
    if (name.startsWith('Roboto') && !name.contains('Condensed') && !name.contains('Italic')) {
      roboto.addFont(data);
    }
    if (name.startsWith('MaterialIcons')) icons.addFont(data);
  }
  await roboto.load();
  await icons.load();
}

SoftphoneEngine _engine({bool data = true}) {
  final e = SoftphoneEngine();
  if (!data) return e;
  final a = SipAccount(
    id: 'a1',
    username: 'dsopuch-egypt',
    domain: 'avettianswer.sip.twilio.com',
    displayName: 'David Egypt',
    transport: SipTransport.tls,
    mediaEncryption: MediaEncryption.srtpMandatory,
  );
  final b = SipAccount(
      id: 'a2', username: 'jtorres', domain: 'avettianswer.sip.twilio.com',
      transport: SipTransport.tls, mediaEncryption: MediaEncryption.srtpMandatory);
  e.accounts.addAll([a, b]);
  e.registration[e.aorOf(a)] = const RegStatus(RegState.registered);
  e.registration[e.aorOf(b)] = const RegStatus(RegState.failed, '403 Forbidden');
  final now = DateTime.now();
  CallRecord r(String uri, String name, CallDirection d, CallOutcome o, Duration ago, int secs) =>
      CallRecord(peerUri: uri, peerName: name, accountAor: e.aorOf(a), direction: d, outcome: o,
          startedAt: now.subtract(ago), duration: Duration(seconds: secs));
  e.history.addAll([
    r('sip:+16472155895@x', 'Maria Santos', CallDirection.outgoing, CallOutcome.answered, const Duration(minutes: 20), 151),
    r('sip:+12494448270@x', '', CallDirection.incoming, CallOutcome.missed, const Duration(minutes: 50), 0),
    r('sip:jtorres@x', '', CallDirection.incoming, CallOutcome.answered, const Duration(hours: 3), 48),
    r('sip:+16472155895@x', '', CallDirection.outgoing, CallOutcome.answered, const Duration(days: 1), 725),
    r('sip:+639171234567@x', '', CallDirection.outgoing, CallOutcome.missed, const Duration(days: 4), 0),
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

Widget _app(SoftphoneEngine e, Widget home, bool dark, {ContactBook? contacts}) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: e),
        ChangeNotifierProvider.value(value: contacts ?? _contacts()),
      ],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Brand.light(),
        darkTheme: Brand.dark(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: home,
      ),
    );

class _Store extends AvettiAnswerStore {
  _Store(this.server, this.key);
  final String? server, key;
  @override
  Future<({String? server, String? key, String? user, bool signedOut})> load() async =>
      (server: server, key: key, user: key == null ? null : 'Joseph Torres · Avetti', signedOut: false);
  @override
  Future<void> save(String s, String k, String? u) async {}
  @override
  Future<void> markSignedOut({bool forgetKey = false}) async {}
}

class _Client extends AvettiAnswerClient {
  @override
  Future<PingResult> ping(String server, String key) async =>
      const PingResult.failed(PingError.invalidKey);
}

Future<AvettiAuth> _auth({bool signedIn = false}) async {
  final a = AvettiAuth(
      client: _Client(),
      store: _Store('dev.avettianswer.com', signedIn ? 'avt_test_0123456789abcdefghijklmnop' : null));
  await a.load();
  return a;
}

Widget _authApp(SoftphoneEngine e, AvettiAuth auth, Widget home, bool dark) => MultiProvider(
      providers: [ChangeNotifierProvider.value(value: e), ChangeNotifierProvider.value(value: auth)],
      child: MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: Brand.light(),
        darkTheme: Brand.dark(),
        themeMode: dark ? ThemeMode.dark : ThemeMode.light,
        home: home,
      ),
    );

const phone = Size(390, 844);
const desktop = Size(1100, 720);

Future<void> shot(WidgetTester t, String name, Size size, Widget Function() build,
    {bool dark = false, Future<void> Function(WidgetTester)? before}) async {
  debugDisableShadows = false; // real shadows in the pictures
  addTearDown(() => debugDisableShadows = true);
  t.view.devicePixelRatio = size == phone ? 2.0 : 1.25;
  t.view.physicalSize = size * t.view.devicePixelRatio;
  addTearDown(t.view.reset);
  await t.pumpWidget(build());
  // let asset images (logo) load
  await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
  await t.pump(const Duration(milliseconds: 300));
  if (before != null) await before(t);
  await t.pump(const Duration(milliseconds: 400));
  await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  await t.pumpWidget(const SizedBox()); // stop timers/animations
}

ActiveCall _call(SoftphoneEngine e, CallState s) {
  final c = ActiveCall(
    id: 'c1',
    accountAor: e.aorOf(e.accounts.first),
    peerUri: 'sip:+16472155895@avettianswer.sip.twilio.com',
    peerName: s == CallState.incoming ? '' : 'Maria Santos',
    direction: s == CallState.incoming ? CallDirection.incoming : CallDirection.outgoing,
    state: s,
  );
  if (s == CallState.established) {
    c.connectedAt = DateTime.now().subtract(const Duration(seconds: 151));
  }
  e.calls[c.id] = c;
  return c;
}

void main() {
  setUpAll(_loadFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));

  for (final dark in [false, true]) {
    final m = dark ? 'dark' : 'light';
    testWidgets('sign in $m', (t) async {
      final out = await t.runAsync(() => _auth());
      await shot(t, '00_signin_phone_$m', phone,
          () => _authApp(_engine(data: false), out!, const SignInScreen(), dark));
      await shot(t, '00_signin_error_phone_$m', phone,
          () => _authApp(_engine(data: false), out!, const SignInScreen(), dark), before: (t) async {
        await t.enterText(find.byKey(const Key('signin-key')), 'avt_live_8fK2abcdefghijklmnopqrstuvwxyz');
        await t.tap(find.byKey(const Key('signin-submit')));
        await t.pumpAndSettle();
      });
      await shot(t, '00_signin_desktop_$m', desktop,
          () => _authApp(_engine(data: false), out!, const SignInScreen(), dark));
      final inside = await t.runAsync(() => _auth(signedIn: true));
      await shot(t, '00_menu_signout_phone_$m', phone,
          () => _authApp(_engine(), inside!, const HomeScreen(), dark), before: (t) async {
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
      });
    });
    testWidgets('home $m', (t) async {
      await shot(t, '01_keypad_phone_$m', phone,
          () => _app(_engine(), const HomeScreen(), dark), dark: dark);
      await shot(t, '01_keypad_typing_phone_$m', phone,
          () => _app(_engine(), const HomeScreen(), dark), before: (t) async {
        await t.tap(find.byKey(const Key('keypad-mode')));
        await t.pumpAndSettle();
        await t.enterText(find.byType(TextField).first, 'jtorres');
        await t.pumpAndSettle();
      });
      await shot(t, '02_keypad_desktop_$m', desktop,
          () => _app(_engine(), const HomeScreen(), dark), dark: dark);
    });
    testWidgets('tabs $m', (t) async {
      await shot(t, '03_recents_phone_$m', phone, () => _app(_engine(), const HomeScreen(), dark),
          before: (t) async {
        await t.tap(find.text('Recents').last);
        await t.pumpAndSettle();
      });
      await shot(t, '04_accounts_phone_$m', phone, () => _app(_engine(), const HomeScreen(), dark),
          before: (t) async {
        await t.tap(find.text('Accounts').last);
        await t.pumpAndSettle();
      });
    });
    testWidgets('contacts $m', (t) async {
      await shot(t, '10_contacts_phone_$m', phone, () => _app(_engine(), const HomeScreen(), dark),
          before: (t) async {
        await t.tap(find.text('Contacts').last);
        await t.pumpAndSettle();
      });
      await shot(t, '10_contacts_empty_phone_$m', phone,
          () => _app(_engine(), const HomeScreen(), dark, contacts: _contacts(empty: true)),
          before: (t) async {
        await t.tap(find.text('Contacts').last);
        await t.pumpAndSettle();
      });
      await shot(t, '11_contact_detail_phone_$m', phone,
          () => _app(_engine(), const ContactDetailScreen(contactId: 'c3'), dark));
      final c = _contacts();
      await shot(t, '12_contact_edit_phone_$m', phone,
          () => _app(_engine(), ContactEditScreen(contact: c.byId('c3')), dark, contacts: c));
      await shot(t, '12_contact_add_phone_$m', phone,
          () => _app(_engine(), const ContactEditScreen(), dark));
      await shot(t, '13_keypad_contact_phone_$m', phone,
          () => _app(_engine(), const HomeScreen(), dark), before: (t) async {
        for (final k in ['6', '4', '7', '5', '5', '5', '1']) {
          await t.tap(find.text(k).first);
        }
        await t.pumpAndSettle();
      });
      await shot(t, '14_contacts_desktop_$m', desktop,
          () => _app(_engine(), const HomeScreen(), dark), before: (t) async {
        await t.tap(find.text('Contacts').last);
        await t.pumpAndSettle();
      });
    });
    testWidgets('account edit $m', (t) async {
      final e = _engine();
      await shot(t, '05_account_edit_phone_$m', phone,
          () => _app(e, AccountEditScreen(existing: e.accounts.first), dark));
      await shot(t, '06_account_edit_advanced_phone_$m', phone,
          () => _app(e, AccountEditScreen(existing: e.accounts.first), dark), before: (t) async {
        await t.scrollUntilVisible(find.text('Advanced'), 300,
            scrollable: find.byType(Scrollable).first);
        await t.tap(find.text('Advanced'));
        await t.pumpAndSettle();
        await t.drag(find.byType(ListView).first, const Offset(0, -500));
        await t.pumpAndSettle();
      });
      await shot(t, '07_account_new_desktop_$m', desktop,
          () => _app(_engine(data: false), const AccountEditScreen(), dark));
    });
    testWidgets('calls $m', (t) async {
      for (final s in [CallState.incoming, CallState.established]) {
        final e = _engine();
        final c = _call(e, s);
        await shot(t, '08_call_${s.name}_phone_$m', phone, () => _app(e, CallScreen(call: c), dark));
      }
      // caller details from Avetti Answer (1.4)
      for (final s in [CallState.incoming, CallState.established]) {
        final e = _engine();
        final c = ActiveCall(
          id: 'c2',
          accountAor: e.aorOf(e.accounts.first),
          peerUri: 'sip:+12494448270@avettianswer.sip.twilio.com',
          direction: CallDirection.incoming,
          state: s,
        )..caller = (CallerInfo(
              avettiCallId: '123',
              name: 'Jane Doe',
              number: '+16475551234',
              reason: 'Billing question about invoice 4471. Wants to move her payment date.')
            ..company = 'Acme Inc.'
            ..lookup = LookupState.found);
        if (s == CallState.established) {
          c.connectedAt = DateTime.now().subtract(const Duration(seconds: 74));
        }
        e.calls[c.id] = c;
        await shot(t, '08_caller_${s.name}_phone_$m', phone, () => _app(e, CallScreen(call: c), dark));
        if (s == CallState.incoming) {
          await shot(t, '08_caller_incoming_small_$m', const Size(360, 640),
              () => _app(e, CallScreen(call: c), dark));
        }
      }
      final el = _engine();
      final cl = _call(el, CallState.incoming)..caller = (CallerInfo(avettiCallId: '1')..lookup = LookupState.loading);
      await shot(t, '08_caller_loading_phone_$m', phone, () => _app(el, CallScreen(call: cl), dark));
      final e = _engine();
      final c = _call(e, CallState.established);
      await shot(t, '09_call_keypad_phone_$m', phone, () => _app(e, CallScreen(call: c), dark),
          before: (t) async {
        await t.tap(find.byIcon(Icons.dialpad_rounded));
        await t.pump(const Duration(milliseconds: 300));
      });
    });
    testWidgets('about $m', (t) async {
      await shot(t, '10_about_phone_$m', phone,
          () => _app(_engine(), const AboutScreen(coreVersion: '0.1.0'), dark));
      await shot(t, '11_licenses_phone_$m', phone,
          () => _app(_engine(), const LicensesScreen(), dark), before: (t) async {
        await t.pumpAndSettle();
      });
    });
    testWidgets('menu, log, empty $m', (t) async {
      await shot(t, '12_menu_phone_$m', phone, () => _app(_engine(), const HomeScreen(), dark),
          before: (t) async {
        await t.tap(find.byTooltip('More'));
        await t.pumpAndSettle();
      });
      await shot(t, '13_log_phone_$m', phone, () => _app(_engine(), const LogScreen(), dark));
      await shot(t, '14_empty_phone_$m', phone,
          () => _app(_engine(data: false), const HomeScreen(), dark));
    });
  }
}
