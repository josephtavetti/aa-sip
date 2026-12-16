// dart:ffi bindings for core/include/sp_core.h.
//
// Keep this file in sync with sp_core.h. Every function here is a thin,
// synchronous call into the native core; the core serializes the work onto
// its own SIP thread, so calls return within milliseconds.

import 'dart:ffi';
import 'dart:io';

import 'package:ffi/ffi.dart';

typedef SpEventCallbackNative = Void Function(Pointer<Utf8> json);

/// Loads the native library for the current platform.
DynamicLibrary _openCore() {
  if (Platform.isAndroid) return DynamicLibrary.open('libsoftphone_core.so');
  if (Platform.isWindows) return DynamicLibrary.open('softphone_core.dll');
  if (Platform.isIOS) {
    // Embedded dynamic framework (scripts/build_core.sh ios).
    return DynamicLibrary.open('SoftphoneCore.framework/SoftphoneCore');
  }
  if (Platform.isMacOS) {
    // Bundled in Softphone.app/Contents/Frameworks (see build workflow).
    final exe = File(Platform.resolvedExecutable); // .../Contents/MacOS/app
    final bundled = '${exe.parent.parent.path}/Frameworks/libsoftphone_core.dylib';
    return DynamicLibrary.open(
        File(bundled).existsSync() ? bundled : 'libsoftphone_core.dylib');
  }
  // Linux (developer builds)
  return DynamicLibrary.open('libsoftphone_core.so');
}

class SpBindings {
  SpBindings._(DynamicLibrary lib)
      : version = lib.lookupFunction<Pointer<Utf8> Function(),
            Pointer<Utf8> Function()>('sp_version'),
        defaultConfig = lib.lookupFunction<Pointer<Utf8> Function(),
            Pointer<Utf8> Function()>('sp_default_config'),
        freeString = lib.lookupFunction<Void Function(Pointer<Utf8>),
            void Function(Pointer<Utf8>)>('sp_free_string'),
        start = lib.lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>,
                Pointer<NativeFunction<SpEventCallbackNative>>),
            int Function(Pointer<Utf8>, Pointer<Utf8>,
                Pointer<NativeFunction<SpEventCallbackNative>>)>('sp_start'),
        stop = lib.lookupFunction<Void Function(), void Function()>('sp_stop'),
        accountAdd = lib.lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size),
            int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>,
                int)>('sp_account_add'),
        accountRemove = _str1(lib, 'sp_account_remove'),
        accountRegister = _str1(lib, 'sp_account_register'),
        accountUnregister = _str1(lib, 'sp_account_unregister'),
        accountIsRegistered = _str1(lib, 'sp_account_is_registered'),
        call = lib.lookupFunction<
            Int32 Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, Size),
            int Function(
                Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int)>('sp_call'),
        answer = _str1(lib, 'sp_answer'),
        hangup = _strInt(lib, 'sp_hangup'),
        hold = _strInt(lib, 'sp_hold'),
        mute = _strInt(lib, 'sp_mute'),
        dtmf = lib.lookupFunction<Int32 Function(Pointer<Utf8>, Int8),
            int Function(Pointer<Utf8>, int)>('sp_dtmf'),
        transfer = _str2(lib, 'sp_transfer'),
        transferAttended = _str2(lib, 'sp_transfer_attended'),
        setDnd = _int1(lib, 'sp_set_dnd'),
        setSipTrace = _int1(lib, 'sp_set_sip_trace'),
        networkChanged = lib.lookupFunction<Int32 Function(), int Function()>('sp_network_changed');

  static SpBindings? _instance;
  static SpBindings get instance => _instance ??= SpBindings._(_openCore());

  final Pointer<Utf8> Function() version;
  final Pointer<Utf8> Function() defaultConfig;
  final void Function(Pointer<Utf8>) freeString;
  final int Function(Pointer<Utf8>, Pointer<Utf8>,
      Pointer<NativeFunction<SpEventCallbackNative>>) start;
  final int Function() networkChanged;
  final void Function() stop;
  final int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int)
      accountAdd;
  final int Function(Pointer<Utf8>) accountRemove;
  final int Function(Pointer<Utf8>) accountRegister;
  final int Function(Pointer<Utf8>) accountUnregister;
  final int Function(Pointer<Utf8>) accountIsRegistered;
  final int Function(Pointer<Utf8>, Pointer<Utf8>, Pointer<Utf8>, int) call;
  final int Function(Pointer<Utf8>) answer;
  final int Function(Pointer<Utf8>, int) hangup;
  final int Function(Pointer<Utf8>, int) hold;
  final int Function(Pointer<Utf8>, int) mute;
  final int Function(Pointer<Utf8>, int) dtmf;
  final int Function(Pointer<Utf8>, Pointer<Utf8>) transfer;
  final int Function(Pointer<Utf8>, Pointer<Utf8>) transferAttended;
  final int Function(int) setDnd;
  final int Function(int) setSipTrace;

  static int Function(Pointer<Utf8>) _str1(DynamicLibrary l, String n) =>
      l.lookupFunction<Int32 Function(Pointer<Utf8>),
          int Function(Pointer<Utf8>)>(n);

  static int Function(Pointer<Utf8>, Pointer<Utf8>) _str2(
          DynamicLibrary l, String n) =>
      l.lookupFunction<Int32 Function(Pointer<Utf8>, Pointer<Utf8>),
          int Function(Pointer<Utf8>, Pointer<Utf8>)>(n);

  static int Function(Pointer<Utf8>, int) _strInt(
          DynamicLibrary l, String n) =>
      l.lookupFunction<Int32 Function(Pointer<Utf8>, Int32),
          int Function(Pointer<Utf8>, int)>(n);

  static int Function(int) _int1(DynamicLibrary l, String n) =>
      l.lookupFunction<Int32 Function(Int32), int Function(int)>(n);
}

/// Thrown when a core call returns a non-zero errno-style code.
class SpException implements Exception {
  SpException(this.op, this.code);
  final String op;
  final int code;

  String get reason => switch (code) {
        2 => 'not found',
        11 => 'core not running',
        12 => 'out of memory',
        22 => 'invalid argument',
        114 || 37 || 56 => 'already running',
        _ => 'error $code',
      };

  @override
  String toString() => '$op failed: $reason';
}
