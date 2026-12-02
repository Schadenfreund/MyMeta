import '../media_probe.dart';
import '../safe_file.dart';
import '../tool_runner.dart';
import 'embed_models.dart';
import 'output_check.dart';

/// Writes MP4/M4V metadata with AtomicParsley.
///
/// AtomicParsley writes to a temp file next to the original; the result is
/// verified and only then swapped in, so a failure never touches the original.
class Mp4Writer {
  Mp4Writer._();

  /// iTunes limits the short description atom to 255 bytes.
  static const int maxShortDescription = 250;

  static Future<EmbedResult> write(
    EmbedJob job,
    ToolSet tools, {
    MediaInfo? before,
  }) async {
    final ap = tools.atomicParsley;
    if (ap == null) {
      return const EmbedResult(EmbedStatus.failed, 'AtomicParsley not installed');
    }

    final fieldArgs = job.embedFields ? buildArgs(job.metadata) : <String>[];
    final coverArgs = job.hasCover
        ? ['--artwork', 'REMOVE_ALL', '--artwork', job.coverPath!]
        : <String>[];
    if (fieldArgs.isEmpty && coverArgs.isEmpty) {
      return const EmbedResult(EmbedStatus.skipped, 'Nothing to write');
    }

    final temp = SafeFile.siblingTemp(job.filePath, 'ap');
    try {
      final r = await ToolRunner.run(
          ap, [job.filePath, ...fieldArgs, ...coverArgs, '--output', temp]);
      // AtomicParsley reports some errors on stdout with exit code 0, so the
      // output check below is what really decides success.
      if (!r.ok) {
        return EmbedResult(
            EmbedStatus.failed, 'AtomicParsley ${r.failureReason}',
            method: 'AtomicParsley');
      }
      final problem = await OutputCheck.problem(
        tools: tools,
        original: job.filePath,
        output: temp,
        before: before,
        expectedImages: job.hasCover ? 1 : null,
      );
      if (problem != null) {
        return EmbedResult(
            EmbedStatus.failed, 'AtomicParsley output rejected: $problem',
            method: 'AtomicParsley');
      }
      SafeFile.replace(job.filePath, temp);
      return const EmbedResult(EmbedStatus.success, 'Metadata written',
          method: 'AtomicParsley');
    } catch (e) {
      return EmbedResult(EmbedStatus.failed, 'AtomicParsley: $e',
          method: 'AtomicParsley');
    } finally {
      SafeFile.deleteQuietly(temp);
    }
  }

  static List<String> buildArgs(EmbedMetadata m) {
    final args = <String>[];
    void add(String flag, String? value) {
      if (value != null && value.trim().isNotEmpty) {
        args.addAll([flag, value.trim()]);
      }
    }

    add('--title', m.containerTitle);
    if (m.year != null) add('--year', '${m.year}');
    final d = m.description;
    if (d != null) {
      add('--description',
          d.length > maxShortDescription ? '${d.substring(0, maxShortDescription - 1)}…' : d);
      add('--longdesc', d);
    }
    // The genre atom is a single string: write all genres, not just the first
    // (issue #18).
    if (m.genres.isNotEmpty) add('--genre', m.genres.join(', '));
    // Many players only show "Artist"; keep the director there as well.
    add('--artist', m.director);

    if (m.isEpisode) {
      args.addAll(['--stik', 'TV Show']);
      add('--TVShowName', m.title);
      add('--TVSeasonNum', '${m.season}');
      add('--TVEpisodeNum', '${m.episode}');
      add('--TVEpisode', m.episodeTitle);
    } else {
      args.addAll(['--stik', 'Movie']);
    }

    // Cast and directors go in Apple's iTunMOVI property list, which is where
    // iTunes/Apple TV, Plex, Kodi, MediaInfo and most tag editors read them.
    final movi = buildITunMovi(m);
    if (movi != null) {
      args.addAll(['--rDNSatom', movi, 'name=iTunMOVI', 'domain=com.apple.iTunes']);
    }
    return args;
  }

  static String? buildITunMovi(EmbedMetadata m) {
    final directors = [if (m.director != null) ...m.director!.split(',')]
        .map((e) => e.trim())
        .where((e) => e.isNotEmpty)
        .toList();
    if (m.actors.isEmpty && directors.isEmpty) return null;

    String people(String key, List<String> names) {
      if (names.isEmpty) return '';
      final items = names
          .map((n) => '<dict><key>name</key><string>${_xml(n)}</string></dict>')
          .join();
      return '<key>$key</key><array>$items</array>';
    }

    return '<?xml version="1.0" encoding="UTF-8"?>'
        '<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" '
        '"http://www.apple.com/DTDs/PropertyList-1.0.dtd">'
        '<plist version="1.0"><dict>'
        '${people('cast', m.actors)}${people('directors', directors)}'
        '</dict></plist>';
  }

  static String _xml(String v) => v
      .replaceAll('&', '&amp;')
      .replaceAll('<', '&lt;')
      .replaceAll('>', '&gt;')
      .replaceAll('"', '&quot;');
}
