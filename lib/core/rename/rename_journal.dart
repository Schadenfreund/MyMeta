import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_log.dart';
import '../app_paths.dart';
import 'rename_executor.dart';
import 'rename_planner.dart';

class JournalEntry {
  final String from;
  final String to;
  const JournalEntry(this.from, this.to);

  Map<String, String> toJson() => {'from': from, 'to': to};
  static JournalEntry fromJson(Map<String, dynamic> j) =>
      JournalEntry(j['from'] as String, j['to'] as String);
}

/// Persists the last rename batch in `UserData/rename_journal.json` so Undo
/// keeps working after MyMeta is closed and reopened.
///
/// Undo covers renames only — embedded metadata is not reverted.
class RenameJournal {
  final String path;
  RenameJournal([String? path]) : path = path ?? AppPaths.renameJournal;

  bool get hasEntries => load().isNotEmpty;

  List<JournalEntry> load() {
    try {
      final f = File(path);
      if (!f.existsSync()) return const [];
      final data = jsonDecode(f.readAsStringSync()) as Map<String, dynamic>;
      return (data['renames'] as List)
          .map((e) => JournalEntry.fromJson(e as Map<String, dynamic>))
          .toList();
    } catch (e) {
      AppLog.warn('rename journal unreadable, ignoring: $e');
      return const [];
    }
  }

  /// Records the successful renames from [outcomes]. Writes atomically
  /// (temp file + rename) so a crash can't leave a half-written journal.
  void record(List<RenameOutcome> outcomes) {
    final renames = outcomes
        .where((o) => o.renamed)
        .map((o) => JournalEntry(o.source, o.finalPath).toJson())
        .toList();
    if (renames.isEmpty) return;
    AppPaths.ensure(p.dirname(path));
    final tmp = '$path.tmp';
    File(tmp).writeAsStringSync(
        const JsonEncoder.withIndent('  ').convert({
          'created': DateTime.now().toIso8601String(),
          'renames': renames,
        }),
        flush: true);
    File(tmp).renameSync(path);
  }

  void clear() {
    try {
      final f = File(path);
      if (f.existsSync()) f.deleteSync();
    } catch (e) {
      AppLog.warn('could not clear rename journal: $e');
    }
  }

  /// Moves every file from the last batch back to its original name.
  ///
  /// Uses the same planner/executor as a normal rename, so if the original
  /// name has been taken in the meantime the file gets a " (2)" suffix instead
  /// of overwriting anything. Files that no longer exist are reported.
  List<RenameOutcome> undo({RenameExecutor executor = const RenameExecutor()}) {
    final entries = load();
    if (entries.isEmpty) return const [];
    final plan = RenamePlanner.plan([
      for (final e in entries) RenameRequest(e.to, p.basename(e.from)),
    ]);
    final outcomes = executor.execute(plan);
    clear();
    return outcomes;
  }
}
