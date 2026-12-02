import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/core/embed/embed_models.dart';
import 'package:mymeta/core/embed/mkv_writer.dart';
import 'package:mymeta/core/embed/mp4_writer.dart';
import 'package:mymeta/core/media_probe.dart';
import 'package:mymeta/core/safe_file.dart';
import 'package:mymeta/core/tool_runner.dart';
import 'package:path/path.dart' as p;

const _probeJson = '''
{"streams":[
 {"index":0,"codec_type":"video","codec_name":"h264"},
 {"index":1,"codec_type":"audio"},{"index":2,"codec_type":"audio"},
 {"index":3,"codec_type":"subtitle"},
 {"index":4,"codec_type":"attachment","tags":{"mimetype":"application/x-truetype-font","filename":"a.ttf"}},
 {"index":5,"codec_type":"video","codec_name":"mjpeg","disposition":{"attached_pic":1},"tags":{"mimetype":"image/jpeg","filename":"cover.jpg"}}
],"format":{"duration":"120.5","tags":{"TITLE":"X"}}}
''';

void main() {
  group('MediaProbe', () {
    test('classifies streams; image attachments are not video', () {
      final info = MediaProbe.parse(_probeJson)!;
      expect(info.video, 1);
      expect(info.audio, 2);
      expect(info.subtitle, 1);
      expect(info.otherAttachments, 1);
      expect(info.images, 1);
      expect(info.durationSeconds, 120.5);
      expect(info.formatTags['title'], 'X');
    });

    test('lossIn detects dropped audio and fonts relabelled as images', () {
      final before = MediaProbe.parse(_probeJson)!;
      final droppedAudio = MediaProbe.parse(
          _probeJson.replaceFirst('{"index":2,"codec_type":"audio"},', ''))!;
      expect(before.lossIn(droppedAudio), contains('audio 2→1'));

      // The #17 failure mode: the font gets mimetype image/jpeg.
      final relabelled = MediaProbe.parse(_probeJson.replaceFirst(
          'application/x-truetype-font', 'image/jpeg'))!;
      expect(before.lossIn(relabelled), contains('font/attachment 1→0'));

      final shorter = MediaProbe.parse(
          _probeJson.replaceFirst('"120.5"', '"60.0"'))!;
      expect(before.lossIn(shorter), contains('duration'));

      expect(before.lossIn(before), isNull);
    });

    test('garbage input returns null', () {
      expect(MediaProbe.parse('not json'), isNull);
    });
  });

  group('MkvWriter', () {
    test('selects only cover images, never fonts', () {
      const json = '''{"attachments":[
        {"content_type":"application/x-truetype-font","file_name":"cover-font.ttf","id":1,"properties":{"uid":1}},
        {"content_type":"image/jpeg","file_name":"Cover.jpg","id":2,"properties":{"uid":2}},
        {"content_type":"image/png","file_name":"poster.png","id":3,"properties":{"uid":3}}]}''';
      expect(MkvWriter.selectCoverAttachments(json, removeAllImages: false), [2]);
      expect(MkvWriter.selectCoverAttachments(json, removeAllImages: true), [2, 3]);
      expect(MkvWriter.selectCoverAttachments('{}', removeAllImages: true), isEmpty);
    });

    test('tag XML escapes special characters and joins lists', () {
      final xml = MkvWriter.buildTagsXml(const EmbedMetadata(
        containerTitle: 'A & B (2000)',
        title: 'A & B <x>',
        genres: ['Drama', 'Crime'],
        actors: ['O\'Neil'],
      ))!;
      expect(xml, contains('<String>A &amp; B &lt;x&gt;</String>'));
      expect(xml, contains('<String>Drama, Crime</String>'));
      expect(xml, contains('O&apos;Neil'));
    });
  });

  group('Mp4Writer', () {
    test('writes all genres, director as artist, iTunMOVI people', () {
      final args = Mp4Writer.buildArgs(const EmbedMetadata(
        containerTitle: 'His Girl Friday (1940)',
        title: 'His Girl Friday',
        genres: ['Comedy', 'Romance', 'Crime'],
        director: 'Howard Hawks',
        actors: ['Cary Grant'],
      ));
      String after(String flag) => args[args.indexOf(flag) + 1];
      expect(after('--genre'), 'Comedy, Romance, Crime');
      expect(after('--artist'), 'Howard Hawks');
      final movi = after('--rDNSatom');
      expect(movi, contains('<key>cast</key>'));
      expect(movi, contains('Cary Grant'));
      expect(movi, contains('<key>directors</key>'));
      expect(args, containsAllInOrder(['name=iTunMOVI', 'domain=com.apple.iTunes']));
    });

    test('short description is truncated, long description kept', () {
      final long = 'x' * 600;
      final args = Mp4Writer.buildArgs(
          EmbedMetadata(containerTitle: 'T', description: long));
      expect(args[args.indexOf('--description') + 1].length,
          Mp4Writer.maxShortDescription);
      expect(args[args.indexOf('--longdesc') + 1], long);
    });
  });

  group('EmbedMetadata', () {
    test('container titles', () {
      expect(EmbedMetadata.buildContainerTitle(title: 'Inception', year: 2010),
          'Inception (2010)');
      expect(
          EmbedMetadata.buildContainerTitle(
              title: 'Show', season: 1, episode: 5, episodeTitle: 'Pilot',
              episodeDigits: 3),
          'Show S01E005: Pilot');
      expect(EmbedMetadata.buildContainerTitle(title: 'Show', season: 2, episode: 3),
          'Show S02E03');
    });

    test('fromMatch trims empty values', () {
      final m = EmbedMetadata.fromMatch(MatchResult(
          newName: 'x', title: ' T ', genres: ['', ' Drama '], director: ' '));
      expect(m.title, 'T');
      expect(m.genres, ['Drama']);
      expect(m.director, isNull);
    });
  });

  group('SafeFile / AppPaths', () {
    late Directory dir;
    setUp(() => dir = Directory.systemTemp.createTempSync('mymeta_safe_'));
    tearDown(() {
      AppPaths.overrideRoot(null);
      dir.deleteSync(recursive: true);
    });

    test('replace swaps content and leaves no leftovers', () {
      final orig = p.join(dir.path, 'm.mkv');
      final temp = p.join(dir.path, 'm.tmp.mkv');
      File(orig).writeAsStringSync('old');
      File(temp).writeAsStringSync('new');
      SafeFile.replace(orig, temp);
      expect(File(orig).readAsStringSync(), 'new');
      expect(dir.listSync().map((e) => p.basename(e.path)), ['m.mkv']);
    });

    test('replace with a missing replacement keeps the original', () {
      final orig = p.join(dir.path, 'm.mkv');
      File(orig).writeAsStringSync('old');
      expect(() => SafeFile.replace(orig, p.join(dir.path, 'nope.mkv')),
          throwsA(isA<FileSystemException>()));
      expect(File(orig).readAsStringSync(), 'old');
    });

    test('backup copies into UserData/Backups without clobbering', () async {
      AppPaths.overrideRoot(dir.path);
      final orig = p.join(dir.path, 'm.mkv');
      File(orig).writeAsStringSync('data');
      final b1 = await SafeFile.backup(orig);
      final b2 = await SafeFile.backup(orig);
      expect(b1, isNot(b2));
      expect(p.isWithin(AppPaths.backups, b1), isTrue);
      expect(File(b2).readAsStringSync(), 'data');
    });

    test('writability check passes on a temp folder', () {
      AppPaths.overrideRoot(dir.path);
      expect(AppPaths.checkWritable(), isNull);
    });

    test('temp files never collide', () {
      AppPaths.overrideRoot(dir.path);
      final a = AppPaths.tempFile('cover', '.img');
      final b = AppPaths.tempFile('cover', '.img');
      expect(a, isNot(b));
    });
  });

  group('ToolRunner', () {
    test('missing executable fails cleanly instead of throwing', () async {
      final r = await ToolRunner.run(r'Z:\definitely\missing.exe', ['-v']);
      expect(r.ok, isFalse);
      expect(r.failureReason, contains('could not start'));
    });

    test('hung tool is killed after the timeout', () async {
      final r = await ToolRunner.run(
        Platform.isWindows ? 'powershell.exe' : 'sleep',
        Platform.isWindows
            ? ['-NoProfile', '-Command', 'Start-Sleep -Seconds 30']
            : ['30'],
        timeout: const Duration(seconds: 2),
      );
      expect(r.timedOut, isTrue);
      expect(r.ok, isFalse);
    });
  });
}
