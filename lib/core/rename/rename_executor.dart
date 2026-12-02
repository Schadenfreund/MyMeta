import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_log.dart';
import 'rename_planner.dart';

/// File-system seam so tests can inject failures.
abstract class FileOps {
  bool exists(String path);
  void rename(String from, String to);
}

class RealFileOps implements FileOps {
  const RealFileOps();
  @override
  bool exists(String path) => File(path).existsSync();
  @override
  void rename(String from, String to) => File(from).renameSync(to);
}

class RenameOutcome {
  final String source;

  /// Where the file is now. Equal to [source] when nothing changed or the
  /// rename failed and was rolled back.
  final String finalPath;
  final bool renamed;
  final bool suffixed;
  final String? error;

  const RenameOutcome({
    required this.source,
    required this.finalPath,
    this.renamed = false,
    this.suffixed = false,
    this.error,
  });

  bool get failed => error != null;
}

/// Executes a [RenamePlanner] plan in two phases:
///
/// 1. every moving file → a unique temporary name in its own folder
/// 2. every temporary name → its final target
///
/// This makes swaps and chains (A→B, B→C) safe. Each file is handled on its
/// own: if one file is locked (open in a player), only that file is reported
/// as failed and put back; the rest of the batch continues.
///
/// Dart's `File.rename` silently replaces an existing target on Windows, so
/// every move checks the target first and never overwrites.
class RenameExecutor {
  final FileOps fs;
  const RenameExecutor({this.fs = const RealFileOps()});

  List<RenameOutcome> execute(List<RenameEntry> plan) {
    final outcomes = List<RenameOutcome?>.filled(plan.length, null);
    final temps = <int, String>{};
    final stamp = DateTime.now().microsecondsSinceEpoch;

    // Phase 1: park movers under temp names.
    for (var i = 0; i < plan.length; i++) {
      final e = plan[i];
      switch (e.action) {
        case RenameAction.unchanged:
          outcomes[i] = RenameOutcome(source: e.source, finalPath: e.source);
          continue;
        case RenameAction.missing:
          outcomes[i] = RenameOutcome(
              source: e.source,
              finalPath: e.source,
              error: 'File not found');
          continue;
        case RenameAction.rename:
          break;
      }
      final temp = p.join(p.dirname(e.source),
          '.mymeta-rename-$stamp-$i${p.extension(e.source)}');
      try {
        fs.rename(e.source, temp);
        temps[i] = temp;
      } catch (err) {
        AppLog.warn('rename: cannot move ${e.source}: $err');
        outcomes[i] = RenameOutcome(
            source: e.source,
            finalPath: e.source,
            error: _friendly(err));
      }
    }

    // Phase 2: temp → final target.
    for (final i in temps.keys) {
      final e = plan[i];
      final temp = temps[i]!;
      var target = e.target;
      var suffixed = e.suffixed;
      // Something may have appeared at the target since planning (another
      // program, or a file in this batch that failed to move away).
      var n = 2;
      while (fs.exists(target)) {
        target = RenamePlanner.withSuffix(e.target, n++);
        suffixed = true;
      }
      try {
        fs.rename(temp, target);
        AppLog.info('renamed: ${e.source} → $target');
        outcomes[i] = RenameOutcome(
            source: e.source,
            finalPath: target,
            renamed: true,
            suffixed: suffixed);
      } catch (err) {
        AppLog.warn('rename: cannot move to $target: $err');
        outcomes[i] = _restore(e.source, temp, err);
      }
    }

    return outcomes.cast<RenameOutcome>();
  }

  RenameOutcome _restore(String source, String temp, Object err) {
    var at = temp;
    if (!fs.exists(source)) {
      try {
        fs.rename(temp, source);
        at = source;
      } catch (restoreErr) {
        AppLog.error('rename: could not restore $source, file is at $temp',
            restoreErr);
      }
    }
    return RenameOutcome(
      source: source,
      finalPath: at,
      error: at == source
          ? _friendly(err)
          : '${_friendly(err)} — file kept as ${p.basename(temp)}',
    );
  }

  static String _friendly(Object err) {
    if (err is FileSystemException) {
      final code = err.osError?.errorCode;
      if (code == 32 || code == 33) {
        return 'File is in use by another program';
      }
      if (code == 5) return 'Access denied';
      return err.osError?.message.trim() ?? err.message;
    }
    return err.toString();
  }
}
