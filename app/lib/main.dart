import 'dart:async';
import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'core/android_background.dart';
import 'core/app_log.dart';
import 'core/contact_book.dart';
import 'core/avetti_answer.dart';
import 'core/call_alerts.dart';
import 'core/softphone_engine.dart';
import 'screens/home_screen.dart';
import 'screens/sign_in_screen.dart';
import 'theme/brand.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final log = AppLog.instance;
  await log.init();
  log.add('=== Avetti Talk 0.1.0 starting on ${Platform.operatingSystem} '
      '${Platform.operatingSystemVersion} (${Platform.localeName}) ===');

  // Capture Dart/Flutter errors into the log as well.
  FlutterError.onError = (details) {
    log.add('FLUTTER ERROR: ${details.exceptionAsString()}\n${details.stack}');
    FlutterError.presentError(details);
  };
  PlatformDispatcher.instance.onError = (error, stack) {
    log.add('UNCAUGHT ERROR: $error\n$stack');
    return true;
  };

  // Show the native (C) libraries on Flutter's license page too.
  LicenseRegistry.addLicense(() async* {
    final text = await rootBundle.loadString('assets/THIRD_PARTY_NOTICES.md');
    yield LicenseEntryWithLineBreaks(
        ['baresip', 'libre', 'Opus', 'OpenSSL'], text);
  });

  // Microphone permission (macOS/Windows prompt via the OS on first use).
  // (iOS asks by itself the first time the microphone is used.)
  if (Platform.isAndroid) {
    final mic = await Permission.microphone.request();
    log.add('Microphone permission: $mic');
  }
  // Android 13+: allowed to show the incoming-call notification
  if (Platform.isAndroid) {
    final n = await Permission.notification.request();
    log.add('Notification permission: $n');
  }

  // Avetti Answer sign-in: nothing but the sign-in screen until the server
  // accepts the API key. SIP only starts once signed in.
  final auth = AvettiAuth();
  await auth.load();

  final contacts = ContactBook();
  await contacts.load();

  final engine = SoftphoneEngine()..callerLookup = auth.lookupCall;
  await engine.loadAppearance();
  // Android: stay reachable in the background, reconnect on network change
  background = AndroidBackground(onNetworkChanged: engine.networkChanged);
  if (auth.signedIn) {
    await engine.start();
    unawaited(auth.recheck());
    unawaited(background!.start());
  }

  // ring/notify about incoming calls while the app is in the background
  callAlerts = CallAlerts(engine);
  await callAlerts!.init();

  runApp(MultiProvider(
    providers: [
      ChangeNotifierProvider.value(value: engine),
      ChangeNotifierProvider.value(value: auth),
      ChangeNotifierProvider.value(value: contacts),
    ],
    child: const SoftphoneApp(),
  ));
}

class SoftphoneApp extends StatefulWidget {
  const SoftphoneApp({super.key});

  @override
  State<SoftphoneApp> createState() => _SoftphoneAppState();
}

CallAlerts? callAlerts;
AndroidBackground? background;

class _SoftphoneAppState extends State<SoftphoneApp> with WidgetsBindingObserver {
  late final AvettiAuth _auth;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _auth = context.read<AvettiAuth>()..addListener(_authChanged);
  }

  @override
  void dispose() {
    _auth.removeListener(_authChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Start SIP after signing in; stop it after signing out.
  void _authChanged() {
    final engine = context.read<SoftphoneEngine>();
    if (_auth.signedIn && !engine.running) {
      engine.start();
      background?.start();
    } else if (!_auth.signedIn && engine.running) {
      AppLog.instance.add('Stopping SIP after sign-out');
      engine.shutdown();
      background?.stop();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    callAlerts?.setForeground(state == AppLifecycleState.resumed);
    if (state == AppLifecycleState.resumed) _auth.recheck();
    if (state == AppLifecycleState.detached) {
      context.read<SoftphoneEngine>().shutdown();
      background?.stop();
    }
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Avetti Talk',
      debugShowCheckedModeBanner: false,
      theme: Brand.light(),
      darkTheme: Brand.dark(),
      themeMode: context.watch<SoftphoneEngine>().themeMode,
      home: context.watch<AvettiAuth>().signedIn ? const HomeScreen() : const SignInScreen(),
    );
  }
}
