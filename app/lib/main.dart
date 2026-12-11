import 'dart:io';
import 'dart:ui' show PlatformDispatcher;

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';

import 'core/app_log.dart';
import 'core/softphone_engine.dart';
import 'screens/home_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final log = AppLog.instance;
  await log.init();
  log.add('=== Avetti SIP 0.1.0 starting on ${Platform.operatingSystem} '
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
  if (Platform.isAndroid || Platform.isIOS) {
    final mic = await Permission.microphone.request();
    log.add('Microphone permission: $mic');
  }

  final engine = SoftphoneEngine();
  await engine.start();

  runApp(ChangeNotifierProvider.value(value: engine, child: const SoftphoneApp()));
}

class SoftphoneApp extends StatefulWidget {
  const SoftphoneApp({super.key});

  @override
  State<SoftphoneApp> createState() => _SoftphoneAppState();
}

class _SoftphoneAppState extends State<SoftphoneApp> with WidgetsBindingObserver {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.detached) {
      context.read<SoftphoneEngine>().shutdown();
    }
  }

  @override
  Widget build(BuildContext context) {
    const seed = Color(0xFF2D529F); // Avetti blue
    return MaterialApp(
      title: 'Avetti SIP',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(colorSchemeSeed: seed, useMaterial3: true),
      darkTheme: ThemeData(
          colorSchemeSeed: seed, brightness: Brightness.dark, useMaterial3: true),
      home: const HomeScreen(),
    );
  }
}
