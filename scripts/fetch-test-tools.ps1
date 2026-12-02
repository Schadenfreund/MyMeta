<#
.SYNOPSIS
  Downloads FFmpeg, MKVToolNix and AtomicParsley into a throw-away folder for
  MyMeta's integration tests.

.DESCRIPTION
  Uses the same download sources the app's "Setup Tools" button uses. Prints
  the resolved executable paths and, when -EnvFile is given, writes them as
  KEY=VALUE lines (GitHub Actions $GITHUB_ENV format).

  The caller owns the destination folder and is responsible for deleting it;
  run-integration-tests.ps1 does that in a finally block.
#>
param(
  [Parameter(Mandatory = $true)][string]$Dest,
  [string]$EnvFile
)

$ErrorActionPreference = 'Stop'
$ProgressPreference = 'SilentlyContinue'   # Invoke-WebRequest is 10x slower with the progress bar

$sources = @{
  ffmpeg        = 'https://github.com/BtbN/FFmpeg-Builds/releases/download/latest/ffmpeg-master-latest-win64-gpl-shared.zip'
  mkvtoolnix    = 'https://mkvtoolnix.download/windows/releases/96.0/mkvtoolnix-64-bit-96.0.7z'
  atomicparsley = 'https://github.com/wez/atomicparsley/releases/download/20240608.083822.1ed9031/AtomicParsleyWindows.zip'
}

New-Item -ItemType Directory -Force -Path $Dest | Out-Null

function Expand-Any([string]$archive, [string]$target) {
  New-Item -ItemType Directory -Force -Path $target | Out-Null
  if ($archive.EndsWith('.zip')) {
    Expand-Archive -Path $archive -DestinationPath $target -Force
  } else {
    # Windows 10+ ships a libarchive tar.exe that reads .7z. Call it by full
    # path: Git for Windows puts GNU tar (no 7z support) earlier on PATH.
    $winTar = Join-Path $env:SystemRoot 'System32\tar.exe'
    $ok = $false
    if (Test-Path $winTar) {
      & $winTar -xf $archive -C $target
      $ok = ($LASTEXITCODE -eq 0)
    }
    if (-not $ok) {
      $sevenZip = Get-Command 7z.exe -ErrorAction SilentlyContinue
      if (-not $sevenZip) { throw "Cannot extract $archive (tar failed, 7z not found)" }
      & $sevenZip.Source x $archive "-o$target" -y | Out-Null
      if ($LASTEXITCODE -ne 0) { throw "7z failed to extract $archive" }
    }
  }
}

function Find-Exe([string]$root, [string]$name) {
  $hit = Get-ChildItem -Path $root -Recurse -Filter $name -File | Select-Object -First 1
  if (-not $hit) { throw "$name not found under $root" }
  return $hit.FullName
}

foreach ($tool in $sources.Keys) {
  $url = $sources[$tool]
  if (Test-Path (Join-Path $Dest $tool)) { Write-Host "$tool already present"; continue }
  $archive = Join-Path $Dest ([IO.Path]::GetFileName($url))
  Write-Host "Downloading $tool ..."
  for ($attempt = 1; $attempt -le 3; $attempt++) {
    try { Invoke-WebRequest -Uri $url -OutFile $archive -UseBasicParsing; break }
    catch { if ($attempt -eq 3) { throw }; Start-Sleep -Seconds (5 * $attempt) }
  }
  try { Expand-Any $archive (Join-Path $Dest $tool) }
  catch { Remove-Item (Join-Path $Dest $tool) -Recurse -Force -ErrorAction SilentlyContinue; throw }
  Remove-Item $archive -Force
}

$paths = [ordered]@{
  MYMETA_FFMPEG        = Find-Exe (Join-Path $Dest 'ffmpeg') 'ffmpeg.exe'
  MYMETA_FFPROBE       = Find-Exe (Join-Path $Dest 'ffmpeg') 'ffprobe.exe'
  MYMETA_MKVPROPEDIT   = Find-Exe (Join-Path $Dest 'mkvtoolnix') 'mkvpropedit.exe'
  MYMETA_MKVMERGE      = Find-Exe (Join-Path $Dest 'mkvtoolnix') 'mkvmerge.exe'
  MYMETA_ATOMICPARSLEY = Find-Exe (Join-Path $Dest 'atomicparsley') 'AtomicParsley.exe'
}

foreach ($k in $paths.Keys) {
  Write-Host "$k=$($paths[$k])"
  # UTF-8 without BOM: Windows PowerShell's -Encoding utf8 adds a BOM, which
  # would corrupt the first variable name.
  if ($EnvFile) {
    [IO.File]::AppendAllText($EnvFile, "$k=$($paths[$k])`n", (New-Object Text.UTF8Encoding $false))
  }
}
