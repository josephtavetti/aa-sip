import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

/// App-wide diagnostic log: SIP messages, engine events, user actions and
/// errors. Kept in memory for the log screen AND written line-by-line to a
/// file (flushed every line, so it survives a crash). The previous session's
/// file is kept as softphone.previous.log.
///
/// Never log passwords. SIP digest auth only sends a one-way hash, so SIP
/// messages themselves are safe to log.
class AppLog {
  AppLog._();
  static final AppLog instance = AppLog._();

  static const _maxLines = 3000;
  static const _maxFileBytes = 2 * 1024 * 1024;

  final List<String> lines = [];
  final ValueNotifier<int> version = ValueNotifier(0);

  File? _file;
  int _fileBytes = 0;

  String? get filePath => _file?.path;
  String? get previousFilePath =>
      _file == null ? null : '${_file!.parent.path}/softphone.previous.log';

  /// Opens the log file; call once at startup before anything is logged.
  Future<void> init() async {
    try {
      final dir = Directory('${(await getApplicationSupportDirectory()).path}/logs');
      await dir.create(recursive: true);
      final current = File('${dir.path}/softphone.log');
      final previous = File('${dir.path}/softphone.previous.log');
      if (current.existsSync()) {
        if (previous.existsSync()) previous.deleteSync();
        current.renameSync(previous.path);
      }
      _file = File('${dir.path}/softphone.log');
      _fileBytes = 0;
    } catch (e) {
      add('log file unavailable: $e');
    }
  }

  void add(String message) {
    final t = DateTime.now();
    String two(int n) => n.toString().padLeft(2, '0');
    final ts = '${t.year}-${two(t.month)}-${two(t.day)} '
        '${two(t.hour)}:${two(t.minute)}:${two(t.second)}.'
        '${t.millisecond.toString().padLeft(3, '0')}';
    final line = '$ts  ${message.trimRight()}';

    lines.add(line);
    if (lines.length > _maxLines) lines.removeRange(0, lines.length - _maxLines);
    version.value++;

    final f = _file;
    if (f != null) {
      try {
        f.writeAsStringSync('$line\n', mode: FileMode.append, flush: true);
        _fileBytes += line.length + 1;
        if (_fileBytes > _maxFileBytes) _rotate();
      } catch (_) {/* never let logging break the app */}
    }
    if (kDebugMode) debugPrint(line);
  }

  void _rotate() {
    final f = _file;
    if (f == null) return;
    try {
      final prev = File(previousFilePath!);
      if (prev.existsSync()) prev.deleteSync();
      f.renameSync(prev.path);
      _fileBytes = 0;
    } catch (_) {}
  }

  /// Everything in memory, oldest first (for Copy).
  String dump() => lines.join('\n');

  void clear() {
    lines.clear();
    version.value++;
  }
}
