import 'dart:io';

import 'package:path/path.dart' as p;

/// Single source of truth for every folder MyMeta writes to.
///
/// MyMeta is portable: all user data lives in `UserData/` next to the
/// executable, so the whole app folder can be moved or copied to a USB stick.
///
/// ```
/// <app folder>/
///   MyMeta.exe
///   UserData/
///     settings.json
///     rename_journal.json   last rename batch, used by Undo
///     tools/                downloaded FFmpeg / MKVToolNix / AtomicParsley
///     Cache/                temporary covers, tag XML (safe to delete)
///     CachedPosters/        resized posters
///     Backups/              optional "keep backup before modifying" copies
///     logs/                 mymeta.log (+ rotated mymeta.1.log …)
/// ```
class AppPaths {
  AppPaths._();

  static String? _rootOverride;

  /// Point every path at [root] instead of the executable folder.
  /// Used by tests; pass `null` to restore the default.
  static void overrideRoot(String? root) => _rootOverride = root;

  /// Folder that contains MyMeta.exe (or the test override).
  static String get appDir =>
      _rootOverride ?? p.dirname(Platform.resolvedExecutable);

  static String get userData => p.join(appDir, 'UserData');
  static String get settingsFile => p.join(userData, 'settings.json');
  static String get renameJournal => p.join(userData, 'rename_journal.json');
  static String get tools => p.join(userData, 'tools');
  static String get cache => p.join(userData, 'Cache');
  static String get cachedPosters => p.join(userData, 'CachedPosters');
  static String get backups => p.join(userData, 'Backups');
  static String get logs => p.join(userData, 'logs');

  /// Returns [path] after making sure the directory exists.
  static String ensure(String path) {
    final dir = Directory(path);
    if (!dir.existsSync()) dir.createSync(recursive: true);
    return path;
  }

  /// Unique file path inside [Cache] — never collides between concurrent jobs.
  static String tempFile(String prefix, String extension) {
    ensure(cache);
    final stamp = DateTime.now().microsecondsSinceEpoch;
    final ext = extension.startsWith('.') ? extension : '.$extension';
    return p.join(cache, '${prefix}_${stamp}_${_counter++}$ext');
  }

  static int _counter = 0;

  /// Checks that `UserData/` can be created and written to.
  ///
  /// Returns `null` when everything is fine, otherwise a user-facing message.
  /// A portable app inside `C:\Program Files` (or on a read-only share) is the
  /// usual cause.
  static String? checkWritable() {
    try {
      ensure(userData);
      final probe = File(p.join(userData, '.write_test'));
      probe.writeAsStringSync('ok', flush: true);
      probe.deleteSync();
      return null;
    } catch (e) {
      return 'MyMeta cannot write to its data folder:\n$userData\n\n'
          'MyMeta is portable and keeps its settings, tools and logs next to '
          'MyMeta.exe. Move the MyMeta folder to a location you can write to '
          '(for example Documents or D:\\Tools) and start it again.\n\n'
          'Details: $e';
    }
  }
}
