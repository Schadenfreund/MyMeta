# MyMeta

**Rename your movies and TV episodes and save proper metadata and cover art into the files — safely.**

![Version](https://img.shields.io/badge/version-1.1.9-blue)
![Platform](https://img.shields.io/badge/platform-Windows-lightgrey)
![License](https://img.shields.io/badge/license-MIT-green)

<img width="542" height="485" alt="download" src="https://github.com/user-attachments/assets/f36e8e76-4627-4cda-a599-2ac465e13606" />


```
show.s01e01.mkv          →  Breaking Bad - S01E01 - Pilot.mkv
random_movie_file.mp4    →  The Matrix (1999).mp4     (with the format "{movie_name} ({year})")
```

## What it does

- **Looks up your files** on TMDB, OMDb or AniDB (anime) and finds title, year, description, genres, director, cast and poster.
- **Renames files** with your own naming format.
- **Saves the information and the cover into MKV and MP4 files**, so Plex, Jellyfin, Kodi, VLC and Windows Explorer show it.
- **Keeps your files safe:** every audio, subtitle and font track is kept, each file is checked before it replaces the original, names are never overwritten, and renames can be undone — even after a restart.
- **Tells you what happened** to every file, and points you to the log when something goes wrong.
- **Portable:** no installer; settings, tools and logs live next to `MyMeta.exe`.

## Get started

1. **Download** the latest release and unzip it anywhere you can write to (e.g. Documents — not `C:\Program Files`).
2. **Run `MyMeta.exe`.**
3. **Settings › Tools › Install** — downloads FFmpeg, MKVToolNix and AtomicParsley into MyMeta's folder.
4. **Settings › Metadata Lookup** — paste a free [TMDB API key](https://www.themoviedb.org/settings/api) (OMDb and AniDB are optional).
5. **Renamer:** drop files or folders in, click **Search all**, check the results, then **Apply all**.

The [Quick Start guide](QUICK_START.md) walks through it with more detail.

## Requirements

- Windows 10 or 11 (64-bit)
- About 20 MB for MyMeta plus about 150 MB for the tools
- Internet access for lookups and the one-time tool download
- A free API key from TMDB, OMDb or AniDB

## FAQ

**Does MyMeta change my original files?**
Yes — that's the point — but carefully. Video, audio, subtitles and fonts are copied untouched (no re-encoding). Every rewritten file is checked before it replaces the original; if anything is off, the original stays as it was. For extra peace of mind, turn on *Settings › When Applying › Keep a backup copy*.

**Which formats are supported?**
MKV, MP4 and M4V get metadata and covers. Other video files (AVI, TS, …) can be renamed.

**A file says "Not changed" or "cover skipped". What now?**
The message on the file says why. For the technical details click *Open log* in the message at the bottom of the window, or go to *Settings › Help & Logs*.

**Is my data private?**
Yes. Everything happens on your PC; only the title searches go to TMDB/OMDb/AniDB, and update checks to GitHub. No tracking.

## Help

- Something went wrong? Open *Settings › Help & Logs › Open log* (`UserData\logs\mymeta.log`).
- Found a bug? [Open an issue](https://github.com/Schadenfreund/MyMeta/issues) and attach the log.

## For developers

- [ARCHITECTURE.md](ARCHITECTURE.md) — how the app is built and how it keeps files safe
- [docs/TESTING.md](docs/TESTING.md) — unit tests and integration tests with the real tools
- [docs/DESIGN.md](docs/DESIGN.md) — UI building blocks and style
- [CHANGELOG.md](CHANGELOG.md) — what changed in each version

Built with Flutter. Uses [FFmpeg](https://ffmpeg.org), [MKVToolNix](https://mkvtoolnix.download) and [AtomicParsley](https://github.com/wez/atomicparsley). Metadata from [TMDB](https://www.themoviedb.org), [OMDb](https://www.omdbapi.com) and [AniDB](https://anidb.net) — MyMeta is not endorsed by any of them.

MIT License — see [LICENSE](LICENSE).
