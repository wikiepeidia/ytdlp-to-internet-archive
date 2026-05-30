# Roadmap: ytdlp-to-internet-archive GUI

## Overview

Five phases move from dependency-free primitives to a fully working GUI archiving tool. Lower layers are built and unit-tested headlessly before any GUI exists; the threading contract is established early to prevent the most expensive retrofit; IA upload correctness is validated before the GUI masks errors; and the Wayback Machine recovery flow is isolated to its own phase to keep the YouTube happy path clean.

## Phases

**Phase Numbering:**
- Integer phases (1, 2, 3): Planned milestone work
- Decimal phases (2.1, 2.2): Urgent insertions (marked with INSERTED)

Decimal phases appear between their surrounding integers in numeric order.

- [ ] **Phase 1: Core Plumbing** - Headless URL parsing, file layout, and dependency detection primitives
- [ ] **Phase 2: Download + Upload Workers** - Headless yt-dlp and IA integrations with threading infrastructure
- [ ] **Phase 3: GUI Shell** - MainWindow skeleton, credential UI, startup checks wired to GUI
- [ ] **Phase 4: YouTube Download Flow** - Full end-to-end happy path from URL input to IA item link
- [ ] **Phase 5: Wayback Machine Flow** - WM URL detection, yt-dlp attempt, fallback routing, manual-drop upload

## Phase Details

### Phase 1: Core Plumbing
**Goal**: Dependency-free lower-layer components exist, are unit-tested, and establish conventions for the rest of the build
**Mode:** mvp
**Depends on**: Nothing (first phase)
**Requirements**: CORE-05, SETUP-01, SETUP-02
**Success Criteria** (what must be TRUE):
  1. URLParser correctly classifies YouTube URLs and Wayback Machine URLs (including youtu.be, timestamp variants, and playback modifiers) and extracts the YouTube video ID from both forms
  2. VideoFolder creates a per-video directory named `youtube-[ID]` under the downloads root and all path operations use pathlib.Path (no string concatenation)
  3. MetadataReader reads `.info.json` files using `.get("field", fallback)` on every field and returns a typed metadata object
  4. DependencyChecker detects yt-dlp, internetarchive, and ffmpeg (via shutil.which) and reports missing dependencies with specific install instructions
  5. All components are exercised by runnable unit tests with no GUI, no network, and no IA credentials required
**Plans**: TBD

### Phase 2: Download + Upload Workers
**Goal**: yt-dlp download and IA upload work correctly as headless scripts, with threading infrastructure proven before any GUI exists
**Mode:** mvp
**Depends on**: Phase 1
**Requirements**: UPLOAD-01, UPLOAD-02, UPLOAD-03, UPLOAD-04
**Success Criteria** (what must be TRUE):
  1. DownloadWorker downloads a YouTube video via the yt-dlp Python API, emits typed progress-hook messages (bytes downloaded, speed, ETA), and places all output files in the correct per-video folder
  2. UploadWorker sets `mediatype=movies` and `collection=opensource_movies` on every upload call and maps all required metadata fields from `.info.json` (title, uploader→creator, upload_date, webpage_url→originalurl, description)
  3. Before every upload, UploadWorker checks whether the IA identifier already exists and surfaces a typed conflict message rather than silently overwriting
  4. UploadWorker calls upload with `reduced_priority=True` and `queue_derive=False` on every invocation
  5. WorkerThread, Queue, and typed message dataclasses form a complete cross-thread channel; a headless integration test shows DownloadWorker then UploadWorker running sequentially via WorkerThread with no widget calls
**Plans**: TBD

### Phase 3: GUI Shell
**Goal**: MainWindow exists with a working tkinter event loop, proven queue polling, credential entry, and startup dependency warnings — user can verify the tool is ready before any download attempt
**Mode:** mvp
**Depends on**: Phase 2
**Requirements**: SETUP-03, GUI-01, GUI-02
**Success Criteria** (what must be TRUE):
  1. App launches to a single window containing a URL input field, an action button, and a scrollable status/log area
  2. On startup the app checks for yt-dlp, internetarchive, and ffmpeg; any missing dependency displays a specific setup guidance message in the log and disables the action button
  3. On startup the app checks for IA credentials via `get_session().access_key`; if missing, a credential entry dialog appears for S3 access and secret keys and writes `ia.ini` on confirmation
  4. The UI remains fully responsive while a background WorkerThread is running (no freeze, no blocked event loop); queue messages from the worker appear in the log via root.after() polling
**Plans**: TBD
**UI hint**: yes

### Phase 4: YouTube Download Flow
**Goal**: User can paste a YouTube URL, click the action button, watch real-time download and upload progress, and get a clickable archive.org link when the upload succeeds — a complete, usable v1 tool
**Mode:** mvp
**Depends on**: Phase 3
**Requirements**: CORE-01, GUI-03, GUI-04
**Success Criteria** (what must be TRUE):
  1. User pastes a YouTube URL, clicks the action button, and the video downloads to the correct per-video folder; download progress (bytes downloaded, speed, ETA) appears live in the log via yt-dlp progress hooks
  2. After download completes, the upload runs automatically; upload progress is shown as "file N of M" with an indeterminate progress bar
  3. On upload success, the log shows a clickable `archive.org/details/youtube-[ID]` link
  4. If the IA identifier already exists, a warning dialog appears letting the user choose to proceed or cancel before any upload call is made
**Plans**: TBD
**UI hint**: yes

### Phase 5: Wayback Machine Flow
**Goal**: User can paste a Wayback Machine URL and the app handles all three outcomes: yt-dlp succeeds and uploads, yt-dlp fails and routes to findyoutubevideo.thetechrobo.ca, or user manually drops an MP4 and triggers upload
**Mode:** mvp
**Depends on**: Phase 4
**Requirements**: CORE-02, CORE-03, CORE-04
**Success Criteria** (what must be TRUE):
  1. App detects a Wayback Machine URL (`web.archive.org/web/...`) and attempts yt-dlp download; if yt-dlp succeeds the video is uploaded exactly as in the YouTube flow
  2. When yt-dlp raises UnsupportedURLIE on a Wayback Machine URL, the app extracts the YouTube video ID and opens `findyoutubevideo.thetechrobo.ca` in the system browser with the ID parameter; the failure is logged as an expected outcome, not a generic error
  3. After the user manually drops an MP4 into the per-video folder, a folder-scan trigger is available; the app uploads with minimal synthesized metadata (video ID, original URL, today's date) and logs a warning that metadata is degraded
**Plans**: TBD

## Progress

**Execution Order:**
Phases execute in numeric order: 1 → 2 → 3 → 4 → 5

| Phase | Plans Complete | Status | Completed |
|-------|----------------|--------|-----------|
| 1. Core Plumbing | 0/TBD | Not started | - |
| 2. Download + Upload Workers | 0/TBD | Not started | - |
| 3. GUI Shell | 0/TBD | Not started | - |
| 4. YouTube Download Flow | 0/TBD | Not started | - |
| 5. Wayback Machine Flow | 0/TBD | Not started | - |
