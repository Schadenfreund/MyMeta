import 'dart:io';

import 'package:path/path.dart' as p;

import '../../backend/match_result.dart';

/// Paths to the external tools. Any of them may be `null` (not installed).
class ToolSet {
  final String? ffmpeg;
  final String? ffprobe;
  final String? mkvpropedit;
  final String? mkvmerge;
  final String? atomicParsley;

  const ToolSet({
    this.ffmpeg,
    this.ffprobe,
    this.mkvpropedit,
    this.mkvmerge,
    this.atomicParsley,
  });
}

/// Container-neutral view of the metadata we write.
class EmbedMetadata {
  /// "Title (Year)" for movies, "Show S01E02: Episode" for episodes.
  final String containerTitle;
  final String? title;
  final int? year;
  final String? description;
  final List<String> genres;
  final String? director;
  final List<String> actors;
  final double? rating;
  final String? contentRating;
  final int? season;
  final int? episode;
  final String? episodeTitle;

  const EmbedMetadata({
    required this.containerTitle,
    this.title,
    this.year,
    this.description,
    this.genres = const [],
    this.director,
    this.actors = const [],
    this.rating,
    this.contentRating,
    this.season,
    this.episode,
    this.episodeTitle,
  });

  bool get isEpisode => season != null && episode != null;

  factory EmbedMetadata.fromMatch(
    MatchResult m, {
    int seasonDigits = 2,
    int episodeDigits = 2,
  }) {
    return EmbedMetadata(
      containerTitle: buildContainerTitle(
        title: m.title,
        year: m.year,
        season: m.season,
        episode: m.episode,
        episodeTitle: m.episodeTitle,
        seasonDigits: seasonDigits,
        episodeDigits: episodeDigits,
      ),
      title: _clean(m.title),
      year: m.year,
      description: _clean(m.description),
      genres: _cleanList(m.genres),
      director: _clean(m.director),
      actors: _cleanList(m.actors),
      rating: m.rating,
      contentRating: _clean(m.contentRating),
      season: m.season,
      episode: m.episode,
      episodeTitle: _clean(m.episodeTitle),
    );
  }

  /// Movies:   "Title (Year)"          e.g. Inception (2010)
  /// TV shows: "Show S##E##: Episode"  e.g. Breaking Bad S01E05: Gray Matter
  static String buildContainerTitle({
    String? title,
    int? year,
    int? season,
    int? episode,
    String? episodeTitle,
    int seasonDigits = 2,
    int episodeDigits = 2,
  }) {
    final t = title?.trim() ?? '';
    if (season != null && episode != null) {
      final s = season.toString().padLeft(seasonDigits, '0');
      final e = episode.toString().padLeft(episodeDigits, '0');
      final base = '$t S${s}E$e'.trim();
      final ep = episodeTitle?.trim();
      return (ep != null && ep.isNotEmpty) ? '$base: $ep' : base;
    }
    return year != null ? '$t ($year)'.trim() : t;
  }

  static String? _clean(String? v) {
    final t = v?.replaceAll('\r', '').trim();
    return (t == null || t.isEmpty) ? null : t;
  }

  static List<String> _cleanList(List<String>? v) =>
      (v ?? const []).map((e) => e.trim()).where((e) => e.isNotEmpty).toList();
}

/// One file to process.
class EmbedJob {
  final String filePath;
  final String? coverPath;
  final EmbedMetadata metadata;

  /// Write text fields (title, genres, …). When false only the cover changes.
  final bool embedFields;

  /// MKV: remove every image attachment before adding the new cover, instead
  /// of only attachments whose file name contains "cover".
  final bool removeAllImages;

  /// Copy the original to `UserData/Backups/` before modifying it.
  final bool keepBackup;

  const EmbedJob({
    required this.filePath,
    required this.metadata,
    this.coverPath,
    this.embedFields = true,
    this.removeAllImages = false,
    this.keepBackup = false,
  });

  String get extension => p.extension(filePath).toLowerCase();
  bool get hasCover => coverPath != null && File(coverPath!).existsSync();
  bool get isMkv => extension == '.mkv';
  bool get isMp4 => extension == '.mp4' || extension == '.m4v';
}

enum EmbedStatus {
  /// Everything requested was written.
  success,

  /// Metadata written, but the cover could not be added without risking the
  /// file's other streams, so it was left out.
  coverSkipped,

  /// Nothing written; the original file is unchanged.
  failed,

  /// Nothing to do (format not supported, or nothing selected).
  skipped,
}

class EmbedResult {
  final EmbedStatus status;

  /// Tool that did the work: "mkvpropedit", "AtomicParsley" or "FFmpeg".
  final String? method;

  /// Short user-facing explanation (shown in the UI).
  final String message;

  final String? backupPath;

  const EmbedResult(this.status, this.message, {this.method, this.backupPath});

  EmbedResult withBackup(String? path) =>
      EmbedResult(status, message, method: method, backupPath: path);

  bool get ok =>
      status == EmbedStatus.success || status == EmbedStatus.coverSkipped;

  @override
  String toString() => '${status.name} [${method ?? "-"}] $message';
}

/// Cover image helpers.
class CoverImage {
  CoverImage._();

  /// Detects JPEG / PNG / WebP from the first bytes. Defaults to JPEG.
  static String mimeType(String path) {
    try {
      final raf = File(path).openSync();
      final b = raf.readSync(12);
      raf.closeSync();
      if (b.length >= 8 && b[0] == 0x89 && b[1] == 0x50 && b[2] == 0x4E) {
        return 'image/png';
      }
      if (b.length >= 12 &&
          b[0] == 0x52 && b[1] == 0x49 && b[2] == 0x46 && b[3] == 0x46 &&
          b[8] == 0x57 && b[9] == 0x45 && b[10] == 0x42 && b[11] == 0x50) {
        return 'image/webp';
      }
    } catch (_) {}
    return 'image/jpeg';
  }

  static String fileName(String path) {
    switch (mimeType(path)) {
      case 'image/png':
        return 'cover.png';
      case 'image/webp':
        return 'cover.webp';
      default:
        return 'cover.jpg';
    }
  }
}
