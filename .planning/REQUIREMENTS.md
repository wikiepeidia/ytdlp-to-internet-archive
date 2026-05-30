# Requirements: ytdlp-to-internet-archive GUI

**Defined:** 2026-05-30
**Core Value:** User pastes any YouTube or Wayback Machine URL → video ends up as a proper archive.org item with metadata, without touching a terminal.

## v1 Requirements

### Core Flow

- [ ] **CORE-01**: User can enter a YouTube URL and have the video downloaded via yt-dlp and uploaded to IA as a new item (identifier: `youtube-[id]`) with full metadata
- [ ] **CORE-02**: User can enter a Wayback Machine URL (`web.archive.org/web/...`) and have the app attempt yt-dlp download automatically
- [ ] **CORE-03**: When yt-dlp fails on a Wayback Machine URL, app extracts the YouTube video ID from the URL and opens `findyoutubevideo.thetechrobo.ca` in the system browser with the ID
- [ ] **CORE-04**: After manually dropping an MP4 into the per-video folder, user can trigger a folder scan and upload with minimal fallback metadata (video ID, original URL, today's date)
- [ ] **CORE-05**: Each video is organized in its own folder named by video ID

### Setup

- [ ] **SETUP-01**: On startup, app checks for yt-dlp, ffmpeg, and internetarchive Python package; shows specific setup guidance for any missing dependency
- [ ] **SETUP-02**: ffmpeg is required; app warns and disables download if ffmpeg is not found
- [ ] **SETUP-03**: On startup, app checks for IA credentials (`~/.config/internetarchive/ia.ini` via `get_session()`); if missing, shows credential entry UI for S3 access/secret keys and writes `ia.ini`

### Upload

- [ ] **UPLOAD-01**: Every IA upload explicitly sets `mediatype=movies` and `collection=opensource_movies`
- [ ] **UPLOAD-02**: IA upload maps metadata from yt-dlp `.info.json`: title, uploader→creator, upload_date, webpage_url→originalurl, description
- [ ] **UPLOAD-03**: Before uploading, app checks if the IA identifier already exists; if it does, shows a warning dialog letting user choose to proceed or cancel
- [ ] **UPLOAD-04**: Upload uses `reduced_priority=True` and `queue_derive=False` to avoid rate limiting and unnecessary IA processing

### GUI

- [ ] **GUI-01**: Single-window UI with URL input field, action button, and scrollable status/log view
- [ ] **GUI-02**: All yt-dlp and IA operations run in background threads; UI remains responsive at all times
- [ ] **GUI-03**: Download progress is shown using yt-dlp progress hooks (bytes downloaded, speed, ETA)
- [ ] **GUI-04**: Upload progress is shown as per-file count (file N of M) with an indeterminate progress bar

## v2 Requirements

### Quality of Life

- **QOL-01**: App remembers the last-used output folder across sessions
- **QOL-02**: Log view can be saved to a text file
- **QOL-03**: App shows a history of successfully uploaded items in the current session

### Packaging

- **PKG-01**: App is distributed as a standalone executable (PyInstaller `--onefile --windowed`) for Windows, macOS, Linux

## Out of Scope

| Feature | Reason |
|---------|--------|
| Batch/queue processing | Personal tool, one video at a time is enough |
| Format/quality selection UI | Always use best quality for preservation — hard-coded |
| Subtitle/caption download | Not needed for this use case |
| Settings screen | Simplicity; credentials handled once at startup |
| Automating findyoutubevideo.thetechrobo.ca | The site does crawl work; can't API it easily; semi-manual by design |
| Non-YouTube-origin videos | Only YouTube (live or Wayback-archived) is the target |
| Multi-user or cloud deployment | This is a local personal tool |

## Traceability

| Requirement | Phase | Status |
|-------------|-------|--------|
| CORE-05 | Phase 1 | Pending |
| SETUP-01 | Phase 1 | Pending |
| SETUP-02 | Phase 1 | Pending |
| UPLOAD-01 | Phase 2 | Pending |
| UPLOAD-02 | Phase 2 | Pending |
| UPLOAD-03 | Phase 2 | Pending |
| UPLOAD-04 | Phase 2 | Pending |
| SETUP-03 | Phase 3 | Pending |
| GUI-01 | Phase 3 | Pending |
| GUI-02 | Phase 3 | Pending |
| CORE-01 | Phase 4 | Pending |
| GUI-03 | Phase 4 | Pending |
| GUI-04 | Phase 4 | Pending |
| CORE-02 | Phase 5 | Pending |
| CORE-03 | Phase 5 | Pending |
| CORE-04 | Phase 5 | Pending |

**Coverage:**
- v1 requirements: 16 total
- Mapped to phases: 16 ✓
- Unmapped: 0 ✓

---
*Requirements defined: 2026-05-30*
*Last updated: 2026-05-30 after roadmap creation — traceability complete*
