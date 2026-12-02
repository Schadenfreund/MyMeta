# MyMeta — Quick Start

From download to renamed, tagged files in about five minutes.

## 1. Install

1. Download the latest release ZIP from [GitHub Releases](https://github.com/Schadenfreund/MyMeta/releases).
2. Unzip it to a folder you can write to, e.g. `Documents\MyMeta` or `D:\Tools\MyMeta`.
   MyMeta is portable and keeps everything in its own folder, so don't put it in `C:\Program Files`.
3. Run `MyMeta.exe`.

> Windows 11 Smart App Control may block MyMeta because it isn't code-signed yet (#20).

## 2. Set up (once)

Hover over the title bar to show the tabs, then open **Settings**.

**Tools** — click **Install**. MyMeta downloads three free programs into its own folder:

| Tool | What it's for |
|------|---------------|
| FFmpeg | Required. Reads your files and checks every result. |
| MKVToolNix | Fast editing of MKV files. |
| AtomicParsley | MP4 artwork, genres and cast. |

**Metadata Lookup** — add at least one key (click *Get a free key* next to it):

- **TMDB** — recommended for movies and TV shows. Create a free account at themoviedb.org, open *Settings › API*, request a key and paste the "API Key".
- **OMDb** — a good second source. omdbapi.com sends a free key by email.
- **AniDB** — for anime. Register a client name on wiki.anidb.net/API.

## 3. Rename and tag your files

1. **Add files** — drop files or whole folders onto the Renamer, or click *Add Files*.
   Files that already contain metadata are recognised right away.
2. **Search** — click the cloud icon at the bottom (*Search all*). Check the suggested titles, adjust any that are wrong, and confirm.
3. **Review** — each card shows the old name → new name and the details found.
   - Wrong match? Click the cloud icon on the card and pick another result.
   - Want to change details or the cover? Click the card to edit it.
   - TV shows: the album icon (*Season covers*) sets one poster per season.
4. **Choose what to change** with the switches at the bottom:
   **Rename** (new file names) · **Cover** (save the poster) · **Info** (title, genres, cast, description).
5. Click **Apply all** — or the ✓ on a single card.

Each card then shows what happened:

- ✅ **Green** — done, e.g. "Renamed · Info and cover saved".
- ℹ️ **Yellow** — done, with a note, e.g. "Name already taken — saved as … (2)".
- ⛔ **Red** — that file wasn't changed; the message says why (e.g. it's open in a media player). A message at the bottom offers *Open log* for the details.

**Undo** (↶ at the bottom) gives the last batch its old names back — even after restarting MyMeta. Metadata that was saved stays in the files.

## 4. Naming formats

The **Formats** tab sets how files are named. Click a token to insert it:

| Token | Example |
|-------|---------|
| `{movie_name}` | Inception |
| `{year}` | 2010 |
| `{series_name}` | Breaking Bad |
| `{season_number}` / `{episode_number}` | 01 / 05 (padding set on the same tab) |
| `{episode_title}` | Gray Matter |

Defaults: `{movie_name}` for movies (add ` ({year})` if you like) and `{series_name} - S{season_number}E{episode_number} - {episode_title}` for episodes.
Characters Windows doesn't allow (like `:` or `?`) are removed automatically.

## 5. Options worth knowing (Settings › When Applying)

- **Season posters** — use each season's poster for TV episodes.
- **Replace all pictures in MKV files** — remove every attached picture, not just the old cover. Fonts and subtitles are never touched.
- **Keep a backup copy** — save a copy of each file in `UserData\Backups` before changing it.

## Troubleshooting

| Problem | What to do |
|---------|------------|
| "Search failed" | Check your internet connection and that the API key is pasted correctly. |
| No matches | Edit the title in the search box (shorter often works), or try another service. |
| "The file is open in another program" | Close it in your media player and click ✓ again. |
| "A required tool is missing" | *Settings › Tools › Install*. |
| "Info saved without cover" | The picture couldn't be added safely — try a different cover. |
| "MyMeta can't start here" | Move the MyMeta folder somewhere writable. |
| Anything else | *Settings › Help & Logs › Open log*, and attach `mymeta.log` to a [GitHub issue](https://github.com/Schadenfreund/MyMeta/issues). |

## Where things are stored

Everything lives in `UserData` next to `MyMeta.exe` (*Settings › Help & Logs › Data folder*):
settings, downloaded tools, logs, backups and the undo history. Copy this folder to keep your setup when moving to another PC; updates leave it untouched.
