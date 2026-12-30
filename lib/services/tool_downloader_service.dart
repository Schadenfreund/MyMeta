import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import '../constants/app_constants.dart';
import '../core/app_paths.dart';
import '../core/tool_runner.dart';
import 'tool_resolver.dart';

/// Service for downloading and managing third-party tools
class ToolDownloaderService {
  /// Get the portable tools directory in UserData
  static Future<Directory> getToolsDirectory() async {
    final toolsDir = Directory(AppPaths.tools);

    if (!toolsDir.existsSync()) {
      toolsDir.createSync(recursive: true);
    }
    return toolsDir;
  }

  /// Check if a tool is installed
  static Future<bool> isToolInstalled(String toolName) async {
    final path = await getToolPath(toolName);
    return path != null;
  }

  /// Path to the installed executable for [toolName] under `UserData/tools`,
  /// or `null` when the tool is not installed. Thin wrapper around
  /// [ToolResolver] preserved for backwards compatibility with existing
  /// callers — note that [ToolResolver] also consults custom-configured
  /// paths and the bundled location.
  static Future<String?> getToolPath(String toolName) =>
      ToolResolver.resolveExe(toolName);

  static const Duration _connectTimeout = Duration(seconds: 30);

  /// Give up when no data arrives for this long.
  static const Duration _stallTimeout = Duration(seconds: 60);
  static const Duration _extractTimeout = Duration(minutes: 10);

  /// Downloads and installs [toolName].
  ///
  /// Everything is prepared in a separate folder and only swapped in once it
  /// is complete, so a failed download never costs the user a working tool.
  static Future<bool> downloadTool(
    String toolName,
    String url, {
    void Function(int done, int total, String status)? progressCallback,
  }) async {
    final key = toolName.toLowerCase();
    if (!ToolConfig.toolSubdirectories.containsKey(key)) {
      throw ArgumentError('Unknown tool: $toolName');
    }
    final toolsDir = await getToolsDirectory();
    final target = Directory(p.join(toolsDir.path, ToolConfig.getSubdirectory(key)));
    final is7z = Uri.parse(url).path.toLowerCase().endsWith('.7z');
    final work = toolsDir.createTempSync('.installing-');
    try {
      if (is7z) {
        progressCallback?.call(0, 100, 'Checking 7-Zip...');
        await _ensure7Zip(work);
      }

      progressCallback?.call(0, 100, 'Connecting...');
      final archive = p.join(work.path, is7z ? 'download.7z' : 'download.zip');
      var size = 0;
      await _download(url, archive, (done, total) {
        size = total;
        progressCallback?.call(done, total,
            'Downloading... ${(done / 1024 / 1024).toStringAsFixed(1)} MB');
      });

      progressCallback?.call(size, size, 'Extracting...');
      final unpacked = Directory(p.join(work.path, 'unpacked'))..createSync();
      if (is7z) {
        await _extract7z(archive, unpacked.path);
      } else {
        await _extractZip(archive, unpacked.path);
      }
      _checkContents(key, unpacked);
      swapDirectory(unpacked, target);

      // Newly-extracted binaries supersede any previously cached location.
      ToolConfig.toolSubdirectories.forEach((tool, folder) {
        if (folder == ToolConfig.getSubdirectory(key)) {
          ToolResolver.invalidate(tool);
        }
      });
      progressCallback?.call(size, size, 'Complete!');
      return true;
    } catch (e) {
      debugPrint('Error downloading $toolName: $e');
      rethrow;
    } finally {
      try {
        work.deleteSync(recursive: true);
      } catch (e) {
        debugPrint('⚠️ Could not clean up ${work.path}: $e');
      }
    }
  }

  /// Replaces [target] with [replacement]. If that fails, for example because
  /// the old tool is still running, the old folder stays in place.
  static void swapDirectory(Directory replacement, Directory target) {
    final old = Directory('${target.path}.old');
    if (!target.existsSync() && old.existsSync()) old.renameSync(target.path);
    if (old.existsSync()) old.deleteSync(recursive: true);

    final hadTarget = target.existsSync();
    if (hadTarget) target.renameSync(old.path);
    try {
      replacement.renameSync(target.path);
    } catch (_) {
      if (hadTarget) old.renameSync(target.path);
      rethrow;
    }
    try {
      if (old.existsSync()) old.deleteSync(recursive: true);
    } catch (e) {
      debugPrint('⚠️ Could not delete ${old.path}: $e');
    }
  }

  /// Makes sure the archive really contained the programs we need.
  static void _checkContents(String key, Directory dir) {
    final names = dir
        .listSync(recursive: true)
        .whereType<File>()
        .map((f) => p.basenameWithoutExtension(f.path).toLowerCase())
        .toSet();
    for (final needed in [key, if (key == 'ffmpeg') 'ffprobe']) {
      if (!names.contains(needed)) {
        throw Exception('The download does not contain $needed');
      }
    }
  }

  /// Streams [url] straight to disk.
  static Future<void> _download(
    String url,
    String path,
    void Function(int done, int total) onProgress,
  ) async {
    final client = http.Client();
    final sink = File(path).openWrite();
    try {
      final request = http.Request('GET', Uri.parse(url))
        ..headers['User-Agent'] = 'MyMeta';
      final response = await client.send(request).timeout(_connectTimeout);
      if (response.statusCode != 200) {
        throw Exception('Failed to download: HTTP ${response.statusCode}');
      }
      final total = response.contentLength ?? 0;
      var done = 0;
      var reported = 0;
      await sink.addStream(response.stream.timeout(_stallTimeout).map((chunk) {
        done += chunk.length;
        // A few updates per megabyte are plenty for a progress bar.
        if (done - reported > 256 * 1024 || done == total) {
          reported = done;
          onProgress(done, total);
        }
        return chunk;
      }));
      if (total > 0 && done != total) {
        throw Exception('Download incomplete ($done of $total bytes)');
      }
    } finally {
      client.close();
      await sink.close();
    }
  }

  static Future<String> get _sevenZip async =>
      p.join((await getToolsDirectory()).path, '7za.exe');

  /// Download standalone 7za.exe if needed
  static Future<void> _ensure7Zip(Directory work) async {
    final exe = await _sevenZip;
    if (File(exe).existsSync()) return;

    final zip = p.join(work.path, '7za.zip');
    await _download('https://www.7-zip.org/a/7za920.zip', zip, (_, __) {});
    final unpacked = Directory(p.join(work.path, '7za'))..createSync();
    await _extractZip(zip, unpacked.path);
    File(p.join(unpacked.path, '7za.exe')).copySync(exe);
  }

  static Future<void> _extract7z(String archivePath, String targetDir) async {
    final result = await ToolRunner.run(
        await _sevenZip, ['x', archivePath, '-o$targetDir', '-y'],
        timeout: _extractTimeout);
    if (!result.ok) {
      throw Exception('7-Zip extraction failed: ${result.failureReason}');
    }
  }

  /// Extracts a ZIP file with .NET, called through Windows PowerShell.
  ///
  /// Not with Expand-Archive: when MyMeta is started from PowerShell 7, Windows
  /// PowerShell inherits its module path, loads the wrong version and fails.
  static Future<void> _extractZip(String zipPath, String targetDir) async {
    String quote(String s) => "'${s.replaceAll("'", "''")}'";
    final result = await ToolRunner.run(
        'powershell',
        [
          '-NoProfile',
          '-NonInteractive',
          '-Command',
          '\$ErrorActionPreference = "Stop"; '
              '[void][Reflection.Assembly]::LoadWithPartialName('
              '"System.IO.Compression.FileSystem"); '
              '[IO.Compression.ZipFile]::ExtractToDirectory('
              '${quote(zipPath)}, ${quote(targetDir)})',
        ],
        timeout: _extractTimeout);
    if (!result.ok) {
      throw Exception('Failed to extract: ${result.failureReason}');
    }
  }
}
