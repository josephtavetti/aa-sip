import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/avetti_answer.dart';

import '../core/softphone_engine.dart';
import '../models/call.dart';
import '../theme/brand.dart';
import 'about_screen.dart';
import 'accounts_view.dart';
import 'call_screen.dart';
import 'contacts_view.dart';
import 'keypad_view.dart';
import 'log_screen.dart';
import 'recents_view.dart';

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  /// Windows wider than this get a sidebar instead of a bottom bar.
  static const wideBreakpoint = 760.0;

  /// Windows wider than this also show recent calls beside the keypad.
  static const panelBreakpoint = 1040.0;

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int _tab = 0;
  final _shownCalls = <String>{}; // calls currently shown on a CallScreen
  final _keypadKey = GlobalKey<KeypadViewState>();

  late final SoftphoneEngine _engine;

  static const _destinations = [
    (Icons.dialpad_rounded, Icons.dialpad_rounded, 'Keypad'),
    (Icons.history_rounded, Icons.history_rounded, 'Recents'),
    (Icons.contacts_outlined, Icons.contacts_rounded, 'Contacts'),
    (Icons.account_circle_outlined, Icons.account_circle, 'Accounts'),
  ];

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
    if (call == null || _shownCalls.contains(call.id) || !mounted) return;
    _shownCalls.add(call.id);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Navigator.of(context).push(PageRouteBuilder(
        pageBuilder: (_, __, ___) => CallScreen(call: call),
        transitionsBuilder: (_, a, __, child) => FadeTransition(
          opacity: a,
          child: SlideTransition(
            position: Tween(begin: const Offset(0, 0.04), end: Offset.zero)
                .animate(CurvedAnimation(parent: a, curve: Curves.easeOutCubic)),
            child: child,
          ),
        ),
        fullscreenDialog: true,
        settings: const RouteSettings(name: callRouteName),
      ));
      _shownCalls.remove(call.id);
      _maybeShowCall(); // another call may be waiting
    });
  }

  void _redial(CallRecord r) {
    setState(() => _tab = 0);
    WidgetsBinding.instance
        .addPostFrameCallback((_) => _keypadKey.currentState?.setNumber(r.callbackTarget));
  }

  void _openAccounts() => setState(() => _tab = 3);

  void _menu(String v, SoftphoneEngine engine) {
    if (v == 'log') {
      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const LogScreen()));
    }
    if (v == 'signout') _confirmSignOut();
    if (v == 'about') {
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) => AboutScreen(coreVersion: engine.running ? engine.coreVersion : '-')));
    }
  }

  Future<void> _confirmSignOut() async {
    final auth = Provider.of<AvettiAuth?>(context, listen: false);
    if (auth == null) return;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Sign out?'),
        content: const Text(
            'Avetti Talk will stop receiving calls until you sign in again. Your server and API key stay saved on this device.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Sign out')),
        ],
      ),
    );
    if (ok == true) await auth.signOut();
  }

  PreferredSizeWidget _appBar(BuildContext context, SoftphoneEngine engine) {
    final auth = Provider.of<AvettiAuth?>(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final scheme = Theme.of(context).colorScheme;
    return AppBar(
      toolbarHeight: 60,
      titleSpacing: 20,
      title: Image.asset(
        dark ? 'assets/branding/avetti_talk_logo_white.png' : 'assets/branding/avetti_talk_logo.png',
        height: 28,
        semanticLabel: 'Avetti Talk',
      ),
      actions: [
        IconButton(
          tooltip: engine.dnd ? 'Do not disturb is on' : 'Do not disturb',
          isSelected: engine.dnd,
          icon: Icon(Icons.do_not_disturb_on_outlined, color: scheme.onSurfaceVariant),
          selectedIcon: const Icon(Icons.do_not_disturb_on, color: Brand.red),
          onPressed: () => engine.setDnd(!engine.dnd),
        ),
        PopupMenuButton<String>(
          tooltip: 'More',
          icon: Icon(Icons.more_vert_rounded, color: scheme.onSurfaceVariant),
          onSelected: (v) => _menu(v, engine),
          // (auth is null in tests that show this screen on its own)
          itemBuilder: (_) => [
            _AppearanceEntry(engine: engine),
            const PopupMenuDivider(),
            const PopupMenuItem(
              value: 'log',
              child: ListTile(
                  leading: Icon(Icons.receipt_long_outlined), title: Text('SIP log'),
                  contentPadding: EdgeInsets.zero),
            ),
            const PopupMenuItem(
              value: 'about',
              child: ListTile(
                  leading: Icon(Icons.info_outline), title: Text('About Avetti Talk'),
                  contentPadding: EdgeInsets.zero),
            ),
            if (auth != null && auth.signedIn) ...[
              const PopupMenuDivider(),
              PopupMenuItem(
                value: 'signout',
                child: ListTile(
                    leading: const Icon(Icons.logout_rounded),
                    title: const Text('Sign out'),
                    subtitle: Text(auth.displayName ?? auth.server ?? '',
                        maxLines: 1, overflow: TextOverflow.ellipsis),
                    contentPadding: EdgeInsets.zero),
              ),
            ],
          ],
        ),
        const SizedBox(width: 8),
      ],
    );
  }

  Widget _dndBanner(SoftphoneEngine engine) => Material(
        color: Brand.red.withValues(alpha: 0.1),
        child: InkWell(
          onTap: () => engine.setDnd(false),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(children: [
              const Icon(Icons.do_not_disturb_on, color: Brand.red, size: 18),
              const SizedBox(width: 10),
              const Expanded(
                child: Text('Do not disturb is on. Incoming calls are declined.',
                    style: TextStyle(fontWeight: FontWeight.w500)),
              ),
              Text('Turn off',
                  style: TextStyle(
                      color: Color.lerp(Brand.red, Colors.black, 0.15),
                      fontWeight: FontWeight.w600)),
            ]),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final engine = context.watch<SoftphoneEngine>();
    final width = MediaQuery.sizeOf(context).width;
    final wide = width >= HomeScreen.wideBreakpoint;
    final panel = width >= HomeScreen.panelBreakpoint;

    final views = [
      KeypadView(key: _keypadKey, onAddAccount: _openAccounts),
      RecentsView(onRedial: _redial),
      const ContactsView(),
      const AccountsView(),
    ];

    Widget body = engine.startError != null
        ? Center(
            child: Padding(
              padding: const EdgeInsets.all(32),
              child: Text('Could not start the SIP engine:\n${engine.startError}',
                  textAlign: TextAlign.center),
            ),
          )
        : IndexedStack(index: _tab, children: views);

    if (panel && engine.startError == null) {
      body = Row(children: [
        Expanded(child: body),
        if (_tab == 0) ...[
          const VerticalDivider(width: 1),
          SizedBox(
            width: 340,
            child: ColoredBox(
              color: Theme.of(context).colorScheme.surface,
              child: RecentsView(
                compact: true,
                onRedial: _redial,
                onSeeAll: () => setState(() => _tab = 1),
              ),
            ),
          ),
        ],
      ]);
    }

    body = Column(children: [
      if (engine.dnd) _dndBanner(engine),
      Expanded(child: body),
    ]);

    if (wide) {
      body = Row(children: [
        NavigationRail(
          selectedIndex: _tab,
          onDestinationSelected: (i) => setState(() => _tab = i),
          labelType: NavigationRailLabelType.all,
          minWidth: 88,
          groupAlignment: -0.9,
          destinations: [
            for (final d in _destinations)
              NavigationRailDestination(
                icon: Icon(d.$1),
                selectedIcon: Icon(d.$2),
                label: Text(d.$3),
                padding: const EdgeInsets.symmetric(vertical: 4),
              ),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(child: body),
      ]);
    }

    return Scaffold(
      appBar: _appBar(context, engine),
      body: body,
      bottomNavigationBar: wide
          ? null
          : DecoratedBox(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: Theme.of(context).dividerColor)),
              ),
              child: NavigationBar(
                selectedIndex: _tab,
                onDestinationSelected: (i) => setState(() => _tab = i),
                destinations: [
                  for (final d in _destinations)
                    NavigationDestination(
                        icon: Icon(d.$1), selectedIcon: Icon(d.$2), label: d.$3),
                ],
              ),
            ),
    );
  }
}


/// "Appearance: System / Light / Dark" row at the top of the ⋯ menu.
class _AppearanceEntry extends PopupMenuEntry<String> {
  const _AppearanceEntry({required this.engine});

  final SoftphoneEngine engine;

  @override
  double get height => 104;

  @override
  bool represents(String? value) => false;

  @override
  State<_AppearanceEntry> createState() => _AppearanceEntryState();
}

class _AppearanceEntryState extends State<_AppearanceEntry> {
  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final current = widget.engine.themeMode;
    Widget option(ThemeMode mode, IconData icon, String label) {
      final on = current == mode;
      return Expanded(
        child: Material(
          color: on ? scheme.primaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(10),
          child: InkWell(
            borderRadius: BorderRadius.circular(10),
            onTap: () {
              widget.engine.setThemeMode(mode);
              Navigator.of(context).pop();
            },
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Icon(icon, size: 20, color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant),
                const SizedBox(height: 4),
                Text(label,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: on ? FontWeight.w600 : FontWeight.w500,
                      color: on ? scheme.onPrimaryContainer : scheme.onSurfaceVariant,
                    )),
              ]),
            ),
          ),
        ),
      );
    }

    return SizedBox(
      width: 252,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text('APPEARANCE',
              style: TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: scheme.onSurfaceVariant)),
          const SizedBox(height: 8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerHigh,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(children: [
              option(ThemeMode.system, Icons.desktop_windows_outlined, 'System'),
              const SizedBox(width: 4),
              option(ThemeMode.light, Icons.light_mode_outlined, 'Light'),
              const SizedBox(width: 4),
              option(ThemeMode.dark, Icons.dark_mode_outlined, 'Dark'),
            ]),
          ),
        ]),
      ),
    );
  }
}
