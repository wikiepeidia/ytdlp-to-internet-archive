# ytdlp-to-internet-archive GUI

## What This Is

A cross-platform Python GUI app for uploading videos to Internet Archive. The user pastes a URL (YouTube or Wayback Machine archived YouTube link), the app downloads the video via yt-dlp, organizes files per-video, and uploads everything to IA as a new archive item with full metadata. Built as a personal tool — simpler and more Windows-friendly than TubeUp, with first-class support for Wayback Machine URLs that TubeUp rejects.

## Core Value

User pastes any YouTube or Wayback Machine URL → video ends up as a proper archive.org item with metadata, without touching a terminal.

## Requirements

### Validated

(None yet — ship to validate)

### Active

- [ ] User can paste a YouTube URL and upload it to IA as a new item (youtube-[id])
- [ ] User can paste a Wayback Machine URL (web.archive.org/...) and have the app attempt yt-dlp download
- [ ] When yt-dlp fails on a Wayback Machine URL, app extracts the YouTube video ID and guides user to findyoutubevideo.thetechrobo.ca with ID pre-filled
- [ ] User can drop a manually downloaded MP4 + metadata into the per-video folder, then trigger upload
- [ ] Each video gets its own folder for file organization
- [ ] App checks if yt-dlp and ia CLI are installed — shows setup guidance if missing
- [ ] App handles IA credentials in the GUI (check existing config, or prompt for credentials)
- [ ] Upload sets correct IA metadata: title, creator, date, original URL, description, mediatype, collection
- [ ] Status/log view shows what the app is doing (download progress, upload progress, errors)
- [ ] Simple single-window UI: URL input, upload button, status log

### Out of Scope

- Automating findyoutubevideo.thetechrobo.ca — semi-manual by design; the site does the heavy crawl work
- Batch/queue processing — one video at a time for a personal tool
- Server/cloud deployment — local desktop app only
- Linux-only dependencies — must run on Windows without WSL (unlike TubeUp)
- Support for non-YouTube-origin content — only YouTube videos (live or archived)

## Context

- Existing `ia.sh` bash script already proves the upload flow works: reads yt-dlp `.info.json` files, assembles metadata, calls `ia upload`. The Python app should replicate this logic in a GUI wrapper.
- Wayback Machine URLs look like: `https://web.archive.org/web/20220807010450/https://www.youtube.com/watch?v=aQvGIIdgFDM` — yt-dlp handles ~1% of these; the rest require manual MP4 retrieval.
- findyoutubevideo.thetechrobo.ca is a crawler that finds MP4s stored in Wayback Machine snapshots by YouTube video ID. User downloads the MP4 manually, drops it into the video folder, then triggers upload.
- TubeUp instantly rejects Wayback Machine URLs — this project's main differentiator.
- yt-dlp is a Python library, making Python the natural host language.
- IA credentials live in `~/.config/internetarchive/ia.ini` when the `ia` CLI is configured.

## Constraints

- **Tech Stack**: Python — best yt-dlp integration (it's a Python library), solid cross-platform GUI options
- **Compatibility**: Cross-platform (Windows, macOS, Linux) — must not require Linux-only tools
- **Scope**: Personal tool — no auth system, no multi-user, no web server
- **Dependencies**: yt-dlp, internetarchive Python package — app should detect and guide installation, not assume they exist

## Key Decisions

| Decision | Rationale | Outcome |
|----------|-----------|---------|
| Python for GUI | yt-dlp is Python; avoids subprocess complexity; tkinter/PyQt give cross-platform GUI | — Pending |
| Per-video folders | Easier file management; matches ia.sh pattern; needed for manual-drop workflow | — Pending |
| Semi-manual WM flow | findyoutubevideo.thetechrobo.ca can't be API'd easily; user downloads MP4 manually | — Pending |

## Evolution

This document evolves at phase transitions and milestone boundaries.

**After each phase transition** (via `/gsd-transition`):
1. Requirements invalidated? → Move to Out of Scope with reason
2. Requirements validated? → Move to Validated with phase reference
3. New requirements emerged? → Add to Active
4. Decisions to log? → Add to Key Decisions
5. "What This Is" still accurate? → Update if drifted

**After each milestone** (via `/gsd-complete-milestone`):
1. Full review of all sections
2. Core Value check — still the right priority?
3. Audit Out of Scope — reasons still valid?
4. Update Context with current state

---
*Last updated: 2026-05-30 after initialization*
