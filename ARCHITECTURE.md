# MyMeta - Architecture

Technical documentation for developers and contributors.

---

## Overview

MyMeta is a portable Flutter Windows desktop application for fetching, editing, and embedding metadata into video files and renaming them. Its first rule: **never lose or damage a user's media file.**

```
┌──────────────────────────────────────────────┐
│ Presentation    pages/, widgets/             │
├──────────────────────────────────────────────┤
│ App state       services/ (ChangeNotifiers,  │
│                 metadata API clients)        │
├──────────────────────────────────────────────┤
│ Core            core/ — file safety, rename, │
│ (no UI)         embed, tools, logging        │
├──────────────────────────────────────────────┤
│ External tools  FFmpeg/ffprobe, mkvpropedit/ │
│                 mkvmerge, AtomicParsley      │
└──────────────────────────────────────────────┘
```

---

## Project Structure

```
lib/
├── main.dart                     # Entry: writability check, logging, providers, theme
├── core/                         # Pure logic, no widgets — unit + integration tested
│   ├── app_paths.dart            # Every UserData path (portable, next to MyMeta.exe)
│   ├── app_log.dart              # Rotating log file UserData/logs/mymeta.log
│   ├── tool_runner.dart          # Runs external tools with timeout, captured output
│   ├── media_probe.dart          # ffprobe → stream layout; detects stream loss
│   ├── safe_file.dart            # Atomic replace, backups, sibling temp files
│   ├── rename/
│   │   ├── rename_planner.dart   # Collision-free target names (" (2)"), never overwrite
│   │   ├── rename_executor.dart  # Two-phase rename with per-file rollback
│   │   └── rename_journal.dart   # Persistent undo of the last batch
│   └── embed/
│       ├── embed_models.dart     # ToolSet, EmbedJob, EmbedMetadata, EmbedResult
│       ├── metadata_embedder.dart# Entry point: primary tool → FFmpeg fallback
│       ├── mkv_writer.dart       # mkvpropedit (in place, one call)
│       ├── mp4_writer.dart       # AtomicParsley (temp → verify → swap), iTunMOVI
│       ├── ffmpeg_writer.dart    # Fallback for MKV + MP4 (temp → verify → swap)
│       └── output_check.dart     # Verifies an output before it replaces the original
├── backend/
│   ├── core_backend.dart         # Metadata search/matching, reading existing metadata
│   ├── match_result.dart         # MatchResult model (metadata from API)
│   ├── media_record.dart         # MediaRecord (per-file state) + ApplyOutcome
│   ├── poster_search.dart        # Posters for the cover picker, same match rules as search
│   └── filename_parser.dart      # The only place that reads title/season/episode from names
├── constants/app_constants.dart  # Enums, tool folder names, file extensions
├── pages/                        # home, renamer, formats, settings
├── services/
│   ├── file_state_service.dart   # File list; search / apply / undo workflows
│   ├── settings_service.dart     # settings.json (atomic, serialised writes)
│   ├── tool_resolver.dart        # Locates tools: UserData → custom → bundled → PATH
│   ├── tmdb/omdb/anidb_service.dart
│   ├── poster_cache_service.dart
│   ├── tool_downloader_service.dart
│   └── update_service.dart / update_installer.dart
├── theme/, widgets/
├── utils/                        # log_access (open log), snackbar_helper, http_client, …
test/
├── rename_test.dart              # Planner, collisions, swaps, rollback, journal
├── file_state_service_test.dart  # Apply pipeline (rename only), undo after restart
├── filename_parser_test.dart     # Movie/series detection, new file names
├── search_and_cover_test.dart    # Search all, covers, poster cache, request limits
├── install_test.dart             # Tool downloads and the update script (Windows)
├── widget_smoke_test.dart        # Page layouts, search across tab switches
├── core_units_test.dart          # Probe parsing, loss detection, tag building, safe replace
└── integration/                  # Real FFmpeg / MKVToolNix / AtomicParsley
scripts/
├── fetch-test-tools.ps1          # Downloads the tools for tests
└── run-integration-tests.ps1     # Fetch → test → always clean up
```

---

## Portable Data (UserData)

Everything MyMeta writes lives in `UserData/` **next to `MyMeta.exe`** (see `AppPaths`). The whole folder can be moved or copied. On startup `AppPaths.checkWritable()` verifies the folder can be written; if not (e.g. MyMeta inside `C:\Program Files`), a clear message is shown instead of a half-working app.

| Path | Contents |
|------|----------|
| `settings.json` | All settings. Written to `settings.json.tmp` then renamed, saves are serialised. An unreadable file is kept as `settings.json.corrupt-*`. |
| `rename_journal.json` | Last rename batch, for Undo across restarts |
| `tools/ffmpeg`, `tools/mkvtoolnix`, `tools/atomicparsley` | Downloaded tools (names from `ToolConfig`) |
| `logs/mymeta.log` | Log, rotated at 2 MB (3 kept). All `debugPrint` output goes here. |
| `Backups/<date>/` | Copies made by "Keep Backup Before Modifying" |
| `Cache/`, `CachedPosters/` | Temporary covers, tag XML, resized posters |
| `Updates/` | Update downloads and the installer log |

---

## Searching

`FileStateService.searchAll()` handles one `SearchRequest` (file, title, movie/series) after another and lives in the service, so it survives tab switches. Every file ends as *found*, *not found* or *failed* (no connection, rejected key); the last two keep the file's info and say so on its card.

`ApiClient` runs at most 8 requests at a time, retries when a provider is busy, and never logs API keys.

`MatchResult.coverFromFile` marks a preview read from the file itself. It is shown, but never written back.

---

## The Apply Pipeline

`FileStateService.renameFiles()` (batch) and `renameSingleFile()` share one pipeline, `_apply()`:

```
1. Eligibility     skip files with no match / no usable name → outcome "skipped"
2. Rename          RenamePlanner.plan(all files)  →  RenameExecutor.execute()
                   → RenameJournal.record()        (Undo, survives restart)
3. Embed           MetadataEmbedder.embed(job, tools), 3 files in parallel
4. Outcome         MediaRecord.outcome = done | warning | failed | skipped
                   ApplySummary → snackbar + statistics (successes only)
```

### Rename safety (`core/rename/`)

- **Plan before touching anything.** Targets that exist on disk, or that another file in the batch wants, get `" (2)"`, `" (3)"` … before the extension. Files keeping their name claim it first. Windows names are compared case-insensitively; case-only renames work.
- **Never overwrite.** `File.rename` on Windows silently replaces an existing target, so every move checks the target first.
- **Two phases.** All movers go to unique temp names, then to their targets — swaps (A↔B) and chains (A→B→C) are safe.
- **Per-file rollback.** A locked file fails alone and is put back; the rest of the batch continues.
- **Undo** reads the journal and runs the same planner/executor in reverse, so it can't overwrite anything either.

### Embed safety (`core/embed/`)

| Format | Primary | Fallback |
|--------|---------|----------|
| MKV | `mkvpropedit` — in place, one call: delete old covers + tags + segment title + new cover | FFmpeg |
| MP4 / M4V | `AtomicParsley --output temp` → verify → swap | FFmpeg |

Rules (each one comes from a real bug report — see CHANGELOG 1.1.9):

1. **FFmpeg always uses `-map 0`** — otherwise it keeps one stream per type and drops extra audio, subtitles and fonts.
2. **Cover metadata targets only the new attachment** (`-metadata:s:t:<n>`); plain `-metadata:s:t` relabels every font as `image/jpeg`.
3. **No escaping of metadata values** — arguments go straight to the process, no shell.
4. **Write to a temp file next to the original, verify, then swap.** `OutputCheck` compares ffprobe stream layouts: video/audio/subtitle/font counts must not drop, attachment MIME types must be unchanged, duration must match, cover count must be as expected. Only then `SafeFile.replace` swaps by rename (original → `.mymeta-old`, temp → original, delete old), so a complete file exists at every moment.
5. **If the cover is the problem, skip the cover**, not the file → status `coverSkipped`.
6. **mkvpropedit exit code 1 = success with warnings**, not failure.
7. **After mkvpropedit edits in place, the file is re-probed.** If something changed unexpectedly, no FFmpeg fallback is run on top (the user is told to restore from backup).
8. **Optional backup** (`keepBackup`) copies the file to `UserData/Backups` before any change; if the backup fails, the file isn't touched.

`EmbedResult` carries `status`, `method` (which tool did it) and a `message`. `FileStateService` turns it into a plain-language `ApplyOutcome` for the file card ("Renamed · Info and cover saved", "Not changed — the file is open in another program"); tool names and tool output only go to the log.

### What gets written

| Field | MKV tag (mkvpropedit & FFmpeg) | MP4 (AtomicParsley) | MP4 (FFmpeg) |
|-------|------------------------------|---------------------|--------------|
| Title | `TITLE` + segment title* | `©nam` (container title) | `title` |
| Year | `DATE_RELEASED` | `©day` | `date` |
| Description | `DESCRIPTION`, `SYNOPSIS` | `desc` (≤250), `ldes` | `description`, `synopsis` |
| Genres | `GENRE` (all, comma-separated) | `©gen` (all) | `genre` (all) |
| Director | `DIRECTOR` | `©ART` + iTunMOVI `directors` | `artist` |
| Cast | `ACTOR` | iTunMOVI `cast` | — |
| TV | `SEASON/PART_NUMBER`, `EPISODE/PART_NUMBER`, `EPISODE/TITLE` | `tvsh`, `tvsn`, `tves`, `tven`, `stik` | `show`, `season_number`, `episode_sort`, `episode_id`, `media_type` |
| Cover | attachment `cover.jpg/png/webp` (real MIME type) | `covr` (old artwork removed) | `attached_pic` |

\* mkvpropedit writes the plain title to the `TITLE` tag and the formatted title ("Movie (Year)", "Show S01E02: Episode") to the segment title and video track name. FFmpeg can only set one, so it writes the formatted title.

---

## External Tools

Tools are downloaded via Settings → Setup Tools into `UserData/tools/`. `ToolResolver` finds them in this order: UserData → folder configured in Settings → next to the exe → system PATH (FFmpeg/ffprobe only). `ToolResolver.resolveToolSet()` resolves everything one Apply needs.

| Tool | Purpose |
|------|---------|
| FFmpeg + ffprobe | Fallback writer; ffprobe verifies every output (required) |
| MKVToolNix (mkvpropedit, mkvmerge) | Fast in-place MKV editing; mkvmerge identifies attachments |
| AtomicParsley | MP4 metadata, artwork and iTunMOVI |

All tool calls go through `ToolRunner` (30 min timeout for writes, 2 min for covers, 1 min for probes; hung processes are killed). `ToolDownloaderService` prepares a download in its own folder and swaps it in only when complete.

---

## State Management

Provider with two root ChangeNotifiers: `SettingsService` and `FileStateService`. `_inputFiles[i]` and `_matchResults[i]` describe the same file; additions keep both lists the same length, and removals are refused while an Apply is running so indices stay stable.

### UI building blocks

Settings are grouped by task (Metadata Lookup → When Applying → Tools → Help & Logs → Appearance → Updates) and built from `AppCard` (optionally collapsible with a status chip and summary), `AppSettingRow`, `AppLabeledInput` and `AppCardDivider` (`widgets/app_card.dart`). Per-file Apply results are shown by `_OutcomeLine` in `renamer_page.dart`.

**Messages:** the UI shows short, useful text only. Every failure uses `SnackbarHelper.showFailure`, which names the log location and has an *Open log* button (`utils/log_access.dart`). See [docs/DESIGN.md](docs/DESIGN.md).

---

## Testing

```powershell
flutter test --exclude-tags integration      # unit tests, no tools needed
./scripts/run-integration-tests.ps1          # downloads tools, runs real-file tests, cleans up
```

Integration tests generate small MKV/MP4 files with ffmpeg (multiple audio and subtitle tracks, embedded fonts) and check stream preservation, tags, cover replacement, fallbacks and failure safety for every writer. They are skipped when the `MYMETA_*` tool paths are not set. CI (`.github/workflows/build_windows.yml`) runs analyze, unit tests and integration tests before building the release.

The update flow has its own PowerShell harness — see [docs/TESTING.md](docs/TESTING.md).

---

## Code Style

- Classes: `PascalCase` | Files: `snake_case.dart` | Variables: `camelCase`
- File operations go through `core/` — never call `File.rename`/`delete` on user media directly from UI or services
- External tools go through `ToolRunner`; tool locations through `ToolResolver`; data paths through `AppPaths`
- Use `AppCard` components for settings UI; report failures with `SnackbarHelper.showFailure` (plain text on screen, details in the log)
- Use the `ApiClient` wrapper for HTTP and `SafeParser` for untrusted data
- New safety behaviour needs an integration test with the real tools
- Comment the *why*, not the *what*

---

## Additional Resources

- [FFmpeg stream selection](https://ffmpeg.org/ffmpeg.html#Stream-selection)
- [mkvpropedit](https://mkvtoolnix.download/doc/mkvpropedit.html)
- [AtomicParsley](https://github.com/wez/atomicparsley)
- [Matroska tags](https://www.matroska.org/technical/tagging.html)
- [TMDB API](https://developer.themoviedb.org/docs) · [OMDb API](http://www.omdbapi.com/) · [AniDB API](https://wiki.anidb.net/API)
