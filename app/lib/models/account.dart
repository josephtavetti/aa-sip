import 'dart:convert';

enum SipTransport { udp, tcp, tls }

enum MediaEncryption {
  none(''),
  srtp('srtp'), // SDES-SRTP, optional
  srtpMandatory('srtp-mand'),
  dtlsSrtp('dtls_srtp');

  const MediaEncryption(this.baresipValue);
  final String baresipValue;
}

/// A SIP account as the user configures it. The password is NOT part of this
/// object's JSON; it lives in secure storage (see AccountStore).
class SipAccount {
  SipAccount({
    required this.id,
    required this.username,
    required this.domain,
    this.displayName = '',
    this.authUser = '',
    this.transport = SipTransport.udp,
    this.port,
    this.outboundProxy = '',
    this.registerIntervalSec = 600,
    this.mediaEncryption = MediaEncryption.none,
    this.stunServer = '',
    this.useIce = false,
    this.enabled = true,
    this.dialCountryCode = '1',
  });

  final String id; // local UUID-ish key
  String username;
  String domain;
  String displayName;
  String authUser;
  SipTransport transport;
  int? port;
  String outboundProxy;
  int registerIntervalSec; // 0 = no registration (peer-to-peer / IP calls)
  MediaEncryption mediaEncryption;
  String stunServer; // host[:port]
  bool useIce;
  /// Country code added to numbers dialed without "+" (e.g. "1", "63").
  String dialCountryCode;
  bool enabled;

  /// The canonical AOR baresip reports back, e.g. sip:alice@example.com
  String get aor => 'sip:$username@$domain';

  String get label =>
      displayName.isNotEmpty ? '$displayName ($username@$domain)' : '$username@$domain';

  /// Builds the baresip account line (without password).
  ///
  /// The AOR never carries ";transport=..." (like Linphone): some servers
  /// (e.g. Twilio) verify the digest against the Request-URI without it and
  /// reject the login (403, "bad user credentials"). TCP/TLS is selected
  /// through the outbound proxy instead, which defaults to the domain.
  String toAorLine() {
    final hostPort = port != null ? '$domain:$port' : domain;
    final b = StringBuffer();
    if (displayName.isNotEmpty) {
      b.write('"${_escapeQuoted(displayName)}" ');
    }
    b.write('<sip:$username@$hostPort>');
    if (authUser.isNotEmpty) b.write(';auth_user=${_param(authUser)}');
    var ob = outboundProxy.isNotEmpty
        ? (outboundProxy.startsWith('sip:') ? outboundProxy : 'sip:$outboundProxy')
        : (transport != SipTransport.udp ? 'sip:$hostPort' : '');
    if (ob.isNotEmpty) {
      if (transport != SipTransport.udp && !ob.contains('transport=')) {
        ob = '$ob;transport=${transport.name}';
      }
      b.write(';outbound="$ob"');
    }
    b.write(';regint=$registerIntervalSec');
    if (mediaEncryption != MediaEncryption.none) {
      b.write(';mediaenc=${mediaEncryption.baresipValue}');
    }
    if (useIce) {
      b.write(';medianat=ice');
    } else if (stunServer.isNotEmpty) {
      b.write(';medianat=stun');
    }
    if (stunServer.isNotEmpty) {
      final s = stunServer.startsWith('stun:') ? stunServer : 'stun:$stunServer';
      b.write(';stunserver="$s"');
    }
    return b.toString();
  }

  static String _escapeQuoted(String s) => s.replaceAll(r'\', r'\\').replaceAll('"', r'\"');

  static String _param(String s) {
    // Quote values that would otherwise break the ';key=value' syntax.
    if (RegExp(r'[;,<>"\s]').hasMatch(s)) return '"${_escapeQuoted(s)}"';
    return s;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'username': username,
        'domain': domain,
        'displayName': displayName,
        'authUser': authUser,
        'transport': transport.name,
        'port': port,
        'outboundProxy': outboundProxy,
        'registerIntervalSec': registerIntervalSec,
        'mediaEncryption': mediaEncryption.name,
        'stunServer': stunServer,
        'useIce': useIce,
        'dialCountryCode': dialCountryCode,
        'enabled': enabled,
      };

  factory SipAccount.fromJson(Map<String, dynamic> j) => SipAccount(
        id: j['id'] as String,
        username: j['username'] as String,
        domain: j['domain'] as String,
        displayName: (j['displayName'] ?? '') as String,
        authUser: (j['authUser'] ?? '') as String,
        transport: SipTransport.values.byName((j['transport'] ?? 'udp') as String),
        port: j['port'] as int?,
        outboundProxy: (j['outboundProxy'] ?? '') as String,
        registerIntervalSec: (j['registerIntervalSec'] ?? 600) as int,
        mediaEncryption:
            MediaEncryption.values.byName((j['mediaEncryption'] ?? 'none') as String),
        stunServer: (j['stunServer'] ?? '') as String,
        useIce: (j['useIce'] ?? false) as bool,
        dialCountryCode: (j['dialCountryCode'] ?? '1') as String,
        enabled: (j['enabled'] ?? true) as bool,
      );

  static List<SipAccount> listFromJson(String s) =>
      (jsonDecode(s) as List).map((e) => SipAccount.fromJson(e as Map<String, dynamic>)).toList();

  static String listToJson(List<SipAccount> l) => jsonEncode(l.map((a) => a.toJson()).toList());
}
