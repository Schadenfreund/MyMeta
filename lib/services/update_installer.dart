import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;

import '../core/powershell.dart';

/// Strategy for installing a downloaded update.
///
/// MyMeta self-installs on Windows (PowerShell + robocopy, all run hidden).
/// On Linux and macOS, packaging conventions vary too widely for an in-app
/// installer to be reliable across distros / .app bundles / Homebrew /
/// AppImage / etc., so on those platforms we point the user at the GitHub
/// release page and let them update by hand. The check-for-update flow
/// itself is identical on every platform.
///
/// `canSelfInstall` is the single switch the UI keys off to choose between
/// "Update Now" (download + restart) and "Open Download Page".
abstract class UpdateInstaller {
  /// Returns `true` when this installer can fully apply the update without
  /// the user leaving the app.
  bool get canSelfInstall;

  /// Substring matched against GitHub release asset names. Only consulted
  /// when [canSelfInstall] is true.
  String get platformAssetKey;

  /// Archive file extension we expect for the release. Only consulted
  /// when [canSelfInstall] is true.
  String get archiveExtension;

  /// Human-readable platform label for diagnostics and UI strings.
  String get label;

  /// Generate the install script. Only called when [canSelfInstall] is true.
  Future<String> createScript({
    required String sourcePath,
    required String targetPath,
    required String exeBaseName,
    required String scriptDir,
    required int appPid,
  });

  /// Launch the install script as a detached process. Only called when
  /// [canSelfInstall] is true. Returns `null` on success, or an error string
  /// on failure.
  Future<String?> launchScript(String scriptPath);

  factory UpdateInstaller.forCurrentPlatform() {
    if (Platform.isWindows) return WindowsInstaller();
    return RedirectInstaller();
  }
}

// =============================================================================
// Windows — full self-install
// =============================================================================

/// PowerShell-based installer, designed to leave **no visible window** at
/// any stage of the update.
///
/// Three layers of hide-the-window:
///   1. `cmd.exe` is spawned with `ProcessStartMode.detached`, which on
///      Windows sets `CREATE_NO_WINDOW`. cmd cannot allocate a console.
///   2. `start "" /b` runs the child in the same (non-existent) console and
///      sets `CREATE_BREAKAWAY_FROM_JOB`, so the script survives our
///      `exit(0)` even when MyMeta is running under VS Code or Explorer
///      (both set a Job Object with `KILL_ON_JOB_CLOSE`).
///   3. PowerShell is invoked with `-WindowStyle Hidden -NonInteractive
///      -NoProfile`, so even if a console somehow appeared, the PS window
///      would be `SW_HIDE` from the first instruction.
///
/// We use `-File <script>` rather than `-EncodedCommand <base64>` because:
///   - it has no length limit (encoded-command tops out around 32 KB),
///   - `-ExecutionPolicy Bypass` makes it safe against any execution policy,
///   - there's no UTF-16LE / base64 dance to get wrong.
class WindowsInstaller implements UpdateInstaller {
  @override
  bool get canSelfInstall => true;

  @override
  String get platformAssetKey => 'windows';

  @override
  String get archiveExtension => '.zip';

  @override
  String get label => 'Windows';

  @override
  Future<String> createScript({
    required String sourcePath,
    required String targetPath,
    required String exeBaseName,
    required String scriptDir,
    required int appPid,
  }) async {
    final scriptPath = p.join(scriptDir, 'update_mymeta.ps1');
    final logPath = p.join(scriptDir, 'update_mymeta.log');

    // Single-quoted PowerShell strings are literal — backslash paths inside
    // them never need escaping. `$ErrorActionPreference = 'Stop'` turns
    // every non-terminating error into a terminating one, so the `catch`
    // block sees real problems instead of a silent half-update.
    final script = '''
\$ErrorActionPreference = 'Stop'
\$log = ${powerShellString(logPath)}
\$new = ${powerShellString(sourcePath)}
\$app = ${powerShellString(targetPath)}
\$old = ${powerShellString(p.join(scriptDir, 'previous'))}
\$exe = ${powerShellString(p.join(targetPath, exeBaseName))}
\$replacing = \$false

function Log(\$msg) {
    "[\$((Get-Date).ToString('yyyy-MM-dd HH:mm:ss'))] \$msg" |
        Out-File -Append -Encoding utf8 -FilePath \$log
}

# Copies everything except UserData. /R:5 /W:1 retries for five seconds per
# file, which covers an antivirus briefly locking the new EXE.
function Copy-App(\$from, \$to) {
    & robocopy \$from \$to /E /XD UserData /R:5 /W:1 /NP /NFL /NDL /NJH /NJS 2>&1 |
        Out-File -Append -Encoding utf8 -FilePath \$log
    \$rc = \$LASTEXITCODE
    Log "Robocopy exit code: \$rc"
    # 0..7 = success, 8+ = at least one file failed
    if (\$rc -ge 8) { throw "File copy failed (robocopy exit \$rc)" }
}

try {
    Log '=== MyMeta Update Started (PID $appPid) ==='
    Log "Source: \$new"
    Log "Target: \$app"

    # Wait for the SPECIFIC running process. Other copies of the app, in other
    # folders, may keep running.
    Wait-Process -Id $appPid -Timeout 60 -ErrorAction SilentlyContinue
    if (Get-Process -Id $appPid -ErrorAction SilentlyContinue) {
        Log 'FATAL: MyMeta is still running, nothing was changed'
        exit 1
    }
    Start-Sleep -Milliseconds 500

    Log 'Saving the installed version...'
    if (Test-Path -LiteralPath \$old) { Remove-Item -LiteralPath \$old -Recurse -Force }
    Copy-App \$app \$old

    # robocopy skips files whose size and time match the installed ones, and
    # the switches to change that differ between Windows versions. A fresh time
    # makes sure every file is replaced, on every version.
    \$now = Get-Date
    Get-ChildItem -LiteralPath \$new -Recurse -File -Force |
        ForEach-Object { \$_.LastWriteTime = \$now }

    Log 'Copying files...'
    \$replacing = \$true
    Copy-App \$new \$app
    \$replacing = \$false
    Remove-Item -LiteralPath \$old -Recurse -Force -ErrorAction SilentlyContinue

    Log 'Restarting app...'
    Start-Process -FilePath \$exe -WorkingDirectory \$app
    Log '=== Update Complete ==='
} catch {
    Log "FATAL: \$(\$_.Exception.Message)"
    Log \$_.ScriptStackTrace
    if (\$replacing) {
        try {
            Log 'Putting the previous version back...'
            Copy-App \$old \$app
            Log 'Previous version restored'
        } catch {
            Log "FATAL: Restore incomplete, the previous version is in \$old"
        }
    }
    try { Start-Process -FilePath \$exe -WorkingDirectory \$app } catch { Log 'Could not start the app' }
    exit 1
}
''';

    // Windows PowerShell only reads a script as UTF-8 when it starts with a
    // BOM; without it, paths like C:\Users\Jürgen are garbled.
    await File(scriptPath).writeAsString('\uFEFF$script');
    debugPrint('📜 Update script: $scriptPath');
    debugPrint('📜 Update log:    $logPath');
    return scriptPath;
  }

  @override
  Future<String?> launchScript(String scriptPath) async {
    try {
      // Argument list for `cmd /c`. `start ""` requires the empty-string
      // title because the next token would otherwise be parsed as the title.
      // `/b` keeps the child in the same (non-existent) console session.
      final args = <String>[
        '/c',
        'start',
        '""',
        '/b',
        'powershell.exe',
        '-ExecutionPolicy', 'Bypass',
        '-WindowStyle', 'Hidden',
        '-NonInteractive',
        '-NoProfile',
        '-File', scriptPath,
      ];

      await Process.start(
        'cmd.exe',
        args,
        mode: ProcessStartMode.detached,
      );
      return null;
    } catch (e) {
      debugPrint('❌ Failed to launch Windows update script: $e');
      return 'Could not start installer. Download manually from GitHub.';
    }
  }
}

// =============================================================================
// Linux + macOS — redirect to GitHub releases
// =============================================================================

/// No-self-install installer used on Linux and macOS.
///
/// The check-for-update flow runs normally (we still hit the GitHub API,
/// still compare versions, still parse release notes), but instead of
/// downloading an archive and running a script, the UI offers the user a
/// button that opens the GitHub releases page. They install by hand.
///
/// Rationale: a reliable cross-distro Linux installer would have to handle
/// AppImage, Flatpak, Snap, .deb, .rpm, Pacman, and tarball installs — each
/// with their own filesystem layout and update conventions. On macOS, code
/// signing and Gatekeeper make in-place .app bundle replacement fragile.
/// Both ecosystems already have well-understood manual update flows, so we
/// don't try to second-guess them.
class RedirectInstaller implements UpdateInstaller {
  @override
  bool get canSelfInstall => false;

  // The asset-matching fields are unused by the orchestrator when
  // [canSelfInstall] is false, but interfaces don't allow nullable getters
  // here. Empty strings are fine.
  @override
  String get platformAssetKey => '';

  @override
  String get archiveExtension => '';

  @override
  String get label => Platform.isMacOS ? 'macOS' : 'Linux';

  @override
  Future<String> createScript({
    required String sourcePath,
    required String targetPath,
    required String exeBaseName,
    required String scriptDir,
    required int appPid,
  }) =>
      throw UnsupportedError(
        'RedirectInstaller does not self-install — open the releases page instead.',
      );

  @override
  Future<String?> launchScript(String scriptPath) =>
      throw UnsupportedError(
        'RedirectInstaller does not self-install — open the releases page instead.',
      );
}
