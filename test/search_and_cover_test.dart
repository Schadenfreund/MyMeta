import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/backend/media_record.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/services/file_state_service.dart';
import 'package:mymeta/services/poster_cache_service.dart';
import 'package:mymeta/services/settings_service.dart';
import 'package:mymeta/services/tool_resolver.dart';
import 'package:mymeta/utils/http_client.dart';

/// Bulk search and cover handling, against a fake TMDB.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const thumbnails = MethodChannel('com.mymeta/thumbnail');
  late Directory root;
  late SettingsService settings;

  Uint8List picture(int fill) =>
      Uint8List.fromList([0xFF, 0xD8, ...List.filled(20000, fill)]);

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mymeta_search_');
    AppPaths.overrideRoot(root.path);
    ApiClient.clearCache();
    ToolResolver.clearCache();
    settings = SettingsService();
    await settings.setTmdbApiKey('key');
  });
  tearDown(() {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(thumbnails, null);
    AppPaths.overrideRoot(null);
    root.deleteSync(recursive: true);
  });

  http.Response json(Object o) => http.Response(jsonEncode(o), 200,
      headers: {'content-type': 'application/json'});

  /// Knows the movie "New" and the series "Show"; everything else is unknown.
  Future<T> online<T>(Future<T> Function() body,
          {bool poster = true, List<Uri>? log}) =>
      http.runWithClient(
          body,
          () => MockClient((r) async {
                log?.add(r.url);
                final path = r.url.path;
                final query = r.url.queryParameters['query'];
                if (r.url.host.contains('image')) {
                  return poster
                      ? http.Response.bytes(picture(9), 200)
                      : http.Response('', 503);
                }
                if (path.endsWith('search/movie')) {
                  return json({
                    'results': [
                      if (query == 'New')
                        {'id': 1, 'title': 'New', 'release_date': '2002-01-01', 'poster_path': '/n.jpg'},
                    ]
                  });
                }
                if (path.endsWith('search/tv')) {
                  return json({
                    'results': [
                      if (query == 'Show')
                        {'id': 2, 'name': 'Show', 'first_air_date': '2002-01-01', 'poster_path': '/s.jpg'},
                    ]
                  });
                }
                return json({'name': 'Pilot', 'id': 1});
              }));

  FileStateService load(Map<String, MatchResult> files) {
    final s = FileStateService();
    files.forEach((name, match) {
      s.inputFiles.add(MediaRecord('${root.path}/$name'));
      s.matchResults.add(match);
    });
    return s;
  }

  MatchResult old() => MatchResult(
      newName: 'Old.mkv', title: 'Old', type: 'movie', coverBytes: picture(1));

  test('a match replaces the old info and cover', () async {
    final s = load({'New.2002.mkv': old()});
    final summary = await online(
        () => s.searchAll([SearchRequest(s.inputFiles[0], title: 'New')], settings));
    expect(summary.found, 1);
    expect(s.matchResults[0].title, 'New');
    expect(s.matchResults[0].coverBytes![5], 9);
    expect(s.inputFiles[0].outcome, isNull);
    expect(s.inputFiles[0].autoMatched, isTrue);
  });

  test('no match is reported, not counted as found', () async {
    final s = load({
      'a.mkv': old(),
      'New.2002.mkv': MatchResult(newName: ''),
    });
    final summary = await online(() => s.searchAll([
          SearchRequest(s.inputFiles[0], title: 'Unknown'),
          SearchRequest(s.inputFiles[1]),
        ], settings));
    expect((summary.found, summary.notFound, summary.failed), (1, 1, 0));
    expect(s.matchResults[0].title, 'Old');
    expect(s.inputFiles[0].outcome!.status, ApplyStatus.skipped);
    expect(s.inputFiles[0].outcome!.message, contains('old info and cover'));
    expect(s.matchResults[1].title, 'New');
    expect(s.isSearching, isFalse);
    expect(s.isLoading, isFalse);
  });

  test('no connection counts as failed, not as "no match"', () async {
    final s = load({'New.2002.mkv': MatchResult(newName: '')});
    final summary = await http.runWithClient(
        () => s.searchAll([SearchRequest(s.inputFiles[0])], settings),
        () => MockClient((_) async => throw const SocketException('offline')));
    expect((summary.failed, summary.notFound), (1, 0));
  });

  test('the user can search a file as series', () async {
    final s = load({'Show.2002.mkv': MatchResult(newName: '')});
    expect(s.typeOf(0), 'movie');
    await online(() => s.searchAll(
        [SearchRequest(s.inputFiles[0], title: 'Show', type: 'episode')], settings));
    expect(s.matchResults[0].type, 'episode');
    expect(s.typeOf(0), 'episode');
    expect(s.inputFiles[0].outcome!.message, contains('number is missing'));
  });

  test('season and episode known from the file are used', () async {
    final urls = <Uri>[];
    final s = load({
      'video.mkv': MatchResult(
          newName: '', title: 'Show', type: 'episode', season: 3, episode: 104)
    });
    await online(
        () => s.searchAll([SearchRequest(s.inputFiles[0], title: 'Show')], settings),
        log: urls);
    expect(urls.map((u) => u.path), contains(endsWith('season/3/episode/104')));
    expect(s.matchResults[0].newName, 'Show - S03E104 - Pilot.mkv');
  });

  test('background reading never puts the old cover on a new match', () async {
    final gate = Completer<void>();
    var calls = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(thumbnails, (_) async {
      if (calls++ == 0) await gate.future;
      return picture(1);
    });
    final s = load({
      'a.mkv': MatchResult(newName: ''),
      'New.2002.mkv': MatchResult(newName: ''),
    });
    final reading = s.extractCoversInBackground(settings: settings);
    await online(() => s.searchAll([SearchRequest(s.inputFiles[1])], settings),
        poster: false);
    gate.complete();
    await reading;
    expect(s.matchResults[0].coverFromFile, isTrue);
    expect(s.matchResults[1].posterUrl, endsWith('/n.jpg'));
    expect(s.matchResults[1].coverBytes, isNull);
  });

  test('a new cover is no longer marked as coming from the file', () {
    final m = old().copyWith(coverBytes: picture(1), coverFromFile: true);
    expect(m.copyWith(title: 'x').coverFromFile, isTrue);
    expect(m.copyWith(coverBytes: picture(2)).coverFromFile, isFalse);
  });

  test('poster cache: one download per poster, never the wrong poster', () async {
    final urls = <Uri>[];
    Future<int> fetch(String url) async {
      final path = await PosterCacheService.downloadAndCachePoster(
          posterUrl: url, title: 'T', year: 2000, mediaType: 'tv', season: 1);
      return File(path!).readAsBytesSync()[5];
    }

    await http.runWithClient(() async {
      expect(
          await Future.wait([for (var i = 0; i < 3; i++) fetch('https://x/1.jpg')]),
          [1, 1, 1]);
      expect(await fetch('https://x/2.jpg'), 2);
      expect(await fetch('https://x/1.jpg'), 1);
    }, () => MockClient((r) async {
          urls.add(r.url);
          return http.Response.bytes(picture(r.url.path == '/1.jpg' ? 1 : 2), 200);
        }));
    expect(urls, hasLength(2));
    expect(Directory(AppPaths.cachedPosters).listSync(), hasLength(2));
  });

  test('the year decides between films with the same title', () async {
    final s = load({'Dune & Co (1984).mkv': MatchResult(newName: '')});
    String? query;
    await http.runWithClient(
        () => s.searchAll([SearchRequest(s.inputFiles[0])], settings),
        () => MockClient((r) async {
              if (r.url.path.endsWith('search/movie')) {
                query = r.url.queryParameters['query'];
                return json({
                  'results': [
                    {'id': 1, 'title': 'Dune', 'release_date': '2021-09-15'},
                    {'id': 2, 'title': 'Dune', 'release_date': '1984-12-14'},
                  ]
                });
              }
              return json({});
            }));
    expect(query, 'Dune & Co');
    expect(s.matchResults[0].year, 1984);
    expect(s.matchResults[0].searchResults, hasLength(2));
  });

  test('requests are limited and server errors are retried', () async {
    var active = 0, most = 0;
    final seen = <String>{};
    final results = await http.runWithClient(
        () => Future.wait([
              for (var i = 0; i < 30; i++)
                ApiClient.getJson(Uri.parse('https://x/$i')),
            ]),
        () => MockClient((r) async {
              most = ++active > most ? active : most;
              await Future.delayed(const Duration(milliseconds: 5));
              active--;
              return seen.add(r.url.path) ? http.Response('', 503) : json({'ok': 1});
            }));
    expect(results.every((r) => r?['ok'] == 1), isTrue);
    expect(most, lessThanOrEqualTo(8));
  });
}
