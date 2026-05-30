# Feature Landscape

**Domain:** Personal video archiving GUI (yt-dlp + Internet Archive)
**Researched:** 2026-05-30
**Confidence:** HIGH for IA metadata fields and yt-dlp API; MEDIUM for UX patterns (pattern-matched from similar tools)

---

## Table Stakes

Features where absence makes the tool broken, annoying, or untrustworthy. Every one of these
is in scope per PROJECT.md — this section validates they are truly required and adds detail
about how each must work.

| Feature | Why Expected | Complexity | Implementation Notes |
|---------|--------------|------------|----------------------|
| YouTube URL download via yt-dlp | Core purpose — without this the tool does nothing | Low | Use yt-dlp as Python library (`from yt_dlp import YoutubeDL`), not subprocess. Avoids PATH issues on Windows. |
| Wayback Machine URL attempt + graceful fail | Project's primary differentiator over TubeUp | Medium | Attempt yt-dlp; on failure extract YouTube video ID from URL and open `findyoutubevideo.thetechrobo.ca/?id=<VIDEO_ID>` in browser |
| Manual MP4 drop + upload trigger | Required to complete the Wayback Machine flow | Medium | Per-video folder already organized; button/detect state that says "I have the file, upload now" |
| Per-video folder organization | Needed for manual-drop flow; prevents file chaos | Low | `downloads/<youtube-id>/` structure. Must be created before yt-dlp runs so user knows where to drop files. |
| IA upload with correct metadata | Without correct metadata, the archive item is nearly useless | Medium | See IA Metadata section below — 7 fields required |
| IA identifier format `youtube-<VIDEO_ID>` | Community-standard naming; enables deduplication and discovery | Low | Hard-code this pattern. Matches what TubeUp and Archive Team use (e.g., `archive.org/details/youtube-aQvGIIdgFDM`) |
| IA credentials check on startup | Without credentials the upload will silently fail or error cryptically | Low | Check `~/.config/internetarchive/ia.ini` (on Windows: `C:\Users\<user>\.config\internetarchive\ia.ini`). Use `internetarchive.get_session()` and inspect `.config` dict for `s3.access` key. |
| IA credentials entry in GUI | User must be able to configure credentials without touching the terminal | Medium | Show input fields for IA access key + secret key if config missing; call `internetarchive.configure(email, password)` or write ia.ini directly |
| yt-dlp dependency detection | If yt-dlp is missing, the tool is inert | Low | `import yt_dlp` in a try/except at startup. If missing, show install instructions: `pip install yt-dlp` |
| internetarchive package detection | Same as yt-dlp | Low | `import internetarchive` try/except at startup. If missing: `pip install internetarchive` |
| Status/log view with real progress | Download + upload can each take minutes; blind spinner = user kills the process | Medium | Scrolling text log + progress bar. yt-dlp provides `progress_hooks` callback with `downloaded_bytes`, `total_bytes`, `speed`, `status`. Hook into this for live updates. |
| Non-blocking UI during download/upload | Blocking the main thread freezes the window — looks crashed | Medium | Run download and upload in a background thread. Use `queue.Queue` or `threading.Thread` to post status updates back to tkinter/Qt main loop safely. |
| Clear error messages | Users need to know WHY something failed and WHAT to do | Low | Translate yt-dlp exceptions and IA API errors into plain English. Never show raw stack traces in the log view — log to file, show summary to user. |

---

## IA Metadata: Required Fields

This deserves its own section because getting it wrong produces broken or mis-categorized
archive items. Based on TubeUp source code inspection and IA official documentation:

| Field | Value Source | Notes |
|-------|-------------|-------|
| `mediatype` | Hard-coded `"movies"` | Required for video player to appear on archive.org page. Default is `"data"` — wrong for video. |
| `collection` | Hard-coded `"opensource_movies"` | The Community Video collection. Items without a collection go to `opensource` (text collection). |
| `title` | `info.json` → `title` | Plain video title |
| `creator` | `info.json` → `uploader` (fallback: `channel`) | YouTube channel name |
| `date` | `info.json` → `upload_date` formatted as `YYYY-MM-DD` | Raw value is `YYYYMMDD` string — must reformat |
| `description` | `info.json` → `description`, newlines → `<br>` | IA renders basic HTML in descriptions |
| `subject` | `info.json` → `tags` joined with `;`, truncated to 255 bytes | Semicolon-separated, not comma — IA convention |
| `originalurl` | The YouTube URL the user pasted | Provenance — important for archival quality |
| `scanner` | App name + version string | Identifies what uploaded the item; good practice |

These fields are read from the yt-dlp `.info.json` file written during download. The existing
`ia.sh` script already does this mapping — the Python port should replicate that logic exactly
before modifying it.

---

## yt-dlp Download Options for Archiving

What to pass to `YoutubeDL()` options dict for a quality archival download:

```python
ydl_opts = {
    # Output template: per-video folder, ID-based filename
    'outtmpl': 'downloads/%(id)s/%(id)s.%(ext)s',

    # Best video + best audio merged (default yt-dlp behavior, explicit here)
    # Prefer mp4/m4a container to avoid needing ffmpeg for every case
    'format': 'bestvideo[ext=mp4]+bestaudio[ext=m4a]/bestvideo+bestaudio/best',

    # Write all archival sidecar files
    'writethumbnail': True,       # save thumbnail image
    'writeinfojson': True,        # save .info.json (metadata source for IA upload)
    'writedescription': True,     # save .description text file

    # Do NOT embed metadata into the video file itself
    # (the separate .info.json is the metadata source; embedding is redundant for archiving)

    # Progress reporting
    'progress_hooks': [your_progress_hook],

    # Do not print to stdout — capture log output
    'quiet': True,
    'no_warnings': False,
    'logger': your_logger_object,
}
```

Format string rationale: `bestvideo[ext=mp4]+bestaudio[ext=m4a]` avoids needing ffmpeg to
remux webm → mp4 on most YouTube videos. The fallback `bestvideo+bestaudio` handles cases
where mp4 is unavailable (rare for YouTube). The final `/best` fallback handles non-split
streams. MEDIUM confidence — ffmpeg may still be needed for merging in some cases.

---

## Differentiators

Features that are not expected but raise the quality bar meaningfully. All are low-effort
relative to their value for a personal archival tool.

| Feature | Value Proposition | Complexity | Notes |
|---------|-------------------|------------|-------|
| Show IA item URL after upload | User can immediately verify the archived item is live | Low | Construct `https://archive.org/details/youtube-<VIDEO_ID>` and show as clickable link in log after upload succeeds |
| Open video folder button | User needs to navigate there for manual MP4 drop | Low | `os.startfile()` on Windows, `subprocess.run(['open', path])` on macOS, `xdg-open` on Linux |
| Copy video ID to clipboard | Speeds up manual Wayback Machine lookup workflow | Low | When displaying the "yt-dlp failed, try manual" message, show the extracted YouTube video ID with a copy button |
| Detect existing `youtube-<ID>` item on IA before uploading | Prevents duplicate uploads — important for a preservation tool | Medium | Call `internetarchive.get_item('youtube-<id>').exists` before starting upload; warn user if item already exists and ask to confirm |
| Persist last-used settings | Format choice, output directory — small quality-of-life | Low | Write a simple JSON config file (`~/.config/ytdlp-ia/config.json`) using the stdlib `json` module |
| Show download quality/format in log | User wants to know what they got (4K vs 720p) | Low | Available in yt-dlp's `progress_hook` final dict: `info_dict['format']` and `info_dict['resolution']` |
| ffmpeg presence check | yt-dlp requires ffmpeg to merge separate video+audio streams | Low | `shutil.which('ffmpeg')` at startup; show warning if missing with download link, since best-quality downloads need it |

---

## Anti-Features

Things to explicitly NOT build. For a personal tool these features create scope creep,
maintenance burden, or complexity that adds no value.

| Anti-Feature | Why Avoid | What to Do Instead |
|--------------|-----------|-------------------|
| Batch / queue processing | Out of scope per PROJECT.md; adds state machine complexity; personal use is one video at a time | Keep the single-URL flow; user can restart app for next video |
| Format / quality selection UI (dropdowns) | Adds UI complexity and a wrong choice breaks archival quality; the right answer is always "best available" for preservation | Hard-code `bestvideo+bestaudio/best` — document why in a tooltip or log message |
| Subtitle / caption download | Adds complexity; IA stores the info.json which is more useful for archival than embedded subs | Omit entirely from first version |
| Playlist / channel support | Scope creep; requires queue, progress tracking per item, partial failure handling | Reject playlist URLs with a clear error message |
| Audio-only extraction | This tool is for video archiving; audio-only is a different use case | Not applicable |
| Embedded thumbnail / metadata in video file | Redundant when uploading to IA — the separate files are the archival artifacts | Write sidecar files only; skip `--embed-thumbnail`, `--embed-metadata` |
| Settings / preferences screen | Over-engineering for a personal tool; defaults should be correct | One-time credential setup only; all other options are fixed |
| Update checker / auto-updater | Maintenance burden; not needed for a personal tool | User updates via pip as normal |
| Multiple IA accounts | No multi-user scenario | Single account configured in ia.ini |
| Download history / database | Adds a dependency (SQLite or JSON DB) and state to manage; IA dedup check is sufficient | Check IA for existing items instead of maintaining a local list |
| Clipboard monitoring / auto-detect URLs | Over-engineering; user pastes URL manually | Keep explicit paste + button flow |
| Dark mode / theme selection | Not worth the widget complexity in tkinter | Use system default theme |

---

## Feature Dependencies

```
IA credentials exist
    └── Upload to IA (all flows)

yt-dlp installed
    └── YouTube URL download
    └── Wayback Machine URL attempt

Per-video folder created
    └── YouTube URL download (yt-dlp writes here)
    └── Manual MP4 drop (user navigates here)
    └── IA upload (reads files from here)

yt-dlp download succeeds (YouTube flow)
    └── .info.json written
        └── IA metadata construction
        └── IA upload

yt-dlp download fails (Wayback Machine flow)
    └── Extract YouTube video ID from URL
    └── Show manual instructions + open browser
    └── User drops MP4 into folder
        └── Manual upload trigger
            └── IA upload (with partial metadata — no .info.json)
```

Note: The Wayback Machine manual flow may have limited metadata (no yt-dlp .info.json).
The app needs a fallback: populate what it can from the URL (video ID, original YouTube URL)
and leave other fields empty or with placeholder values. This is a design decision that needs
resolution in Phase 1.

---

## MVP Recommendation

Phase 1 (make it work):
1. yt-dlp + internetarchive dependency check with install instructions
2. IA credential check + entry UI
3. YouTube URL download with best-quality format + all sidecar files
4. IA upload with the 9 metadata fields listed above
5. Status log with real yt-dlp progress hook output
6. Non-blocking UI (background thread)
7. Show IA item URL on success

Phase 2 (complete the Wayback Machine flow):
8. Wayback Machine URL detection and yt-dlp attempt
9. Failure path: extract video ID, open browser to findyoutubevideo, instruct manual drop
10. Manual upload trigger once MP4 is in folder
11. Open video folder button

Phase 3 (quality-of-life):
12. Detect existing IA item before uploading (dedup check)
13. ffmpeg presence check and warning
14. Copy video ID to clipboard in failure flow
15. Show IA item URL as clickable link

Defer indefinitely: Everything in the Anti-Features table.

---

## Sources

- TubeUp source code (metadata field mapping): https://github.com/bibanon/tubeup
- Internet Archive metadata docs: https://internetarchive.readthedocs.io/en/stable/metadata.html
- IA configuration / credentials: https://archive.org/developers/internetarchive/configuration.html
- IA collection identifiers (Community Video = opensource_movies): https://internetarchive.archiveteam.org/index.php/Uploading_With_Python
- IA identifier naming convention (youtube-<ID>): community standard confirmed by search
- yt-dlp Python embedding / progress hooks: https://yt-dlp.eknerd.com/docs/embedding%20yt-dlp/using-yt-dlp-in-python-scripts/
- yt-dlp format selection: https://mintlify.wiki/yt-dlp/yt-dlp/core-concepts/format-selection
- yt-dlp archiving options: https://blog.ctms.me/posts/2023-12-18-download-options-youtube-archiving/
- GUI front-end feature survey: https://www.blog.brightcoding.dev/2025/12/06/the-ultimate-guide-to-gui-front-ends-for-youtube-dl-yt-dlp-download-videos-like-a-pro-2025-edition/
