# Changelog

What's new in each version of MyMeta.

## [1.2.2] - 2026-12-31

Coming from 1.1.9? This is everything new since then.

### Searching

- **Searching many files at once is reliable.** It keeps running when you switch tabs, and files without a match say so.
- **Remakes are told apart by year:** "Dune (1984)" no longer matches the 2021 film.
- Searching is faster, and a lost connection is reported as a failed search.

### Covers

- **Old covers no longer stick after a search.** A new match always replaces the old cover.
- **The poster you choose is the one you get,** not an earlier one for the same title.
- Existing covers keep their quality when you apply without a new one.

### Movies and series

- **Switch between Movie and Series** when searching. Every file shows which one it is.
- **Better detection from file names,** such as "Show - 05", "S01 E02" and "Season 01" folders.
- File names no longer contain "{None}" or empty brackets.

### Updates

- **A failed update puts the previous version back,** starts it again and is reported. *(new in 1.2.2)*
- **See what's new at a glance** before you update.
- Downloads are checked before they are installed.

### Tools

- **A failed tool download never removes the version you have.**
- Installing tools works in more folders, including those with a curly apostrophe (’) in their name. *(new in 1.2.2)*
- API keys no longer appear in the log.

## [1.2.1] - 2026-12-30

- New update message: see what's new at a glance.
- If an update fails, MyMeta tells you why.

## [1.2.0] - 2026-12-30

Searching many files at once is now reliable, and you decide what is a movie and what is a series.

### Covers

- **Old covers no longer stick after a search.** When a file gets a new match, its old cover is gone for good. If a poster can't be downloaded right away, Apply tries again.
- **Choosing another poster always uses that poster**, not an earlier one for the same title.
- **Searching for a cover shows the same title as *Search all***, starting with the poster it would use. Before, it could pick another movie or show with the same name.
- **Existing covers keep their quality.** Applying without a new cover no longer replaces the file's cover with a small preview.
- With *Cover* turned off, new posters are shown faded, because the file keeps the cover it has.
- *Clear Image* in the editor works.

### Movies and series

- **Switch between Movie and Series** in *Search all* and when searching a single file. Every file shows which one it is.
- **Better detection from file names:** "Show - 05", "S01 E02", "Season 1 Episode 2" and "Season 01" folders are recognised as series. Resolutions such as 1920x1080 no longer turn a movie into a series, and titles like "2012" or "Blade Runner 2049" work.
- Episode numbers above 99 are read correctly from files that already have info.

### Searching

- **Files without a match say so** instead of being counted as found, and a lost connection is reported as a failed search.
- **Remakes are told apart by year:** "Dune (1984)" no longer matches the 2021 film. Titles containing "&" are searched in full.
- **Search all keeps running when you switch tabs.**
- Searching TMDB is faster: candidates are looked up at the same time.
- File names no longer contain "{None}" or empty brackets when the year or episode title is missing.

### Tools and updates

- **A failed tool download never removes the version you have.** Downloads also need far less memory.
- Installing tools also works when MyMeta was started from PowerShell 7.
- **Updates are only installed when their checksum could be verified**, and work in folders with apostrophes or special characters in their name.
- Reading and resizing covers has a time limit, so a damaged file can't block MyMeta.
- API keys no longer appear in the log.

## [1.1.9] - 2026-12-02

This release is about trust: MyMeta will not damage or lose your files, tells you clearly what it did, and is much easier to set up.

### Your files are safe

- **No more missing audio, subtitle or font tracks.** In rare cases MyMeta used a slower backup method that could quietly drop extra audio tracks, subtitles and fonts from MKV files (#13, #15, #17). That's fixed: every track is kept, and MyMeta now checks each finished file before it replaces the original. If anything looks wrong, your original stays exactly as it was.
- **Renaming never overwrites a file.** If a name is already taken — by another file in the folder or by two of your files ending up with the same name — MyMeta saves it as "Name (2)" instead of replacing anything.
- **One problem file no longer stops the batch.** A file that's open in a media player, or one without a match yet, is skipped with a clear note while the rest are processed.
- **Undo works after restarting MyMeta.** The last batch of renames can be undone even after closing the app.
- **Optional backups.** Turn on *Settings › When Applying › Keep a backup copy* to save a copy of each file before it's changed.
- **Settings can't get corrupted** by a crash, so you won't lose your API keys.

### Better information in your files

- **MP4 files now get all genres, the cast and the directors** — not just the first genre (#18).
- PNG and WebP covers are stored with the right type, and titles no longer show stray backslashes (e.g. "Pilot\: Part 1").

### Clearer feedback

- **Every file shows what happened** after Apply, for example "Renamed · Info and cover saved", "Name already taken — saved as … (2)" or "Not changed — the file is open in another program".
- **When something fails, a message at the bottom of the window takes you straight to the log** (*Open log*). Technical details stay in the log (`UserData\logs\mymeta.log`) instead of cluttering the screen.
- Apply All ends with a short summary, such as "8 applied, 1 failed".

### Easier to use

- **Settings are reorganised by task:** Metadata Lookup, When Applying, Tools, Help & Logs, Appearance and Updates. Cards you rarely need fold away, and every option has a short, plain explanation.
- **Tools:** each tool shows whether it's installed and what it's for. One click installs whatever is missing. Advanced download links are tucked away.
- **API keys:** a *Get a free key* link next to each service, and a button to show or hide the key while typing.
- **Help & Logs:** open the log, the log folder or the data folder, or report a problem on GitHub.
- **Renamer toolbar:** *Rename*, *Cover* and *Info* are labelled switches, and *Apply all* is a clear main button.
- MyMeta tells you right away if it was put in a folder it can't write to (such as `C:\Program Files`).

### Under the hood

- File handling was rebuilt as a small, well-tested core and checked with automated tests that run the real FFmpeg, MKVToolNix and AtomicParsley on sample videos. See [ARCHITECTURE.md](ARCHITECTURE.md).
- Faster MKV editing: harmless warnings from MKVToolNix no longer trigger the slow backup method.
- Hung tools are stopped automatically instead of freezing the app.

## [1.1.8] - 2026-05-23

### Added

- **Safer updates.** Downloads are verified before installing, MyMeta checks it can write to its folder before starting, and a failed update is reported with a link to its log.
- **"Skip this version"** in the update dialog.
- If checking for updates fails (no internet, GitHub limit), MyMeta now says so instead of claiming you're up to date.
- Linux and macOS builds show an "Open download page" button instead of updating themselves.

### Changed

- Updates install silently in the background — no flashing console windows — and retry once on a flaky connection.
- Larger release-notes area in the update dialog.
- All messages at the bottom of the window share one consistent style.
- Large internal clean-up: one place now finds FFmpeg, MKVToolNix and AtomicParsley, and a lot of duplicated code was removed.

## [1.1.7] - 2026-05-14

### Added

- **Season Covers** — New toolbar button (photo album icon) opens a Season Covers dialog when TV episode files are loaded. Files are grouped by series + season. Each row shows the current cover thumbnail, an Auto button that fetches the season-specific poster from TMDB (falling back to the show-level poster), a Search button that opens the full cover picker, and a Custom button to pick a local image file. A Season / Show toggle switches whether Auto and Search look for season-specific or show-level posters. Confirming applies the chosen cover bytes to every episode in each group.

### Changed

- **Search All Performance** — API responses are now cached by URL for the duration of a session. Repeated calls for the same show (e.g. 20 episodes of one series) reuse the cached response instead of hitting the network again — typically a 5–10× reduction in API calls for a TV batch. Concurrent identical in-flight requests are also deduplicated. The cache is cleared when the file list is cleared.
- **Apply All Performance** — File embedding now runs up to 3 files concurrently instead of sequentially. Each file's external tool call (mkvpropedit / AtomicParsley) and cover download are independent, so wall-clock time scales roughly with the slowest file in each group rather than the sum of all files.
- **Progress Feedback** — The small corner spinner is replaced by a full-width progress bar at the bottom of the file list. Search All shows "Searching metadata (3 / 20)" with a determinate bar and percentage; Apply All shows "Applying metadata (5 / 20)" similarly. Results appear in the list as each file completes. The floating action buttons are hidden during both operations to avoid flicker.

### Fixed

- **Statistics Not Counting** — TV Shows Matched and Movies Matched counters in the Settings tab were only incremented when using the per-row apply button. Using Apply All or the inline metadata editor's rename action no longer silently skips the counters.

## [1.1.6] - 2026-05-14

### Added

- **Provider Selection in Cover Art Modal** — The "Select Cover Art" gallery modal now includes the same provider dropdown (TMDB / OMDb / AniDB) found in the other search modals. TMDB returns a full poster gallery; OMDb and AniDB return the poster image from each search result. Defaults to the last-used metadata source and auto-searches when the provider is changed.
- **Grouped Titles in Search All Metadata** — Files with the same parsed title are now grouped under a single shared text field instead of showing one field per file. Editing the shared field updates the search query for the whole group. Expanding a group reveals per-file overrides (seeded from the shared value) for cases where individual files need different titles. A badge shows the file count per group.

### Changed

- **Modal Style Consistency** — Full pass across all three search/picker modals (Select Cover Art, Select Match, Search All Metadata): unified close-button sizing, consistent header/search-bar layout, and matching separator treatment between sections.

## [1.1.5] - 2026-05-02

### Added

- **Three Independent Apply Toggles** — Replaced the single Metadata-Only toggle with three separate persistent buttons in the renamer toolbar: Rename, Update Cover, and Embed Metadata Fields. Each can be toggled independently and persists across sessions. Migrates automatically from the old setting.
- **Remove All Covers Before Embed** — New toggle in Settings → Metadata Source (MKV only). When enabled, all image attachments are stripped by MIME type before adding the new cover — useful when existing covers have non-standard filenames. When disabled, only attachments named `cover*` are removed.

### Fixed

- **MKV Metadata Missing After First Apply** — On some MKV files, only the Title showed up in MediaInfo after applying; all other fields required a second Apply to appear. Fixed by combining all mkvpropedit writes into a single call so the file index is rebuilt correctly in one pass.
- **Duplicate Covers on MKV Files** — Existing cover attachments with uppercase names like `Cover.jpg` were not detected and removed, leaving two covers in the file after embed. Cover name matching is now case-insensitive.
- **Unnecessary File Rewrite When Nothing to Embed** — With both Update Cover and Embed Metadata Fields disabled, FFmpeg was still invoked as a fallback and rewrote the entire file. FFmpeg is now skipped when there is nothing to do.

- **Software Update Not Applying** — Pressing "Restart Now to Update" would close the app but the update was never installed. The PowerShell update script was silently blocked by Windows execution policy on launch. Fixed by adding `-ExecutionPolicy Bypass` and switching from `-Command "& 'script'"` to `-File script` for more robust path handling.

## [1.1.2] - 2026-04-04

### Fixed

- **Update Process Robustness** — Rewrote the auto-update script from CMD batch to hidden PowerShell, eliminating visible console windows during updates. Process detection now uses `Get-Process` instead of `tasklist | find` (which spawned visible subprocesses). Added a 60-second timeout on process wait to prevent hangs.
- **DRY Update Code** — Consolidated duplicated update-launch logic in the UI into a single `launchUpdateScript()` method in UpdateService. GitHub release URLs are now centralized as static getters instead of being constructed inline in multiple places.

## [1.1.1] - 2026-04-04

### Added

- **Search Bar in Fix Match & Gallery Modals** — Both the Fix Match (search results) and Cover Gallery modals now include a search text field. You can type any title to search for different matches or poster art directly from within the modal, matching the main search modal's UX. The gallery modal no longer requires pre-fetched alternatives — it always opens and lets you search TMDB for posters.

### Fixed

- **Cover Art Embedding** — Fixed covers not being embedded into media files despite being visible in the UI. The poster cache service now falls back to caching the original download when FFmpeg resize is unavailable, instead of discarding the downloaded poster entirely.
- **FFmpeg Discovery for Poster Resize** — `ImageUtils` now checks `UserData/tools/ffmpeg/` (the recommended portable location) in addition to the app directory and system PATH.
- **Cover Fallback Chain** — If in-memory cover bytes fail to write to disk, the poster URL download fallback now properly kicks in instead of being skipped.

## [1.1.0] - 2026-04-04

### Fixed

- **Software Updates** — The auto-update feature now works reliably. Replaced PowerShell script with a CMD batch script (avoids execution policy blocks), switched to `robocopy` for file copying with retry logic, and added logging for easier troubleshooting. Old covers and stale files in the app directory are properly replaced while `UserData/` (settings, tools, database) is preserved.

### Added

- **Persistent Update Downloads** — Updates are now downloaded into `UserData/Updates/` instead of the system temp directory. Clicking "Restart Later" keeps the download; on next launch the Settings card shows a "Restart Now to Update" banner so you can apply it without re-downloading.

### Changed

- **ZIP Extraction Hardening** — Normalized path separators when extracting release archives, preventing failures when the ZIP was created on Windows with backslash entries.

## [1.0.9] - 2026-04-04

### Fixed

- **TV Show Metadata Embedding** — Fixed an issue where TV show episodes would only embed the title and video track name while all other metadata (Description, Genre, Actors, Rating, Season/Episode numbers) was missing. The MKV embedding function returned success unconditionally even when XML tag writing failed, preventing the FFmpeg fallback from triggering. Also hardened the XML escaping to handle quotes and apostrophes in metadata values that could produce invalid XML.
- **Number Padding in MP4/FFmpeg** — The MP4 (AtomicParsley) and FFmpeg embedding paths were using hardcoded 2-digit padding instead of the user's configured season/episode digit settings.

## [1.0.8] - 2026-04-03

### Added

- **Folder Drag-and-Drop** — Dropping a folder (or multiple folders) now scans recursively for video files inside instead of trying to rename the folder itself. Supports `.mp4`, `.mkv`, `.avi`, `.mov`, `.m4v`, `.wmv`, `.flv`, `.ts`, `.m2ts`, `.webm`, `.mpg`, `.mpeg`.
- **Metadata-Only Mode** — New toggle button in the renamer toolbar. When active, clicking Apply embeds metadata into files without renaming them. Useful for bulk-updating embedded Genre/tags in an existing collection (e.g. fixing Plex library views) while keeping filenames untouched. Setting persists across sessions.
- **Configurable Number Padding** — You can now choose how many digits to use for season and episode numbers: episode 2/3/4 digits (`E01` / `E001` / `E0001`), season 2/3 digits (`S01` / `S001`). Live preview updates instantly.

### Fixed

- **Episode Parsing Bug** — Regex `\d{1,2}` was truncating 3-digit episode numbers (e.g. `E001` parsed as episode `00` instead of `1`). Changed to `\d+` to capture any digit count correctly.
- **TMDB Search Crash on Certain Shows** — TMDB occasionally returns an empty string for `first_air_date` rather than `null`. Calling `.substring(0, 4)` on an empty string threw `RangeError (end): Invalid value: Only valid value is 0: 4`, crashing the search and showing "No results found". Fixed with a proper length guard.
- **Season 0 / Specials Fallback** — Shows that list their first episode under Season 0 (Specials) on TMDB — such as *One Piece (2023)*, *Solo Leveling*, and *Fallout* — now match correctly for Episode 1. The app retries with Season 0 before skipping a result, so S01E01 searches succeed even when TMDB stores the episode as S00E01.

### Changed

- **Unified Search Modal** — The per-file search button and Fix Match modal have been merged into a single "Select Match" dialog with a search text field. Users can now type a custom search query and pick from results, regardless of whether the file was auto-matched. The inline metadata editor's search button also opens the same modal.
- **Formats Page** — The standalone "Number Padding" card has been folded into the TV Series Format card as a compact inline row, reducing clutter. The preview now reflects the actual padding settings.

## [1.0.5] - 2026-01-09

### Added
- **Pre-Search Confirmation Modal** - When using "Search All Metadata", a modal now appears asking you to confirm or correct the TV Show/Movie name before searching. This prevents wrong matches and ensures accurate bulk metadata fetching.
- **Title Override Support** - All metadata search operations now support overriding the detected title, allowing for more accurate searches when filename parsing doesn't capture the correct name.
- **Smart Title Guessing** - The confirmation modal pre-fills with an intelligent guess based on the first file's name, stripping common patterns like season/episode markers, years, and quality indicators.

### Changed
- **Search All Metadata Workflow** - The bulk search feature now requires user confirmation of the series/movie name before proceeding, improving match accuracy.
- **MediaRecord Enhancement** - Added title override capability to the `MediaRecord.withOverrides` constructor for more flexible metadata searching.

## [1.0.3] - 2025-12-24

- **Auto-Update Feature** - Added "Software Updates" card in Settings that checks GitHub Releases for new versions

## [1.0.2] - 2025-12-24

### Fixed
- **Critical: Metadata Reading on Paths with Spaces** - Fixed FFprobe failing to read embedded metadata when project/file paths contain spaces (like "My Drive"). Changed `runInShell` from `true` to `false` to properly handle paths with spaces. Metadata now correctly persists after embedding and can be read on re-import.
- **Metadata Field Round-Tripping** - Fixed year, rating, and age rating not persisting after embedding. Added proper MKV tag mappings (`DATE_RELEASED`, `LAW_RATING`, `RATING`) so these fields correctly round-trip when writing and re-reading metadata.
- **Fix Match Modal Responsiveness** - Fixed laggy behavior when clicking Fix Match button. Modal now opens instantly and performs search in background with loading indicator, making the app feel much more responsive.
- **Fix Match Source Switching** - Fixed issue where changing metadata source in Fix Match modal wouldn't trigger new search. Modal now automatically searches when opened with no results and when source is changed.
- **Portable App Tool Path Validation** - Added startup validation that checks if saved tool paths are still valid after the app is moved. Automatically attempts to fix paths by searching `UserData/tools`. Clears invalid paths and provides detailed logging. Critical for portable app reliability.
- **Metadata Editor Field Updates** - Fixed inline metadata editor not reliably updating all fields when new metadata is fetched from online search. Now properly detects changes across all metadata fields (title, year, season, episode, description, genres, actors, rating, etc.) and updates the UI accordingly.
- **Fix Match Complete Metadata** - Fixed Fix Match modal not downloading cover art or generating formatted filenames when selecting an alternative match. Now properly completes metadata with cover download and applies user's naming format settings.
- **Search Results Race Conditions** - Fixed race conditions in the search results picker that could cause metadata fields to be lost or incorrectly saved. Refactored to use cleaner async flow with proper state management.
- **Cover Extraction Field Preservation** - Fixed background cover extraction losing metadata fields (like tmdbId, imdbId, searchResults, alternativePosterUrls) when updating match results with extracted cover bytes.

### Added
- **Auto-Update Feature** - Added "Software Updates" card in Settings that checks GitHub Releases for new versions
- **Update Service** - Complete auto-update implementation with progress tracking and UserData preservation during updates
- **Better Error Logging** - FFprobe errors now show stderr output for easier debugging
- **Startup Path Validation** - Tool paths validated on every app launch with auto-fix attempts
- **App Constants Module** - New centralized constants for metadata sources, HTTP configuration, image settings, and search limits
- **Safe Parser Utility** - Robust parsing for years, runtime, integers, doubles, and comma-separated lists with proper bounds checking
- **HTTP Client Wrapper** - Centralized API client with 15-second timeout, retry logic, and consistent error handling
- **MatchResult.copyWith()** - Safe method for copying MatchResult objects without losing fields

### Changed
- **Build Script** - Now automatically reads version from `pubspec.yaml` instead of hardcoded default
- **Tool Path Management** - More robust handling of tool paths for portable installations
- **TMDB Service Refactored** - Now uses centralized HTTP client with timeouts and safe parsing utilities
- **OMDB Service Refactored** - Now uses centralized HTTP client with timeouts and safe parsing utilities
- **AniDB Service Refactored** - Now uses centralized HTTP client with timeouts, extracted XML parsing into reusable method

### Improved
- **Code Quality** - Applied DRY principles throughout codebase with shared utilities
- **API Reliability** - All HTTP requests now have 15-second timeouts to prevent indefinite hangs
- **Year Parsing** - Robust year extraction that handles various date formats and validates range (1888-2100)
- **Error Handling** - Consistent null-safety patterns across all API services

## [1.0.1] - 2025-12-24

### Added
- **Episode-Specific Descriptions**: All metadata sources (TMDB, OMDb, AniDB/MAL) now fetch and display episode-specific descriptions instead of series overviews
- **Season/Episode Override**: Edit season and episode numbers in metadata editor and re-search with corrected values - perfect for fixing wrong filename parsing or handling MAL's unique season numbering
- **Auto-Match Visual Indicators**: Files matched via "Search All Metadata" now show a 🔄 change icon instead of ☁️ cloud icon, making it easy to spot and fix incorrect auto-matches
- **Fix Match Modal Integration**: Click the 🔄 icon on auto-matched files to open Fix Match modal with all 10 search results for easy correction
- **Complete Fix Match Metadata**: All search results in Fix Match now have complete metadata (episode titles, descriptions, etc.) instead of just the first 3 results

### Fixed
- **Metadata Editor**: Fixed critical setState() during build errors that prevented typing more than one character in metadata fields
- **Excessive Save Calls**: Implemented pending save flag to prevent cascade of save operations when editing metadata
- **Episode Descriptions**: Fixed TV show episodes and anime showing series descriptions instead of episode-specific descriptions
- **AniDB/MAL Episode Details**: Now correctly fetches episode titles and descriptions from Jikan API for all anime results
- **TMDB Episode Descriptions**: Now uses episode details API to get episode-specific descriptions instead of series overview
- **Alternative Covers Button**: Renamed from "Browse Gallery" to "Alternative Covers" and shows helpful message when no covers are available instead of silent failure
- **Rate Limiting**: Removed restrictive rate limiting for search results to ensure Fix Match always has complete metadata

### Changed
- **Search All Workflow**: More transparent and user-friendly - auto-matched files visually indicated and easy to correct with one click
- **Icon Behavior**: Search icon (☁️) vs Fix Match icon (🔄) provides clear visual feedback on file matching source
- **UserData Management**: Better handling of episode override persistence across searches

### Improved
- **Metadata Completeness**: Centralized and robust metadata fetching ensures all fields are populated across all sources
- **User Experience**: More dynamic and intuitive interface that adapts based on user actions
- **Code Quality**: Cleaner, more maintainable code with better separation of concerns

## [1.0.0] - 2025-12-23

### Added
- Initial release of MyMeta
- **Multi-Source Metadata**: Search TMDB, OMDb, and AniDB for movies and TV shows
- **Bulk Operations**: Search All Metadata and Apply All for efficient batch processing
- **Inline Metadata Editor**: Edit all metadata fields inline with live preview
- **Cover Art Management**: Paste from clipboard, choose files, or browse alternative covers
- **External Tools Integration**: FFmpeg, mkvpropedit, and AtomicParsley support
- **Statistics Tracking**: Lifetime TV shows and movies matched
- **Customizable Appearance**: Accent color picker with 8 preset colors
- **Fix Match Modal**: Select different search results if auto-match is incorrect
- **Settings Persistence**: SQLite database for reliable settings storage
- **UserData Folder**: Centralized user data in AppData/Roaming folder

### Features
- Drag-and-drop file support
- File picker for manual file selection
- Real-time metadata preview
- Episode title fetching for TV shows
- Season and episode detection from filenames
- Smart filename parsing
- Cover art embedding for MKV and MP4 files
- Alternative poster selection
- Manual metadata editing
- Search result re-matching

### Technical
- Flutter Windows desktop application
- Material Design 3 theming
- Provider state management
- SQLite database
- Multi-threaded processing
- External process management
- HTTP client for API calls
- XML parsing for AniDB
- JSON parsing for TMDB/OMDb/Jikan

---

## Release Notes Format

### Added
New features and capabilities

### Fixed  
Bug fixes and corrections

### Changed
Changes to existing functionality

### Deprecated
Features marked for removal

### Removed
Features removed

### Security
Security-related changes
