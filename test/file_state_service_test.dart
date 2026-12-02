import 'dart:io';

import 'package:cross_file/cross_file.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/backend/match_result.dart';
import 'package:mymeta/backend/media_record.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/services/file_state_service.dart';
import 'package:mymeta/services/settings_service.dart';
import 'package:mymeta/services/tool_resolver.dart';
import 'package:path/path.dart' as p;

/// Apply pipeline tests with embedding switched off (rename only), so they
/// run without any external tools. Embedding is covered by
/// test/integration/.
void main() {
  late Directory root;
  late Directory media;
  late SettingsService settings;

  setUp(() async {
    root = Directory.systemTemp.createTempSync('mymeta_fss_');
    media = Directory(p.join(root.path, 'media'))..createSync();
    AppPaths.overrideRoot(root.path);
    ToolResolver.clearCache();
    settings = SettingsService();
    await settings.setDoCover(false);
    await settings.setDoEmbedFields(false);
  });

  tearDown(() {
    AppPaths.overrideRoot(null);
    root.deleteSync(recursive: true);
  });

  String file(String name) {
    final path = p.join(media.path, name);
    File(path).writeAsStringSync(name);
    return path;
  }

  List<String> names() =>
      media.listSync().map((e) => p.basename(e.path)).toList()..sort();

  Future<FileStateService> load(List<String> paths) async {
    final s = FileStateService();
    await s.addFiles(paths.map(XFile.new).toList(), settings: settings);
    return s;
  }

  MatchResult movie(String newName) =>
      MatchResult(newName: newName, title: 'Movie', type: 'movie', year: 2001);

  test('batch with duplicate target names keeps every file', () async {
    final s = await load([file('a.mkv'), file('b.mkv')]);
    s.updateManualMatch(0, movie('Movie (2001).mkv'));
    s.updateManualMatch(1, movie('Movie (2001).mkv'));

    final summary = await s.renameFiles(settings: settings);

    expect(summary.failed, 0);
    expect(names(), ['Movie (2001) (2).mkv', 'Movie (2001).mkv']);
    expect(s.inputFiles[1].outcome!.status, ApplyStatus.warning);
    expect(s.inputFiles[1].outcome!.message, contains('Name already taken'));
    expect(s.inputFiles.every((r) => r.isRenamed), isTrue);
  });

  test('unmatched file is skipped and does not abort the batch', () async {
    final s = await load([file('matched.mkv'), file('unmatched.mkv')]);
    s.updateManualMatch(0, movie('Good Name.mkv'));

    final summary = await s.renameFiles(settings: settings);

    expect(summary.succeeded, 1);
    expect(summary.skipped, 1);
    expect(names(), ['Good Name.mkv', 'unmatched.mkv']);
    expect(s.inputFiles[1].outcome!.status, ApplyStatus.skipped);
    expect(s.inputFiles[1].isRenamed, isFalse);
  });

  test('missing extension is added and invalid characters removed', () async {
    final s = await load([file('x.mkv')]);
    s.updateManualMatch(0, movie('Who: Are "You"?'));
    await s.renameFiles(settings: settings);
    expect(names(), ['Who - Are You.mkv']);
  });

  test('already applied files are not processed again', () async {
    final s = await load([file('a.mkv')]);
    s.updateManualMatch(0, movie('First.mkv'));
    await s.renameFiles(settings: settings);
    s.updateManualMatch(0, movie('Second.mkv'));
    final summary = await s.renameFiles(settings: settings);
    expect(summary.total, 0);
    expect(names(), ['First.mkv']);
  });

  test('reset after apply works on the renamed path', () async {
    final s = await load([file('a.mkv')]);
    s.updateManualMatch(0, movie('First.mkv'));
    await s.renameFiles(settings: settings);
    s.resetRenamedStatus(0);
    expect(s.inputFiles[0].fullFilePath, p.join(media.path, 'First.mkv'));
    s.updateManualMatch(0, movie('Second.mkv'));
    final ok = await s.renameSingleFile(0, settings: settings);
    expect(ok, isTrue);
    expect(names(), ['Second.mkv']);
  });

  test('undo is available after restart and restores names', () async {
    final s = await load([file('a.mkv'), file('b.mkv')]);
    s.updateManualMatch(0, movie('A New.mkv'));
    s.updateManualMatch(1, movie('B New.mkv'));
    await s.renameFiles(settings: settings);
    expect(s.canUndo, isTrue);

    final afterRestart = FileStateService();
    expect(afterRestart.canUndo, isTrue);
    final r = afterRestart.undo();
    expect(r.restored, 2);
    expect(names(), ['a.mkv', 'b.mkv']);
    expect(afterRestart.canUndo, isFalse);
  });

  test('lists stay aligned when adding files', () async {
    final s = await load([file('1.mkv'), file('2.mkv'), file('3.mkv')]);
    expect(s.matchResults.length, s.inputFiles.length);
    s.removeFileAt(1);
    expect(s.matchResults.length, s.inputFiles.length);
  });
}
