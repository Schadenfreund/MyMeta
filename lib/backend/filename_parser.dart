import 'package:path/path.dart' as p;

class ParsedMetadata {
  final String? title;
  final int? year;
  final int? season;
  final int? episode;
  final String type; // 'movie' or 'episode'
  final String container;

  ParsedMetadata({
    this.title,
    this.year,
    this.season,
    this.episode,
    required this.type,
    required this.container,
  });

  @override
  String toString() {
    return 'ParsedMetadata(title: $title, year: $year, season: $season, episode: $episode, type: $type, container: $container)';
  }
}

/// Works out title, year, season and episode from a file path.
///
/// This is the only place that knows how episode numbers are written in file
/// names; everything else asks here so the rules can't drift apart.
class FilenameParser {
  FilenameParser._();

  /// `S01E02`, any number of digits. Also used for titles stored in files.
  static final RegExp episodeCode =
      RegExp(r'[sS](\d{1,4})[eE](\d{1,4})(?!\d)');

  static final List<RegExp> _episodePatterns = [
    episodeCode,
    // S01 E02, S01.E02, S01_E02
    RegExp(r'(?<![a-z0-9])s(\d{1,3})[\s._-]+e(\d{1,4})(?!\d)',
        caseSensitive: false),
    // Season 1 Episode 2
    RegExp(
        r'(?<![a-z])season[\s._-]*(\d{1,3})[\s._,-]*(?:episode|ep|e)[\s._-]*(\d{1,4})(?!\d)',
        caseSensitive: false),
    // 1x02 — but not resolutions (1920x1080) or codecs (x264)
    RegExp(r'(?<![a-z0-9])(\d{1,2})x(?!26[45](?!\d))(\d{1,4})(?!\d)',
        caseSensitive: false),
  ];

  /// Anime style "Show - 05" (optionally "[Group] Show - 05v2 [1080p]").
  static final RegExp _dashEpisode = RegExp(
      r'^(?:\[[^\]]*\]\s*)?(.+?)\s+-\s+(\d{2,3})(?:v\d)?(?=\s*(?:$|[\[(]|\s-\s))');

  static final RegExp _seasonFolder =
      RegExp(r'^(?:season|s)[\s._-]*(\d{1,3})$', caseSensitive: false);
  static final RegExp _leadingEpisode = RegExp(
      r'^(?:episode|ep|e)?[\s._-]*(\d{1,3})(?![\dp])',
      caseSensitive: false);

  static final RegExp _yearCheck = RegExp(r'\b(?:19|20)\d{2}\b');
  static final RegExp _trailingYear =
      RegExp(r'\s*[(\[](?:19|20)\d{2}[)\]]\s*$');
  static final RegExp _separators = RegExp(r'[.\s\-_]+');

  static ParsedMetadata parse(String filePath) {
    final name = p.basenameWithoutExtension(filePath);
    final container = p.extension(filePath).replaceAll('.', '');
    final year = _findYear(name);

    ParsedMetadata episodeOf(String title, String season, String episode) {
      final clean = _clean(title);
      final withoutYear = clean.replaceFirst(_trailingYear, '').trim();
      return ParsedMetadata(
        title: withoutYear.isEmpty ? clean : withoutYear,
        year: year?.value,
        season: int.tryParse(season),
        episode: int.tryParse(episode),
        type: 'episode',
        container: container,
      );
    }

    for (final pattern in _episodePatterns) {
      final m = pattern.firstMatch(name);
      if (m != null) {
        final before = name.substring(0, m.start);
        return episodeOf(
            _clean(before).isEmpty ? _showFromFolders(filePath) : before,
            m.group(1)!,
            m.group(2)!);
      }
    }

    // "Show/Season 01/02 - Pilot.mkv": the folders say what the name doesn't.
    final folder = _seasonFolder.firstMatch(p.basename(p.dirname(filePath)));
    final number = _leadingEpisode.firstMatch(name);
    if (folder != null && number != null) {
      return episodeOf(
          _showFromFolders(filePath), folder.group(1)!, number.group(1)!);
    }

    final dash = _dashEpisode.firstMatch(name);
    if (dash != null) return episodeOf(dash.group(1)!, '1', dash.group(2)!);

    // Movie: everything before the year. When the year comes first it is part
    // of the title ("2012", "2001 A Space Odyssey").
    final beforeYear = year == null
        ? ''
        : _clean(name.substring(0, year.start))
            .replaceFirst(RegExp(r'[(\[]\s*$'), '')
            .trim();
    return ParsedMetadata(
      title: beforeYear.isEmpty ? _clean(name) : beforeYear,
      year: beforeYear.isEmpty ? null : year?.value,
      type: 'movie',
      container: container,
    );
  }

  static String _clean(String s) => s.replaceAll(_separators, ' ').trim();

  /// Last plausible release year. Years in the future are part of the title
  /// ("Blade Runner 2049").
  static ({int value, int start})? _findYear(String name) {
    final latest = DateTime.now().year + 2;
    ({int value, int start})? found;
    for (final m in _yearCheck.allMatches(name)) {
      final value = int.parse(m.group(0)!);
      if (value <= latest) found = (value: value, start: m.start);
    }
    return found;
  }

  /// Show title from the folder above, skipping a "Season 1" folder.
  static String _showFromFolders(String filePath) {
    var dir = p.dirname(filePath);
    if (_seasonFolder.hasMatch(p.basename(dir))) dir = p.dirname(dir);
    final name = p.basename(dir);
    return name == '.' || p.rootPrefix(dir) == dir ? '' : name;
  }
}
