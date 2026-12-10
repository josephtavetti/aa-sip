import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/account.dart';
import '../widgets/dialpad.dart';
import '../widgets/reg_badge.dart';

class KeypadView extends StatefulWidget {
  const KeypadView({super.key});

  @override
  State<KeypadView> createState() => KeypadViewState();
}

class KeypadViewState extends State<KeypadView> {
  final _number = TextEditingController();
  String? _accountId;

  void setNumber(String n) => setState(() => _number.text = n);

  @override
  void dispose() {
    _number.dispose();
    super.dispose();
  }

  SipAccount? _selected(SoftphoneEngine e) {
    final enabled = e.accounts.where((a) => a.enabled).toList();
    if (enabled.isEmpty) return null;
    return enabled.firstWhere((a) => a.id == _accountId, orElse: () => enabled.first);
  }

  void _dial(SoftphoneEngine engine) {
    final acc = _selected(engine);
    if (acc == null) return;
    final err = engine.dial(acc, _number.text);
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(err)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final acc = _selected(engine);
    final enabled = engine.accounts.where((a) => a.enabled).toList();

    if (acc == null) {
      return const Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text('Add a SIP account in the Accounts tab to start calling.',
              textAlign: TextAlign.center),
        ),
      );
    }

    return SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 420),
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                child: Row(
                  children: [
                    Expanded(
                      child: DropdownButton<String>(
                        isExpanded: true,
                        value: acc.id,
                        underline: const SizedBox.shrink(),
                        items: [
                          for (final a in enabled)
                            DropdownMenuItem(value: a.id, child: Text(a.label, overflow: TextOverflow.ellipsis)),
                        ],
                        onChanged: enabled.length < 2 ? null : (v) => setState(() => _accountId = v),
                      ),
                    ),
                    RegBadge(status: engine.registrationOf(acc)),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 8),
                child: TextField(
                  controller: _number,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.headlineMedium,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    hintText: 'Number or SIP address',
                    border: InputBorder.none,
                    suffixIcon: IconButton(
                      icon: const Icon(Icons.backspace_outlined),
                      onPressed: () {
                        final t = _number.text;
                        if (t.isNotEmpty) setNumber(t.substring(0, t.length - 1));
                      },
                    ),
                  ),
                  onSubmitted: (_) => _dial(engine),
                ),
              ),
              const Spacer(),
              Dialpad(onKey: (k) => setNumber(_number.text + k)),
              const SizedBox(height: 20),
              SizedBox(
                width: 72,
                height: 72,
                child: FloatingActionButton(
                  heroTag: 'dial',
                  backgroundColor: Colors.green,
                  foregroundColor: Colors.white,
                  shape: const CircleBorder(),
                  onPressed: () => _dial(engine),
                  child: const Icon(Icons.call, size: 32),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}
