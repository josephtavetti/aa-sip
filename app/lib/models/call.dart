import 'dart:convert';

enum CallState { outgoing, ringing, incoming, established, onHold, closed }

enum CallDirection { incoming, outgoing }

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
  });

  final String peerUri;
  final String peerName;
  final String accountAor;
  final CallDirection direction;
  final CallOutcome outcome;
  final DateTime startedAt;
  final Duration duration;

  factory CallRecord.fromCall(ActiveCall c, CallOutcome outcome) => CallRecord(
        peerUri: c.peerUri,
        peerName: c.peerName,
        accountAor: c.accountAor,
        direction: c.direction,
        outcome: outcome,
        startedAt: c.startedAt,
        duration: c.talkTime,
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
      };

  factory CallRecord.fromJson(Map<String, dynamic> j) => CallRecord(
        peerUri: j['peerUri'] as String,
        peerName: (j['peerName'] ?? '') as String,
        accountAor: (j['accountAor'] ?? '') as String,
        direction: CallDirection.values.byName(j['direction'] as String),
        outcome: CallOutcome.values.byName(j['outcome'] as String),
        startedAt: DateTime.parse(j['startedAt'] as String),
        duration: Duration(seconds: (j['durationSec'] ?? 0) as int),
      );

  static List<CallRecord> listFromJson(String s) =>
      (jsonDecode(s) as List).map((e) => CallRecord.fromJson(e as Map<String, dynamic>)).toList();

  static String listToJson(List<CallRecord> l) => jsonEncode(l.map((r) => r.toJson()).toList());
}
