import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/account.dart';
import '../models/call.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';
import '../widgets/dialpad.dart';

/// Route name of the call screen, so one call's screen can tell another's.
const callRouteName = 'call';

/// Full-screen view for one call: incoming (answer/decline) or in progress.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.call});

  final ActiveCall call;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> with SingleTickerProviderStateMixin {
  Timer? _ticker;
  bool _showKeypad = false;
  String _dtmfSent = '';
  bool _closing = false;
  late final AnimationController _pulse =
      AnimationController(vsync: this, duration: const Duration(milliseconds: 1800));

  ActiveCall get call => widget.call;

  @override
  void initState() {
    super.initState();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _pulse.dispose();
    super.dispose();
  }

  void _closeSoon() {
    if (_closing) return;
    _closing = true;
    Future.delayed(const Duration(milliseconds: 1400), () {
      if (!mounted) return;
      // Close this call's own screen, not whatever is on top: a transfer box
      // for this call is closed with it, but another call's screen above it
      // (call waiting) stays open.
      final route = ModalRoute.of(context);
      if (route == null || !route.isActive) return;
      final nav = Navigator.of(context);
      nav.popUntil((r) => r == route || r.settings.name == callRouteName);
      if (route.isCurrent) {
        nav.pop();
      } else if (route.isActive) {
        nav.removeRoute(route);
      }
    });
  }

  bool get _waiting =>
      call.state == CallState.incoming ||
      call.state == CallState.outgoing ||
      call.state == CallState.ringing;

  String get _status => switch (call.state) {
        CallState.incoming => 'Incoming call',
        CallState.outgoing => 'Calling…',
        CallState.ringing => 'Ringing…',
        CallState.established => call.remoteHold ? 'On hold by the other party' : _timer(),
        CallState.onHold => 'On hold · ${_timer()}',
        CallState.closed => call.closeCode >= 400 && call.connectedAt == null
            ? 'Call failed · ${call.closeReason}'
            : 'Call ended',
      };

  String _timer() {
    final d = call.talkTime;
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  SipAccount? _account(SoftphoneEngine engine) {
    for (final a in engine.accounts) {
      if (engine.aorOf(a) == call.accountAor) return a;
    }
    return null;
  }

  Future<void> _transfer(SoftphoneEngine engine) async {
    final ctl = TextEditingController();
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(Icons.phone_forwarded_rounded),
        title: const Text('Transfer call'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(hintText: 'Number or SIP address'),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, ctl.text), child: const Text('Transfer')),
        ],
      ),
    );
    if (target == null || target.trim().isEmpty || !mounted) return;
    final err = engine.transfer(call, target);
    if (err != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    if (call.state == CallState.closed) _closeSoon();

    if (_waiting && !_pulse.isAnimating) _pulse.repeat();
    if (!_waiting && _pulse.isAnimating) _pulse.stop();

    final incoming = call.state == CallState.incoming;
    final active = call.state == CallState.established || call.state == CallState.onHold;
    final keypad = _showKeypad && active;
    final acc = _account(engine);
    final secure = acc != null && acc.mediaEncryption != MediaEncryption.none;
    final via = acc == null
        ? ''
        : (acc.displayName.isNotEmpty ? acc.displayName : acc.username);

    return PopScope(
      canPop: call.state == CallState.closed,
      child: Scaffold(
        backgroundColor: Brand.navy,
        body: Container(
          decoration: const BoxDecoration(gradient: Brand.callGradient),
          child: SafeArea(
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 440),
                child: LayoutBuilder(builder: (context, box) {
                  final tall = box.maxHeight > 640;
                  final sub = _secondLine();
                  // Caller info (or the in-call keypad) is centred in the space
                  // above the buttons and scales down on short screens.
                  final header = keypad
                      ? Column(mainAxisSize: MainAxisSize.min, children: [
                          _name(22),
                          const SizedBox(height: 6),
                          _statusText(),
                          const SizedBox(height: 16),
                          SizedBox(
                            height: 32,
                            child: Text(_dtmfSent,
                                style: const TextStyle(
                                    color: Colors.white, fontSize: 24, letterSpacing: 2)),
                          ),
                          const SizedBox(height: 8),
                          Dialpad(
                            onDark: true,
                            keySize: 66,
                            onKey: (k) {
                              if (k == '+') return;
                              engine.sendDtmf(call, k);
                              setState(() => _dtmfSent += k);
                            },
                          ),
                        ])
                      : Column(mainAxisSize: MainAxisSize.min, children: [
                          _avatar(size: tall ? 120 : 104),
                          const SizedBox(height: 24),
                          _name(30),
                          if (sub != null) ...[
                            const SizedBox(height: 6),
                            Text(sub,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.65), fontSize: 15)),
                          ],
                          const SizedBox(height: 10),
                          _statusText(),
                          if (call.caller.fromAvetti) ...[
                            const SizedBox(height: 20),
                            _callerCard(),
                          ],
                        ]);
                  return Column(
                    children: [
                      _topBar(secure: secure, via: via),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.symmetric(vertical: 12),
                          child: Center(
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: SizedBox(width: box.maxWidth, child: header),
                            ),
                          ),
                        ),
                      ),
                      if (active) _controls(engine, keypad),
                      SizedBox(height: tall ? 36 : 20),
                      if (call.state != CallState.closed)
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                          children: [
                            CallActionButton(
                              color: Brand.red,
                              icon: Icons.call_end_rounded,
                              label: incoming ? 'Decline' : 'End',
                              labelColor: Colors.white70,
                              onTap: () => engine.hangup(call),
                            ),
                            if (incoming)
                              CallActionButton(
                                color: Brand.green,
                                icon: Icons.call_rounded,
                                label: 'Answer',
                                labelColor: Colors.white70,
                                onTap: () => engine.answer(call),
                              ),
                          ],
                        ),
                      SizedBox(height: tall ? 44 : 24),
                    ],
                  );
                }),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _name(double size) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 24),
        child: Text(
          call.displayName,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: TextStyle(
            color: Colors.white,
            fontSize: size,
            fontWeight: FontWeight.w600,
            letterSpacing: 0.2,
          ),
        ),
      );

  /// Number / address under the name, without the server part for phone
  /// numbers and our own SIP domain; null when it would repeat the name.
  String? _secondLine() {
    final full = _shortUri(call.peerUri);
    final at = full.indexOf('@');
    final user = at > 0 ? full.substring(0, at) : full;
    final shown = RegExp(r'^\+?[0-9*#]+$').hasMatch(user) ? user : full;
    return shown == call.displayName ? null : shown;
  }

  /// The person behind the call, from Avetti Answer: name, number, reason.
  Widget _callerCard() {
    final c = call.caller;
    final loading = c.lookup == LookupState.loading;
    Widget line(String label, String? value, String key, {int lines = 2}) => Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Text.rich(
            TextSpan(children: [
              TextSpan(
                  text: '$label: ',
                  style: TextStyle(color: Colors.white.withValues(alpha: 0.7), fontWeight: FontWeight.w600)),
              TextSpan(
                  text: value ?? (loading ? 'Looking up…' : 'Not provided'),
                  style: TextStyle(color: value == null ? Colors.white.withValues(alpha: 0.55) : Colors.white)),
            ]),
            key: Key(key),
            maxLines: lines,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontSize: 16, height: 1.35),
          ),
        );
    return Container(
      key: const Key('caller-card'),
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: 28),
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 14),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.14)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
        Text('DETAILS OF CALLER',
            style: TextStyle(
                color: Colors.white.withValues(alpha: 0.6),
                fontSize: 11,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8)),
        const SizedBox(height: 2),
        line('Caller Name', c.name, 'caller-name', lines: 1),
        if (c.company != null) line('Company', c.company, 'caller-company', lines: 1),
        line("Caller's Number", c.number, 'caller-number', lines: 1),
        line('Reason', c.reason, 'caller-reason', lines: 4),
      ]),
    );
  }

  static String _shortUri(String uri) =>
      uri.replaceFirst(RegExp(r'^sips?:'), '').replaceFirst(RegExp(r';.*$'), '');

  Widget _topBar({required bool secure, required String via}) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 14, 20, 0),
        child: Row(children: [
          if (secure)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: Colors.white.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(20),
              ),
              child: const Row(mainAxisSize: MainAxisSize.min, children: [
                Icon(Icons.lock_rounded, size: 13, color: Colors.white),
                SizedBox(width: 5),
                Text('Secure call',
                    style: TextStyle(color: Colors.white, fontSize: 12, fontWeight: FontWeight.w600)),
              ]),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(via.isEmpty ? '' : 'via $via',
                textAlign: TextAlign.end,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: Colors.white.withValues(alpha: 0.6), fontSize: 12)),
          ),
        ]),
      );

  Widget _avatar({required double size}) {
    final avatar = Avatar(name: call.displayName, size: size, onDark: true);
    if (!_waiting) return avatar;
    return SizedBox(
      width: size * 1.7,
      height: size * 1.7,
      child: AnimatedBuilder(
        animation: _pulse,
        builder: (_, child) => Stack(alignment: Alignment.center, children: [
          for (final offset in const [0.0, 0.5])
            Builder(builder: (_) {
              final t = (_pulse.value + offset) % 1.0;
              return Container(
                width: size * (1 + 0.7 * t),
                height: size * (1 + 0.7 * t),
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: Colors.white.withValues(alpha: 0.14 * (1 - t)),
                ),
              );
            }),
          child!,
        ]),
        child: avatar,
      ),
    );
  }

  Widget _statusText() {
    final failed = call.state == CallState.closed && call.closeCode >= 400 && call.connectedAt == null;
    final timer = call.state == CallState.established && !call.remoteHold;
    return Text(
      _status,
      textAlign: TextAlign.center,
      style: TextStyle(
        color: failed ? const Color(0xFFFFB4B4) : Colors.white.withValues(alpha: 0.85),
        fontSize: timer ? 18 : 16,
        fontWeight: timer ? FontWeight.w500 : FontWeight.w400,
        letterSpacing: timer ? 1 : 0.2,
        fontFeatures: const [FontFeature.tabularFigures()],
      ),
    );
  }

  Widget _controls(SoftphoneEngine engine, bool keypad) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
        children: [
          _CallControl(
            icon: call.muted ? Icons.mic_off_rounded : Icons.mic_none_rounded,
            label: call.muted ? 'Unmute' : 'Mute',
            active: call.muted,
            onTap: () => engine.toggleMute(call),
          ),
          _CallControl(
            icon: Icons.dialpad_rounded,
            label: keypad ? 'Hide' : 'Keypad',
            active: keypad,
            onTap: () => setState(() => _showKeypad = !_showKeypad),
          ),
          _CallControl(
            icon: Icons.pause_rounded,
            label: call.localHold ? 'Resume' : 'Hold',
            active: call.localHold,
            onTap: () => engine.toggleHold(call),
          ),
          _CallControl(
            icon: Icons.phone_forwarded_rounded,
            label: 'Transfer',
            active: false,
            onTap: () => _transfer(engine),
          ),
        ],
      ),
    );
  }
}

class _CallControl extends StatelessWidget {
  const _CallControl({
    required this.icon,
    required this.label,
    required this.active,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      Material(
        color: active ? Colors.white : Colors.white.withValues(alpha: 0.14),
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: onTap,
          child: SizedBox(
            width: 62,
            height: 62,
            child: Icon(icon, size: 27, color: active ? Brand.blue : Colors.white),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(label,
          style: TextStyle(
              color: Colors.white.withValues(alpha: 0.8),
              fontSize: 12.5,
              fontWeight: FontWeight.w500)),
    ]);
  }
}
