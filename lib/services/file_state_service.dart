import 'dart:async';
import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter/material.dart';
import 'package:path/path.dart' as p;

import '../backend/core_backend.dart';
import '../backend/match_result.dart';
import '../backend/media_record.dart';
import '../constants/app_constants.dart';
import '../core/app_log.dart';
import '../core/app_paths.dart';
import '../core/embed/embed_models.dart';
import '../core/embed/metadata_embedder.dart';
import '../core/rename/rename_executor.dart';
import '../core/rename/rename_journal.dart';
import '../core/rename/rename_planner.dart';
import '../core/safe_file.dart';
import '../utils/http_client.dart';
import 'poster_cache_service.dart';
import 'settings_service.dart';
import 'tool_resolver.dart';

/// Holds the file list and runs the match / apply / undo workflows.
///
/// `_inputFiles[i]` and `_matchResults[i]` describe the same file. While an
/// Apply is running, removals are refused so indices stay stable.
class FileStateService with ChangeNotifier {
  final List<MediaRecord> _inputFiles = [];
  final List<MatchResult> _matchResults = [];

  bool _isLoading = false;
  bool _isAddingFiles = false;
  int _applyProgress = 0;
  int _applyTotal = 0;

  final RenameJournal _journal;
  late bool _canUndo = _journalHasEntries();

  /// How many files are processed at the same time during Apply.
  static const int parallelJobs = 3;

  FileStateService({RenameJournal? journal})
      : _journal = journal ?? RenameJournal();

  List<MediaRecord> get inputFiles => _inputFiles;
  List<MatchResult> get matchResults => _matchResults;
  bool get isLoading => _isLoading;
  bool get isAddingFiles => _isAddingFiles;

  /// True when the last rename batch can be undone (persists across restarts).
  bool get canUndo => _canUndo;
  int get applyProgress => _applyProgress;
  int get applyTotal => _applyTotal;

  bool _journalHasEntries() {
    try {
      return _journal.hasEntries;
    } catch (_) {
      return false;
    }
  }

  /// Sanitize filename by removing/replacing invalid Windows characters.
  /// Colons become " - " (preserves readability for titles like "Show: Subtitle").
  String _sanitizeFilename(String filename) {
    return filename
        .replaceAll(':', ' - ')
        .replaceAll(FileConfig.invalidFilenameChars, '')
        .replaceAll(FileConfig.multipleSpaces, ' ')
        .trim();
  }

  /// Prepare a cover image for embedding by walking the priority chain:
  ///   1. In-memory `coverBytes` already on the [MatchResult].
  ///   2. Locally cached, resized poster from [PosterCacheService]. Also
  ///      updates `cachedPosterPath` on the result.
  ///   3. Direct download of `posterUrl`.
  ///   4. Local file referenced by `posterUrl` (user picked an image).
  ///
  /// [tempPath] is a unique scratch path for this job. Returns the path to a
  /// usable cover file, or `null` when no cover could be prepared (metadata
  /// is still embedded without artwork).
  Future<String?> _prepareCoverPath(int index, String tempPath) async {
    final match = _matchResults[index];

    if (match.coverBytes != null && match.coverBytes!.isNotEmpty) {
      try {
        await File(tempPath).writeAsBytes(match.coverBytes!, flush: true);
        return tempPath;
      } catch (e) {
        AppLog.warn('could not write cover bytes: $e');
      }
    }

    final posterUrl = match.posterUrl;
    if (posterUrl == null || posterUrl.isEmpty) return null;

    if (posterUrl.startsWith('http')) {
      final cachedPath = await PosterCacheService.downloadAndCachePoster(
        posterUrl: posterUrl,
        title: match.title ?? 'unknown',
        year: match.year,
        mediaType: match.season != null ? 'tv' : 'movie',
        season: match.season,
      );
      if (cachedPath != null && File(cachedPath).existsSync()) {
        _matchResults[index] = match.copyWith(cachedPosterPath: cachedPath);
        return cachedPath;
      }
      final bytes = await ApiClient.getImageBytes(posterUrl);
      if (bytes != null && bytes.length > 1000) {
        await File(tempPath).writeAsBytes(bytes, flush: true);
        return tempPath;
      }
      return null;
    }

    if (File(posterUrl).existsSync()) {
      await File(posterUrl).copy(tempPath);
      return tempPath;
    }
    return null;
  }

  // Manual Override Support
  void updateManualMatch(int index, MatchResult result) {
    if (index >= 0 && index < _inputFiles.length) {
      while (_matchResults.length <= index) {
        _matchResults.add(MatchResult(newName: ""));
      }
      _matchResults[index] = result;
      notifyListeners();
    }
  }

  /// Make an applied file pending again so metadata can be re-applied. The
  /// record moves to the file's current location so Apply uses the right path.
  void resetRenamedStatus(int index) {
    if (index >= 0 && index < _inputFiles.length) {
      _inputFiles[index] = MediaRecord(_inputFiles[index].currentPath);
      notifyListeners();
    }
  }

  Future<void> matchFiles(SettingsService settings) async {
    if (_inputFiles.isEmpty) return;

    if (!settings.hasAnyMetadataKey) {
      debugPrint('⚠️ No API keys configured for batch matching');
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      List<MatchResult> results = await CoreBackend.matchTitles(
        _inputFiles,
        seriesFormat: settings.seriesFormat,
        movieFormat: settings.movieFormat,
        tmdbApiKey: settings.tmdbApiKey,
        omdbApiKey: settings.omdbApiKey,
        anidbClientId: settings.anidbClientId,
        metadataSource: settings.metadataSource,
        useSeasonPoster: settings.useSeasonPoster,
        episodeDigits: settings.episodeDigits,
        seasonDigits: settings.seasonDigits,
      );

      _matchResults.clear();
      _matchResults.addAll(results);
    } catch (e) {
      debugPrint("Error matching: $e");
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // Match a single file by index
  Future<void> matchSingleFile(
    int index,
    SettingsService settings, {
    String? overrideTitle,
    int? overrideSeason,
    int? overrideEpisode,
    String? overrideSource,
  }) async {
    if (index < 0 || index >= _inputFiles.length) return;

    if (!settings.hasAnyMetadataKey) {
      debugPrint('⚠️ No API keys configured for metadata search');
      return;
    }

    _isLoading = true;
    notifyListeners();

    try {
      final originalFile = _inputFiles[index];

      final MediaRecord fileToMatch;
      if (overrideTitle != null || overrideSeason != null || overrideEpisode != null) {
        debugPrint(
            '🔄 Using overridden values for search: Title="${overrideTitle ?? originalFile.title}" S${overrideSeason ?? originalFile.season}E${overrideEpisode ?? originalFile.episode}');
        fileToMatch = MediaRecord.withOverrides(
          originalFile.fullFilePath,
          title: overrideTitle,
          season: overrideSeason,
          episode: overrideEpisode,
        );
      } else {
        fileToMatch = originalFile;
      }

      List<MatchResult> results = await CoreBackend.matchTitles(
        [fileToMatch],
        seriesFormat: settings.seriesFormat,
        movieFormat: settings.movieFormat,
        tmdbApiKey: settings.tmdbApiKey,
        omdbApiKey: settings.omdbApiKey,
        anidbClientId: settings.anidbClientId,
        metadataSource: overrideSource ?? settings.metadataSource,
        useSeasonPoster: settings.useSeasonPoster,
        episodeDigits: settings.episodeDigits,
        seasonDigits: settings.seasonDigits,
      );

      if (results.isNotEmpty && index < _inputFiles.length) {
        while (_matchResults.length <= index) {
          _matchResults.add(MatchResult(newName: ""));
        }

        MatchResult result = results.first;

        // Download cover immediately if posterUrl is available
        if (result.posterUrl != null &&
            result.posterUrl!.isNotEmpty &&
            result.posterUrl!.startsWith('http')) {
          debugPrint("📥 Downloading cover for: ${result.title}");
          final bytes = await ApiClient.getImageBytes(result.posterUrl!);
          if (bytes != null && bytes.isNotEmpty) {
            result = result.copyWith(coverBytes: bytes);
            debugPrint("✅ Cover downloaded (${bytes.length} bytes)");
          }
        }

        _matchResults[index] = result;
      }
    } catch (e) {
      debugPrint("Error matching single file: $e");
    } finally {
      _isLoading = false;
      notifyListeners();
    }
  }

  // ---------------------------------------------------------------------------
  // Apply (rename + cover + metadata)
  // ---------------------------------------------------------------------------

  /// Apply rename/cover/metadata to every file that hasn't been applied yet.
  Future<ApplySummary> renameFiles({SettingsService? settings}) {
    final pending = [
      for (var i = 0; i < _inputFiles.length; i++)
        if (!_inputFiles[i].isRenamed) i,
    ];
    return _apply(pending, settings);
  }

  /// Apply a single file. Returns true when it was applied (possibly with
  /// notes such as "cover skipped").
  Future<bool> renameSingleFile(int index, {SettingsService? settings}) async {
    if (index < 0 || index >= _inputFiles.length) return false;
    if (_inputFiles[index].isRenamed) return true;
    final summary = await _apply([index], settings);
    return summary.failed == 0 && summary.skipped == 0;
  }

  /// The shared Apply pipeline:
  ///  1. decide which files can be processed (matched, have a name)
  ///  2. rename them all safely (collision-free, never overwrites, journaled)
  ///  3. write cover + metadata, [parallelJobs] files at a time
  ///  4. record a per-file [ApplyOutcome] for the UI
  Future<ApplySummary> _apply(List<int> indices, SettingsService? settings) async {
    final summary = ApplySummary();
    if (indices.isEmpty || _isLoading) return summary;

    _isLoading = true;
    _applyProgress = 0;
    _applyTotal = indices.length;
    notifyListeners();

    final doRename = settings?.doRename ?? true;
    final doCover = settings?.doCover ?? true;
    final doEmbedFields = settings?.doEmbedFields ?? true;

    try {
      // 1. Eligibility.
      final work = <int>[];
      final names = <int, String>{};
      for (final i in indices) {
        final match = i < _matchResults.length ? _matchResults[i] : null;
        final hasMatch = match != null &&
            ((match.title?.trim().isNotEmpty ?? false) ||
                match.newName.trim().isNotEmpty);
        if (!hasMatch) {
          _finish(i, summary, const ApplyOutcome(ApplyStatus.skipped,
              'No metadata yet — search for this file first'));
          continue;
        }
        if (doRename) {
          final name = _targetName(match.newName, _inputFiles[i].currentPath);
          if (name == null) {
            _finish(i, summary, const ApplyOutcome(ApplyStatus.skipped,
                'No new file name — check the naming format'));
            continue;
          }
          names[i] = name;
        }
        work.add(i);
      }

      // 2. Rename, all at once so collisions inside the batch are resolved.
      final paths = <int, String>{};
      final notes = <int, List<String>>{};
      if (doRename && work.isNotEmpty) {
        final plan = RenamePlanner.plan([
          for (final i in work)
            RenameRequest(_inputFiles[i].currentPath, names[i]!),
        ]);
        final outcomes = const RenameExecutor().execute(plan);
        try {
          _journal.record(outcomes);
          if (outcomes.any((o) => o.renamed)) _canUndo = true;
        } catch (e) {
          AppLog.warn('could not save undo journal: $e');
        }
        for (var k = 0; k < work.length; k++) {
          final i = work[k];
          final o = outcomes[k];
          if (o.failed) {
            _finish(i, summary,
                ApplyOutcome(ApplyStatus.failed, 'Rename failed: ${o.error}'));
            continue;
          }
          paths[i] = o.finalPath;
          _matchResults[i].newName = p.basename(o.finalPath);
          if (o.suffixed) {
            (notes[i] ??= []).add(
                'Name already taken — saved as "${p.basename(o.finalPath)}"');
          }
        }
      } else {
        for (final i in work) {
          paths[i] = _inputFiles[i].currentPath;
        }
      }

      // 3. Embed.
      final queue = paths.keys.toList();
      if (!doCover && !doEmbedFields) {
        for (final i in queue) {
          _finish(i, summary, _outcomeFor(null, notes[i], renamed: doRename),
              path: paths[i]);
        }
      } else if (queue.isNotEmpty) {
        final tools = await ToolResolver.resolveToolSet(settings: settings);
        var next = 0;
        Future<void> worker() async {
          while (next < queue.length) {
            final i = queue[next++];
            final path = paths[i]!;
            String? tempCover;
            try {
              String? coverPath;
              if (doCover) {
                tempCover = AppPaths.tempFile('cover', '.img');
                coverPath = await _prepareCoverPath(i, tempCover);
                if (coverPath == null) (notes[i] ??= []).add('No cover available');
              }
              final result = await MetadataEmbedder.embed(
                EmbedJob(
                  filePath: path,
                  coverPath: coverPath,
                  metadata: EmbedMetadata.fromMatch(
                    _matchResults[i],
                    seasonDigits: settings?.seasonDigits ?? 2,
                    episodeDigits: settings?.episodeDigits ?? 2,
                  ),
                  embedFields: doEmbedFields,
                  removeAllImages: settings?.removeAllCoversBeforeEmbed ?? false,
                  keepBackup: settings?.keepBackupBeforeModify ?? false,
                ),
                tools,
              );
              final saved = doEmbedFields
                  ? (coverPath != null ? 'Info and cover saved' : 'Info saved')
                  : 'Cover saved';
              _finish(
                  i,
                  summary,
                  _outcomeFor(result, notes[i],
                      renamed: doRename, saved: saved),
                  path: path, embedFailed: result.status == EmbedStatus.failed);
            } catch (e, st) {
              AppLog.error('apply failed for $path', e, st);
              _finish(
                  i,
                  summary,
                  const ApplyOutcome(ApplyStatus.failed,
                      'Not changed — your file was left untouched'),
                  path: path, embedFailed: true);
            } finally {
              SafeFile.deleteQuietly(tempCover);
            }
          }
        }

        await Future.wait(List.generate(parallelJobs, (_) => worker()));
      }
    } catch (e, st) {
      AppLog.error('apply crashed', e, st);
    } finally {
      _isLoading = false;
      _applyProgress = 0;
      _applyTotal = 0;
      notifyListeners();
    }
    AppLog.info('apply finished: ${summary.describe()}');
    await AppLog.flush();
    return summary;
  }

  /// Final file name for [newName]: sanitized, with the source file's
  /// extension added when missing. Returns null if nothing usable is left.
  String? _targetName(String newName, String sourcePath) {
    var name = _sanitizeFilename(newName);
    final ext = p.extension(sourcePath);
    if (ext.isNotEmpty && !name.toLowerCase().endsWith(ext.toLowerCase())) {
      name = '$name$ext';
    }
    final stem = name.substring(0, name.length - ext.length).trim();
    if (stem.isEmpty || stem == '.' || stem == '..') return null;
    return name;
  }

  ApplyOutcome _outcomeFor(EmbedResult? r, List<String>? notes,
      {required bool renamed, String saved = 'Info saved'}) {
    // UI messages are short and plain; the tool used and any technical
    // output are already in the log (MetadataEmbedder logs every result).
    final hasNotes = notes != null && notes.isNotEmpty;
    final extra = hasNotes ? ' · ${notes.join(' · ')}' : '';
    final okStatus = hasNotes ? ApplyStatus.warning : ApplyStatus.done;
    final prefix = renamed ? 'Renamed · ' : '';
    if (r == null) {
      return ApplyOutcome(
          okStatus, '${renamed ? 'Renamed' : 'Nothing selected to change'}$extra');
    }
    switch (r.status) {
      case EmbedStatus.success:
        return ApplyOutcome(okStatus, '$prefix$saved$extra');
      case EmbedStatus.coverSkipped:
        return ApplyOutcome(ApplyStatus.warning,
            '${prefix}Info saved without cover — the picture couldn\'t be added safely$extra');
      case EmbedStatus.skipped:
        return ApplyOutcome(ApplyStatus.warning, '$prefix${r.message}$extra');
      case EmbedStatus.failed:
        return ApplyOutcome(ApplyStatus.failed,
            '${renamed ? 'Renamed, but info not saved' : 'Not changed'} — ${_failureReason(r.message)}');
    }
  }

  /// Turns a technical failure into something the user can act on.
  static String _failureReason(String technical) {
    final t = technical.toLowerCase();
    if (t.contains('not installed') ||
        t.contains('ffprobe not found') ||
        t.contains('could not start')) {
      return 'a required tool is missing (Settings › Tools)';
    }
    if (t.contains('file not found')) return 'the file was moved or deleted';
    if (t.contains('backup')) return 'the backup copy couldn\'t be created (disk full?)';
    if (t.contains('in use') || t.contains('being used')) {
      return 'the file is open in another program';
    }
    if (t.contains('cannot read') || t.contains('unreadable')) {
      return 'the file couldn\'t be read';
    }
    return 'your file was left untouched';
  }

  /// Stores the outcome and the file's current location.
  ///
  /// When embedding failed the record is moved to [path] but left pending, so
  /// the user can fix the cause and press Apply again.
  void _finish(int i, ApplySummary summary, ApplyOutcome outcome,
      {String? path, bool embedFailed = false}) {
    if (i >= _inputFiles.length) return;
    if (path != null && embedFailed) {
      _inputFiles[i] = MediaRecord(path)..outcome = outcome;
    } else {
      if (path != null) _inputFiles[i].renamedPath = path;
      _inputFiles[i].outcome = outcome;
    }
    summary.add(
        outcome.status, i < _matchResults.length ? _matchResults[i].type : null);
    _applyProgress++;
    notifyListeners();
  }

  void clearRenamedFiles() {
    if (_isLoading) return;
    for (int i = _inputFiles.length - 1; i >= 0; i--) {
      if (_inputFiles[i].isRenamed) {
        _inputFiles.removeAt(i);
        if (i < _matchResults.length) _matchResults.removeAt(i);
      }
    }
    notifyListeners();
  }

  /// Undo the last rename batch (also after a restart). Written metadata is
  /// not reverted. A file whose original name has been taken in the meantime
  /// gets a " (2)" suffix instead of overwriting anything.
  ({int restored, int failed}) undo() {
    if (_isLoading) return (restored: 0, failed: 0);
    final outcomes = _journal.undo();
    _canUndo = false;
    var restored = 0, failed = 0;
    for (final o in outcomes) {
      if (!o.renamed) {
        failed++;
        continue;
      }
      restored++;
      final i = _inputFiles.indexWhere((r) => p.equals(r.currentPath, o.source));
      if (i >= 0) _inputFiles[i] = MediaRecord(o.finalPath);
    }
    notifyListeners();
    return (restored: restored, failed: failed);
  }

  // ---------------------------------------------------------------------------
  // Adding files
  // ---------------------------------------------------------------------------

  /// Recursively lists video files inside a directory.
  List<String> _listVideoFiles(String dirPath) {
    try {
      return Directory(dirPath)
          .listSync(recursive: true)
          .whereType<File>()
          .where((f) => FileConfig.isVideoFile(f.path))
          .map((f) => f.path)
          .toList()
        ..sort();
    } catch (e) {
      debugPrint("⚠️  Failed to scan directory '$dirPath': $e");
      return [];
    }
  }

  Future<void> addFiles(List<XFile> files, {SettingsService? settings}) async {
    if (_isLoading) return;
    _isAddingFiles = true;
    notifyListeners();

    // Expand any dropped directories to their contained video files
    final expanded = <XFile>[];
    for (final file in files) {
      if (FileSystemEntity.isDirectorySync(file.path)) {
        final found = _listVideoFiles(file.path);
        expanded.addAll(found.map((f) => XFile(f)));
        debugPrint(
            "📂 Expanded '${p.basename(file.path)}': ${found.length} video file(s)");
      } else {
        expanded.add(file);
      }
    }

    int filesWithMetadata = 0;
    int filesAdded = 0;

    debugPrint("\n📁 Adding ${expanded.length} files...");

    try {
      for (var file in expanded) {
        final exists =
            _inputFiles.any((f) => p.equals(f.currentPath, file.path));
        if (exists) {
          debugPrint("  ⊘ Skipped (duplicate): ${p.basename(file.path)}");
          continue;
        }

        // Keep both lists the same length at every step.
        _inputFiles.add(MediaRecord(file.path));
        _matchResults.add(MatchResult(newName: ""));
        filesAdded++;
        debugPrint("  Processing: ${p.basename(file.path)}");

        try {
          final existing =
              await CoreBackend.readMetadata(file.path, settings: settings);
          if (existing != null) {
            _matchResults[_inputFiles.length - 1] = existing;
            filesWithMetadata++;
            debugPrint("    ✓ Metadata found: ${existing.title}");
          } else {
            debugPrint("    ✗ No metadata found");
          }
        } catch (e) {
          debugPrint("    ❌ Error reading metadata: $e");
        }
      }

      debugPrint(
          "📊 Summary: Added $filesAdded files, $filesWithMetadata with metadata\n");

      _lastAddResult = {
        'added': filesAdded,
        'withMetadata': filesWithMetadata,
      };
    } finally {
      _isAddingFiles = false;
      notifyListeners();
    }
  }

  Map<String, int>? _lastAddResult;
  Map<String, int>? get lastAddResult => _lastAddResult;

  void clearLastAddResult() {
    _lastAddResult = null;
  }

  /// Extract covers in background for all files that don't have them yet
  Future<void> extractCoversInBackground({SettingsService? settings}) async {
    debugPrint("\n🖼️  Starting background cover extraction...");

    for (int i = 0; i < _inputFiles.length; i++) {
      if (i >= _matchResults.length) break;
      final match = _matchResults[i];
      final record = _inputFiles[i];
      if (match.coverBytes != null || record.isRenamed) continue;

      try {
        final String filePath = record.currentPath;
        debugPrint("  Extracting cover for: ${p.basename(filePath)}");

        final coverBytes =
            await CoreBackend.extractCover(filePath, settings: settings);

        // The list may have changed while we were extracting.
        if (coverBytes != null &&
            i < _inputFiles.length &&
            identical(_inputFiles[i], record) &&
            identical(_matchResults[i], match)) {
          _matchResults[i] = match.copyWith(coverBytes: coverBytes);
          notifyListeners();
          debugPrint("    ✅ Cover extracted");
        } else if (coverBytes == null) {
          debugPrint("    ⚠️  No cover found");
        }
      } catch (e) {
        debugPrint("    ❌ Error extracting cover: $e");
      }
    }

    debugPrint("🖼️  Background cover extraction complete\n");
  }

  void setMatchResults(List<MatchResult> results) {
    _matchResults.clear();
    _matchResults.addAll(results);
    notifyListeners();
  }

  void clearAll() {
    if (_isLoading) return;
    _inputFiles.clear();
    _matchResults.clear();
    ApiClient.clearCache();
    notifyListeners();
  }

  void removeFileAt(int index) {
    if (_isLoading) return; // indices must stay stable while applying
    if (index < _inputFiles.length) {
      _inputFiles.removeAt(index);
      if (index < _matchResults.length) _matchResults.removeAt(index);
      notifyListeners();
    }
  }
}

/// Counts from one Apply run, used for the summary message and statistics.
class ApplySummary {
  int done = 0;
  int warnings = 0;
  int failed = 0;
  int skipped = 0;
  int episodesApplied = 0;
  int moviesApplied = 0;

  int get total => done + warnings + failed + skipped;
  int get succeeded => done + warnings;

  void add(ApplyStatus status, String? type) {
    switch (status) {
      case ApplyStatus.done:
        done++;
      case ApplyStatus.warning:
        warnings++;
      case ApplyStatus.failed:
        failed++;
      case ApplyStatus.skipped:
        skipped++;
    }
    if (status == ApplyStatus.done || status == ApplyStatus.warning) {
      if (type == 'episode') episodesApplied++;
      if (type == 'movie') moviesApplied++;
    }
  }

  String describe() {
    final parts = <String>[
      if (succeeded > 0) '$succeeded applied',
      if (warnings > 0) '$warnings with notes',
      if (failed > 0) '$failed failed',
      if (skipped > 0) '$skipped skipped',
    ];
    return parts.isEmpty ? 'Nothing to apply' : parts.join(', ');
  }
}
