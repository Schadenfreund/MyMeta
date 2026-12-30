import 'package:path/path.dart' as p;
import 'filename_parser.dart';

/// Result of the last Apply for one file, shown on its card.
enum ApplyStatus {
  /// Renamed and/or metadata written as requested.
  done,

  /// Done, but with something worth knowing (cover skipped, name suffixed).
  warning,

  /// Nothing (or only the rename) happened; see [ApplyOutcome.message].
  failed,

  /// Not processed (e.g. no match yet).
  skipped,
}

class ApplyOutcome {
  final ApplyStatus status;
  final String message;
  const ApplyOutcome(this.status, this.message);
}

class MediaRecord {
  final String fullFilePath;
  final String fileName;
  late ParsedMetadata metadata;

  /// Where the file is after Apply. Set as soon as the file has been
  /// processed (even if embedding then failed) so the app always knows the
  /// file's current location.
  String? renamedPath;
  bool get isRenamed => renamedPath != null;

  /// Outcome of the last Apply, or `null` if never applied.
  ApplyOutcome? outcome;

  /// True while the match comes from "Search all" and wasn't picked by hand.
  bool autoMatched = false;

  /// Current location on disk.
  String get currentPath => renamedPath ?? fullFilePath;

  MediaRecord(this.fullFilePath) : fileName = p.basename(fullFilePath) {
    _analyze();
  }

  /// Same file, with values the user corrected before searching.
  MediaRecord.withOverrides(
    this.fullFilePath, {
    String? title,
    int? season,
    int? episode,
    String? type,
  }) : fileName = p.basename(fullFilePath) {
    _analyze();
    // Override specific fields after parsing
    if (title != null || season != null || episode != null || type != null) {
      metadata = ParsedMetadata(
        title: title ?? metadata.title,
        year: metadata.year,
        season: season ?? metadata.season,
        episode: episode ?? metadata.episode,
        type: type ?? metadata.type,
        container: metadata.container,
      );
    }
  }

  void _analyze() {
    metadata = FilenameParser.parse(fullFilePath);
  }

  String get container => metadata.container;
  String get type => metadata.type;
  String? get title => metadata.title;
  int? get year => metadata.year;
  int? get season => metadata.season;
  int? get episode => metadata.episode;

  @override
  String toString() {
    return fileName;
  }
}
