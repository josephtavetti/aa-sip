import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/call.dart';
import '../widgets/dialpad.dart';

/// Full-screen view for one call: incoming (answer/decline) or in progress.
class CallScreen extends StatefulWidget {
  const CallScreen({super.key, required this.call});

  final ActiveCall call;

  @override
  State<CallScreen> createState() => _CallScreenState();
}

class _CallScreenState extends State<CallScreen> {
  Timer? _ticker;
  bool _showKeypad = false;
  String _dtmfSent = '';
  bool _closing = false;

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
    super.dispose();
  }

  void _closeSoon() {
    if (_closing) return;
    _closing = true;
    Future.delayed(const Duration(milliseconds: 1200), () {
      if (mounted) Navigator.of(context).maybePop();
    });
  }

  String get _status => switch (call.state) {
        CallState.incoming => 'Incoming call',
        CallState.outgoing => 'Calling…',
        CallState.ringing => 'Ringing…',
        CallState.established => call.remoteHold ? 'On hold by other party' : _timer(),
        CallState.onHold => 'On hold · ${_timer()}',
        CallState.closed => call.closeCode >= 400 && call.connectedAt == null
            ? 'Call failed (${call.closeReason})'
            : 'Call ended',
      };

  String _timer() {
    final d = call.talkTime;
    final h = d.inHours;
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return h > 0 ? '$h:$m:$s' : '$m:$s';
  }

  Future<void> _transfer(SoftphoneEngine engine) async {
    final ctl = TextEditingController();
    final target = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Transfer call'),
        content: TextField(
          controller: ctl,
          autofocus: true,
          keyboardType: TextInputType.phone,
          decoration: const InputDecoration(hintText: 'Number or SIP address'),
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
    final scheme = Theme.of(context).colorScheme;
    if (call.state == CallState.closed) _closeSoon();

    final incoming = call.state == CallState.incoming;
    final active = call.state == CallState.established || call.state == CallState.onHold;

    return PopScope(
      canPop: call.state == CallState.closed,
      child: Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                children: [
                  const SizedBox(height: 48),
                  CircleAvatar(
                    radius: 44,
                    backgroundColor: scheme.primaryContainer,
                    child: Text(
                      call.displayName.isEmpty ? '?' : call.displayName[0].toUpperCase(),
                      style: Theme.of(context).textTheme.headlineLarge,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(call.displayName,
                      style: Theme.of(context).textTheme.headlineMedium, textAlign: TextAlign.center),
                  const SizedBox(height: 4),
                  Text(call.peerUri,
                      style: Theme.of(context).textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant)),
                  const SizedBox(height: 12),
                  Text(_status, style: Theme.of(context).textTheme.titleMedium),
                  const Spacer(),
                  if (_showKeypad && active) ...[
                    Text(_dtmfSent, style: Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    Dialpad(
                      compact: true,
                      onKey: (k) {
                        if (k == '+') return;
                        engine.sendDtmf(call, k);
                        setState(() => _dtmfSent += k);
                      },
                    ),
                    const SizedBox(height: 16),
                  ],
                  if (active)
                    Wrap(
                      spacing: 20,
                      runSpacing: 12,
                      alignment: WrapAlignment.center,
                      children: [
                        _ToggleButton(
                          icon: call.muted ? Icons.mic_off : Icons.mic,
                          label: 'Mute',
                          active: call.muted,
                          onTap: () => engine.toggleMute(call),
                        ),
                        _ToggleButton(
                          icon: Icons.pause,
                          label: 'Hold',
                          active: call.localHold,
                          onTap: () => engine.toggleHold(call),
                        ),
                        _ToggleButton(
                          icon: Icons.dialpad,
                          label: 'Keypad',
                          active: _showKeypad,
                          onTap: () => setState(() => _showKeypad = !_showKeypad),
                        ),
                        _ToggleButton(
                          icon: Icons.phone_forwarded,
                          label: 'Transfer',
                          active: false,
                          onTap: () => _transfer(engine),
                        ),
                      ],
                    ),
                  const SizedBox(height: 32),
                  if (call.state != CallState.closed)
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        _RoundAction(
                          color: Colors.red,
                          icon: Icons.call_end,
                          label: incoming ? 'Decline' : 'End',
                          onTap: () => engine.hangup(call),
                        ),
                        if (incoming)
                          _RoundAction(
                            color: Colors.green,
                            icon: Icons.call,
                            label: 'Answer',
                            onTap: () => engine.answer(call),
                          ),
                      ],
                    ),
                  const SizedBox(height: 48),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ToggleButton extends StatelessWidget {
  const _ToggleButton({required this.icon, required this.label, required this.active, required this.onTap});

  final IconData icon;
  final String label;
  final bool active;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      IconButton.filled(
        iconSize: 28,
        style: IconButton.styleFrom(
          fixedSize: const Size(64, 64),
          backgroundColor: active ? scheme.primary : scheme.surfaceContainerHighest,
          foregroundColor: active ? scheme.onPrimary : scheme.onSurface,
        ),
        onPressed: onTap,
        icon: Icon(icon),
      ),
      const SizedBox(height: 4),
      Text(label, style: Theme.of(context).textTheme.labelMedium),
    ]);
  }
}

class _RoundAction extends StatelessWidget {
  const _RoundAction({required this.color, required this.icon, required this.label, required this.onTap});

  final Color color;
  final IconData icon;
  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Column(mainAxisSize: MainAxisSize.min, children: [
      SizedBox(
        width: 72,
        height: 72,
        child: FloatingActionButton(
          heroTag: label,
          backgroundColor: color,
          foregroundColor: Colors.white,
          shape: const CircleBorder(),
          onPressed: onTap,
          child: Icon(icon, size: 32),
        ),
      ),
      const SizedBox(height: 6),
      Text(label),
    ]);
  }
}
