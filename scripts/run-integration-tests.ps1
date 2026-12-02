<#
.SYNOPSIS
  Runs MyMeta's integration tests against freshly downloaded tools.

.DESCRIPTION
  1. Downloads FFmpeg, MKVToolNix and AtomicParsley into a new temp folder
     (scripts/fetch-test-tools.ps1).
  2. Runs `flutter test test/integration` with the tool paths in MYMETA_*.
  3. Always deletes the temp folder afterwards — also when tests fail or the
     run is interrupted — and removes any leftover test media.

  Usage:  ./scripts/run-integration-tests.ps1
#>
param([string]$Flutter = 'flutter')

$ErrorActionPreference = 'Stop'
$root = Split-Path -Parent $PSScriptRoot
$tools = Join-Path ([IO.Path]::GetTempPath()) ("mymeta-test-tools-" + [guid]::NewGuid().ToString('N'))
$envFile = "$tools.env"
$exitCode = 1

try {
  & (Join-Path $PSScriptRoot 'fetch-test-tools.ps1') -Dest $tools -EnvFile $envFile
  foreach ($line in Get-Content $envFile) {
    $k, $v = $line -split '=', 2
    Set-Item -Path "Env:$k" -Value $v
  }

  Push-Location $root
  try {
    & $Flutter test test/integration --reporter expanded
    $exitCode = $LASTEXITCODE
  } finally {
    Pop-Location
  }
}
finally {
  Write-Host "Cleaning up test tools in $tools ..."
  foreach ($path in @($tools, $envFile)) {
    if (Test-Path $path) { Remove-Item $path -Recurse -Force -ErrorAction SilentlyContinue }
  }
  # Test media is created under %TEMP%\mymeta_*; remove anything a crashed
  # run left behind.
  Get-ChildItem ([IO.Path]::GetTempPath()) -Directory -Filter 'mymeta_*' -ErrorAction SilentlyContinue |
    Remove-Item -Recurse -Force -ErrorAction SilentlyContinue
  foreach ($k in 'MYMETA_FFMPEG', 'MYMETA_FFPROBE', 'MYMETA_MKVPROPEDIT', 'MYMETA_MKVMERGE', 'MYMETA_ATOMICPARSLEY') {
    Remove-Item "Env:$k" -ErrorAction SilentlyContinue
  }
  if (Test-Path $tools) {
    Write-Warning "Could not fully remove $tools"
  } else {
    Write-Host "Test tools removed."
  }
}

exit $exitCode
