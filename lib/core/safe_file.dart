import 'dart:io';

import 'package:path/path.dart' as p;

import 'app_log.dart';
import 'app_paths.dart';

/// File operations that never leave the user without their original file.
class SafeFile {
  SafeFile._();

  /// Temp output path next to [original] (same volume, so the final swap is a
  /// cheap rename). The extension is preserved so tools pick the right muxer.
  static String siblingTemp(String original, String tag) {
    final dir = p.dirname(original);
    final base = p.basenameWithoutExtension(original);
    final ext = p.extension(original);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    return p.join(dir, '.$base.mymeta-$tag-$stamp$ext');
  }

  /// Replaces [original] with [replacement] so that at every instant one
  /// complete copy of the file exists on disk:
  ///
  /// 1. `original`    → `original.mymeta-old`   (rename, instant)
  /// 2. `replacement` → `original`              (rename, instant)
  /// 3. delete `original.mymeta-old`
  ///
  /// If step 2 fails, step 1 is reversed. Throws [FileSystemException] when the
  /// swap could not be completed; the original is then untouched.
  static void replace(String original, String replacement) {
    final parked = '$original.mymeta-old';
    if (File(parked).existsSync()) File(parked).deleteSync();

    File(original).renameSync(parked);
    try {
      File(replacement).renameSync(original);
    } catch (e) {
      try {
        File(parked).renameSync(original);
      } catch (restoreError) {
        AppLog.error(
            'CRITICAL: could not restore $original — your file is safe at '
            '$parked',
            restoreError);
      }
      rethrow;
    }
    try {
      File(parked).deleteSync();
    } catch (e) {
      AppLog.warn('could not delete leftover $parked: $e');
    }
  }

  /// Copies [original] into `UserData/Backups/<date>/` and returns the copy's
  /// path. Used by the opt-in "Keep backup before modifying" setting.
  static Future<String> backup(String original) async {
    final day = DateTime.now().toIso8601String().substring(0, 10);
    final dir = AppPaths.ensure(p.join(AppPaths.backups, day));
    var target = p.join(dir, p.basename(original));
    var n = 2;
    while (File(target).existsSync()) {
      target = p.join(dir,
          '${p.basenameWithoutExtension(original)} ($n)${p.extension(original)}');
      n++;
    }
    await File(original).copy(target);
    return target;
  }

  static void deleteQuietly(String? path) {
    if (path == null) return;
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (e) {
      AppLog.warn('could not delete temp file $path: $e');
    }
  }
}
