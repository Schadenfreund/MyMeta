# Build and package the Windows app with its current source snapshot.
param([switch]$SkipBuild, [switch]$KeepBuild)

$ErrorActionPreference = 'Stop'
Set-Location -LiteralPath $PSScriptRoot
. (Join-Path $PSScriptRoot 'scripts/release-package.ps1')
$BuildSource = $null
if (-not $SkipBuild) {
    if (-not $KeepBuild) {
        flutter clean
        if ($LASTEXITCODE -ne 0) { throw 'Flutter clean failed.' }
    }
    flutter pub get
    if ($LASTEXITCODE -ne 0) { throw 'Flutter dependency resolution failed.' }
    $BuildSource = @(Get-ReleaseSourceManifest $PSScriptRoot)
    flutter build windows --release --no-pub
    if ($LASTEXITCODE -ne 0) { throw 'Flutter Windows build failed.' }
}
$FlutterExecutable = if (-not $SkipBuild) { 'flutter' }
$release = New-WindowsReleasePackage -ProjectRoot $PSScriptRoot -AppName 'MyMeta' -ExeName 'MyMeta.exe' `
    -BuildSource $BuildSource -FlutterExecutable $FlutterExecutable -PreparePackage {
    param($OutputPath)
    # Create UserData structure. Folder names must match ToolConfig in
    # lib/constants/app_constants.dart - that is where MyMeta looks.
    Write-Host "  - Creating UserData structure..." -ForegroundColor Gray
    New-Item -ItemType Directory -Force -Path "$OutputPath\UserData\tools\ffmpeg" | Out-Null
    New-Item -ItemType Directory -Force -Path "$OutputPath\UserData\tools\mkvtoolnix" | Out-Null
    New-Item -ItemType Directory -Force -Path "$OutputPath\UserData\tools\atomicparsley" | Out-Null

    # Create UserData README
    @"
# UserData Folder

MyMeta is portable: everything it stores lives in this folder, next to
MyMeta.exe. It is preserved when MyMeta updates itself.

## What's Stored Here
- settings.json        Your configuration (API keys, preferences, statistics)
- rename_journal.json  The last rename batch, used by Undo (also after restart)
- tools/               External tools downloaded via Settings > Setup Tools
  - ffmpeg/            ffmpeg.exe + ffprobe.exe (required)
  - mkvtoolnix/        mkvpropedit.exe + mkvmerge.exe (fast MKV editing)
  - atomicparsley/     AtomicParsley.exe (fast MP4 editing)
- logs/                mymeta.log - attach it when reporting a problem
- Backups/             Copies made when "Keep Backup Before Modifying" is on
- Cache/, CachedPosters/   Temporary files, safe to delete

## Notes
- Back up this folder to keep your settings and API keys.
- MyMeta must be able to write here. Don't put the MyMeta folder in
  C:\Program Files - use e.g. Documents or D:\Tools instead.
- Easiest tool setup: Settings > Setup Tools. To install manually, extract
  the executables into the folders above (a bin\ subfolder also works).

For detailed instructions, see QUICK_START.md
"@ | Out-File "$OutputPath\UserData\README.txt" -Encoding UTF8
}
Write-Host "Created $($release.ZipPath) with $($release.SourceFiles) source files." -ForegroundColor Green
Write-Host "Test folder: $($release.OutputPath)"
