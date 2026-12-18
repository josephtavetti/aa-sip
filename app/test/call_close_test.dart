// The call screen must close by itself when a call ends, however it ended
// and whatever is open on top of it.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/contact_book.dart';
import 'package:softphone/core/softphone_engine.dart';
import 'package:softphone/models/account.dart';
import 'package:softphone/screens/call_screen.dart';
import 'package:softphone/screens/home_screen.dart';
import 'package:softphone/theme/brand.dart';

late String _aor;

SoftphoneEngine _engine() {
  final e = SoftphoneEngine();
  final a = SipAccount(
    id: 'a1',
    username: 'dsopuch2',
    domain: 'avettianswer.sip.twilio.com',
    transport: SipTransport.tls,
    mediaEncryption: MediaEncryption.srtpMandatory,
  );
  e.accounts.add(a);
  _aor = e.aorOf(a);
  e.registration[_aor] = const RegStatus(RegState.registered);
  return e;
}

Widget _app(SoftphoneEngine e) => MultiProvider(
      providers: [
        ChangeNotifierProvider.value(value: e),
        ChangeNotifierProvider.value(value: ContactBook()..seed([])),
      ],
      child: MaterialApp(theme: Brand.light(), home: const HomeScreen()),
    );

void _ev(SoftphoneEngine e, String type, String id, {int scode = 0, String text = ''}) =>
    e.handleEvent({
      'type': type,
      'aor': _aor,
      'call_id': id,
      'peer_uri': 'sip:jtorres@avettianswer.sip.twilio.com',
      if (scode != 0) 'scode': scode,
      if (text.isNotEmpty) 'text': text,
    });

Future<void> _settle(WidgetTester t) async {
  for (var i = 0; i < 30; i++) {
    await t.pump(const Duration(milliseconds: 100));
  }
}

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<SoftphoneEngine> start(WidgetTester t) async {
    t.view.devicePixelRatio = 1;
    t.view.physicalSize = const Size(390, 844);
    addTearDown(t.view.reset);
    final e = _engine();
    await t.pumpWidget(_app(e));
    await t.pump();
    return e;
  }

  Future<void> done(WidgetTester t) async {
    await t.pumpWidget(const SizedBox());
  }

  testWidgets('closes after an answered outgoing call ends', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x1');
    await _settle(t);
    expect(find.byType(CallScreen), findsOneWidget);
    _ev(e, 'CALL_RINGING', 'x1');
    _ev(e, 'CALL_ESTABLISHED', 'x1');
    await _settle(t);
    _ev(e, 'CALL_CLOSED', 'x1', text: 'Connection reset by user');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('closes after an incoming call is hung up by the caller', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_INCOMING', 'x2');
    await _settle(t);
    expect(find.byType(CallScreen), findsOneWidget);
    _ev(e, 'CALL_ESTABLISHED', 'x2');
    await _settle(t);
    _ev(e, 'CALL_CLOSED', 'x2');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('closes after a missed incoming call', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_INCOMING', 'x3');
    await _settle(t);
    _ev(e, 'CALL_CLOSED', 'x3', scode: 487, text: 'Request Terminated');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('closes when the call ends before the screen has opened', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x4');
    _ev(e, 'CALL_CLOSED', 'x4', scode: 404, text: 'Not Found');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('closes when the call ends with the dialpad open', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x5');
    _ev(e, 'CALL_ESTABLISHED', 'x5');
    await _settle(t);
    await t.tap(find.byIcon(Icons.dialpad_rounded).last);
    await _settle(t);
    _ev(e, 'CALL_CLOSED', 'x5');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('closes when the call ends with the transfer box open', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x6');
    _ev(e, 'CALL_ESTABLISHED', 'x6');
    await _settle(t);
    await t.tap(find.byIcon(Icons.phone_forwarded_rounded).last);
    await _settle(t);
    expect(find.text('Transfer call'), findsOneWidget);
    _ev(e, 'CALL_CLOSED', 'x6');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    expect(find.text('Transfer call'), findsNothing);
    await done(t);
  });

  testWidgets('call waiting: each call closes its own screen', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x7');
    _ev(e, 'CALL_ESTABLISHED', 'x7');
    await _settle(t);
    _ev(e, 'CALL_INCOMING', 'x8');
    await _settle(t);
    expect(find.byType(CallScreen, skipOffstage: false), findsNWidgets(2));
    _ev(e, 'CALL_CLOSED', 'x7');
    await _settle(t);
    // the first call's screen is gone, the ringing call's screen stays
    expect(find.byType(CallScreen, skipOffstage: false), findsOneWidget);
    expect(find.text('Incoming call'), findsOneWidget);
    _ev(e, 'CALL_CLOSED', 'x8', scode: 487);
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });

  testWidgets('call waiting: second call ends first, then the first', (t) async {
    final e = await start(t);
    _ev(e, 'CALL_OUTGOING', 'x9');
    _ev(e, 'CALL_ESTABLISHED', 'x9');
    await _settle(t);
    _ev(e, 'CALL_INCOMING', 'x10');
    await _settle(t);
    _ev(e, 'CALL_CLOSED', 'x10', scode: 487);
    await _settle(t);
    expect(find.byType(CallScreen, skipOffstage: false), findsOneWidget);
    _ev(e, 'CALL_CLOSED', 'x9');
    await _settle(t);
    expect(find.byType(CallScreen), findsNothing);
    await done(t);
  });
}
