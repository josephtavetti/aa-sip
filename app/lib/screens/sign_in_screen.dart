import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/avetti_answer.dart';
import '../theme/brand.dart';
import 'log_screen.dart';

/// First screen: the app stays here until the Avetti Answer server accepts
/// the API key.
class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  final _server = TextEditingController();
  final _key = TextEditingController();
  final _keyFocus = FocusNode();
  bool _showKey = false;
  bool _busy = false;
  String? _serverError;
  String? _keyError;
  String? _error;

  @override
  void initState() {
    super.initState();
    final auth = context.read<AvettiAuth>();
    _server.text = auth.server ?? '';
    _key.text = auth.savedKey ?? ''; // kept from the last sign-in: one tap to get back in
    _error = auth.signedOutReason;
  }

  @override
  void dispose() {
    _server.dispose();
    _key.dispose();
    _keyFocus.dispose();
    super.dispose();
  }

  Future<void> _paste() async {
    final d = await Clipboard.getData(Clipboard.kTextPlain);
    if (d?.text != null) setState(() => _key.text = d!.text!.trim());
  }

  Future<void> _submit() async {
    if (_busy) return;
    setState(() {
      _serverError = _keyError = _error = null;
    });
    try {
      normalizeServer(_server.text);
    } on FormatException catch (e) {
      setState(() => _serverError = e.message);
      return;
    }
    try {
      normalizeApiKey(_key.text);
    } on FormatException catch (e) {
      setState(() => _keyError = e.message);
      return;
    }
    setState(() => _busy = true);
    final r = await context.read<AvettiAuth>().signIn(_server.text, _key.text);
    if (!mounted) return;
    setState(() {
      _busy = false;
      if (!r.ok) _error = r.message;
    });
    // on success the app switches to the main screen by itself
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final dark = theme.brightness == Brightness.dark;
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 32, 20, 24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: AutofillGroup(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset(
                        dark
                            ? 'assets/branding/avetti_talk_logo_white.png'
                            : 'assets/branding/avetti_talk_logo.png',
                        height: 48,
                        semanticLabel: 'Avetti Talk',
                      ),
                    ),
                    const SizedBox(height: 32),
                    Text('Sign in',
                        style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w600)),
                    const SizedBox(height: 6),
                    Text('Connect Avetti Talk to your Avetti Answer server.',
                        style: theme.textTheme.bodyMedium?.copyWith(color: scheme.onSurfaceVariant)),
                    const SizedBox(height: 24),
                    TextField(
                      key: const Key('signin-server'),
                      controller: _server,
                      enabled: !_busy,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.next,
                      autofillHints: const [AutofillHints.url],
                      onSubmitted: (_) => _keyFocus.requestFocus(),
                      decoration: InputDecoration(
                        labelText: 'Server address',
                        hintText: 'e.g. app.yourcompany.com',
                        prefixIcon: const Icon(Icons.dns_outlined),
                        errorText: _serverError,
                        errorMaxLines: 2,
                      ),
                    ),
                    const SizedBox(height: 16),
                    TextField(
                      key: const Key('signin-key'),
                      controller: _key,
                      focusNode: _keyFocus,
                      enabled: !_busy,
                      obscureText: !_showKey,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _submit(),
                      decoration: InputDecoration(
                        labelText: 'API key',
                        hintText: 'avt_live_…',
                        prefixIcon: const Icon(Icons.key_outlined),
                        errorText: _keyError,
                        errorMaxLines: 2,
                        suffixIcon: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            IconButton(
                              tooltip: 'Paste',
                              icon: const Icon(Icons.content_paste_rounded),
                              onPressed: _busy ? null : _paste,
                            ),
                            IconButton(
                              tooltip: _showKey ? 'Hide key' : 'Show key',
                              icon: Icon(_showKey
                                  ? Icons.visibility_off_outlined
                                  : Icons.visibility_outlined),
                              onPressed: () => setState(() => _showKey = !_showKey),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Create a key in Avetti Answer under Settings > Softphone / API keys.',
                      style: theme.textTheme.bodySmall?.copyWith(color: scheme.onSurfaceVariant),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        key: const Key('signin-error'),
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: Brand.red.withValues(alpha: dark ? 0.18 : 0.08),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: Brand.red.withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.error_outline_rounded, color: Brand.red, size: 20),
                            const SizedBox(width: 10),
                            Expanded(child: SelectableText(_error!, style: theme.textTheme.bodyMedium)),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    SizedBox(
                      height: 48,
                      child: FilledButton(
                        key: const Key('signin-submit'),
                        onPressed: _busy ? null : _submit,
                        child: _busy
                            ? const Row(
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  SizedBox(
                                      width: 18,
                                      height: 18,
                                      child: CircularProgressIndicator(strokeWidth: 2)),
                                  SizedBox(width: 12),
                                  Text('Checking…'),
                                ],
                              )
                            : const Text('Sign in'),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Center(
                      child: TextButton.icon(
                        icon: const Icon(Icons.receipt_long_outlined, size: 18),
                        label: const Text('View log'),
                        onPressed: () => Navigator.of(context)
                            .push(MaterialPageRoute(builder: (_) => const LogScreen())),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
