import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_paths.dart';

/// Minimal rotating file logger.
///
/// Every line also goes to stdout so `flutter run` keeps working as before.
/// The log lives in `UserData/logs/mymeta.log`; when it grows past
/// [maxBytes] it is rotated to `mymeta.1.log` … `mymeta.<keep>.log`.
///
/// `main()` calls [enableFile] and routes Flutter's `debugPrint` through
/// [debug], so existing diagnostics end up in the file without changes.
class AppLog {
  AppLog._();

  static const int maxBytes = 2 * 1024 * 1024;
  static const int keep = 3;

  static IOSink? _sink;
  static int _written = 0;
  static bool _failed = false;
  static bool _fileEnabled = false;

  /// Start writing to `UserData/logs/mymeta.log`. Called once from `main()`;
  /// until then (and in tests) lines only go to stdout.
  static void enableFile() => _fileEnabled = true;

  static String get logFile => p.join(AppPaths.logs, 'mymeta.log');

  static void info(String message) => _write('INFO ', message);
  static void warn(String message) => _write('WARN ', message);
  static void error(String message, [Object? error, StackTrace? stack]) {
    final buffer = StringBuffer(message);
    if (error != null) buffer.write(': $error');
    if (stack != null) buffer.write('\n$stack');
    _write('ERROR', buffer.toString());
  }

  /// Raw line from `debugPrint`; level is inferred from the emoji prefixes
  /// used throughout the existing code.
  static void debug(String message) {
    final level = message.contains('❌')
        ? 'ERROR'
        : (message.contains('⚠') ? 'WARN ' : 'DEBUG');
    _write(level, message);
  }

  static void _write(String level, String message) {
    final line = '${DateTime.now().toIso8601String()} $level $message';
    // ignore: avoid_print
    print(line);
    if (!_fileEnabled || _failed) return;
    try {
      _sink ??= _open();
      _sink!.writeln(line);
      _written += line.length + 1;
      if (_written > maxBytes) _rotate();
    } catch (_) {
      // Logging must never take the app down; give up on the file quietly.
      _failed = true;
    }
  }

  static IOSink _open() {
    AppPaths.ensure(AppPaths.logs);
    final file = File(logFile);
    _written = file.existsSync() ? file.lengthSync() : 0;
    if (_written > maxBytes) {
      _rotateFiles();
      _written = 0;
    }
    return file.openWrite(mode: FileMode.append);
  }

  static void _rotate() {
    final sink = _sink;
    _sink = null;
    sink?.close();
    _rotateFiles();
    _written = 0;
  }

  static void _rotateFiles() {
    for (var i = keep - 1; i >= 1; i--) {
      final from = File(p.join(AppPaths.logs, 'mymeta.$i.log'));
      if (from.existsSync()) {
        from.renameSync(p.join(AppPaths.logs, 'mymeta.${i + 1}.log'));
      }
    }
    final current = File(logFile);
    if (current.existsSync()) {
      current.renameSync(p.join(AppPaths.logs, 'mymeta.1.log'));
    }
  }

  /// Close the file (tests use this before deleting their temp folder).
  static Future<void> close() async {
    final sink = _sink;
    _sink = null;
    _fileEnabled = false;
    try {
      await sink?.close();
    } catch (_) {}
  }

  static Future<void> flush() async {
    try {
      await _sink?.flush();
    } catch (_) {}
  }
}
