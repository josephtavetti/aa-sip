import 'dart:convert';

enum CallState { outgoing, ringing, incoming, established, onHold, closed }

enum CallDirection { incoming, outgoing }

enum LookupState { none, loading, found, notFound, failed }

/// Who is calling and why, from Avetti Answer: first from the SIP headers it
/// adds when transferring the call (instant), then from the caller lookup.
class CallerInfo {
  CallerInfo({this.avettiCallId, this.twilioCallSid, this.name, this.number, this.reason});

  /// Reads the X- headers the core passes on (`xhdr` in the event).
  factory CallerInfo.fromHeaders(Map<String, dynamic>? h) {
    String? v(String k) {
      final raw = h?.entries
          .firstWhere((e) => e.key.toLowerCase() == k.toLowerCase(),
              orElse: () => const MapEntry('', null))
          .value;
      if (raw is! String || raw.trim().isEmpty) return null;
      var s = raw.trim();
      if (s.contains('%')) {
        try {
          s = Uri.decodeComponent(s);
        } on ArgumentError {
          // keep as received
        }
      }
      return s;
    }

    return CallerInfo(
      avettiCallId: v('X-Avetti-Call-Id'),
      twilioCallSid: v('X-Twilio-CallSid'),
      name: v('X-Caller-Name'),
      number: v('X-Caller-Number'),
      reason: v('X-Reason'),
    );
  }

  final String? avettiCallId;
  final String? twilioCallSid;
  String? name;
  String? number; // E.164, the number to call back
  String? reason;
  String? company;
  LookupState lookup = LookupState.none;

  /// Transferred by Avetti Answer (the SIP caller is the receptionist line).
  bool get fromAvetti => avettiCallId != null || hasDetails;

  /// Worth asking Avetti Answer about.
  bool get canLookup => avettiCallId != null || twilioCallSid != null;
  bool get hasDetails => name != null || number != null || reason != null;
}

/// A live call, updated from core events.
class ActiveCall {
  ActiveCall({
    required this.id,
    required this.accountAor,
    required this.peerUri,
    required this.direction,
    this.peerName = '',
    required this.state,
  }) : startedAt = DateTime.now();

  final String id; // SIP Call-ID
  final String accountAor;
  final String peerUri;
  final CallDirection direction;
  String peerName;
  CallState state;
  final DateTime startedAt;
  DateTime? connectedAt;
  bool muted = false;
  bool localHold = false;
  bool remoteHold = false;
  String closeReason = '';
  int closeCode = 0;
  CallerInfo caller = CallerInfo();

  String get displayName {
    if (peerName.isNotEmpty) return peerName;
    // sip:1001@pbx.example.com -> 1001
    final m = RegExp(r'^sips?:([^@;>]+)').firstMatch(peerUri);
    return m?.group(1) ?? peerUri;
  }

  Duration get talkTime =>
      connectedAt == null ? Duration.zero : DateTime.now().difference(connectedAt!);
}

enum CallOutcome { answered, missed, rejected, failed, cancelled }

/// A finished call, persisted in the history list.
class CallRecord {
  CallRecord({
    required this.peerUri,
    required this.peerName,
    required this.accountAor,
    required this.direction,
    required this.outcome,
    required this.startedAt,
    required this.duration,
    this.callerName,
    this.callerNumber,
    this.reason,
    this.viaAvetti = false,
  });

  final String peerUri;
  final String peerName;
  final String accountAor;
  final CallDirection direction;
  final CallOutcome outcome;
  final DateTime startedAt;
  final Duration duration;
  final String? callerName;
  final String? callerNumber; // the real customer number from Avetti Answer
  final String? reason;

  /// Transferred by Avetti Answer (peerUri is then the receptionist line).
  final bool viaAvetti;

  /// What to dial to call this person back: the real customer number when
  /// Avetti Answer gave one, else the SIP address the call came from.
  String get callbackTarget => callerNumber ?? peerUri;

  factory CallRecord.fromCall(ActiveCall c, CallOutcome outcome) => CallRecord(
        peerUri: c.peerUri,
        peerName: c.peerName,
        accountAor: c.accountAor,
        direction: c.direction,
        outcome: outcome,
        startedAt: c.startedAt,
        duration: c.talkTime,
        callerName: c.caller.name,
        callerNumber: c.caller.number,
        reason: c.caller.reason,
        viaAvetti: c.caller.fromAvetti,
      );

  String get displayName {
    if (peerName.isNotEmpty) return peerName;
    final m = RegExp(r'^sips?:([^@;>]+)').firstMatch(peerUri);
    return m?.group(1) ?? peerUri;
  }

  Map<String, dynamic> toJson() => {
        'peerUri': peerUri,
        'peerName': peerName,
        'accountAor': accountAor,
        'direction': direction.name,
        'outcome': outcome.name,
        'startedAt': startedAt.toIso8601String(),
        'durationSec': duration.inSeconds,
        if (callerName != null) 'callerName': callerName,
        if (callerNumber != null) 'callerNumber': callerNumber,
        if (reason != null) 'reason': reason,
        if (viaAvetti) 'viaAvetti': true,
      };

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        peerUri: j['peerUri'] as String,
        peerName: (j['peerName'] ?? '') as String,
        accountAor: (j['accountAor'] ?? '') as String,
        direction: CallDirection.values.byName(j['direction'] as String),
        outcome: CallOutcome.values.byName(j['outcome'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        duration: Duration(seconds: (j['durationSec'] ?? 0) as int),
        callerName: j['callerName'] as String?,
        callerNumber: j['callerNumber'] as String?,
        reason: j['reason'] as String?,
        viaAvetti: j['viaAvetti'] == true || j['callerName'] != null || j['callerNumber'] != null,
      );

  static List<CallRecord> listFromJson(String s) =>
      (jsonDecode(s) as List).map((e) => CallRecord.fromJson(e as Map<String, dynamic>)).toList();

  static String listToJson(List<CallRecord> l) => jsonEncode(l.map((r) => r.toJson()).toList());
}
