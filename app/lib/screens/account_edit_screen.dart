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
    // new accounts: secure by default (what Twilio with Secure Media needs)
    _transport = a?.transport ?? SipTransport.tls;
    _enc = a?.mediaEncryption ?? MediaEncryption.srtpMandatory;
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

  /// Section title + card holding its fields, with even spacing.
  Widget _section(String title, List<Widget> children, {String? note}) {
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 20),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
          child: Text(title.toUpperCase(),
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                letterSpacing: 0.8,
                color: scheme.onSurfaceVariant,
              )),
        ),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (var i = 0; i < children.length; i++) ...[
                  if (i > 0) const SizedBox(height: 14),
                  children[i],
                ],
              ],
            ),
          ),
        ),
        if (note != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(4, 8, 4, 0),
            child: Text(note, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          ),
      ]),
    );
  }

  Widget _switchRow(String title, String? subtitle, bool value, ValueChanged<bool> onChanged) {
    final scheme = Theme.of(context).colorScheme;
    return Row(children: [
      Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(title, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w500)),
          if (subtitle != null) ...[
            const SizedBox(height: 2),
            Text(subtitle, style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
          ],
        ]),
      ),
      const SizedBox(width: 12),
      Switch(value: value, onChanged: onChanged),
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final editing = widget.existing != null;
    final scheme = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: Text(editing ? 'Edit account' : 'New SIP account'),
        actions: [
          if (editing)
            IconButton(
              tooltip: 'Delete account',
              icon: const Icon(Icons.delete_outline_rounded),
              onPressed: _delete,
            ),
          const SizedBox(width: 4),
        ],
      ),
      body: Form(
        key: _form,
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 20, 16, 32),
              children: [
                _section('Account', [
                  TextFormField(
                    controller: _display,
                    textInputAction: TextInputAction.next,
                    decoration: const InputDecoration(
                        labelText: 'Display name', hintText: 'Shown to people you call (optional)'),
                  ),
                  TextFormField(
                    controller: _user,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    decoration: const InputDecoration(labelText: 'Username / extension'),
                    validator: _noSpaces,
                  ),
                  TextFormField(
                    controller: _domain,
                    textInputAction: TextInputAction.next,
                    autocorrect: false,
                    decoration: const InputDecoration(
                        labelText: 'Domain or server', hintText: 'example.sip.twilio.com'),
                    keyboardType: TextInputType.url,
                    validator: _noSpaces,
                  ),
                  TextFormField(
                    controller: _password,
                    obscureText: _obscure,
                    autocorrect: false,
                    enableSuggestions: false,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      hintText: editing ? 'Leave empty to keep the current password' : null,
                      suffixIcon: IconButton(
                        tooltip: _obscure ? 'Show password' : 'Hide password',
                        icon: Icon(_obscure
                            ? Icons.visibility_outlined
                            : Icons.visibility_off_outlined),
                        onPressed: () => setState(() => _obscure = !_obscure),
                      ),
                    ),
                  ),
                ]),
                _section('Connection', [
                  Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Text('Transport',
                        style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 8),
                    SegmentedButton<SipTransport>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: SipTransport.udp, label: Text('UDP')),
                        ButtonSegment(value: SipTransport.tcp, label: Text('TCP')),
                        ButtonSegment(value: SipTransport.tls, label: Text('TLS')),
                      ],
                      selected: {_transport},
                      onSelectionChanged: (s) => setState(() => _transport = s.first),
                    ),
                  ]),
                  DropdownButtonFormField<MediaEncryption>(
                    value: _enc,
                    decoration: const InputDecoration(labelText: 'Media encryption'),
                    items: const [
                      DropdownMenuItem(value: MediaEncryption.none, child: Text('None (RTP)')),
                      DropdownMenuItem(value: MediaEncryption.srtp, child: Text('SRTP (optional)')),
                      DropdownMenuItem(
                          value: MediaEncryption.srtpMandatory, child: Text('SRTP (required)')),
                      DropdownMenuItem(value: MediaEncryption.dtlsSrtp, child: Text('DTLS-SRTP')),
                    ],
                    onChanged: (v) => setState(() => _enc = v ?? MediaEncryption.none),
                  ),
                ], note: 'Twilio with Secure Media: TLS and SRTP (required).'),
                _section('Dialing', [
                  TextFormField(
                    controller: _cc,
                    decoration: const InputDecoration(
                      labelText: 'Default country code',
                      prefixText: '+',
                      helperText: 'Added to numbers dialed without + (1 = US/Canada, 63 = Philippines)',
                      helperMaxLines: 2,
                    ),
                    keyboardType: TextInputType.number,
                    validator: (v) => (v == null ||
                            v.trim().isEmpty ||
                            RegExp(r'^\+?[0-9]{1,3}$').hasMatch(v.trim()))
                        ? null
                        : '1–3 digits',
                  ),
                  _switchRow('Account enabled', 'Turn off to stop signing in',
                      _enabled, (v) => setState(() => _enabled = v)),
                ]),
                Padding(
                  padding: const EdgeInsets.only(bottom: 20),
                  child: Card(
                    clipBehavior: Clip.antiAlias,
                    child: Theme(
                      // no extra divider lines around the expansion tile
                      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
                      child: ExpansionTile(
                        title: const Text('Advanced',
                            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
                        subtitle: Text('Proxy, port, registration, STUN / ICE',
                            style: TextStyle(fontSize: 12.5, color: scheme.onSurfaceVariant)),
                        initiallyExpanded: _showAdvanced,
                        onExpansionChanged: (v) => _showAdvanced = v,
                        childrenPadding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                        expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          for (final w in <Widget>[
                            TextFormField(
                              controller: _authUser,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                  labelText: 'Auth username', hintText: 'Only if different from the username'),
                            ),
                            TextFormField(
                              controller: _port,
                              decoration: const InputDecoration(
                                  labelText: 'Port', hintText: 'Default for the transport'),
                              keyboardType: TextInputType.number,
                              validator: (v) => _optionalInt(v, 1, 65535),
                            ),
                            TextFormField(
                              controller: _proxy,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                  labelText: 'Outbound proxy', hintText: 'sip:proxy.example.com (optional)'),
                            ),
                            TextFormField(
                              controller: _regint,
                              decoration: const InputDecoration(
                                labelText: 'Registration interval (seconds)',
                                helperText: '0 = don’t register',
                              ),
                              keyboardType: TextInputType.number,
                              validator: (v) => _optionalInt(v, 0, 86400),
                            ),
                            TextFormField(
                              controller: _stun,
                              autocorrect: false,
                              decoration: const InputDecoration(
                                  labelText: 'STUN server', hintText: 'stun.example.com:3478 (optional)'),
                            ),
                            _switchRow('Use ICE for NAT traversal', null, _ice,
                                (v) => setState(() => _ice = v)),
                          ]) ...[
                            const SizedBox(height: 14),
                            w,
                          ],
                        ],
                      ),
                    ),
                  ),
                ),
                FilledButton(
                  onPressed: _save,
                  child: Text(editing ? 'Save changes' : 'Add account'),
                ),
                if (editing) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: _delete,
                    style: TextButton.styleFrom(foregroundColor: scheme.error),
                    child: const Text('Delete account'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
