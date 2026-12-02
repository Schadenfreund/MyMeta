import 'dart:io';

import 'package:path/path.dart' as p;

/// What the user asked for: give [source] the file name [desiredName]
/// (in the same folder).
class RenameRequest {
  final String source;
  final String desiredName;
  const RenameRequest(this.source, this.desiredName);
}

enum RenameAction {
  /// File will be renamed to [RenameEntry.target].
  rename,

  /// Source already has the desired name — nothing to do.
  unchanged,

  /// Source file does not exist; nothing will be touched.
  missing,
}

class RenameEntry {
  final String source;
  final String target;
  final RenameAction action;

  /// True when [target] got a " (2)"-style suffix because the desired name
  /// was already taken on disk or by another file in the same batch.
  final bool suffixed;

  const RenameEntry(this.source, this.target, this.action,
      {this.suffixed = false});

  String get targetName => p.basename(target);
}

/// Decides final target paths for a batch of renames *before* anything is
/// touched, so that no file is ever overwritten.
///
/// Rules:
/// * A target that already exists on disk (and is not itself being moved away
///   in this batch) gets " (2)", " (3)" … appended before the extension.
/// * Two files in the batch that want the same name: the first keeps it, the
///   next ones get suffixes.
/// * Swaps (A→B, B→A) are allowed; the executor moves through temp names.
/// * On Windows, names are compared case-insensitively ("Movie.mkv" and
///   "movie.mkv" are the same file). A case-only rename is allowed.
class RenamePlanner {
  RenamePlanner._();

  static List<RenameEntry> plan(
    List<RenameRequest> requests, {
    bool Function(String path)? exists,
    bool? caseInsensitive,
  }) {
    final fileExists = exists ?? (String path) => File(path).existsSync();
    final ci = caseInsensitive ?? Platform.isWindows;
    String key(String path) => ci ? p.normalize(path).toLowerCase() : p.normalize(path);

    final entries = List<RenameEntry?>.filled(requests.length, null);
    final claimed = <String>{};
    final vacated = <String>{};

    // Pass 1: classify. Files that keep their name claim it first, so no
    // other file in the batch can take it.
    for (var i = 0; i < requests.length; i++) {
      final r = requests[i];
      if (!fileExists(r.source)) {
        entries[i] = RenameEntry(r.source, r.source, RenameAction.missing);
        continue;
      }
      final target = p.join(p.dirname(r.source), r.desiredName);
      if (target == r.source) {
        entries[i] = RenameEntry(r.source, r.source, RenameAction.unchanged);
        claimed.add(key(r.source));
      } else {
        vacated.add(key(r.source));
      }
    }

    // Pass 2: assign targets to the files that move.
    for (var i = 0; i < requests.length; i++) {
      if (entries[i] != null) continue;
      final r = requests[i];
      final desired = p.join(p.dirname(r.source), r.desiredName);

      bool taken(String candidate) {
        final k = key(candidate);
        if (claimed.contains(k)) return true;
        // Case-only rename of this very file: the "existing" file is itself.
        if (k == key(r.source)) return false;
        // Occupied on disk, unless that file moves away in this batch.
        return fileExists(candidate) && !vacated.contains(k);
      }

      var candidate = desired;
      var n = 2;
      while (taken(candidate)) {
        candidate = withSuffix(desired, n++);
      }
      claimed.add(key(candidate));
      entries[i] = RenameEntry(r.source, candidate, RenameAction.rename,
          suffixed: candidate != desired);
    }

    return entries.cast<RenameEntry>();
  }

  /// `C:\x\Movie (2019).mkv` + 2 → `C:\x\Movie (2019) (2).mkv`
  static String withSuffix(String path, int n) {
    final ext = p.extension(path);
    final base = p.basenameWithoutExtension(path);
    return p.join(p.dirname(path), '$base ($n)$ext');
  }
}
