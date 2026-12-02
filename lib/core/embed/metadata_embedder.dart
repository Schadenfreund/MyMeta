import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_log.dart';
import '../media_probe.dart';
import '../safe_file.dart';
import 'embed_models.dart';
import 'ffmpeg_writer.dart';
import 'mkv_writer.dart';
import 'mp4_writer.dart';

/// Entry point for writing metadata and cover art into a media file.
///
/// * MKV: mkvpropedit (in place, fast) → FFmpeg fallback
/// * MP4/M4V: AtomicParsley (temp + verify + swap) → FFmpeg fallback
///
/// Always returns an [EmbedResult]; never throws. On failure the original
/// file is unchanged.
class MetadataEmbedder {
  MetadataEmbedder._();

  static const supportedExtensions = {'.mkv', '.mp4', '.m4v'};

  static Future<EmbedResult> embed(EmbedJob job, ToolSet tools) async {
    final name = p.basename(job.filePath);
    AppLog.info('embed: $name (fields=${job.embedFields}, '
        'cover=${job.hasCover})');
    try {
      final result = await _embed(job, tools);
      final log = result.ok ? AppLog.info : AppLog.warn;
      log('embed result for $name: $result');
      return result;
    } catch (e, st) {
      AppLog.error('embed crashed for $name', e, st);
      return EmbedResult(EmbedStatus.failed, 'Unexpected error: $e');
    }
  }

  static Future<EmbedResult> _embed(EmbedJob job, ToolSet tools) async {
    if (!File(job.filePath).existsSync()) {
      return const EmbedResult(EmbedStatus.failed, 'File not found');
    }
    if (!supportedExtensions.contains(job.extension)) {
      return EmbedResult(EmbedStatus.skipped,
          'Info can only be saved in MKV and MP4 files (this is ${job.extension})');
    }
    if (!job.embedFields && !job.hasCover) {
      return const EmbedResult(EmbedStatus.skipped, 'Nothing to write');
    }

    final before = tools.ffprobe == null
        ? null
        : await MediaProbe.probe(tools.ffprobe!, job.filePath);

    String? backupPath;
    if (job.keepBackup) {
      try {
        backupPath = await SafeFile.backup(job.filePath);
        AppLog.info('backup: $backupPath');
      } catch (e) {
        // The user asked for a backup; don't modify the file without one.
        return EmbedResult(EmbedStatus.failed, 'Could not create backup: $e');
      }
    }

    final (EmbedResult, bool) attempt;
    if (job.isMkv) {
      attempt = await _mkvInPlace(job, tools, before);
    } else {
      attempt = (await Mp4Writer.write(job, tools, before: before), true);
    }
    final (primary, mayFallBack) = attempt;
    if (primary.ok) return primary.withBackup(backupPath);
    if (!mayFallBack) return primary.withBackup(backupPath);

    AppLog.warn('${primary.method ?? "primary tool"} failed '
        '(${primary.message}); falling back to FFmpeg');
    final fallback = await FfmpegWriter.write(job, tools);
    if (fallback.ok) return fallback.withBackup(backupPath);

    final why = primary.method == null
        ? fallback.message
        : '${primary.message}; FFmpeg: ${fallback.message}';
    return EmbedResult(EmbedStatus.failed, why,
            method: fallback.method ?? primary.method)
        .withBackup(backupPath);
  }

  /// mkvpropedit edits in place, so the check happens afterwards. A problem
  /// here is reported loudly (and is why "Keep backup" exists); mkvpropedit
  /// does not touch track data, so this is a safety net, not a routine path.
  ///
  /// Returns the result and whether falling back to FFmpeg is allowed: once
  /// mkvpropedit has modified the file and something looks wrong, running
  /// FFmpeg on top would only make it worse.
  static Future<(EmbedResult, bool)> _mkvInPlace(
      EmbedJob job, ToolSet tools, MediaInfo? before) async {
    final r = await MkvWriter.write(job, tools);
    if (!r.ok || before == null || tools.ffprobe == null) return (r, true);
    final after = await MediaProbe.probe(tools.ffprobe!, job.filePath);
    if (after == null) {
      return (
        const EmbedResult(EmbedStatus.failed,
            'File is unreadable after mkvpropedit — restore it from a backup',
            method: 'mkvpropedit'),
        false,
      );
    }
    final loss = before.lossIn(after);
    if (loss != null) {
      AppLog.error('mkvpropedit changed streams: $loss');
      return (
        EmbedResult(EmbedStatus.failed,
            'mkvpropedit changed the file\'s streams ($loss)',
            method: 'mkvpropedit'),
        false,
      );
    }
    return (r, true);
  }
}
