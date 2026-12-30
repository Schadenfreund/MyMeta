import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymeta/backend/core_backend.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/backend/poster_search.dart';
import 'package:mymeta/utils/http_client.dart';

/// The cover picker must agree with the metadata search about which title and
/// which poster come first.
void main() {
  setUp(ApiClient.clearCache);

  // Two films called "Dune"; two shows called "Shadow", only #21 has S02E03.
  http.Response reply(http.Request r) {
    Map<String, Object?> images(String name) => {
          'posters': [
            {'file_path': '/$name-gallery.jpg', 'vote_count': 9},
          ]
        };
    final body = switch (r.url.path.replaceFirst('/3', '')) {
      '/search/movie' => {
          'results': [
            {'id': 11, 'title': 'Dune', 'release_date': '2021-01-01', 'poster_path': '/m11.jpg'},
            {'id': 12, 'title': 'Dune', 'release_date': '1984-01-01', 'poster_path': '/m12.jpg'},
          ]
        },
      '/movie/11' => {'poster_path': '/m11.jpg'},
      '/movie/12' => {'poster_path': '/m12.jpg'},
      '/movie/11/images' => images('m11'),
      '/movie/12/images' => images('m12'),
      '/search/tv' => {
          'results': [
            {'id': 20, 'name': 'Shadow', 'poster_path': '/t20.jpg'},
            {'id': 21, 'name': 'Shadow', 'poster_path': '/t21.jpg'},
          ]
        },
      '/tv/20' => {'id': 20, 'poster_path': '/t20.jpg'},
      '/tv/21' => {'id': 21, 'poster_path': '/t21.jpg'},
      '/tv/20/images' => images('t20'),
      '/tv/21/images' => images('t21'),
      '/tv/21/season/2' => {'poster_path': '/t21s2.jpg'},
      '/tv/21/season/2/images' => images('t21s2'),
      '/tv/21/season/2/episode/3' => {'name': 'Third'},
      _ => null,
    };
    return body == null
        ? http.Response('{}', 404)
        : http.Response(jsonEncode(body), 200);
  }

  Future<T> online<T>(Future<T> Function() f) =>
      http.runWithClient(f, () => MockClient((r) async => reply(r)));

  Future<List<String>> posters(MatchResult? match,
          {String? query, bool isMovie = true, bool preferSeason = false}) async =>
      (await online(() => PosterSearch.find(
                source: 'tmdb',
                apiKey: 'k',
                query: query ?? match!.title!,
                isMovie: isMovie,
                match: match,
                preferSeason: preferSeason,
              )))
          .map((u) => u.split('/').last)
          .toList();

  Future<MatchResult> batch(
          {required String title, int? year, int? season, int? episode, bool useSeasonPoster = false}) async =>
      (await online(() => CoreBackend.searchMetadata(
                title: title,
                year: year,
                isMovie: season == null,
                source: 'tmdb',
                apiKey: 'k',
                season: season,
                episode: episode,
                useSeasonPoster: useSeasonPoster,
              )))
          .first;

  test('movie: first poster is the one the search used', () async {
    final match = await batch(title: 'Dune', year: 1984);
    final found = await posters(match);
    expect(match.posterUrl, endsWith('/m12.jpg'));
    expect(found, ['m12.jpg', 'm12-gallery.jpg']);
    expect(match.alternativePosterUrls!.first, match.posterUrl);
  });

  test('movie known only from its file: the year decides', () async {
    final found = await posters(
        MatchResult(newName: '', title: 'Dune', year: 1984, type: 'movie'));
    expect(found, ['m12.jpg', 'm12-gallery.jpg', 'm11.jpg']);
  });

  test('series: same show as the search, matched or not', () async {
    for (final useSeason in [false, true]) {
      final match = await batch(
          title: 'Shadow', season: 2, episode: 3, useSeasonPoster: useSeason);
      expect(match.tmdbId, 21);
      final first = match.posterUrl!.split('/').last;
      expect(first, useSeason ? 't21s2.jpg' : 't21.jpg');
      final unmatched = MatchResult(
          newName: '', title: 'Shadow', type: 'episode', season: 2, episode: 3);
      for (final m in [match, unmatched]) {
        final found = await posters(m, isMovie: false, preferSeason: useSeason);
        expect(found.first, first);
      }
    }
  });

  test('typing another title or type ignores the old match', () async {
    final match = await batch(title: 'Dune', year: 1984);
    expect((await posters(match, query: 'Dune 2021')).first, 'm11.jpg');
    expect((await posters(match, query: 'Dune', isMovie: false)).first, 't20.jpg');
  });

  test('the picker starts with the provider the match came from', () {
    MatchResult m({int? tmdb, String? imdb, String? poster}) => MatchResult(
        newName: '', tmdbId: tmdb, imdbId: imdb, posterUrl: poster);
    expect(m(tmdb: 1, imdb: 'tt1').source, 'tmdb');
    expect(m(imdb: 'tt1').source, 'omdb');
    expect(m(poster: 'https://cdn.myanimelist.net/a.jpg').source, 'anidb');
    expect(m().source, isNull);
  });
}
