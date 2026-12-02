import '../app_log.dart';
import '../media_probe.dart';
import '../safe_file.dart';
import '../tool_runner.dart';
import 'embed_models.dart';
import 'output_check.dart';

/// Fallback writer for MKV and MP4 using FFmpeg stream copy (no re-encode).
///
/// Safety rules, each learned from a real bug report:
/// * `-map 0` always — without it FFmpeg keeps one stream per type and drops
///   extra audio, subtitles and fonts (#13, #15, #17).
/// * Cover metadata targets ONLY the new attachment (`-metadata:s:t:<n>`).
///   Plain `-metadata:s:t` relabels every font as `image/jpeg` (#17).
/// * Values are passed as plain process arguments — no escaping. The old
///   `\:` escaping ended up literally in titles ("S01E05\: Pilot").
/// * Output is written to a temp file, verified with ffprobe (stream counts,
///   attachment types, duration) and only then swapped in atomically.
/// * If the cover is what breaks the file, retry without it and report
///   "cover skipped" instead of failing or damaging the file.
class FfmpegWriter {
  FfmpegWriter._();

  static Future<EmbedResult> write(EmbedJob job, ToolSet tools) async {
    final ffmpeg = tools.ffmpeg;
    if (ffmpeg == null) {
      return const EmbedResult(EmbedStatus.failed, 'FFmpeg not installed');
    }
    final ffprobe = tools.ffprobe;
    if (ffprobe == null) {
      return const EmbedResult(EmbedStatus.failed,
          'ffprobe not found — it is needed to verify FFmpeg output',
          method: 'FFmpeg');
    }
    final before = await MediaProbe.probe(ffprobe, job.filePath);
    if (before == null) {
      return const EmbedResult(
          EmbedStatus.failed, 'ffprobe cannot read this file',
          method: 'FFmpeg');
    }

    final attempts = <_Attempt>[
      if (job.hasCover) const _Attempt(withCover: true),
      if (job.hasCover && job.isMp4)
        const _Attempt(withCover: true, dropData: true),
      if (job.embedFields) const _Attempt(withCover: false),
      if (job.embedFields && job.isMp4)
        const _Attempt(withCover: false, dropData: true),
    ];
    if (attempts.isEmpty) {
      return const EmbedResult(EmbedStatus.skipped, 'Nothing to write');
    }

    String lastProblem = 'unknown error';
    for (final a in attempts) {
      final temp = SafeFile.siblingTemp(job.filePath, 'ff');
      try {
        final plan = _buildArgs(job, before, a, temp);
        final r = await ToolRunner.run(ffmpeg, plan.args);
        if (!r.ok) {
          lastProblem = 'FFmpeg ${r.failureReason}';
          continue;
        }
        final problem = await OutputCheck.problem(
          tools: tools,
          original: job.filePath,
          output: temp,
          before: before,
          expectedImages: plan.expectedImages,
          allowDataLoss: a.dropData,
        );
        if (problem != null) {
          lastProblem = problem;
          AppLog.warn('FFmpeg attempt rejected ($a): $problem');
          continue;
        }
        SafeFile.replace(job.filePath, temp);
        if (a.dropData) {
          AppLog.warn('FFmpeg: data tracks (e.g. timecode) were not kept');
        }
        if (job.hasCover && !a.withCover) {
          // Full FFmpeg output is already in the log; keep the UI short.
          AppLog.warn('cover skipped for ${job.filePath}: $lastProblem');
          return const EmbedResult(EmbedStatus.coverSkipped,
              'Metadata written; cover skipped (the image could not be '
              'embedded safely — details in the log)',
              method: 'FFmpeg');
        }
        return const EmbedResult(EmbedStatus.success, 'Metadata written',
            method: 'FFmpeg');
      } catch (e) {
        lastProblem = '$e';
      } finally {
        SafeFile.deleteQuietly(temp);
      }
    }
    return EmbedResult(EmbedStatus.failed, lastProblem, method: 'FFmpeg');
  }

  static _ArgPlan _buildArgs(
      EmbedJob job, MediaInfo before, _Attempt a, String temp) {
    final args = <String>['-y', '-v', 'error', '-i', job.filePath];
    final cover = a.withCover ? job.coverPath : null;

    // Covers being replaced: MP4 keeps only one; MKV removes "cover*" images
    // (or all images when the user asked for it).
    final removed = cover == null
        ? const <ProbeStream>[]
        : before.imageStreams.where((s) {
            if (job.isMp4 || job.removeAllImages) return true;
            return (s.fileName ?? '').toLowerCase().contains('cover');
          }).toList();
    final keptImages = before.images - removed.length;

    if (job.isMp4 && cover != null) args.addAll(['-i', cover]);

    args.addAll(['-map', '0']);
    for (final s in removed) {
      args.addAll(['-map', '-0:${s.index}']);
    }
    if (a.dropData) args.addAll(['-map', '-0:d']);

    if (job.isMp4 && cover != null) args.addAll(['-map', '1']);
    args.addAll(['-c', 'copy']);

    if (job.isMp4 && cover != null) {
      // Output video index of the new cover = video-type streams kept from
      // input (real video + kept covers, which MP4 never keeps).
      final keptVideoType = before.streams
          .where((s) => s.codecType == 'video')
          .where((s) => !removed.any((r) => r.index == s.index))
          .length;
      args.addAll(['-disposition:v:$keptVideoType', 'attached_pic']);
    }

    if (job.embedFields) args.addAll(_metadataArgs(job));

    if (job.isMkv && cover != null) {
      // New attachment's index among output attachment-type streams = the
      // attachment streams kept from input (fonts etc.; image attachments are
      // demuxed as video streams and don't count).
      final keptAttachments = before.streams
          .where((s) => s.codecType == 'attachment')
          .where((s) => !removed.any((r) => r.index == s.index))
          .length;
      args.addAll([
        '-attach', cover,
        '-metadata:s:t:$keptAttachments', 'mimetype=${CoverImage.mimeType(cover)}',
        '-metadata:s:t:$keptAttachments', 'filename=${CoverImage.fileName(cover)}',
      ]);
    }

    args.add(temp);
    return _ArgPlan(args, cover == null ? before.images : keptImages + 1);
  }

  static List<String> _metadataArgs(EmbedJob job) {
    final m = job.metadata;
    final args = <String>[];
    void meta(String key, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        args.addAll(['-metadata', '$key=${value.trim()}']);
      }
    }

    meta('title', m.containerTitle);
    if (m.containerTitle.isNotEmpty) {
      args.addAll(['-metadata:s:v:0', 'title=${m.containerTitle}']);
    }
    final genres = m.genres.isEmpty ? null : m.genres.join(', ');

    if (job.isMkv) {
      // Same tag names mkvpropedit writes, so both paths read back identically.
      if (m.year != null) meta('DATE_RELEASED', '${m.year}');
      meta('DESCRIPTION', m.description);
      meta('SYNOPSIS', m.description);
      meta('GENRE', genres);
      meta('DIRECTOR', m.director);
      if (m.actors.isNotEmpty) meta('ACTOR', m.actors.join(', '));
      if (m.rating != null) meta('RATING', m.rating!.toStringAsFixed(1));
      meta('LAW_RATING', m.contentRating);
      if (m.isEpisode) {
        meta('CONTENT_TYPE', 'TV Show');
        meta('SEASON/PART_NUMBER', '${m.season}');
        meta('EPISODE/PART_NUMBER', '${m.episode}');
        meta('EPISODE/TITLE', m.episodeTitle);
      } else {
        meta('CONTENT_TYPE', 'Movie');
      }
    } else {
      // MP4 keys the mov muxer maps to standard iTunes atoms.
      if (m.year != null) meta('date', '${m.year}');
      meta('description', m.description);
      meta('synopsis', m.description);
      meta('comment', m.description);
      meta('genre', genres);
      meta('artist', m.director);
      if (m.isEpisode) {
        meta('media_type', '10');
        meta('show', m.title);
        meta('season_number', '${m.season}');
        meta('episode_sort', '${m.episode}');
        meta('episode_id', m.episodeTitle);
      } else {
        meta('media_type', '9');
      }
    }
    return args;
  }
}

class _Attempt {
  final bool withCover;
  final bool dropData;
  const _Attempt({required this.withCover, this.dropData = false});
  @override
  String toString() => 'cover=$withCover dropData=$dropData';
}

class _ArgPlan {
  final List<String> args;
  final int expectedImages;
  const _ArgPlan(this.args, this.expectedImages);
}
