import 'dart:io' show Platform;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:provider/provider.dart';

import '../core/contact_book.dart';
import '../core/softphone_engine.dart';
import '../models/account.dart';
import '../theme/brand.dart';
import '../widgets/avatar.dart';
import '../widgets/dialpad.dart';
import '../widgets/reg_badge.dart';

class KeypadView extends StatefulWidget {
  const KeypadView({super.key, this.onAddAccount});

  final VoidCallback? onAddAccount;

  @override
  State<KeypadView> createState() => KeypadViewState();
}

class KeypadViewState extends State<KeypadView> {
  final _number = TextEditingController();
  final _focus = FocusNode();
  String? _accountId;

  /// ABC mode: the device keyboard instead of the dialpad, to type a SIP
  /// username or address. The dialpad stays the default.
  bool _typing = false;

  void _setTyping(bool on) {
    if (on == _typing) return;
    setState(() => _typing = on);
    if (on) {
      // reconnect the input so the new keyboard type (text) takes effect
      _focus.unfocus();
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focus.requestFocus();
      });
    } else if (!_desktop) {
      _focus.unfocus(); // hide the phone keyboard, back to the dialpad
    }
  }

  static bool get _desktop =>
      !kIsWeb && (Platform.isMacOS || Platform.isWindows || Platform.isLinux);

  void setNumber(String n) {
    setState(() {
      _number.text = n;
      _number.selection = TextSelection.collapsed(offset: n.length);
    });
  }

  @override
  void initState() {
    super.initState();
    _number.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _number.dispose();
    _focus.dispose();
    super.dispose();
  }

  SipAccount? _selected(SoftphoneEngine e) {
    final enabled = e.accounts.where((a) => a.enabled).toList();
    if (enabled.isEmpty) return null;
    return enabled.firstWhere((a) => a.id == _accountId, orElse: () => enabled.first);
  }

  void _press(String k) => setNumber(_number.text + k);

  void _backspace() {
    final t = _number.text;
    if (t.isNotEmpty) setNumber(t.substring(0, t.length - 1));
  }

  void _dial(SoftphoneEngine engine) {
    final acc = _selected(engine);
    if (acc == null || _number.text.trim().isEmpty) return;
    final err = engine.dial(acc, _number.text);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final acc = _selected(engine);
    final scheme = Theme.of(context).colorScheme;

    if (acc == null) return _NoAccount(onAdd: widget.onAddAccount);

    final enabled = engine.accounts.where((a) => a.enabled).toList();
    final hasNumber = _number.text.isNotEmpty;
    // a saved contact matching what was typed (tap to use its number)
    final matches = Provider.of<ContactBook?>(context)?.suggest(_number.text, max: 1) ?? const [];
    final suggestion = matches.isEmpty ||
            matches.first.$2.dialTarget(acc.domain) == _number.text.trim() ||
            matches.first.$2.value.trim() == _number.text.trim()
        ? null
        : matches.first;
    final len = _number.text.length;
    final numberSize = len <= 11 ? 36.0 : (len <= 15 ? 30.0 : (len <= 20 ? 24.0 : 20.0));

    return SafeArea(
      child: LayoutBuilder(builder: (context, box) {
        // fit the keypad to the window height
        // the column is ~140 px of fixed content plus ~6.9 key heights
        final keySize = ((box.maxHeight - 150) / 6.9).clamp(44.0, 78.0);
        return Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 440),
            child: Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                  child: _AccountCard(
                    account: acc,
                    status: engine.registrationOf(acc),
                    choices: enabled,
                    onChanged: (id) => setState(() => _accountId = id),
                  ),
                ),
                const Spacer(flex: 1),
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 24),
                  child: TextField(
                    controller: _number,
                    focusNode: _focus,
                    autofocus: _desktop,
                    textAlign: TextAlign.center,
                    // phones: the on-screen dialpad is the input (paste still works);
                    // ABC switches to the device keyboard for SIP usernames
                    keyboardType: _typing
                        ? TextInputType.emailAddress
                        : (_desktop ? TextInputType.phone : TextInputType.none),
                    autocorrect: false,
                    enableSuggestions: false,
                    textInputAction: TextInputAction.go,
                    inputFormatters: [
                      FilteringTextInputFormatter.deny(RegExp(r'[\n\r\t]')),
                    ],
                    style: TextStyle(
                      fontSize: numberSize,
                      fontWeight: FontWeight.w400,
                      letterSpacing: 1,
                      color: scheme.onSurface,
                    ),
                    cursorColor: scheme.primary,
                    decoration: InputDecoration(
                      filled: false,
                      border: InputBorder.none,
                      enabledBorder: InputBorder.none,
                      focusedBorder: InputBorder.none,
                      hintText: 'Enter a number or SIP address',
                      hintStyle: TextStyle(
                          fontSize: 17, color: scheme.onSurfaceVariant.withValues(alpha: 0.7)),
                    ),
                    onSubmitted: (_) => _dial(engine),
                  ),
                ),
                if (suggestion != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _ContactChip(
                      name: suggestion.$1.name,
                      detail: suggestion.$2.display,
                      onTap: () => setNumber(suggestion.$2.dialTarget(acc.domain)),
                    ),
                  )
                else
                SizedBox(
                  height: keySize * 0.3 + 4,
                  child: _typing
                      ? Text('Type a SIP username or address',
                          key: const Key('typing-hint'),
                          style: TextStyle(fontSize: 13, color: scheme.onSurfaceVariant))
                      : _desktop
                          ? Text('Type on your keyboard and press Enter to call',
                              style: TextStyle(fontSize: 12, color: scheme.onSurfaceVariant))
                          : null,
                ),
                // shrinks to fit short windows instead of overflowing
                Flexible(
                  flex: 12,
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (!_typing) ...[
                          Dialpad(onKey: _press, keySize: keySize),
                          SizedBox(height: keySize * 0.32),
                        ],
                        Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            SizedBox(
                              width: keySize * 1.36 + keySize * 0.36,
                              child: Center(
                                child: _ModeButton(
                                  typing: _typing,
                                  onTap: () => _setTyping(!_typing),
                                ),
                              ),
                            ),
                            CallActionButton(
                              color: Brand.green,
                              icon: Icons.call_rounded,
                              size: keySize,
                              tooltip: 'Call',
                              onTap: hasNumber ? () => _dial(engine) : null,
                            ),
                            SizedBox(
                              width: keySize * 1.36 + keySize * 0.36,
                              child: AnimatedOpacity(
                                opacity: hasNumber ? 1 : 0,
                                duration: const Duration(milliseconds: 150),
                                child: GestureDetector(
                                  onLongPress: hasNumber ? () => setNumber('') : null,
                                  child: IconButton(
                                    tooltip: 'Delete (hold to clear)',
                                    iconSize: 26,
                                    color: scheme.onSurfaceVariant,
                                    icon: const Icon(Icons.backspace_outlined),
                                    onPressed: hasNumber ? _backspace : null,
                                  ),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                SizedBox(height: keySize * 0.4),
              ],
            ),
          ),
        );
      }),
    );
  }
}

/// "Jane Doe +1 647 555 1234" above the dialpad: tap to fill in.
class _ContactChip extends StatelessWidget {
  const _ContactChip({required this.name, required this.detail, required this.onTap});

  final String name;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Material(
      key: const Key('keypad-contact'),
      color: scheme.surface,
      shape: StadiumBorder(side: BorderSide(color: Theme.of(context).dividerColor)),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(6, 5, 14, 5),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Avatar(name: name, size: 30),
            const SizedBox(width: 10),
            Flexible(
              child: Text.rich(
                TextSpan(children: [
                  TextSpan(text: name, style: const TextStyle(fontWeight: FontWeight.w600)),
                  TextSpan(text: '  $detail', style: TextStyle(color: scheme.onSurfaceVariant)),
                ]),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontSize: 14),
              ),
            ),
          ]),
        ),
      ),
    );
  }
}

/// ABC (show the device keyboard) / 123 (back to the dialpad).
class _ModeButton extends StatelessWidget {
  const _ModeButton({required this.typing, required this.onTap});

  final bool typing;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Tooltip(
      message: typing ? 'Show keypad' : 'Show keyboard',
      child: InkResponse(
        key: const Key('keypad-mode'),
        onTap: onTap,
        radius: 32,
        child: Padding(
          padding: const EdgeInsets.all(8),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(typing ? Icons.dialpad_rounded : Icons.keyboard_outlined, size: 26, color: color),
            const SizedBox(height: 2),
            Text(typing ? '123' : 'ABC',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, letterSpacing: 0.4, color: color)),
          ]),
        ),
      ),
    );
  }
}

class _AccountCard extends StatelessWidget {
  const _AccountCard({
    required this.account,
    required this.status,
    required this.choices,
    required this.onChanged,
  });

  final SipAccount account;
  final RegStatus? status;
  final List<SipAccount> choices;
  final ValueChanged<String> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final name = account.displayName.isNotEmpty ? account.displayName : account.username;

    final content = Padding(
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Row(children: [
        Avatar(name: name, size: 38),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 15)),
            ],
          ),
        ),
        const SizedBox(width: 8),
        RegBadge(status: status),
        if (choices.length > 1) ...[
          const SizedBox(width: 4),
          Icon(Icons.expand_more_rounded, color: scheme.onSurfaceVariant),
        ],
      ]),
    );

    return Card(
      clipBehavior: Clip.antiAlias,
      child: choices.length < 2
          ? content
          : PopupMenuButton<String>(
              tooltip: 'Choose account',
              onSelected: onChanged,
              position: PopupMenuPosition.under,
              itemBuilder: (_) => [
                for (final a in choices)
                  PopupMenuItem(
                    value: a.id,
                    child: Row(children: [
                      Avatar(name: a.displayName.isNotEmpty ? a.displayName : a.username, size: 28),
                      const SizedBox(width: 10),
                      Expanded(child: Text(a.label, overflow: TextOverflow.ellipsis)),
                      if (a.id == account.id)
                        Icon(Icons.check_rounded, color: scheme.primary, size: 18),
                    ]),
                  ),
              ],
              child: content,
            ),
    );
  }
}

class _NoAccount extends StatelessWidget {
  const _NoAccount({this.onAdd});

  final VoidCallback? onAdd;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 360),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 88,
              height: 88,
              decoration: BoxDecoration(color: scheme.primaryContainer, shape: BoxShape.circle),
              child: Icon(Icons.phone_in_talk_rounded, size: 42, color: scheme.primary),
            ),
            const SizedBox(height: 20),
            Text('Set up your SIP account',
                style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
            const SizedBox(height: 8),
            Text('Add your SIP account to start making and receiving calls.',
                textAlign: TextAlign.center,
                style: TextStyle(color: scheme.onSurfaceVariant, height: 1.4)),
            const SizedBox(height: 24),
            FilledButton.icon(
              onPressed: onAdd,
              icon: const Icon(Icons.add_rounded),
              label: const Text('Add account'),
            ),
          ]),
        ),
      ),
    );
  }
}
