@TestOn('windows')
library;

import 'dart:convert';
import 'dart:io';

import 'package:archive/archive.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mymeta/core/app_paths.dart';
import 'package:mymeta/services/tool_downloader_service.dart';
import 'package:mymeta/services/update_installer.dart';
import 'package:mymeta/services/update_service.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;

/// Installing tools and updates, with real files in awkward folders.
void main() {
  late Directory root;
  setUp(() {
    // Apostrophe, space and non-ASCII letters: all legal in a Windows path.
    root = Directory.systemTemp.createTempSync("mymeta Jürgen's ’ ");
    AppPaths.overrideRoot(root.path);
  });
  tearDown(() async {
    AppPaths.overrideRoot(null);
    // Windows keeps a program locked for a moment after it has ended.
    for (var attempt = 1;; attempt++) {
      try {
        root.deleteSync(recursive: true);
        return;
      } on FileSystemException {
        if (attempt == 40) rethrow;
        await Future.delayed(const Duration(milliseconds: 250));
      }
    }
  });

  group('tool download', () {
    late HttpServer server;
    late List<int> body;
    var status = 200;
    setUp(() async {
      status = 200;
      server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((r) async {
        r.response.statusCode = status;
        r.response.add(body);
        await r.response.close();
      });
      final tool = Directory(p.join(AppPaths.tools, 'atomicparsley'))
        ..createSync(recursive: true);
      File(p.join(tool.path, 'AtomicParsley.exe')).writeAsStringSync('old');
    });
    tearDown(() => server.close(force: true));

    List<int> zip(String name) => ZipEncoder().encode(
        Archive()..addFile(ArchiveFile(name, 3, 'new'.codeUnits)))!;
    Future<bool> install() => ToolDownloaderService.downloadTool(
        'atomicparsley', 'http://127.0.0.1:${server.port}/tool.zip');
    String installed() =>
        File(p.join(AppPaths.tools, 'atomicparsley', 'AtomicParsley.exe'))
            .readAsStringSync();
    void expectNoLeftovers() => expect(
        Directory(AppPaths.tools).listSync().map((e) => p.basename(e.path)),
        ['atomicparsley']);

    test('replaces the old version', () async {
      body = zip('AtomicParsley.exe');
      expect(await install(), isTrue);
      expect(installed(), 'new');
      expectNoLeftovers();
    });
    test('a failed download keeps the working tool', () async {
      body = const [];
      status = 500;
      await expectLater(install(), throwsException);
      expect(installed(), 'old');
      expectNoLeftovers();
    });
    test('a broken or wrong archive keeps the working tool', () async {
      body = 'not a zip'.codeUnits;
      await expectLater(install(), throwsException);
      body = zip('readme.txt');
      await expectLater(install(), throwsException);
      expect(installed(), 'old');
      expectNoLeftovers();
    });
  });

  test('update script installs and keeps UserData', () async {
    final source = Directory(p.join(root.path, 'new'))..createSync();
    final target = Directory(p.join(root.path, 'app'))..createSync();
    Directory(p.join(target.path, 'UserData')).createSync();
    File(p.join(target.path, 'UserData', 'settings.json')).writeAsStringSync('mine');
    File(p.join(target.path, 'data.txt')).writeAsStringSync('old');
    File(p.join(source.path, 'data.txt')).writeAsStringSync('new');
    // Same size and time as the old file: must be replaced all the same. The
    // pause gives them different change times, which robocopy looks at too.
    await Future.delayed(const Duration(milliseconds: 300));
    File(p.join(source.path, 'data.txt')).writeAsStringSync('new');
    final time = DateTime(2026);
    for (final dir in [source, target]) {
      File(p.join(dir.path, 'data.txt')).setLastModifiedSync(time);
    }
    // A harmless program that exits at once stands in for MyMeta.exe.
    File(p.join(Platform.environment['SystemRoot']!, 'System32', 'whoami.exe'))
        .copySync(p.join(source.path, 'MyMeta.exe'));

    final script = await WindowsInstaller().createScript(
      sourcePath: source.path,
      targetPath: target.path,
      exeBaseName: 'MyMeta.exe',
      scriptDir: root.path,
      appPid: 999999, // not running
    );
    final r = await Process.run('powershell.exe',
        ['-ExecutionPolicy', 'Bypass', '-NonInteractive', '-NoProfile', '-File', script]);
    final log = File(p.join(root.path, 'update_mymeta.log')).readAsStringSync();
    expect(r.exitCode, 0, reason: '${r.stderr}\n$log');
    expect(log, contains('Update Complete'));
    expect(File(p.join(target.path, 'data.txt')).readAsStringSync(), 'new',
        reason: log);
    expect(File(p.join(target.path, 'UserData', 'settings.json')).readAsStringSync(), 'mine');
  });

  test('a failed update puts the previous version back', () async {
    final source = Directory(p.join(root.path, 'new'))..createSync();
    final target = Directory(p.join(root.path, 'app'))..createSync();
    for (final name in ['a.dll', 'z.dll']) {
      File(p.join(source.path, name)).writeAsStringSync('new');
      File(p.join(target.path, name)).writeAsStringSync('old');
    }
    File(p.join(Platform.environment['SystemRoot']!, 'System32', 'whoami.exe'))
        .copySync(p.join(target.path, 'MyMeta.exe'));

    final script = await WindowsInstaller().createScript(
      sourcePath: source.path,
      targetPath: target.path,
      exeBaseName: 'MyMeta.exe',
      scriptDir: root.path,
      appPid: 999999, // not running
    );
    final locked = File(p.join(target.path, 'z.dll'))
        .openSync(mode: FileMode.append)
      ..lockSync();
    final r = await Process.run('powershell.exe',
        ['-ExecutionPolicy', 'Bypass', '-NonInteractive', '-NoProfile', '-File', script]);
    locked.closeSync();
    final log = File(p.join(root.path, 'update_mymeta.log')).readAsStringSync();
    expect(r.exitCode, 1, reason: log);
    expect(File(p.join(target.path, 'a.dll')).readAsStringSync(), 'old',
        reason: log);
    expect(File(p.join(target.path, 'z.dll')).readAsStringSync(), 'old');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('an update that was tried without success is reported as failed',
      () async {
    PackageInfo.setMockInitialValues(
      appName: 'MyMeta',
      packageName: 'mymeta',
      version: '1.0.0',
      buildNumber: '1',
      buildSignature: '',
    );
    final updates = Directory(UpdateService.getUpdatesDir())
      ..createSync(recursive: true);
    final script = File(p.join(updates.path, 'update_mymeta.ps1'))
      ..writeAsStringSync('');
    File(p.join(updates.path, 'pending.json')).writeAsStringSync(
        jsonEncode({'version': '2.0.0', 'scriptPath': script.path}));

    expect((await UpdateService().checkPendingUpdateState()).pending?.version,
        '2.0.0');
    File(p.join(updates.path, 'update_mymeta.log')).writeAsStringSync('FATAL');
    expect((await UpdateService().checkPendingUpdateState()).failedVersion,
        '2.0.0');
  });
}
