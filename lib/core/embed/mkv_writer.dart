import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

import '../app_log.dart';
import '../app_paths.dart';
import '../safe_file.dart';
import '../tool_runner.dart';
import 'embed_models.dart';

/// Writes MKV metadata in place with mkvpropedit (fast — no remux).
///
/// Old-cover removal, tags, segment title and the new cover are all applied
/// in ONE mkvpropedit call so the Seekhead is rebuilt once (separate calls
/// left MediaInfo unable to find the tags until a second apply — issue #9).
class MkvWriter {
  MkvWriter._();

  static Future<EmbedResult> write(EmbedJob job, ToolSet tools) async {
    final mkvpropedit = tools.mkvpropedit;
    if (mkvpropedit == null) {
      return const EmbedResult(EmbedStatus.failed, 'mkvpropedit not installed');
    }

    final args = <String>[job.filePath];
    String? xmlPath;

    if (job.hasCover) {
      args.addAll(await _coverDeleteArgs(job, tools));
    }

    if (job.embedFields) {
      final xml = buildTagsXml(job.metadata);
      if (xml != null) {
        xmlPath = AppPaths.tempFile('tags', '.xml');
        await File(xmlPath).writeAsString(xml);
        args.addAll(['--tags', 'all:$xmlPath']);
      }
      final title = job.metadata.containerTitle;
      if (title.isNotEmpty) {
        args.addAll(['--edit', 'info', '--set', 'title=$title']);
        args.addAll(['--edit', 'track:v1', '--set', 'name=$title']);
      }
    }

    if (job.hasCover) {
      args.addAll([
        '--attachment-name', CoverImage.fileName(job.coverPath!),
        '--attachment-mime-type', CoverImage.mimeType(job.coverPath!),
        '--add-attachment', job.coverPath!,
      ]);
    }

    if (args.length == 1) {
      return const EmbedResult(EmbedStatus.skipped, 'Nothing to write');
    }

    final r = await ToolRunner.run(mkvpropedit, args);
    SafeFile.deleteQuietly(xmlPath);

    // mkvpropedit exit codes: 0 = success, 1 = success with warnings,
    // 2 = error. Treating 1 as failure used to push files into the slower
    // FFmpeg fallback for no reason.
    if (r.exitCode == 0 || (r.exitCode == 1 && !r.timedOut)) {
      if (r.exitCode == 1) {
        AppLog.warn('mkvpropedit warnings: ${r.stdout.trim()}');
      }
      return const EmbedResult(EmbedStatus.success, 'Metadata written',
          method: 'mkvpropedit');
    }
    return EmbedResult(EmbedStatus.failed, 'mkvpropedit ${r.failureReason}',
        method: 'mkvpropedit');
  }

  /// `--delete-attachment <id>` pairs for existing covers. Uses mkvmerge's
  /// JSON identify output. Fonts and other non-image attachments are never
  /// selected.
  static Future<List<String>> _coverDeleteArgs(
      EmbedJob job, ToolSet tools) async {
    final mkvmerge = tools.mkvmerge ??
        (tools.mkvpropedit == null
            ? null
            : p.join(p.dirname(tools.mkvpropedit!),
                Platform.isWindows ? 'mkvmerge.exe' : 'mkvmerge'));
    if (mkvmerge == null || !File(mkvmerge).existsSync()) return const [];

    final r = await ToolRunner.run(
      mkvmerge,
      ['--identification-format', 'json', '--identify', job.filePath],
      timeout: ToolRunner.probeTimeout,
      logCommand: false,
    );
    // mkvmerge --identify also uses exit code 1 for warnings.
    if (r.exitCode > 1 || r.timedOut) return const [];
    return selectCoverAttachments(r.stdout, removeAllImages: job.removeAllImages)
        .expand((id) => ['--delete-attachment', '$id'])
        .toList();
  }

  /// Picks attachment IDs to delete from `mkvmerge -J` output.
  static List<int> selectCoverAttachments(String identifyJson,
      {required bool removeAllImages}) {
    final ids = <int>[];
    try {
      final data = jsonDecode(identifyJson) as Map<String, dynamic>;
      for (final a in (data['attachments'] as List? ?? const [])) {
        final m = a as Map<String, dynamic>;
        final mime = '${m['content_type'] ?? ''}'.toLowerCase();
        final name = '${m['file_name'] ?? ''}'.toLowerCase();
        final id = (m['id'] as num?)?.toInt();
        if (id == null || !mime.startsWith('image/')) continue;
        if (removeAllImages || name.contains('cover')) ids.add(id);
      }
    } catch (e) {
      AppLog.warn('could not parse mkvmerge output: $e');
    }
    return ids;
  }

  /// Matroska tag XML, or `null` when there is nothing to write.
  static String? buildTagsXml(EmbedMetadata m) {
    final tags = <MapEntry<String, String>>[];
    void add(String name, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        tags.add(MapEntry(name, value.trim()));
      }
    }

    add('TITLE', m.title);
    if (m.year != null) add('DATE_RELEASED', '${m.year}');
    add('DESCRIPTION', m.description);
    add('SYNOPSIS', m.description);
    if (m.genres.isNotEmpty) add('GENRE', m.genres.join(', '));
    add('DIRECTOR', m.director);
    if (m.actors.isNotEmpty) add('ACTOR', m.actors.join(', '));
    if (m.rating != null) add('RATING', m.rating!.toStringAsFixed(1));
    add('LAW_RATING', m.contentRating);
    if (m.isEpisode) {
      add('CONTENT_TYPE', 'TV Show');
      add('SEASON/PART_NUMBER', '${m.season}');
      add('EPISODE/PART_NUMBER', '${m.episode}');
      add('EPISODE/TITLE', m.episodeTitle);
    } else {
      add('CONTENT_TYPE', 'Movie');
    }
    if (tags.isEmpty) return null;

    final b = StringBuffer()
      ..writeln('<?xml version="1.0" encoding="UTF-8"?>')
      ..writeln('<Tags><Tag><Targets></Targets>');
    for (final t in tags) {
      b.writeln('<Simple><Name>${_xml(t.key)}</Name>'
          '<String>${_xml(t.value)}</String></Simple>');
    }
    b.writeln('</Tag></Tags>');
    return b.toString();
  }

  static String _xml(String v) => v
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;')
      .replaceAll("'", '&apos;')
      // Control characters other than tab/newline are invalid in XML 1.0.
      .replaceAll(RegExp(r'[\x00-\x08\x0B\x0C\x0E-\x1F]'), '');
}
