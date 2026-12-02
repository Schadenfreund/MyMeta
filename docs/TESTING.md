# Testing MyMeta

## Unit tests (no tools needed)

```powershell
flutter test --exclude-tags integration
```

| File | Covers |
|------|--------|
| `rename_test.dart` | Collision suffixes, in-batch duplicates, swaps/chains, case-only renames, locked-file rollback, persistent undo journal |
| `file_state_service_test.dart` | The Apply pipeline (rename only): skipping unmatched files, adding missing extensions, re-apply, undo after restart |
| `widget_smoke_test.dart` | Renders Settings (all cards open) and the Renamer at 1000×700 in light and dark mode; any layout overflow fails the test |
| `core_units_test.dart` | ffprobe parsing and stream-loss detection (incl. fonts relabelled as images), MKV/MP4 tag building, safe file replace, backups, tool timeouts |

Tests that touch `UserData` call `AppPaths.overrideRoot(tempDir)` so nothing is written next to the Flutter test runner.

## Integration tests (real FFmpeg / MKVToolNix / AtomicParsley)

```powershell
./scripts/run-integration-tests.ps1
```

1. Downloads the tools into a fresh temp folder (same sources as the app's Setup Tools).
2. Runs `flutter test test/integration` with `MYMETA_FFMPEG`, `MYMETA_FFPROBE`, `MYMETA_MKVPROPEDIT`, `MYMETA_MKVMERGE`, `MYMETA_ATOMICPARSLEY` set.
3. Always deletes the tools and any `%TEMP%\mymeta_*` test media — also on failure.

The tests generate MKV files with 2 audio, 2 subtitle and 2 font tracks (the layout from issues #15/#17) and MP4 files with 2 audio tracks and a subtitle, then check for every writer (mkvpropedit, AtomicParsley, FFmpeg for both formats):

- no stream is lost and font MIME types are unchanged
- tags read back correctly (all genres, director, cast, no stray escaping)
- applying twice replaces the cover instead of adding another
- an unusable cover leads to "cover skipped", never to a damaged file
- missing tools / missing ffprobe fail cleanly with the original untouched
- the full Apply → Undo pipeline works with tools resolved like in the app

To reuse already downloaded tools, set the `MYMETA_*` variables yourself and run `flutter test test/integration`. Without them the integration tests are skipped.

CI runs all of the above before building a release.

## Update flow tests (Windows only)

The update flow is tested by a PowerShell harness at the project root, not by
Flutter tests, because it exercises `cmd.exe` + `powershell.exe` + the
filesystem of an installed build.

### One-shot end-to-end check

```powershell
flutter build windows --release      # rebuild if code changed
.\test_update_staging.ps1 -Automated   # run from the project root
```

Stages a fake pending update against the release build, fires the production
launch chain, polls the install log for completion, asserts that:

- `Robocopy` finished cleanly (exit code < 8)
- The marker injected into the staged release made it into the app folder
  (proves the copy actually ran)
- The sentinel in `UserData/` survived (proves `/XD UserData` worked)
- `MyMeta.exe` relaunched within 10 seconds
- No `FATAL` line in the install log

Always cleans up after itself (kills the relaunched MyMeta, removes
`UserData/Updates/`, deletes the marker + sentinel) — runs in a `try/finally`
so cleanup happens even on failure.

Output goes to console **and** `test_update_log.txt` in the project root,
which also captures the full install log (which the cleanup step deletes from
its original location).

Exits non-zero if any assertion fails, so you can gate releases on it:

```powershell
.\test_update_staging.ps1 -Automated
if ($LASTEXITCODE -ne 0) { throw "update test failed" }
```

### What automation can't check

The script can't reliably detect a console window that flashed for 50 ms.
The screen during step `[4/5]` should show **nothing** — eyeball it on the
first run after any change to `lib/services/update_installer.dart`.

### Other modes (manual)

```powershell
..\test_update_staging.ps1                # stages only; you drive the app
..\test_update_staging.ps1 -Launch        # stages + fires launch chain, no app
..\test_update_staging.ps1 -FakeVersion 1.1.7   # tests the "Updated to v…" toast
```

See the comment block at the top of `test_update_staging.ps1` for the full
parameter list.
