import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:softphone/core/avetti_answer.dart';
import 'package:softphone/models/call.dart';

const key = 'avt_test_0123456789abcdefghijklmnopqrstuvwxyzABCDEFG';

void main() {
  group('CallerInfo.fromHeaders', () {
    test('reads the Avetti headers, any case, URL-decoded', () {
      final c = CallerInfo.fromHeaders({
        'X-Avetti-Call-Id': '123',
        'x-caller-number': '%2B16475551234',
        'X-Caller-Name': 'Jane%20Doe',
        'X-Reason': 'Billing question',
        'X-Twilio-CallSid': 'CA0001',
      });
      expect(c.avettiCallId, '123');
      expect(c.number, '+16475551234');
      expect(c.name, 'Jane Doe');
      expect(c.reason, 'Billing question');
      expect(c.twilioCallSid, 'CA0001');
      expect(c.canLookup, isTrue);
      expect(c.hasDetails, isTrue);
    });
    test('missing or blank headers', () {
      final none = CallerInfo.fromHeaders(null);
      expect(none.canLookup, isFalse);
      expect(none.hasDetails, isFalse);
      final blank = CallerInfo.fromHeaders({'X-Avetti-Call-Id': '  ', 'X-Reason': 'bad %zz'});
      expect(blank.avettiCallId, isNull);
      expect(blank.reason, 'bad %zz'); // not valid percent-encoding: kept as is
    });
  });

  group('CallRecord', () {
    test('keeps the real caller and calls back the real number', () {
      final call = ActiveCall(
        id: 'c1',
        accountAor: 'sip:dsopuch-egypt@avettianswer.sip.twilio.com',
        peerUri: 'sip:+12494448270@avettianswer.sip.twilio.com',
        direction: CallDirection.incoming,
        state: CallState.incoming,
      )..caller = CallerInfo(name: 'Jane Doe', number: '+16475551234', reason: 'Billing');
      final r = CallRecord.fromCall(call, CallOutcome.answered);
      expect(r.callbackTarget, '+16475551234');
      final back = CallRecord.listFromJson(CallRecord.listToJson([r])).single;
      expect((back.callerName, back.callerNumber, back.reason), ('Jane Doe', '+16475551234', 'Billing'));

      final plain = CallRecord.fromJson({
        'peerUri': 'sip:1001@pbx',
        'direction': 'outgoing',
        'outcome': 'answered',
        'startedAt': '2026-12-16T10:00:00Z',
      });
      expect(plain.callbackTarget, 'sip:1001@pbx'); // old history entries still work
    });
  });

  group('lookupCall against a local server', () {
    late HttpServer server;
    late String host;
    late int status;
    late String body;
    late Duration delay;
    final requests = <HttpRequest>[];

    setUp(() async {
      HttpOverrides.global = null;
      status = 200;
      delay = Duration.zero;
      body = jsonEncode({
        'avetti_call_id': '123',
        'caller': {'name': 'Jane Doe', 'number': '+16475551234', 'company': 'Acme Inc.'},
        'reason': 'Billing question about invoice 4471',
      });
      requests.clear();
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      host = '127.0.0.1:${server.port}';
      server.listen((req) async {
        requests.add(req);
        await Future<void>.delayed(delay);
        req.response.statusCode = status;
        req.response.write(body);
        await req.response.close();
      });
    });
    tearDown(() => server.close(force: true));

    final client = AvettiAnswerClient(insecureForTesting: true);

    test('sends the call ID and key, returns name, number and reason', () async {
      final r = await client.lookupCall(host, key,
          avettiCallId: '123', twilioCallSid: 'CA9', from: '+12494448270', sipUser: 'dsopuch-egypt');
      expect(r.ok, isTrue);
      expect((r.name, r.number, r.reason, r.company),
          ('Jane Doe', '+16475551234', 'Billing question about invoice 4471', 'Acme Inc.'));
      final q = requests.single.uri;
      expect(q.path, '/api/softphone/v1/calls/lookup');
      expect(q.queryParameters, {
        'avetti_call_id': '123',
        'twilio_call_sid': 'CA9',
        'from': '+12494448270',
        'sip_user': 'dsopuch-egypt',
      });
      expect(requests.single.headers.value('authorization'), 'Bearer $key');
    });
    test('null fields are fine', () async {
      body = '{"caller": {"name": null, "number": "+16475551234"}, "reason": null}';
      final r = await client.lookupCall(host, key, avettiCallId: '1');
      expect(r.ok, isTrue);
      expect((r.name, r.number, r.reason), (null, '+16475551234', null));
    });
    test('404, 401, 403', () async {
      status = 404;
      expect((await client.lookupCall(host, key, avettiCallId: '1')).error, LookupError.notFound);
      status = 401;
      expect((await client.lookupCall(host, key, avettiCallId: '1')).error, LookupError.invalidKey);
      status = 403;
      expect((await client.lookupCall(host, key, avettiCallId: '1')).error, LookupError.forbidden);
    });
    test('gives up quickly when the server is slow', () async {
      delay = const Duration(seconds: 3);
      final r = await client.lookupCall(host, key,
          avettiCallId: '1', timeout: const Duration(milliseconds: 500));
      expect(r.error, LookupError.timeout);
    });
  });
}
