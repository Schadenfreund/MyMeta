import 'dart:io';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'media_record.dart';
import 'match_result.dart';
import '../services/tmdb_service.dart';
import '../services/omdb_service.dart';
import '../services/anidb_service.dart';
import '../services/settings_service.dart';
import '../services/tool_resolver.dart';
import '../utils/cover_extractor.dart';
import '../core/tool_runner.dart';

class CoreBackend {
  static String createFormattedTitle(
    String template,
    Map<String, dynamic> context,
  ) {
    // Basic substitution: {series_name}, {year}, {season_number}, {episode_number}, {episode_title}
    String result = template;
    context.forEach((key, value) {
      String replacement = value?.toString() ?? "{None}";
      result = result.replaceAll('{$key}', replacement);
    });
    return result;
  }

  /// Centralized metadata search method
  /// Searches for movies or TV shows and returns results with full metadata
  /// For TV shows, preserves season/episode/episodeTitle from the original file
  static Future<List<MatchResult>> searchMetadata({
    required String title,
    int? year,
    required bool isMovie,
    required String source, // 'tmdb' or 'omdb'
    required String apiKey,
    int? season, // For TV shows - preserved from original file
    int? episode, // For TV shows - preserved from original file
    String? episodeTitle, // For TV shows - preserved from original file
    bool fetchAllEpisodes =
        false, // If true, fetches all episode details (no rate limit)
    bool useSeasonPoster = false, // TMDB only: prefer season poster over show poster
  }) async {
    // Validation: Ensure required parameters are valid
    if (apiKey.trim().isEmpty) {
      debugPrint('❌ searchMetadata: API key is empty for source "$source"');
      return [];
    }

    if (title.trim().isEmpty) {
      debugPrint('❌ searchMetadata: Title is empty, cannot search');
      return [];
    }

    if (source != 'tmdb' && source != 'omdb' && source != 'anidb') {
      debugPrint('❌ searchMetadata: Unknown source "$source"');
      return [];
    }

    List<MatchResult> results = [];

    try {
      if (source == 'tmdb') {
        final tmdb = TmdbService(apiKey);

        if (isMovie) {
          // Search for movies and fetch full details for each
          final allResults = await tmdb.searchMovieAll(title, year);

          for (var result in allResults) {
            int? movieId = result['id'];

            // Basic info from search
            String? posterUrl = result['poster_path'] != null
                ? "https://image.tmdb.org/t/p/w500${result['poster_path']}"
                : null;

            // Variables for detailed metadata
            List<String>? genres;
            String? director;
            List<String>? actors;
            String? description = result['overview'];
            double? rating = result['vote_average']?.toDouble();
            String? contentRating;
            int? runtime;
            List<String>? alternativePosters;

            // Fetch full details if we have an ID
            if (movieId != null) {
              try {
                final details = await tmdb.getMovieDetails(movieId);
                if (details != null) {
                  genres = TmdbService.extractGenres(details);
                  director = TmdbService.extractDirector(details);
                  actors = TmdbService.extractCast(details);
                  description = details['overview'] ?? description;
                  rating = details['vote_average']?.toDouble() ?? rating;
                  contentRating = TmdbService.extractContentRating(
                    details,
                    false,
                  );
                  runtime = details['runtime'];
                }

                // Fetch alternative posters
                alternativePosters = await tmdb.getMoviePosters(movieId);
              } catch (e) {
                debugPrint('Error fetching movie details for ID $movieId: $e');
              }
            }

            results.add(
              MatchResult(
                newName: result['title'] ?? 'Unknown',
                posterUrl: posterUrl,
                title: result['title'],
                year: result['release_date'] != null &&
                        result['release_date'].length >= 4
                    ? int.tryParse(result['release_date'].substring(0, 4))
                    : null,
                type: 'movie',
                description: description,
                genres: genres,
                director: director,
                actors: actors,
                rating: rating,
                contentRating: contentRating,
                runtime: runtime,
                tmdbId: movieId,
                alternativePosterUrls: alternativePosters,
              ),
            );
          }
        } else {
          // Search for TV shows and fetch full details for each
          final allResults = await tmdb.searchTVAll(title);

          for (var result in allResults) {
            int? tvId = result['id'];

            // Basic info from search
            String? posterUrl = result['poster_path'] != null
                ? "https://image.tmdb.org/t/p/w500${result['poster_path']}"
                : null;

            // Variables for detailed metadata
            List<String>? genres;
            List<String>? actors;
            String? description = result['overview'];
            double? rating = result['vote_average']?.toDouble();
            String? contentRating;
            List<String>? alternativePosters;
            String? fetchedEpisodeTitle =
                episodeTitle; // Start with provided value

            // Fetch full details if we have an ID
            if (tvId != null) {
              try {
                final details = await tmdb.getTVDetails(tvId);
                if (details != null) {
                  genres = TmdbService.extractGenres(details);
                  actors = TmdbService.extractCast(details);
                  description = details['overview'] ?? description;
                  rating = details['vote_average']?.toDouble() ?? rating;
                  contentRating = TmdbService.extractContentRating(
                    details,
                    true,
                  );
                }

                // Fetch alternative posters
                alternativePosters = await tmdb.getTVPosters(tvId);

                // Override with season-specific poster when enabled
                if (useSeasonPoster && season != null) {
                  final seasonPoster =
                      await tmdb.getSeasonPosterUrl(tvId, season);
                  if (seasonPoster != null) {
                    posterUrl = seasonPoster;
                    debugPrint('🖼️  Using season $season poster for $tvId');
                  }
                }

                // Fetch specific episode title and description if season/episode provided
                if (season != null && episode != null) {
                  debugPrint(
                    '🔎 Fetching episode details for S${season}E${episode} from TMDB show $tvId',
                  );
                  try {
                    // Fetch episode details including description
                    Map<String, dynamic>? episodeDetails =
                        await tmdb.getEpisodeDetails(tvId, season, episode);

                    // Fallback: some shows list early episodes under Season 0
                    // (Specials) on TMDB rather than Season 1 (e.g. One Piece,
                    // Solo Leveling, Fallout). Try Season 0 before skipping.
                    if (episodeDetails == null && season == 1) {
                      episodeDetails =
                          await tmdb.getEpisodeDetails(tvId, 0, episode);
                      if (episodeDetails != null) {
                        debugPrint(
                          '✅ Found S${season}E${episode} under Season 0 (Specials) for "${result['name']}"',
                        );
                      }
                    }

                    if (episodeDetails != null) {
                      // Use episode-specific title and description
                      fetchedEpisodeTitle = episodeDetails['name'];
                      description = episodeDetails['overview'] ?? description;
                      debugPrint(
                        '✅ Fetched episode details for S${season}E${episode}: $fetchedEpisodeTitle',
                      );
                    } else {
                      debugPrint(
                        '⚠️ Show "${result['name']}" doesn\'t have S${season}E${episode} - skipping',
                      );
                      continue; // Skip this show - it doesn't have this episode
                    }
                  } catch (e) {
                    debugPrint(
                      'Error fetching episode details: $e - skipping show',
                    );
                    continue; // Skip on error too
                  }
                }
              } catch (e) {
                debugPrint('Error fetching TV details for ID $tvId: $e');
                continue; // Skip this result
              }
            }

            // Debug: Log what we're about to add
            debugPrint('📝 Creating TV MatchResult:');
            debugPrint('   Title: ${result['name']}');
            final airDate = result['first_air_date'] as String?;
            debugPrint(
                '   Year: ${(airDate != null && airDate.length >= 4) ? airDate.substring(0, 4) : "null"}');
            debugPrint('   Rating: $rating');
            debugPrint('   Content Rating: $contentRating');
            debugPrint('   Genres: ${genres?.join(", ") ?? "null"}');

            results.add(
              MatchResult(
                newName: result['name'] ?? 'Unknown',
                posterUrl: posterUrl,
                title: result['name'],
                year: result['first_air_date'] != null &&
                        result['first_air_date'].length >= 4
                    ? int.tryParse(result['first_air_date'].substring(0, 4))
                    : null,
                season: season,
                episode: episode,
                episodeTitle: fetchedEpisodeTitle,
                type: 'episode',
                description: description,
                genres: genres,
                actors: actors,
                rating: rating,
                contentRating: contentRating,
                tmdbId: tvId,
                alternativePosterUrls: alternativePosters,
              ),
            );
          }
        }
      } else if (source == 'omdb') {
        final omdb = OmdbService(apiKey);

        if (isMovie) {
          // Search for movies and fetch full details for each
          final allResults = await omdb.searchMovieAll(title, year);

          for (var result in allResults) {
            String? imdbId = result['imdbID'];

            // Basic info from search
            String? posterUrl =
                result['Poster'] != null && result['Poster'] != 'N/A'
                    ? result['Poster']
                    : null;

            // Variables for detailed metadata
            List<String>? genres;
            String? director;
            List<String>? actors;
            String? description;
            double? rating = OmdbService.extractRating(result);
            String? contentRating;
            int? runtime;

            // Fetch full details if we have an ID
            if (imdbId != null) {
              try {
                final details = await omdb.getMovieDetails(imdbId);
                if (details != null) {
                  genres = OmdbService.extractGenres(details);
                  director = OmdbService.extractDirector(details);
                  actors = OmdbService.extractActors(details);
                  description = details['Plot'];
                  if (description == 'N/A') description = null;
                  rating = OmdbService.extractRating(details) ?? rating;
                  contentRating = OmdbService.extractContentRating(details);
                  runtime = OmdbService.extractRuntime(details);
                }
              } catch (e) {
                debugPrint(
                  'Error fetching movie details for IMDb ID $imdbId: $e',
                );
              }
            }

            results.add(
              MatchResult(
                newName: result['Title'] ?? 'Unknown',
                posterUrl: posterUrl,
                title: result['Title'],
                year: result['Year'] != null && result['Year'].length >= 4
                    ? int.tryParse(
                        RegExp(r'\d{4}').firstMatch(result['Year'])?.group(0) ??
                            '',
                      )
                    : null,
                type: 'movie',
                description: description,
                genres: genres,
                director: director,
                actors: actors,
                rating: rating,
                contentRating: contentRating,
                runtime: runtime,
                imdbId: imdbId,
              ),
            );
          }
        } else {
          // Search for TV shows and fetch full details for each
          final allResults = await omdb.searchSeriesAll(title);

          for (var result in allResults) {
            String? imdbId = result['imdbID'];

            // Basic info from search
            String? posterUrl =
                result['Poster'] != null && result['Poster'] != 'N/A'
                    ? result['Poster']
                    : null;

            // Variables for detailed metadata
            List<String>? genres;
            List<String>? actors;
            String? description;
            double? rating = OmdbService.extractRating(result);
            String? contentRating;
            String? fetchedEpisodeTitle =
                episodeTitle; // Start with provided value

            // Fetch full details if we have an ID
            if (imdbId != null) {
              try {
                final details = await omdb.getSeriesDetails(imdbId);
                if (details != null) {
                  genres = OmdbService.extractGenres(details);
                  actors = OmdbService.extractActors(details);
                  description = details['Plot'];
                  if (description == 'N/A') description = null;
                  rating = OmdbService.extractRating(details) ?? rating;
                  contentRating = OmdbService.extractContentRating(details);
                }

                // Fetch specific episode title if season/episode provided
                if (season != null && episode != null) {
                  debugPrint(
                    '🔎 Fetching episode title for S${season}E${episode} from OMDb series $imdbId',
                  );
                  try {
                    final episodeLookup = await omdb.getEpisodeLookup(imdbId, [
                      season,
                    ]);
                    String key = "S${season}E${episode}";
                    if (episodeLookup.containsKey(key)) {
                      fetchedEpisodeTitle = episodeLookup[key];
                      debugPrint(
                        '✅ Fetched episode title for $key: $fetchedEpisodeTitle',
                      );
                    } else {
                      debugPrint(
                        '⚠️ Show "${result['Title']}" doesn\'t have $key - skipping',
                      );
                      continue; // Skip this show - it doesn't have this episode
                    }
                  } catch (e) {
                    debugPrint(
                      'Error fetching episode title: $e - skipping show',
                    );
                    continue; // Skip on error too
                  }
                }
              } catch (e) {
                debugPrint(
                  'Error fetching series details for IMDb ID $imdbId: $e',
                );
                continue; // Skip this result
              }
            }

            results.add(
              MatchResult(
                newName: result['Title'] ?? 'Unknown',
                posterUrl: posterUrl,
                title: result['Title'],
                year: result['Year'] != null && result['Year'].length >= 4
                    ? int.tryParse(
                        RegExp(r'\d{4}').firstMatch(result['Year'])?.group(0) ??
                            '',
                      )
                    : null,
                season: season,
                episode: episode,
                episodeTitle: fetchedEpisodeTitle,
                type: 'episode',
                description: description,
                genres: genres,
                actors: actors,
                rating: rating,
                contentRating: contentRating,
                imdbId: imdbId,
              ),
            );
          }
        }
      } else if (source == 'anidb') {
        // AniDB/MAL search - primarily for anime content
        final anidb = AnidbService(apiKey);

        // Search using hybrid approach (AniDB + Jikan/MAL)
        final allResults = await anidb.searchAnimeAll(title);

        // Build MatchResult list for searchResults
        List<MatchResult> allMatchResults = [];

        // Fetch episode details for all results when building searchResults
        // Users expect complete metadata in Fix Match modal
        for (var result in allResults) {
          // Basic info from search
          String? posterUrl = result['poster_url'];
          String? resultTitle = result['title'];
          String? description = result['description'];

          // Extract year from startdate
          int? year;
          final startDate = result['startdate'];
          if (startDate != null && startDate.toString().length >= 4) {
            year = int.tryParse(startDate.toString().substring(0, 4));
          }

          // Extract rating (AniDB uses 10-point scale, MAL also uses 10-point)
          double? rating;
          final ratingStr = result['rating'];
          if (ratingStr != null) {
            rating = double.tryParse(ratingStr.toString());
          }

          // Extract episode count
          int? episodeCount;
          final epCountStr = result['episodecount'];
          if (epCountStr != null) {
            episodeCount = int.tryParse(epCountStr.toString());
          }

          // For now, treat all anime as TV series
          // AniDB type field includes: TV Series, Movie, OVA, Web, etc.
          String type = isMovie ? 'movie' : 'episode';

          // Variables for episode-specific data
          String? fetchedEpisodeTitle = episodeTitle;

          // Fetch episode title and description if we have season/episode info
          if (!isMovie &&
              season != null &&
              episode != null &&
              (result['aid'] != null || result['mal_id'] != null)) {
            try {
              // Try AniDB first (if we have AID)
              if (result['aid'] != null) {
                final aid = result['aid'] as int;
                debugPrint('🔍 Fetching episodes from AniDB (AID: $aid)');
                final episodeLookup =
                    await anidb.getEpisodeLookup(aid, [season]);
                String key = "S${season}E${episode}";

                if (episodeLookup.containsKey(key)) {
                  fetchedEpisodeTitle = episodeLookup[key];
                  debugPrint(
                    '✅ Fetched episode title for $key: $fetchedEpisodeTitle',
                  );
                } else {
                  debugPrint(
                    'ℹ️  Episode $key not found in "${resultTitle}" - will show without episode title',
                  );
                  fetchedEpisodeTitle = null;
                }
              }
              // Fall back to MAL/Jikan if we have MAL ID
              else if (result['mal_id'] != null) {
                final malId = result['mal_id'] as int;
                debugPrint(
                    '🔍 Fetching episode details from MAL (ID: $malId, Episode: $episode)');

                // Fetch episode details including description
                final episodeDetails =
                    await anidb.getEpisodeDetailsFromMAL(malId, episode);

                if (episodeDetails != null) {
                  fetchedEpisodeTitle = episodeDetails['title'];
                  // Use episode-specific description if available
                  if (episodeDetails['description']?.isNotEmpty == true) {
                    description = episodeDetails['description'];
                  }
                  debugPrint(
                    '✅ Fetched episode details for E${episode}: $fetchedEpisodeTitle',
                  );
                } else {
                  debugPrint(
                    'ℹ️  Episode E${episode} not found in MAL ID $malId - will show without episode details',
                  );
                  fetchedEpisodeTitle = null;
                }
              }
            } catch (e) {
              debugPrint(
                  '⚠️  Error fetching episode details: $e - continuing without it');
              // Don't skip - just proceed without episode title
              fetchedEpisodeTitle = null;
            }
          }

          final matchResult = MatchResult(
            newName: resultTitle ?? 'Unknown',
            posterUrl: posterUrl,
            title: resultTitle,
            year: year,
            season: !isMovie ? season : null,
            episode: !isMovie ? episode : null,
            episodeTitle: !isMovie ? fetchedEpisodeTitle : null,
            type: type,
            description: description,
            genres: result['tags'] != null
                ? List<String>.from(result['tags'])
                : null,
            rating: rating,
            runtime: episodeCount, // Episode count for anime series
            // Anime-specific metadata from Jikan/MAL
            director: null, // Anime credits creators, not directors typically
            actors: null, // Voice actors would require additional API call
            contentRating:
                result['age_rating']?.toString(), // G, PG, PG-13, R, etc.
            studio: result['studios'] != null &&
                    (result['studios'] as List).isNotEmpty
                ? (result['studios'] as List)
                    .join(', ') // Join multiple studios
                : null,
            // Store source-specific IDs
            tmdbId: null,
            imdbId: null,
            // Note: result['mal_id'] available if we add malId field to MatchResult
            alternativePosterUrls:
                null, // AniDB doesn't provide multiple posters
            searchResults: null, // Will be set after loop
          );

          allMatchResults.add(matchResult);
        }

        // Add searchResults to all results for Fix Match functionality
        for (var matchResult in allMatchResults) {
          matchResult.searchResults = List.from(allMatchResults);
        }

        results.addAll(allMatchResults);
      }
    } catch (e) {
      debugPrint('Search error: $e');
      rethrow;
    }

    return results;
  }

  /// Batch match multiple media records to metadata
  /// Now uses centralized searchMetadata for consistency
  static Future<List<MatchResult>> matchTitles(
    List<MediaRecord> records, {
    required String seriesFormat,
    required String movieFormat,
    String? tmdbApiKey,
    String? omdbApiKey,
    String? anidbClientId,
    String metadataSource = 'tmdb',
    bool useSeasonPoster = false,
    int episodeDigits = 2,
    int seasonDigits = 2,
  }) async {
    List<MatchResult> results = [];

    // Determine which API source to use
    // Try preferred source first, then fallback to any available
    String? activeSource;
    String? activeApiKey;

    // Try user's preferred source first
    if (metadataSource == 'tmdb' &&
        tmdbApiKey != null &&
        tmdbApiKey.isNotEmpty) {
      activeSource = 'tmdb';
      activeApiKey = tmdbApiKey;
    } else if (metadataSource == 'omdb' &&
        omdbApiKey != null &&
        omdbApiKey.isNotEmpty) {
      activeSource = 'omdb';
      activeApiKey = omdbApiKey;
    } else if (metadataSource == 'anidb' &&
        anidbClientId != null &&
        anidbClientId.isNotEmpty) {
      activeSource = 'anidb';
      activeApiKey = anidbClientId;
    }

    // Fallback to any available API if preferred source isn't configured
    if (activeSource == null) {
      if (tmdbApiKey != null && tmdbApiKey.isNotEmpty) {
        activeSource = 'tmdb';
        activeApiKey = tmdbApiKey;
        debugPrint(
            '⚠️ Preferred source "$metadataSource" not configured, using TMDB instead');
      } else if (omdbApiKey != null && omdbApiKey.isNotEmpty) {
        activeSource = 'omdb';
        activeApiKey = omdbApiKey;
        debugPrint(
            '⚠️ Preferred source "$metadataSource" not configured, using OMDb instead');
      } else if (anidbClientId != null && anidbClientId.isNotEmpty) {
        activeSource = 'anidb';
        activeApiKey = anidbClientId;
        debugPrint(
            '⚠️ Preferred source "$metadataSource" not configured, using AniDB instead');
      }
    }

    if (activeSource == null || activeApiKey == null) {
      debugPrint('⚠️ No API keys configured for batch matching');
      return results;
    }

    debugPrint('📦 Batch matching ${records.length} files using $activeSource');

    for (var record in records) {
      try {
        if (record.title == null) {
          debugPrint('⚠️ Skipping record with no title');
          continue;
        }

        // Use centralized search to get comprehensive metadata
        final searchResults = await searchMetadata(
          title: record.title!,
          year: record.year,
          isMovie: record.type == 'movie',
          source: activeSource,
          apiKey: activeApiKey,
          season: record.season,
          episode: record.episode,
          episodeTitle: null, // Will be fetched for the matched show
          useSeasonPoster: useSeasonPoster,
        );

        if (searchResults.isEmpty) {
          debugPrint('⚠️ No results found for: ${record.title}');
          continue;
        }

        // Take the first result as the best match
        final bestMatch = searchResults.first;

        // Create formatted filename
        String format = record.type == 'episode' ? seriesFormat : movieFormat;
        Map<String, dynamic> context;

        if (record.type == 'episode') {
          context = {
            "series_name": bestMatch.title,
            "year": bestMatch.year,
            "season_number": record.season?.toString().padLeft(seasonDigits, '0'),
            "episode_number": record.episode?.toString().padLeft(episodeDigits, '0'),
            "episode_title": bestMatch.episodeTitle ?? "Title",
          };
        } else {
          context = {"movie_name": bestMatch.title, "year": bestMatch.year};
        }

        // Create the final match result with formatted name and all search results
        results.add(
          MatchResult(
            newName:
                "${createFormattedTitle(format, context)}.${record.container}",
            posterUrl: bestMatch.posterUrl,
            title: bestMatch.title,
            year: bestMatch.year,
            season: bestMatch.season,
            episode: bestMatch.episode,
            episodeTitle: bestMatch.episodeTitle,
            type: bestMatch.type,
            description: bestMatch.description,
            genres: bestMatch.genres,
            director: bestMatch.director,
            actors: bestMatch.actors,
            rating: bestMatch.rating,
            contentRating: bestMatch.contentRating,
            runtime: bestMatch.runtime,
            studio: bestMatch.studio,
            tmdbId: bestMatch.tmdbId,
            imdbId: bestMatch.imdbId,
            alternativePosterUrls: bestMatch.alternativePosterUrls,
            searchResults: searchResults, // All results for fix match modal
            coverBytes: null, // Will be downloaded separately if needed
          ),
        );

        debugPrint('✅ Matched: ${record.title} -> ${bestMatch.title}');
      } catch (e) {
        debugPrint('❌ Error matching ${record.title}: $e');
        // Continue with next record instead of failing entire batch
      }
    }

    debugPrint(
      '📦 Batch matching complete: ${results.length}/${records.length} matched',
    );
    return results;
  }

  /// Read existing metadata from a media file using FFprobe
  static Future<MatchResult?> readMetadata(
    String filePath, {
    SettingsService? settings,
  }) async {
    debugPrint("\n" + "=" * 60);
    debugPrint("📖 READING METADATA: ${p.basename(filePath)}");
    debugPrint("=" * 60);

    // Validate input file
    if (!File(filePath).existsSync()) {
      debugPrint("❌ File doesn't exist: $filePath");
      debugPrint("=" * 60 + "\n");
      return null;
    }

    String ext = p.extension(filePath).toLowerCase();
    if (ext != '.mp4' && ext != '.mkv') {
      debugPrint("⚠️  Unsupported format (only .mp4 and .mkv supported)");
      debugPrint("=" * 60 + "\n");
      return null;
    }

    final ffprobePath = await ToolResolver.resolveExe(
          'ffprobe',
          settings: settings,
          usePathFallback: true,
        ) ??
        'ffprobe';
    debugPrint('✅ Using FFprobe: $ffprobePath');

    // Run FFprobe to get metadata
    try {
      final result = await ToolRunner.run(
        ffprobePath,
        [
          '-v', 'quiet',
          '-print_format', 'json',
          '-show_format',
          '-show_streams',
          filePath,
        ],
        timeout: ToolRunner.probeTimeout,
        logCommand: false,
      );

      if (result.exitCode != 0) {
        debugPrint("❌ FFprobe failed (exit ${result.exitCode})");
        if (result.stderr.toString().isNotEmpty) {
          debugPrint("   Stderr: ${result.stderr}");
        }
        debugPrint("=" * 60 + "\n");
        return null;
      }

      // Parse JSON output
      final jsonData = json.decode(result.stdout);
      final format = jsonData['format'];

      if (format == null || format['tags'] == null) {
        debugPrint("ℹ️  No metadata tags found");
        debugPrint("=" * 60 + "\n");
        return null;
      }

      final tags = format['tags'];

      // DEBUG: Print ALL tags found
      debugPrint("🔍 ALL TAGS FOUND:");
      tags.forEach((key, value) {
        debugPrint("   $key: $value");
      });
      debugPrint("");

      // Extract metadata - check multiple variations
      String? title = tags['title'] ?? tags['TITLE'];
      String? yearStr = tags['year'] ??
          tags['date'] ??
          tags['YEAR'] ??
          tags['DATE'] ??
          tags['DATE_RELEASED'] ?? // MKV standard tag
          tags['date_released'];
      int? year;
      if (yearStr != null) {
        year = int.tryParse(yearStr.toString().substring(0, 4));
      }

      String? description = tags['comment'] ??
          tags['description'] ??
          tags['synopsis'] ??
          tags['COMMENT'] ??
          tags['DESCRIPTION'] ??
          tags['SYNOPSIS'];

      String? genre = tags['genre'] ?? tags['GENRE'];
      List<String>? genres = genre?.split(',').map((e) => e.trim()).toList();

      String? director = tags['director'] ??
          tags['artist'] ??
          tags['DIRECTOR'] ??
          tags['ARTIST'];

      String? actorStr =
          tags['actor'] ?? tags['ACTOR'] ?? tags['actors'] ?? tags['ACTORS'];
      List<String>? actors = actorStr?.split(',').map((e) => e.trim()).toList();

      double? rating;
      String? ratingStr = tags['rating'] ?? tags['RATING'];
      if (ratingStr != null) {
        rating = double.tryParse(ratingStr);
      }

      String? contentRating = tags['content_rating'] ??
          tags['CONTENT_RATING'] ??
          tags['LAW_RATING'] ?? // MKV standard tag
          tags['law_rating'];

      // TV Show metadata - check MANY variations!
      String? show = tags['show'] ??
          tags['SHOW'] ??
          tags['series'] ??
          tags['SERIES'] ??
          tags['album'] ?? // Sometimes stored as album
          tags['ALBUM'];

      // Season - check multiple possible names
      String? seasonStr = tags['season_number'] ??
          tags['SEASON_NUMBER'] ??
          tags['season'] ??
          tags['SEASON'] ??
          tags['PART'] ??
          tags['part'];
      int? season;
      if (seasonStr != null) {
        season = int.tryParse(seasonStr.toString());
      }

      // Episode - check multiple possible names
      String? episodeStr = tags['episode_sort'] ??
          tags['EPISODE_SORT'] ??
          tags['episode'] ??
          tags['EPISODE'] ??
          tags['EPISODE_NUMBER'] ??
          tags['episode_number'] ??
          tags['PART_NUMBER'] ??
          tags['part_number'] ??
          tags['track'] ?? // Sometimes stored as track
          tags['TRACK'];
      int? episode;
      if (episodeStr != null) {
        episode = int.tryParse(episodeStr.toString());
      }

      String? episodeTitle = tags['episode_id'] ??
          tags['EPISODE_ID'] ??
          tags['subtitle'] ??
          tags['SUBTITLE'];

      // SMART PARSING: Check if TITLE contains episode pattern (S##E##)
      // This prevents duplication when TITLE is already formatted
      if (title != null && title.contains(RegExp(r'[Ss]\d{1,2}[Ee]\d{1,2}'))) {
        debugPrint("🧠 Smart parsing: TITLE contains episode pattern");

        // Extract from TITLE instead of filename
        RegExpMatch? titleMatch = RegExp(
          r'[Ss](\d{1,2})[Ee](\d{1,2})',
        ).firstMatch(title);

        if (titleMatch != null) {
          // Parse season/episode if not already in tags
          season ??= int.tryParse(titleMatch.group(1)!);
          episode ??= int.tryParse(titleMatch.group(2)!);

          // Extract show name (text before S##E##)
          if (show == null || show.isEmpty) {
            String before = title.substring(0, titleMatch.start).trim();
            before = before.replaceFirst(RegExp(r'[\s\-\.]+$'), '');
            if (before.isNotEmpty) {
              show = before;
            }
          }

          // Extract episode title (text after S##E##)
          if (episodeTitle == null || episodeTitle.isEmpty) {
            int afterPattern = titleMatch.end;
            String after = title.substring(afterPattern).trim();
            after = after.replaceFirst(RegExp(r'^[\s\-\.]+'), '');
            if (after.isNotEmpty) {
              episodeTitle = after;
            }
          }

          // For 'title' field, use the show name for TV episodes
          title = show;
        }
      } else {
        // Standard parsing: Check filename for S##E## pattern if tags don't have season/episode
        if (season == null || episode == null) {
          String filename = p.basenameWithoutExtension(filePath);
          RegExpMatch? match = RegExp(
            r'[Ss](\d{1,2})[Ee](\d{1,2})',
          ).firstMatch(filename);
          if (match != null) {
            season ??= int.tryParse(match.group(1)!);
            episode ??= int.tryParse(match.group(2)!);

            // Extract episode title from filename
            if (episodeTitle == null) {
              int afterPattern = match.end;
              String after = filename.substring(afterPattern).trim();
              after = after.replaceFirst(RegExp(r'^[\s\-\.]+'), '');
              if (after.isNotEmpty) {
                episodeTitle = after;
              }
            }

            // Extract show name from filename
            if (show == null || show.isEmpty) {
              String before = filename.substring(0, match.start).trim();
              before = before.replaceFirst(RegExp(r'[\s\-\.]+$'), '');
              if (before.isNotEmpty) {
                show = before;
                // For TV episodes, title should be the show name
                if (title == null || title.isEmpty) {
                  title = show;
                }
              }
            }
          }
        }
      }

      // Determine type
      String type = (season != null && episode != null) ? 'episode' : 'movie';

      // Movie titles written as "Title (Year)" (container title) read back as
      // the plain title so a re-search doesn't include the year twice.
      if (type == 'movie' && title != null) {
        final m = RegExp(r'^(.*\S)\s*\((\d{4})\)$').firstMatch(title.trim());
        if (m != null) {
          title = m.group(1);
          year ??= int.tryParse(m.group(2)!);
        }
      }

      debugPrint("📊 Found metadata:");
      debugPrint("   Title: ${title ?? 'N/A'}");
      debugPrint("   Year: ${year ?? 'N/A'}");
      debugPrint("   Type: $type");
      if (type == 'episode') {
        debugPrint("   Show: ${show ?? 'N/A'}");
        debugPrint("   Season: ${season ?? 'N/A'}");
        debugPrint("   Episode: ${episode ?? 'N/A'}");
        debugPrint("   Episode Title: ${episodeTitle ?? 'N/A'}");
      }
      debugPrint("=" * 60 + "\n");

      // Generate newName using user format settings (if provided)
      String newName;
      final ext = p.extension(filePath);

      if (type == 'episode' && season != null && episode != null) {
        // TV Show format - use user's series format template
        final String formatTemplate = settings?.seriesFormat ??
            "{series_name} - S{season_number}E{episode_number} - {episode_title}";

        Map<String, dynamic> context = {
          'series_name': title ?? show ?? 'Unknown Show',
          'season_number': season.toString().padLeft(settings?.seasonDigits ?? 2, '0'),
          'episode_number': episode.toString().padLeft(settings?.episodeDigits ?? 2, '0'),
          'episode_title': episodeTitle ?? '',
        };

        newName = createFormattedTitle(formatTemplate, context) + ext;
      } else {
        // Movie format - use user's movie format template
        final String formatTemplate =
            settings?.movieFormat ?? "{movie_name} ({year})";

        Map<String, dynamic> context = {
          'movie_name': title ?? 'Unknown Movie',
          'year': year?.toString() ?? '',
        };

        newName = createFormattedTitle(formatTemplate, context) + ext;
      }

      debugPrint("📝 Generated newName: $newName");
      debugPrint("=" * 60 + "\n");

      // Note: Cover extraction is skipped during initial file import for speed
      // Covers will be extracted later when needed (during rename/embed operations)
      Uint8List? coverBytes;

      // Create MatchResult with existing metadata
      return MatchResult(
        newName: newName, // Properly formatted name
        title: title ?? (type == 'episode' ? show : null),
        year: year,
        season: season,
        episode: episode,
        episodeTitle: episodeTitle,
        type: type,
        description: description,
        genres: genres,
        director: director,
        actors: actors,
        rating: rating,
        contentRating: contentRating,
        coverBytes: coverBytes, // Include extracted cover art as bytes
      );
    } catch (e) {
      debugPrint("❌ Error reading metadata: $e");
      debugPrint("=" * 60 + "\n");
      return null;
    }
  }

  /// Extract cover bytes from media file (wrapper around CoverExtractor)
  static Future<Uint8List?> extractCover(
    String filePath, {
    SettingsService? settings,
  }) async {
    return await CoverExtractor.extractCoverBytes(filePath, settings: settings);
  }
}
