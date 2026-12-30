import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/backend/core_backend.dart';
import 'package:mymeta/backend/filename_parser.dart';
import 'package:mymeta/backend/match_result.dart';

void main() {
  void episode(String path, String title, int season, int episode) =>
      test('series: $path', () {
        final r = FilenameParser.parse(path);
        expect((r.type, r.title, r.season, r.episode),
            ('episode', title, season, episode));
      });
  void movie(String path, String title, int? year) =>
      test('movie: $path', () {
        final r = FilenameParser.parse(path);
        expect((r.type, r.title, r.year), ('movie', title, year));
        expect((r.season, r.episode), (null, null));
      });

  episode('Show.Name.S01E02.1080p.mkv', 'Show Name', 1, 2);
  episode('Show.S01E100.mkv', 'Show', 1, 100);
  episode('Show.S01E1001.mkv', 'Show', 1, 1001);
  episode('Show S01 E02.mkv', 'Show', 1, 2);
  episode('Show.S01.E02.mkv', 'Show', 1, 2);
  episode('Show Season 1 Episode 2.mkv', 'Show', 1, 2);
  episode('Show - 1x02 - Pilot.mkv', 'Show', 1, 2);
  episode('Show (2010) - S02E03.mkv', 'Show', 2, 3);
  episode('Space 1999 S01E01.mkv', 'Space 1999', 1, 1);
  episode('Show - 05.mkv', 'Show', 1, 5);
  episode('[Group] Some Show - 12v2 [1080p].mkv', 'Some Show', 1, 12);
  episode('Show/Season 01/02 - Pilot.mkv', 'Show', 1, 2);
  episode('Show (2010)/S03/Episode 7.mkv', 'Show', 3, 7);
  episode('Show/Season 2/S02E04.mkv', 'Show', 2, 4);

  movie('Movie.Name.2010.1920x1080.mkv', 'Movie Name', 2010);
  movie('Movie.Name.(2010).x264.mkv', 'Movie Name', 2010);
  movie('Movie.Name.2010.DD5.1x264.mkv', 'Movie Name', 2010);
  movie('2012.mkv', '2012', null);
  movie('2012 (2009).mkv', '2012', 2009);
  movie('2001 A Space Odyssey.mkv', '2001 A Space Odyssey', null);
  movie('Blade Runner 2049.mkv', 'Blade Runner 2049', null);
  movie('Blade.Runner.2049.2017.mkv', 'Blade Runner 2049', 2017);
  movie('Spider-Man - Homecoming (2017).mkv', 'Spider Man Homecoming', 2017);
  movie('Movie - 720p.mkv', 'Movie 720p', null);

  group('new names', () {
    String name(MatchResult m, {String movie = '{movie_name} ({year})'}) =>
        CoreBackend.formatFileName(m,
            extension: '.mkv',
            seriesFormat:
                '{series_name} - S{season_number}E{episode_number} - {episode_title}',
            movieFormat: movie,
            episodeDigits: 3);

    test('missing values leave no trace', () {
      expect(name(MatchResult(newName: '', type: 'movie', title: 'X')), 'X.mkv');
      expect(
          name(MatchResult(
              newName: '', type: 'episode', title: 'X', season: 1, episode: 2)),
          'X - S01E002.mkv');
      expect(
          name(MatchResult(newName: '', type: 'movie', title: 'X'),
              movie: '{year} - {movie_name}'),
          'X.mkv');
    });
    test('complete names are used exactly as formatted', () {
      expect(
          name(MatchResult(newName: '', type: 'movie', title: 'A  B', year: 2001)),
          'A  B (2001).mkv');
    });
  });
}
