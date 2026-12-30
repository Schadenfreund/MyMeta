import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'app_log.dart';

/// Outcome of one external tool invocation.
class ToolResult {
  final int exitCode;
  /// Raw output, for tools that write a picture to stdout.
  final Uint8List? stdoutBytes;
  final String? _stdout;
  String get stdout =>
      _stdout ??
      (stdoutBytes == null
          ? ''
          : const Utf8Decoder(allowMalformed: true).convert(stdoutBytes!));
  final String stderr;
  final bool timedOut;
  final Object? startError;

  const ToolResult({
    required this.exitCode,
    String? stdout,
    this.stdoutBytes,
    this.stderr = '',
    this.timedOut = false,
    this.startError,
  }) : _stdout = stdout;

  bool get ok => exitCode == 0 && !timedOut && startError == null;

  /// One-line reason suitable for logs and the UI.
  String get failureReason {
    if (startError != null) return 'could not start: $startError';
    if (timedOut) return 'timed out';
    final err = stderr.trim().isNotEmpty ? stderr.trim() : stdout.trim();
    var firstLines = err.split('\n').take(2).map((l) => l.trim()).join(' | ');
    if (firstLines.length > 200) firstLines = '${firstLines.substring(0, 199)}…';
    return 'exit code $exitCode${firstLines.isEmpty ? '' : ': $firstLines'}';
  }
}

/// Runs external CLI tools (ffmpeg, mkvpropedit, AtomicParsley…) with a
/// timeout, captured output and logging. Never throws.
///
/// A hung tool is killed after [timeout] so one bad file can't freeze a batch.
class ToolRunner {
  ToolRunner._();

  /// Long enough for FFmpeg to remux a large file on a slow USB disk.
  static const Duration defaultTimeout = Duration(minutes: 30);

  /// For quick probes (ffprobe, mkvmerge --identify).
  static const Duration probeTimeout = Duration(minutes: 1);

  /// Reading or resizing a cover picture.
  static const Duration imageTimeout = Duration(minutes: 2);

  static Future<ToolResult> run(
    String executable,
    List<String> args, {
    Duration timeout = defaultTimeout,
    String? workingDirectory,
    bool logCommand = true,
  }) async {
    if (logCommand) AppLog.info('run: $executable ${_quote(args)}');
    final Process process;
    try {
      process = await Process.start(
        executable,
        args,
        workingDirectory: workingDirectory,
        runInShell: false,
      );
    } catch (e) {
      AppLog.error('could not start $executable', e);
      return ToolResult(exitCode: -1, startError: e);
    }

    final collected = BytesBuilder(copy: false);
    final stdoutFuture = process.stdout.forEach(collected.add);
    final stderrFuture =
        process.stderr.transform(_decoder).join();
    // stdin is not used by any tool we call; close it so nothing waits on it.
    unawaited(process.stdin.close().catchError((_) {}));

    var timedOut = false;
    final exitCode = await process.exitCode.timeout(timeout, onTimeout: () {
      timedOut = true;
      process.kill(ProcessSignal.sigkill);
      return -1;
    });

    await stdoutFuture.timeout(const Duration(seconds: 5), onTimeout: () {});
    final err = await stderrFuture.timeout(const Duration(seconds: 5),
        onTimeout: () => '');

    final result = ToolResult(
      exitCode: exitCode,
      stdoutBytes: collected.takeBytes(),
      stderr: err,
      timedOut: timedOut,
    );
    if (timedOut) {
      AppLog.error('$executable timed out after ${timeout.inSeconds}s');
    } else if (exitCode != 0 && logCommand) {
      AppLog.warn('$executable exited ${result.failureReason}');
    }
    return result;
  }

  // Tools print filenames in mixed encodings; never fail on a bad byte.
  static const _decoder = Utf8Decoder(allowMalformed: true);

  static String _quote(List<String> args) =>
      args.map((a) => a.contains(' ') ? '"$a"' : a).join(' ');
}
