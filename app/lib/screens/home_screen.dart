import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/softphone_engine.dart';
import '../models/call.dart';
import 'accounts_view.dart';
import 'call_screen.dart';
import 'keypad_view.dart';
import 'log_screen.dart';
import 'recents_view.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  String? _shownCallId; // call currently displayed on a CallScreen
  final _keypadKey = GlobalKey<KeypadViewState>();

  late final SoftphoneEngine _engine;

  @override
  void initState() {
    super.initState();
    _engine = context.read<SoftphoneEngine>();
    _engine.addListener(_maybeShowCall);
  }

  @override
  void dispose() {
    _engine.removeListener(_maybeShowCall);
    super.dispose();
  }

  /// Opens the call screen automatically for incoming / new calls.
  void _maybeShowCall() {
    final call = _engine.focusedCall;
    if (call == null || call.id == _shownCallId || !mounted) return;
    _shownCallId = call.id;
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => CallScreen(call: call),
        fullscreenDialog: true,
      ));
      _shownCallId = null;
      _maybeShowCall(); // another call may be waiting
    });
  }

  void _redial(CallRecord r) {
    setState(() => _tab = 0);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _keypadKey.currentState?.setNumber(r.peerUri));
  }

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final views = [
      KeypadView(key: _keypadKey),
      RecentsView(onRedial: _redial),
      const AccountsView(),
    ];

    return Scaffold(
      appBar: AppBar(
        title: Image.asset(
          Theme.of(context).brightness == Brightness.dark
              ? 'assets/branding/avetti_sip_logo_white.png'
              : 'assets/branding/avetti_sip_logo.png',
          height: 34,
          semanticLabel: 'Avetti SIP',
        ),
        actions: [
          if (engine.dnd)
            const Padding(
              padding: EdgeInsets.only(right: 4),
              child: Chip(label: Text('Do not disturb'), visualDensity: VisualDensity.compact),
            ),
          PopupMenuButton<String>(
            onSelected: (v) {
              if (v == 'dnd') engine.setDnd(!engine.dnd);
              if (v == 'log') {
                Navigator.of(context)
                    .push(MaterialPageRoute(builder: (_) => const LogScreen()));
              }
              if (v == 'about') {
                showAboutDialog(
                  context: context,
                  applicationName: 'Avetti SIP',
                  applicationIcon: Image.asset('assets/branding/app_icon_1024.png', width: 56),
                  applicationVersion: '0.1.0 (core ${engine.coreVersion})',
                  applicationLegalese:
                      'SIP engine: baresip and libre, BSD-3-Clause.\n'
                      'Audio codec: Opus, BSD-3-Clause.',
                );
              }
            },
            itemBuilder: (_) => [
              CheckedPopupMenuItem(value: 'dnd', checked: engine.dnd, child: const Text('Do not disturb')),
              const PopupMenuItem(value: 'log', child: Text('SIP log')),
              const PopupMenuItem(value: 'about', child: Text('About & licenses')),
            ],
          ),
        ],
      ),
      body: engine.startError != null
          ? Center(child: Text('Could not start the SIP engine:\n${engine.startError}', textAlign: TextAlign.center))
          : IndexedStack(index: _tab, children: views),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _tab,
        onDestinationSelected: (i) => setState(() => _tab = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dialpad), label: 'Keypad'),
          NavigationDestination(icon: Icon(Icons.history), label: 'Recents'),
          NavigationDestination(icon: Icon(Icons.manage_accounts_outlined), label: 'Accounts'),
        ],
      ),
    );
  }
}
