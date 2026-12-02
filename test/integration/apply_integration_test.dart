// End-to-end: FileStateService.renameFiles with real tools resolved the way
// the app resolves them (tool folders configured in Settings).
@Tags(['integration'])
library;

import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/backend/media_record.dart';
import 'package:mymeta/core/app_log.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/core/media_probe.dart';
import 'package:mymeta/services/file_state_service.dart';
import 'package:mymeta/services/settings_service.dart';
import 'package:mymeta/services/tool_resolver.dart';
import 'package:path/path.dart' as p;

final _env = Platform.environment;
String? _dir(String key) {
  final v = _env[key];
  return v == null ? null : p.dirname(v);
}

final _have = ['MYMETA_FFMPEG', 'MYMETA_FFPROBE', 'MYMETA_MKVPROPEDIT', 'MYMETA_ATOMICPARSLEY']
    .every((k) => _env[k] != null && File(_env[k]!).existsSync());

void main() {
  late Directory root, media;
  late SettingsService settings;

  Future<void> ff(List<String> args) async {
    final r = await Process.run(_env['MYMETA_FFMPEG']!, ['-y', '-v', 'error', ...args],
        workingDirectory: media.path);
    if (r.exitCode != 0) throw StateError('${r.stderr}');
  }

  setUp(() async {
    if (!_have) return;
    root = Directory.systemTemp.createTempSync('mymeta_apply_');
    media = Directory(p.join(root.path, 'media'))..createSync();
    AppPaths.overrideRoot(root.path);
    AppLog.enableFile();
    ToolResolver.clearCache();
    settings = SettingsService();
    await settings.setFFmpegPath(_dir('MYMETA_FFMPEG')!);
    await settings.setMkvpropeditPath(_dir('MYMETA_MKVPROPEDIT')!);
    await settings.setAtomicParsleyPath(_dir('MYMETA_ATOMICPARSLEY')!);

    for (final name in ['show.s01e01.mkv', 'show.s01e02.mkv']) {
      await ff(['-f', 'lavfi', '-i', 'testsrc=d=1:s=160x120', '-f', 'lavfi',
          '-i', 'sine=d=1', '-f', 'lavfi', '-i', 'sine=d=1:f=600',
          '-map', '0', '-map', '1', '-map', '2', '-c:v', 'libx264',
          '-c:a', 'aac', name]);
    }
    await ff(['-f', 'lavfi', '-i', 'testsrc=d=1:s=160x120', '-f', 'lavfi',
        '-i', 'sine=d=1', '-c:v', 'libx264', '-c:a', 'aac', 'movie.mp4']);
    await ff(['-f', 'lavfi', '-i', 'color=green:s=200x300', '-frames:v', '1',
        p.join(root.path, 'cover.jpg')]);
  });

  tearDown(() async {
    if (!_have) return;
    await AppLog.close();
    AppPaths.overrideRoot(null);
    ToolResolver.clearCache();
    root.deleteSync(recursive: true);
  });

  test('apply renames, embeds with the primary tools, and undo restores names',
      () async {
    final s = FileStateService();
    await s.addFiles(
        media.listSync().map((e) => XFile(e.path)).toList()
          ..sort((a, b) => a.path.compareTo(b.path)),
        settings: settings);
    final cover = File(p.join(root.path, 'cover.jpg')).readAsBytesSync();

    for (var i = 0; i < s.inputFiles.length; i++) {
      final f = s.inputFiles[i].fileName;
      final ep = f.startsWith('show') ? int.parse(f.substring(9, 11)) : 0;
      s.updateManualMatch(
        i,
        f.startsWith('show')
            ? MatchResult(
                newName: 'Show - S01E0$ep.mkv',
                title: 'Show',
                type: 'episode',
                season: 1,
                episode: ep,
                episodeTitle: 'Ep $ep',
                genres: ['Drama'],
                coverBytes: cover)
            : MatchResult(
                newName: 'Film (1999).mp4',
                title: 'Film',
                year: 1999,
                type: 'movie',
                genres: ['Action', 'Sci-Fi'],
                director: 'Someone',
                coverBytes: cover),
      );
    }

    final summary = await s.renameFiles(settings: settings);
    final messages = s.inputFiles.map((r) => '${r.fileName}: ${r.outcome?.message}').join('\n');
    expect(summary.failed, 0, reason: messages);
    expect(summary.succeeded, 3, reason: messages);
    expect(s.inputFiles.every((r) => r.outcome!.status == ApplyStatus.done), isTrue,
        reason: messages);
    // The UI says what happened in plain words; which tool did the work is
    // only recorded in the log.
    expect(messages, contains('Info and cover saved'));
    expect(messages, isNot(contains('mkvpropedit')));
    await AppLog.flush();
    final log = File(AppLog.logFile).readAsStringSync();
    expect(log, contains('[mkvpropedit]'));
    expect(log, contains('[AtomicParsley]'));

    final names = media.listSync().map((e) => p.basename(e.path)).toList()..sort();
    expect(names, ['Film (1999).mp4', 'Show - S01E01.mkv', 'Show - S01E02.mkv']);

    final mp4 = (await MediaProbe.probe(
        _env['MYMETA_FFPROBE']!, p.join(media.path, 'Film (1999).mp4')))!;
    expect(mp4.formatTags['genre'], 'Action, Sci-Fi');
    expect(mp4.images, 1);
    final mkv = (await MediaProbe.probe(
        _env['MYMETA_FFPROBE']!, p.join(media.path, 'Show - S01E02.mkv')))!;
    expect(mkv.audio, 2);
    expect(mkv.images, 1);

    // No temp or cache leftovers next to the media.
    expect(media.listSync().where((e) => p.basename(e.path).startsWith('.')), isEmpty);

    final undo = FileStateService().undo();
    expect(undo.restored, 3);
    final restored = media.listSync().map((e) => p.basename(e.path)).toList()..sort();
    expect(restored, ['movie.mp4', 'show.s01e01.mkv', 'show.s01e02.mkv']);
  }, skip: _have ? null : 'MYMETA_* tool paths not set');
}
