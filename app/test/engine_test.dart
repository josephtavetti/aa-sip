import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:softphone/core/app_log.dart';
import 'package:softphone/core/softphone_engine.dart';
import 'package:softphone/models/account.dart';
import 'package:softphone/models/call.dart';

void main() {
  group('SipAccount.toAorLine', () {
    test('minimal UDP account', () {
      final a = SipAccount(id: '1', username: '1001', domain: 'pbx.example.com');
      expect(a.toAorLine(), '<sip:1001@pbx.example.com>;regint=600');
      expect(a.aor, 'sip:1001@pbx.example.com');
    });

    test('TLS + port + display name + proxy + SRTP + ICE', () {
      final a = SipAccount(
        id: '2',
        username: 'alice',
        domain: 'sip.example.com',
        displayName: 'Alice "A" Smith',
        transport: SipTransport.tls,
        port: 5061,
        outboundProxy: 'proxy.example.com',
        mediaEncryption: MediaEncryption.srtpMandatory,
        stunServer: 'stun.example.com:3478',
        useIce: true,
      );
      expect(
        a.toAorLine(),
        r'"Alice \"A\" Smith" <sip:alice@sip.example.com:5061>'
        ';outbound="sip:proxy.example.com;transport=tls";regint=600'
        ';mediaenc=srtp-mand;medianat=ice;stunserver="stun:stun.example.com:3478"',
      );
    });

    test('TLS without proxy routes via the domain, no transport in AOR', () {
      final a = SipAccount(
          id: '5', username: 'jtorres', domain: 'avettianswer.sip.twilio.com',
          transport: SipTransport.tls);
      expect(a.toAorLine(),
          '<sip:jtorres@avettianswer.sip.twilio.com>'
          ';outbound="sip:avettianswer.sip.twilio.com;transport=tls";regint=600');
    });

    test('auth user with special characters is quoted', () {
      final a = SipAccount(id: '3', username: 'u', domain: 'd', authUser: 'a;b');
      expect(a.toAorLine(), contains(';auth_user="a;b"'));
    });

    test('JSON round trip keeps every field', () {
      final a = SipAccount(
          id: '4', username: 'u', domain: 'd', transport: SipTransport.tcp, port: 5080);
      final b = SipAccount.listFromJson(SipAccount.listToJson([a])).single;
      expect(b.toJson(), a.toJson());
    });
  });

  group('normalizeTarget', () {
    test('cleans formatted phone numbers', () {
      expect(SoftphoneEngine.normalizeTarget('+1(647) 215-5895'), '+16472155895');
      expect(SoftphoneEngine.normalizeTarget(' 1 647.215.5895 '), '16472155895');
      expect(SoftphoneEngine.normalizeTarget('1001'), '1001');
      expect(SoftphoneEngine.normalizeTarget('*72#'), '*72#');
    });
    test('any phone format becomes E.164 with a default country code', () {
      String n(String s, [String cc = '1']) => SoftphoneEngine.normalizeTarget(s, countryCode: cc);
      expect(n('+1(647) 215-5895'), '+16472155895');
      expect(n('(647) 215-5895'), '+16472155895');
      expect(n('647-215-5895'), '+16472155895');
      expect(n('647.215.5895'), '+16472155895');
      expect(n('1-647-215-5895'), '+16472155895');
      expect(n('011 44 20 7946 0958'), '+442079460958');
      expect(n('00 44 20 7946 0958'), '+442079460958');
      expect(n('1-800-FLOWERS'), '+18003569377');
      expect(n('0917 123 4567', '63'), '+639171234567');
      expect(n('917 123 4567', '63'), '+639171234567');
      expect(n('63 917 123 4567', '63'), '+639171234567');
      expect(n('1001'), '1001');
      expect(n('*72'), '*72');
      expect(n('alice'), 'alice');
      expect(n('jtorres2'), 'jtorres2');
    });

    test('keeps SIP addresses intact', () {
      expect(SoftphoneEngine.normalizeTarget('sip:bob@example.com'), 'sip:bob@example.com');
      expect(SoftphoneEngine.normalizeTarget(' alice@pbx.example.com '), 'alice@pbx.example.com');
    });
  });

  group('SoftphoneEngine.handleEvent', () {
    late SoftphoneEngine engine;

    setUp(() {
      SharedPreferences.setMockInitialValues({});
      AppLog.instance.clear();
      engine = SoftphoneEngine();
    });

    Map<String, dynamic> ev(String type,
            {String id = 'c1', String aor = 'sip:a@x', int scode = 0, String text = ''}) =>
        {
          'type': type,
          'aor': aor,
          'call_id': id,
          'peer_uri': 'sip:1002@x',
          'peer_name': 'Bob',
          'direction': '',
          'scode': scode,
          'text': text,
        };

    test('registration states', () {
      engine.handleEvent(ev('REGISTERING'));
      expect(engine.registration['sip:a@x']!.state, RegState.registering);
      engine.handleEvent(ev('REGISTER_OK'));
      expect(engine.registration['sip:a@x']!.state, RegState.registered);
      engine.handleEvent(ev('REGISTER_FAIL', text: '403 Forbidden'));
      expect(engine.registration['sip:a@x']!.detail, '403 Forbidden');
    });

    test('incoming call answered then closed -> answered history entry', () {
      engine.handleEvent(ev('CALL_INCOMING'));
      expect(engine.focusedCall!.state, CallState.incoming);
      expect(engine.focusedCall!.displayName, 'Bob');
      engine.handleEvent(ev('CALL_ESTABLISHED'));
      expect(engine.calls['c1']!.state, CallState.established);
      engine.handleEvent(ev('CALL_CLOSED'));
      expect(engine.calls, isEmpty);
      expect(engine.history.single.outcome, CallOutcome.answered);
    });

    test('unanswered incoming call -> missed', () {
      engine.handleEvent(ev('CALL_INCOMING'));
      engine.handleEvent(ev('CALL_CLOSED', text: 'Request terminated'));
      expect(engine.history.single.outcome, CallOutcome.missed);
    });

    test('outgoing call rejected with 486 -> failed', () {
      engine.handleEvent(ev('CALL_OUTGOING'));
      engine.handleEvent(ev('CALL_RINGING'));
      expect(engine.calls['c1']!.state, CallState.ringing);
      engine.handleEvent(ev('CALL_CLOSED', scode: 486, text: '486 Busy Here'));
      expect(engine.history.single.outcome, CallOutcome.failed);
    });

    test('state events are logged with details', () {
      engine.handleEvent(ev('REGISTER_FAIL', text: '403 Forbidden'));
      expect(AppLog.instance.lines.last,
          allOf(contains('REGISTER_FAIL'), contains('sip:a@x'), contains('403 Forbidden')));
    });

    test('remote hold flags', () {
      engine.handleEvent(ev('CALL_OUTGOING'));
      engine.handleEvent(ev('CALL_ESTABLISHED'));
      engine.handleEvent(ev('CALL_HOLD'));
      expect(engine.calls['c1']!.remoteHold, isTrue);
      engine.handleEvent(ev('CALL_RESUME'));
      expect(engine.calls['c1']!.remoteHold, isFalse);
    });

    test('LOG and SIP events go to the log, not to calls', () {
      engine.handleEvent({'type': 'SIP', 'text': 'RECV TLS a -> b\nSIP/2.0 403 Forbidden\n'});
      engine.handleEvent({'type': 'LOG', 'text': 'reg: 403 Forbidden'});
      expect(engine.calls, isEmpty);
      expect(AppLog.instance.lines.length, 2);
      expect(AppLog.instance.lines.first, contains('403 Forbidden'));
    });

    test('incoming call takes focus over an existing call', () {
      engine.handleEvent(ev('CALL_OUTGOING', id: 'out'));
      engine.handleEvent(ev('CALL_ESTABLISHED', id: 'out'));
      engine.handleEvent(ev('CALL_INCOMING', id: 'in'));
      expect(engine.focusedCall!.id, 'in');
    });
  });
}
