import '../constants/app_constants.dart';
import '../services/anidb_service.dart';
import '../services/omdb_service.dart';
import '../services/tmdb_service.dart';
import 'match_result.dart';

/// Finds posters for the cover picker.
///
/// Follows the same rules as a metadata search, so the first poster is the one
/// "Search all" would use: the title that was already matched if there is one,
/// otherwise the best candidate by year (movies) or episode (series).
class PosterSearch {
  PosterSearch._();

  static Future<List<String>> find({
    required String source,
    required String apiKey,
    required String query,
    required bool isMovie,

    /// What the file is matched to now. Ignored once the user types another
    /// title.
    MatchResult? match,

    /// Put season posters before the poster of the whole show.
    bool preferSeason = false,
  }) async {
    final known = match != null &&
            _same(match.title, query) &&
            (match.type != 'episode') == isMovie
        ? match
        : null;
    final posters = switch (source) {
      'tmdb' => isMovie
          ? await _tmdbMovie(TmdbService(apiKey), query, known)
          : await _tmdbShow(TmdbService(apiKey), query, known, preferSeason),
      'omdb' => await _omdb(OmdbService(apiKey), query, isMovie, known),
      'anidb' => [
          for (final r in await AnidbService(apiKey).searchAnimeAll(query))
            r['poster_url'] as String?,
        ],
      _ => const <String?>[],
    };
    // Keeps the order, drops duplicates.
    return {
      for (final url in posters)
        if (url != null && url.startsWith('http')) url,
    }.toList();
  }

  static bool _same(String? a, String b) =>
      a != null && a.trim().toLowerCase() == b.trim().toLowerCase();

  static String? _tmdbUrl(Map<String, dynamic>? item) {
    final path = item?['poster_path'];
    return path == null
        ? null
        : '${ImageConfig.tmdbImageBaseUrl}${ImageConfig.tmdbPosterSize}$path';
  }

  static Future<List<String?>> _tmdbMovie(
      TmdbService tmdb, String query, MatchResult? known) async {
    if (known?.tmdbId != null) {
      final id = known!.tmdbId!;
      final (details, gallery) =
          await (tmdb.getMovieDetails(id), tmdb.getMoviePosters(id)).wait;
      return [_tmdbUrl(details), ...gallery];
    }
    final found = await tmdb.searchMovieAll(query, known?.year);
    if (found.isEmpty) return const [];
    return [
      _tmdbUrl(found.first),
      ...await tmdb.getMoviePosters(found.first['id'] as int),
      ...found.skip(1).map(_tmdbUrl),
    ];
  }

  static Future<List<String?>> _tmdbShow(TmdbService tmdb, String query,
      MatchResult? known, bool preferSeason) async {
    final season = known?.season;
    Map<String, dynamic>? show;
    var others = const <Map<String, dynamic>>[];
    if (known?.tmdbId != null) {
      show = await tmdb.getTVDetails(known!.tmdbId!) ?? {'id': known.tmdbId};
    } else {
      final found = await tmdb.searchTVAll(query);
      if (found.isEmpty) return const [];
      show = found.first;
      final episode = known?.episode;
      if (season != null && episode != null) {
        for (final candidate in found) {
          if (await tmdb.hasEpisode(candidate['id'] as int, season, episode)) {
            show = candidate;
            break;
          }
        }
      }
      others = found.where((r) => r != show).toList();
    }

    final id = show!['id'] as int;
    final (main, gallery, seasonMain, seasonGallery) = await (
      Future.value(_tmdbUrl(show)),
      tmdb.getTVPosters(id),
      season == null
          ? Future<String?>.value()
          : tmdb.getSeasonPosterUrl(id, season),
      season == null
          ? Future.value(const <String>[])
          : tmdb.getSeasonPosters(id, season),
    ).wait;
    final ofShow = [main, ...gallery];
    final ofSeason = [seasonMain, ...seasonGallery];
    return [
      ...preferSeason ? ofSeason : ofShow,
      ...preferSeason ? ofShow : ofSeason,
      ...others.map(_tmdbUrl),
    ];
  }

  static Future<List<String?>> _omdb(OmdbService omdb, String query,
      bool isMovie, MatchResult? known) async {
    final found = isMovie
        ? await omdb.searchMovieAll(query, known?.year)
        : await omdb.searchSeriesAll(query);
    // The matched title first, the rest in OMDb's order.
    bool matched(Map<String, dynamic> r) =>
        known?.imdbId != null && r['imdbID'] == known!.imdbId;
    return [
      for (final r in [
        ...found.where(matched),
        ...found.where((r) => !matched(r)),
      ])
        r['Poster'] as String?,
    ];
  }
}
