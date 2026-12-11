import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/account.dart';

class AccountEditScreen extends StatefulWidget {
  const AccountEditScreen({super.key, this.existing});

  final SipAccount? existing;

  @override
  State<AccountEditScreen> createState() => _AccountEditScreenState();
}

class _AccountEditScreenState extends State<AccountEditScreen> {
  final _form = GlobalKey<FormState>();
  late final TextEditingController _display, _user, _domain, _password,
      _authUser, _port, _proxy, _stun, _regint, _cc;
  late SipTransport _transport;
  late MediaEncryption _enc;
  late bool _ice, _enabled;
  bool _showAdvanced = false;
  bool _obscure = true;

  @override
  void initState() {
    super.initState();
    final a = widget.existing;
    _display = TextEditingController(text: a?.displayName ?? '');
    _user = TextEditingController(text: a?.username ?? '');
    _domain = TextEditingController(text: a?.domain ?? '');
    _password = TextEditingController();
    _authUser = TextEditingController(text: a?.authUser ?? '');
    _port = TextEditingController(text: a?.port?.toString() ?? '');
    _proxy = TextEditingController(text: a?.outboundProxy ?? '');
    _stun = TextEditingController(text: a?.stunServer ?? '');
    _regint = TextEditingController(text: (a?.registerIntervalSec ?? 600).toString());
    _cc = TextEditingController(text: a?.dialCountryCode ?? '1');
    _transport = a?.transport ?? SipTransport.udp;
    _enc = a?.mediaEncryption ?? MediaEncryption.none;
    _ice = a?.useIce ?? false;
    _enabled = a?.enabled ?? true;
  }

  @override
  void dispose() {
    for (final c in [_display, _user, _domain, _password, _authUser, _port, _proxy, _stun, _regint, _cc]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    final engine = context.read<SoftphoneEngine>();
    final acc = SipAccount(
      id: widget.existing?.id ?? DateTime.now().microsecondsSinceEpoch.toString(),
      username: _user.text.trim(),
      domain: _domain.text.trim(),
      displayName: _display.text.trim(),
      authUser: _authUser.text.trim(),
      transport: _transport,
      port: int.tryParse(_port.text.trim()),
      outboundProxy: _proxy.text.trim(),
      registerIntervalSec: int.tryParse(_regint.text.trim()) ?? 600,
      mediaEncryption: _enc,
      stunServer: _stun.text.trim(),
      useIce: _ice,
      enabled: _enabled,
      dialCountryCode: _cc.text.trim().replaceAll('+', ''),
    );
    // Empty password field on edit = keep the stored password.
    var pw = _password.text.isEmpty && widget.existing != null ? null : _password.text;
    if (pw != null && pw != pw.trim()) {
      final trim = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Password has spaces at the start or end'),
          content: const Text(
              'This usually happens when pasting. Remove the leading/trailing spaces?'),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Keep as typed')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Remove spaces')),
          ],
        ),
      );
      if (!mounted) return;
      if (trim == true) pw = pw.trim();
    }
    try {
      await engine.saveAccount(acc, password: pw);
    } catch (e) {
      if (!mounted) return;
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not save account'),
          content: SelectableText('$e'),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('OK'))],
        ),
      );
      return;
    }
    if (mounted) Navigator.of(context).pop();
  }

  Future<void> _delete() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Delete account?'),
        content: Text(widget.existing!.label),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Delete')),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    await context.read<SoftphoneEngine>().deleteAccount(widget.existing!);
    if (mounted) Navigator.of(context).pop();
  }

  String? _required(String? v) => (v == null || v.trim().isEmpty) ? 'Required' : null;

  String? _noSpaces(String? v) {
    if (_required(v) != null) return 'Required';
    if (RegExp(r'[\s@<>;]').hasMatch(v!)) return 'No spaces or @ < > ;';
    return null;
  }

  String? _optionalInt(String? v, int min, int max) {
    if (v == null || v.trim().isEmpty) return null;
    final n = int.tryParse(v.trim());
    return (n == null || n < min || n > max) ? 'Must be $min–$max' : null;
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit account' : 'New SIP account'),
        actions: [
          if (editing) IconButton(icon: const Icon(Icons.delete_outline), onPressed: _delete),
        ],
      ),
      body: Form(
        key: _form,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                TextFormField(
                  controller: _display,
                  decoration: const InputDecoration(labelText: 'Display name (optional)'),
                ),
                TextFormField(
                  controller: _user,
                  decoration: const InputDecoration(labelText: 'Username / extension'),
                  validator: _noSpaces,
                ),
                TextFormField(
                  controller: _domain,
                  decoration: const InputDecoration(labelText: 'Domain or server', hintText: 'pbx.example.com'),
                  keyboardType: TextInputType.url,
                  validator: _noSpaces,
                ),
                TextFormField(
                  controller: _password,
                  obscureText: _obscure,
                  decoration: InputDecoration(
                    labelText: editing ? 'Password (leave empty to keep)' : 'Password',
                    suffixIcon: IconButton(
                      icon: Icon(_obscure ? Icons.visibility : Icons.visibility_off),
                      onPressed: () => setState(() => _obscure = !_obscure),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text('Transport', style: Theme.of(context).textTheme.labelLarge),
                const SizedBox(height: 8),
                SegmentedButton<SipTransport>(
                  segments: const [
                    ButtonSegment(value: SipTransport.udp, label: Text('UDP')),
                    ButtonSegment(value: SipTransport.tcp, label: Text('TCP')),
                    ButtonSegment(value: SipTransport.tls, label: Text('TLS')),
                  ],
                  selected: {_transport},
                  onSelectionChanged: (s) => setState(() => _transport = s.first),
                ),
                TextFormField(
                  controller: _cc,
                  decoration: const InputDecoration(
                      labelText: 'Default country code',
                      helperText: 'Added to numbers dialed without + (1 = US/Canada, 63 = Philippines)',
                      prefixText: '+'),
                  keyboardType: TextInputType.number,
                  validator: (v) => (v == null || v.trim().isEmpty ||
                          RegExp(r'^\+?[0-9]{1,3}$').hasMatch(v.trim()))
                      ? null
                      : '1–3 digits',
                ),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Enabled'),
                  value: _enabled,
                  onChanged: (v) => setState(() => _enabled = v),
                ),
                ExpansionTile(
                  tilePadding: EdgeInsets.zero,
                  title: const Text('Advanced'),
                  initiallyExpanded: _showAdvanced,
                  onExpansionChanged: (v) => _showAdvanced = v,
                  children: [
                    TextFormField(
                      controller: _authUser,
                      decoration: const InputDecoration(labelText: 'Auth username (if different)'),
                    ),
                    TextFormField(
                      controller: _port,
                      decoration: const InputDecoration(labelText: 'Port (optional)'),
                      keyboardType: TextInputType.number,
                      validator: (v) => _optionalInt(v, 1, 65535),
                    ),
                    TextFormField(
                      controller: _proxy,
                      decoration: const InputDecoration(
                          labelText: 'Outbound proxy (optional)', hintText: 'sip:proxy.example.com'),
                    ),
                    TextFormField(
                      controller: _regint,
                      decoration: const InputDecoration(
                          labelText: 'Registration interval (seconds, 0 = don\'t register)'),
                      keyboardType: TextInputType.number,
                      validator: (v) => _optionalInt(v, 0, 86400),
                    ),
                    const SizedBox(height: 12),
                    DropdownButtonFormField<MediaEncryption>(
                      value: _enc,
                      decoration: const InputDecoration(labelText: 'Media encryption'),
                      items: const [
                        DropdownMenuItem(value: MediaEncryption.none, child: Text('None (RTP)')),
                        DropdownMenuItem(value: MediaEncryption.srtp, child: Text('SRTP (optional)')),
                        DropdownMenuItem(value: MediaEncryption.srtpMandatory, child: Text('SRTP (required)')),
                        DropdownMenuItem(value: MediaEncryption.dtlsSrtp, child: Text('DTLS-SRTP')),
                      ],
                      onChanged: (v) => setState(() => _enc = v ?? MediaEncryption.none),
                    ),
                    TextFormField(
                      controller: _stun,
                      decoration: const InputDecoration(
                          labelText: 'STUN server (optional)', hintText: 'stun.example.com:3478'),
                    ),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Use ICE for NAT traversal'),
                      value: _ice,
                      onChanged: (v) => setState(() => _ice = v),
                    ),
                  ],
                ),
                const SizedBox(height: 24),
                FilledButton(onPressed: _save, child: const Text('Save')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
