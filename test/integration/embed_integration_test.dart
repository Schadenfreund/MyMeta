// Integration tests: run the real FFmpeg / MKVToolNix / AtomicParsley
// binaries against generated media files.
//
// Tool paths come from environment variables (see scripts/fetch-test-tools.ps1
// and scripts/run-integration-tests.ps1). Tests are skipped when unset.
@Tags(['integration'])
library;

import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/core/embed/embed_models.dart';
import 'package:mymeta/core/embed/metadata_embedder.dart';
import 'package:mymeta/core/media_probe.dart';
import 'package:path/path.dart' as p;

final _env = Platform.environment;
final _all = ToolSet(
  ffmpeg: _env['MYMETA_FFMPEG'],
  ffprobe: _env['MYMETA_FFPROBE'],
  mkvpropedit: _env['MYMETA_MKVPROPEDIT'],
  mkvmerge: _env['MYMETA_MKVMERGE'],
  atomicParsley: _env['MYMETA_ATOMICPARSLEY'],
);
final _ffmpegOnly = ToolSet(ffmpeg: _all.ffmpeg, ffprobe: _all.ffprobe);
final _haveTools = [
  _all.ffmpeg, _all.ffprobe, _all.mkvpropedit, _all.mkvmerge, _all.atomicParsley
].every((t) => t != null && File(t).existsSync());

const _movie = EmbedMetadata(
  containerTitle: 'His Girl Friday (1940)',
  title: 'His Girl Friday',
  year: 1940,
  description: 'Editor: "Walter" = schemer; reporter \\ Hildy: quits.',
  genres: ['Comedy', 'Romance', 'Crime'],
  director: 'Howard Hawks',
  actors: ['Cary Grant', 'Rosalind Russell'],
  rating: 7.8,
);

const _episode = EmbedMetadata(
  containerTitle: 'Breaking Bad S01E05: Gray Matter',
  title: 'Breaking Bad',
  year: 2008,
  season: 1,
  episode: 5,
  episodeTitle: 'Gray Matter',
  genres: ['Drama', 'Crime'],
  actors: ['Bryan Cranston'],
);

late Directory work;
late String srcMkv, srcMp4, coverJpg, coverPng, badCover;

Future<void> ff(List<String> args) async {
  final r = await Process.run(_all.ffmpeg!, ['-y', '-v', 'error', ...args],
      workingDirectory: work.path);
  if (r.exitCode != 0) throw StateError('ffmpeg failed: ${r.stderr}');
}

Future<MediaInfo> probe(String path) async =>
    (await MediaProbe.probe(_all.ffprobe!, path))!;

String sha(String path) =>
    sha256.convert(File(path).readAsBytesSync()).toString();

/// Fresh copy of a source sample for one test.
String copy(String src, String name) {
  final dst = p.join(work.path, name);
  File(src).copySync(dst);
  return dst;
}

void expectIntact(MediaInfo before, MediaInfo after) {
  expect(before.lossIn(after), isNull,
      reason: 'before: ${before.describe()}\nafter:  ${after.describe()}');
}

void main() {
  setUpAll(() async {
    if (!_haveTools) return;
    work = Directory.systemTemp.createTempSync('mymeta_it_');
    AppPaths.overrideRoot(work.path);
    final fontDir = p.join(Directory.current.path, 'design', 'fonts');
    File(p.join(work.path, 'a.srt'))
        .writeAsStringSync('1\n00:00:00,000 --> 00:00:01,000\nHello\n');

    // MKV: 1 video, 2 audio, 2 subtitles, 2 fonts — the layout from #15/#17.
    await ff([
      '-f', 'lavfi', '-i', 'testsrc=d=2:s=320x240:r=24',
      '-f', 'lavfi', '-i', 'sine=d=2',
      '-f', 'lavfi', '-i', 'sine=d=2:f=880',
      '-i', 'a.srt', '-i', 'a.srt',
      '-map', '0', '-map', '1', '-map', '2', '-map', '3', '-map', '4',
      '-c:v', 'libx264', '-c:a', 'aac', '-c:s', 'srt',
      '-attach', p.join(fontDir, 'Roboto-Regular.ttf'),
      '-metadata:s:t:0', 'mimetype=application/x-truetype-font',
      '-attach', p.join(fontDir, 'Roboto-Bold.ttf'),
      '-metadata:s:t:1', 'mimetype=application/x-truetype-font',
      'src.mkv',
    ]);
    // MP4: 1 video, 2 audio, 1 mov_text subtitle.
    await ff([
      '-f', 'lavfi', '-i', 'testsrc=d=2:s=320x240:r=24',
      '-f', 'lavfi', '-i', 'sine=d=2',
      '-f', 'lavfi', '-i', 'sine=d=2:f=880',
      '-i', 'a.srt',
      '-map', '0', '-map', '1', '-map', '2', '-map', '3',
      '-c:v', 'libx264', '-c:a', 'aac', '-c:s', 'mov_text',
      'src.mp4',
    ]);
    await ff(['-f', 'lavfi', '-i', 'color=red:s=300x450', '-frames:v', '1',
        'cover.jpg']);
    await ff(['-f', 'lavfi', '-i', 'color=blue:s=300x450', '-frames:v', '1',
        'cover.png']);
    File(p.join(work.path, 'bad.jpg')).writeAsStringSync('not an image');

    srcMkv = p.join(work.path, 'src.mkv');
    srcMp4 = p.join(work.path, 'src.mp4');
    coverJpg = p.join(work.path, 'cover.jpg');
    coverPng = p.join(work.path, 'cover.png');
    badCover = p.join(work.path, 'bad.jpg');
  });

  tearDownAll(() {
    AppPaths.overrideRoot(null);
    if (_haveTools && work.existsSync()) work.deleteSync(recursive: true);
  });

  final skip = _haveTools ? null : 'MYMETA_* tool paths not set';

  group('MKV', () {
    for (final variant in ['mkvpropedit', 'FFmpeg']) {
      final tools = variant == 'FFmpeg' ? _ffmpegOnly : _all;

      test('$variant keeps every stream, writes tags and one cover', () async {
        final file = copy(srcMkv, 'mkv_$variant.mkv');
        final before = await probe(file);

        for (var run = 1; run <= 2; run++) {
          final r = await MetadataEmbedder.embed(
              EmbedJob(filePath: file, metadata: _movie, coverPath: coverJpg),
              tools);
          expect(r.status, EmbedStatus.success, reason: r.message);
          expect(r.method, variant);
        }

        final after = await probe(file);
        expectIntact(before, after);
        expect(after.audio, 2);
        expect(after.subtitle, 2);
        expect(after.otherAttachments, 2);
        expect(after.otherAttachmentMimes,
            everyElement('application/x-truetype-font'));
        expect(after.images, 1, reason: 'second run must replace, not add');

        final tags = after.formatTags;
        // mkvpropedit: TITLE tag = plain title, segment title = formatted.
        // FFmpeg can only set one, so it uses the formatted title.
        expect(tags['title'],
            variant == 'mkvpropedit' ? 'His Girl Friday' : 'His Girl Friday (1940)');
        expect(tags['genre'], 'Comedy, Romance, Crime');
        expect(tags['director'], 'Howard Hawks');
        expect(tags['actor'], 'Cary Grant, Rosalind Russell');
        expect(tags['description'], _movie.description,
            reason: 'special characters must not be escaped into the tag');
      });

      test('$variant writes episode tags and keeps a PNG cover type', () async {
        final file = copy(srcMkv, 'ep_$variant.mkv');
        final r = await MetadataEmbedder.embed(
            EmbedJob(filePath: file, metadata: _episode, coverPath: coverPng),
            tools);
        expect(r.ok, isTrue, reason: r.message);
        final after = await probe(file);
        expect(after.formatTags['title'],
            variant == 'mkvpropedit' ? 'Breaking Bad' : 'Breaking Bad S01E05: Gray Matter');
        if (variant == 'mkvpropedit') {
          final info = await Process.run(_all.mkvmerge!, ['-J', file]);
          expect(info.stdout as String, contains('Breaking Bad S01E05: Gray Matter'),
              reason: 'segment title should be the formatted title');
        }
        expect(after.imageStreams.single.mimeType, 'image/png');
      });
    }

    test('cover-only mode leaves tags alone', () async {
      final file = copy(srcMkv, 'coveronly.mkv');
      final r = await MetadataEmbedder.embed(
          EmbedJob(
              filePath: file,
              metadata: _movie,
              coverPath: coverJpg,
              embedFields: false),
          _all);
      expect(r.ok, isTrue, reason: r.message);
      final after = await probe(file);
      expect(after.images, 1);
      expect(after.formatTags['genre'], isNull);
    });

    test('FFmpeg keeps unrelated images unless "remove all" is on', () async {
      final file = copy(srcMkv, 'poster.mkv');
      await ff(['-i', file, '-map', '0', '-c', 'copy', '-attach', coverPng,
          '-metadata:s:t:2', 'mimetype=image/png',
          '-metadata:s:t:2', 'filename=poster.png', 'poster2.mkv']);
      final withPoster = p.join(work.path, 'poster2.mkv');

      final keep = copy(withPoster, 'keep.mkv');
      var r = await MetadataEmbedder.embed(
          EmbedJob(filePath: keep, metadata: _movie, coverPath: coverJpg),
          _ffmpegOnly);
      expect(r.status, EmbedStatus.success, reason: r.message);
      expect((await probe(keep)).images, 2);

      final removeAll = copy(withPoster, 'removeall.mkv');
      r = await MetadataEmbedder.embed(
          EmbedJob(
              filePath: removeAll,
              metadata: _movie,
              coverPath: coverJpg,
              removeAllImages: true),
          _ffmpegOnly);
      expect(r.status, EmbedStatus.success, reason: r.message);
      final after = await probe(removeAll);
      expect(after.images, 1);
      expect(after.otherAttachments, 2);
    });
  }, skip: skip);

  group('MP4', () {
    for (final variant in ['AtomicParsley', 'FFmpeg']) {
      final tools = variant == 'FFmpeg' ? _ffmpegOnly : _all;

      test('$variant keeps streams, writes all genres and one cover', () async {
        final file = copy(srcMp4, 'mp4_$variant.mp4');
        final before = await probe(file);

        for (var run = 1; run <= 2; run++) {
          final r = await MetadataEmbedder.embed(
              EmbedJob(filePath: file, metadata: _movie, coverPath: coverJpg),
              tools);
          expect(r.status, EmbedStatus.success, reason: r.message);
          expect(r.method, variant);
        }

        final after = await probe(file);
        expectIntact(before, after);
        expect(after.audio, 2);
        expect(after.subtitle, 1);
        expect(after.images, 1, reason: 'second run must replace, not add');
        final tags = after.formatTags;
        expect(tags['title'], 'His Girl Friday (1940)');
        expect(tags['genre'], 'Comedy, Romance, Crime');
        expect(tags['artist'], 'Howard Hawks');
        expect(Directory(work.path).listSync().where(
                (e) => p.basename(e.path).contains('.mymeta-')),
            isEmpty,
            reason: 'temp files must be cleaned up');
      });
    }

    test('AtomicParsley writes cast and directors (iTunMOVI)', () async {
      final file = copy(srcMp4, 'movi.mp4');
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie), _all);
      expect(r.status, EmbedStatus.success, reason: r.message);
      final dump = await Process.run(_all.atomicParsley!, [file, '-t'],
          stdoutEncoding: utf8);
      final out = dump.stdout as String;
      expect(out, contains('iTunMOVI'));
      expect(out, contains('Rosalind Russell'));
      expect(out, contains('Howard Hawks'));
    });

    test('unusable cover → metadata written, cover skipped, streams intact',
        () async {
      final file = copy(srcMp4, 'badcover.mp4');
      final before = await probe(file);
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie, coverPath: badCover),
          _ffmpegOnly);
      expect(r.status, EmbedStatus.coverSkipped, reason: r.message);
      final after = await probe(file);
      expectIntact(before, after);
      expect(after.formatTags['genre'], 'Comedy, Romance, Crime');
    });
  }, skip: skip);

  group('Safety', () {
    test('FFmpeg without ffprobe refuses and leaves the file untouched',
        () async {
      final file = copy(srcMkv, 'noprobe.mkv');
      final hash = sha(file);
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie, coverPath: coverJpg),
          ToolSet(ffmpeg: _all.ffmpeg));
      expect(r.status, EmbedStatus.failed);
      expect(sha(file), hash);
    });

    test('broken FFmpeg path fails cleanly, original untouched', () async {
      final file = copy(srcMp4, 'nobin.mp4');
      final hash = sha(file);
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie),
          ToolSet(ffmpeg: p.join(work.path, 'missing.exe'), ffprobe: _all.ffprobe));
      expect(r.status, EmbedStatus.failed);
      expect(sha(file), hash);
    });

    test('"keep backup" stores an identical copy before modifying', () async {
      final file = copy(srcMkv, 'backup.mkv');
      final hash = sha(file);
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie, keepBackup: true), _all);
      expect(r.ok, isTrue, reason: r.message);
      expect(r.backupPath, isNotNull);
      expect(p.isWithin(AppPaths.backups, r.backupPath!), isTrue);
      expect(sha(r.backupPath!), hash);
      expect(sha(file), isNot(hash));
    });

    test('unsupported format is skipped, not failed', () async {
      final file = p.join(work.path, 'clip.avi');
      File(file).writeAsStringSync('x');
      final r = await MetadataEmbedder.embed(
          EmbedJob(filePath: file, metadata: _movie), _all);
      expect(r.status, EmbedStatus.skipped);
    });
  }, skip: skip);
}
