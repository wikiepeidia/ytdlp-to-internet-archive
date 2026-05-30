# Project Research Summary

**Project:** ytdlp-to-internet-archive GUI
**Domain:** Personal video archiving desktop app (yt-dlp + Internet Archive)
**Researched:** 2026-05-30
**Confidence:** HIGH

## Executive Summary

This is a single-user Python desktop GUI wrapping two well-documented libraries -- yt-dlp and internetarchive -- into a point-and-click archival workflow. TubeUp is the reference implementation; both library APIs have stable official documentation. The recommended approach is tkinter + threading + queue: tkinter for GUI (stdlib, ~15 MB PyInstaller bundle), background threads for all blocking I/O, and queue.Queue + root.after() polling as the only cross-thread channel. The architecture is layered and build-order-driven -- lower layers (URL parsing, file system abstraction, metadata mapping) are dependency-free and can be built and tested headlessly before any GUI exists.

The primary risk is threading: tkinter is not thread-safe and yt-dlp/internetarchive calls are fully blocking. Establish the threading pattern in Phase 1 or face a painful retrofit. The secondary risk is IA upload correctness -- mediatype must be set to movies on item creation (write-once; IA staff required to change it after), and the identifier must be existence-checked before every upload to prevent silently overwriting another account item. The Wayback Machine flow has a ~1% yt-dlp success rate; its failure path is a first-class feature, not an error handler.

All dependencies are actively maintained (yt-dlp 2026.3.17, internetarchive 5.9.0, PyInstaller 6.20.0). No unknowns remain that would block roadmap planning.

---

## Key Findings

### Recommended Stack

The stack is entirely Python stdlib + two pip installs + one build tool. Python 3.11+ is required (yt-dlp needs >=3.10; 3.11 is the stable sweet spot for PyInstaller 6.x). tkinter is the correct GUI choice: bundled with CPython (zero install surface), ~15 MB PyInstaller --onefile exe vs. 120-460 MB for PySide6, and the UI spec (form + scrolled log) needs nothing from Qt. customtkinter is ruled out -- no PyPI releases since January 2024, effectively unmaintained per GitHub discussion and Snyk maintenance rating.

**Runtime pip installs:**
- yt-dlp>=2026.3.17
- internetarchive>=5.9.0 (upgrade past 5.4.2 mandatory -- directory traversal CVE in older versions)

**Build/packaging:**
- pyinstaller>=6.20.0

**All other dependencies are Python stdlib** (tkinter, threading, queue, pathlib, json, webbrowser, configparser, re)

**System dependency:** ffmpeg (not pip-installable; must be detected at startup via shutil.which)

**Core technology decisions:**
- Python 3.11+ -- yt-dlp requires >=3.10; 3.11 is widest-supported stable target for PyInstaller 6.x
- tkinter over PySide6/customtkinter -- smallest bundle, zero extra install, UI scope is form + log
- yt-dlp as Python library, not subprocess -- structured info_dict, typed exceptions, progress_hooks
- internetarchive Python library, not CLI subprocess -- avoids Unicode path issues (project path contains Vietnamese characters)

### Table Stakes Features (must have for v1)

1. YouTube URL download via yt-dlp Python API (YoutubeDL class, not subprocess)
2. Wayback Machine URL attempt via yt-dlp + graceful failure routing to findyoutubevideo.thetechrobo.ca
3. Manual MP4 drop + upload trigger (completes the Wayback Machine recovery flow)
4. Per-video folder organization: downloads/youtube-ID/ created before download begins
5. IA upload with 9 required metadata fields: mediatype=movies, collection=opensource_movies, title, creator, date (YYYY-MM-DD), description, subject (semicolon-separated tags), originalurl, scanner
6. IA identifier format youtube-VIDEO_ID -- community standard, hard-coded, never derived from title
7. IA credentials check on startup via get_session().access_key; credential entry UI if not configured
8. yt-dlp and internetarchive import check on startup with install instructions if missing
9. ffmpeg presence check on startup (shutil.which) with setup guidance if missing
10. Status log with real yt-dlp progress_hook output (bytes downloaded, speed, ETA)
11. Non-blocking UI -- all I/O in daemon WorkerThread; GUI polls queue via root.after()
12. Translated error messages -- no raw stack traces to user; log to file, summarize in UI

### Should-Have Features (differentiators)

- Show archive.org/details/youtube-ID as clickable link after upload succeeds
- Open video folder button (os.startfile on Windows)
- Copy video ID to clipboard in the Wayback Machine failure flow
- Pre-upload existence check via ia.get_item(identifier).exists to prevent silent overwrites
- Show detected download quality/format (resolution, format string) in log

### Defer to v2+

Batch processing, format/quality selection UI, subtitle download, playlist support, download history database, clipboard monitoring, dark mode, update checker, multiple IA accounts -- all explicitly out of scope per PROJECT.md.

### Architecture Approach

Single-process, multi-threaded desktop app with a strict GUI/worker boundary:
- MainWindow owns the tkinter event loop; polls queue.Queue every 100ms via root.after()
- WorkerThread is daemon=True; orchestrates DownloadWorker then UploadWorker sequentially
- All cross-thread communication is typed dataclass messages via queue.Queue -- no widget refs, no shared state, no locks
- Only one WorkerThread runs at a time; action buttons disabled while worker is active

**Component build order (Layer 0 first, Layer 4 last):**
- Layer 0: URLParser (pure function, no I/O), DependencyChecker (import check only)
- Layer 1: VideoFolder (file system), CredentialManager (reads ia config)
- Layer 2: MetadataReader (reads info.json), DownloadWorker (yt-dlp), UploadWorker (IA)
- Layer 3: WorkerThread + Queue message dataclasses
- Layer 4: MainWindow (wires everything)

**File layout per video:** downloads/youtube-ID/ID.mp4, ID.info.json, ID.jpg, ID.description

**Key constraint:** internetarchive library has no byte-level upload progress callback. Use per-file granularity (file 1 of 4) with an indeterminate progress bar -- not a smooth byte bar.

### Top 5 Critical Pitfalls

1. **Blocking the GUI thread** -- ydl.download() and item.upload() are synchronous blocking calls. Called from the main thread they freeze the window permanently. Establish threading.Thread + queue.Queue + root.after() in Phase 1; do not retrofit.

2. **Widget calls from worker thread** -- tkinter is not thread-safe (Python bug tracker #11077, #16823, #33412). Any widget method from a non-main thread causes silent corruption or hangs. Worker may only call queue.put(); never label.config(), text.insert(), or StringVar.set().

3. **IA mediatype write-once default** -- uploading without mediatype=movies creates an item defaulting to mediatype=data. No video player appears. IA staff required to change it. Assert metadata["mediatype"] == "movies" before every upload call.

4. **IA identifier conflict -- silent overwrite** -- item.upload() silently overwrites if the identifier exists under any IA account. Call ia.get_item(identifier).exists before every upload; prompt user to confirm if item already exists.

5. **IA credentials via hardcoded path** -- ia.ini path varies by OS/version; IA_CONFIG_FILE env var overrides it. Use internetarchive.get_session().access_key is not None -- never hardcode the config file path.

**Additional pitfalls to carry into implementation:**
- Catch yt-dlp exceptions by specific type: UnsupportedURLIE triggers Wayback fallback; PostProcessingError means ffmpeg is missing
- Wayback Machine URL regex must handle optional playback modifiers (id_, if_), variable-length timestamps (4-14 digits), and both youtube.com/watch?v= and youtu.be/ forms
- All info.json field access must use .get("field", fallback) -- upload_date, description, uploader are not guaranteed present
- All file paths must use pathlib.Path -- the project path contains Vietnamese Unicode characters that break string-concatenated subprocess calls
- PyInstaller requires --collect-all yt_dlp for hidden extractor imports and a bundled ffmpeg binary (address in packaging phase only)

---

## Implications for Roadmap

### Phase 1: Core Plumbing (Headless)
**Rationale:** Build and unit-test lower-layer components before any GUI exists. Prove threading contract and file layout first to prevent the most expensive retrofit.
**Delivers:** URLParser (unit-tested against 10+ URL variants), DependencyChecker, VideoFolder, MetadataReader, pathlib-only path handling convention established.
**Pitfalls addressed:** Wayback Machine regex edge cases (Pitfall 8), Unicode path failures (Pitfall 13).
**Research flag:** Standard patterns -- no research-phase needed.

### Phase 2: Download + Upload Workers (Headless)
**Rationale:** Prove yt-dlp and IA API integrations as runnable scripts before GUI exists. Surface rate limits, credential issues, and API surprises in isolation where errors are easy to diagnose.
**Delivers:** DownloadWorker (yt-dlp + typed exceptions + progress hooks), UploadWorker (IA + per-file progress + retries=5 + reduced_priority=True + existence check), WorkerThread, Queue + Message dataclasses.
**Pitfalls addressed:** All threading pitfalls (1, 2), mediatype default (3), identifier conflict (4), rate limiting (5), missing info.json fields (6), broad exception catching (7).
**Research flag:** Validate IA upload edge cases (503 handling, queue_derive=False behavior) against a real test item before committing to retry strategy.

### Phase 3: GUI Shell + Credential UI
**Rationale:** Wire proven workers into MainWindow. First GUI interaction is credential setup and dependency status -- user can verify the tool is ready before any download attempt.
**Delivers:** MainWindow skeleton + after() queue poller, startup dependency warnings (yt-dlp/internetarchive/ffmpeg), CredentialManager + S3 key entry dialog, button enable/disable state machine.
**Pitfalls addressed:** Hardcoded credential path (Pitfall 9).
**Research flag:** Standard patterns -- no research-phase needed.

### Phase 4: YouTube Download Flow (Full GUI)
**Rationale:** The happy path (YouTube URL to download to IA upload to item URL) is the highest-value deliverable. End-to-end in one phase means a usable v1 tool exists at phase completion.
**Delivers:** URL input + URLParser integration, Download & Upload button, real-time progress log (bytes, speed, ETA), IA item URL as clickable link on success, open video folder button.
**Addresses:** All 12 table stakes features; differentiators: show IA URL, open folder, show format in log.
**Research flag:** Standard patterns -- no research-phase needed.

### Phase 5: Wayback Machine Flow
**Rationale:** Depends on Phase 4 IA upload path. Isolated to its own phase to avoid complicating the happy path with a distinct failure/recovery state machine.
**Delivers:** Wayback URL detection + yt-dlp attempt, failure routing to findyoutubevideo.thetechrobo.ca with extracted video ID + copy-to-clipboard, VideoFolder.scan() for manual MP4 detection, synthesized minimal info.json when none exists, upload trigger button.
**Pitfalls addressed:** UnsupportedURLIE as expected outcome not generic error (Pitfall 7, 11).
**Research flag:** Confirm findyoutubevideo.thetechrobo.ca ?id= URL format before building browser-open call.

### Phase 6: Packaging (if distributable exe is in scope)
**Rationale:** Deferred until core flows are stable. tkinter packaging is straightforward but yt-dlp requires spec file customization for hidden imports.
**Delivers:** PyInstaller .spec file, Windows --onefile --windowed exe, bundled ffmpeg binary with sys._MEIPASS path resolution at runtime.
**Pitfalls addressed:** Hidden extractor imports (Pitfall 15) via --collect-all yt_dlp; ffmpeg absent in packaged build.
**Research flag:** Standard patterns -- PyInstaller docs explicitly cover yt-dlp hidden imports.

### Phase Ordering Rationale

- Dependency-free lower layers built first so workers and GUI are developed against tested primitives
- Threading pattern established before any GUI code -- retrofitting is the single most expensive mistake in tkinter apps
- IA upload correctness validated headlessly before GUI masks the errors
- Wayback Machine flow isolated because its failure/recovery state machine would complicate Phase 4
- Packaging deferred -- not on the critical path for a personal tool

---

## Confidence Assessment

| Area | Confidence | Notes |
|------|------------|-------|
| Stack | HIGH | All versions verified against PyPI 2026-05-30; bundle sizes confirmed; customtkinter maintenance confirmed via GitHub + Snyk |
| Features | HIGH / MEDIUM | IA metadata fields confirmed via TubeUp source + official docs (HIGH); UX patterns pattern-matched from similar tools (MEDIUM) |
| Architecture | HIGH | progress_hooks verified against YoutubeDL.py source; threading confirmed via Python bug tracker and tkdocs; IA upload API confirmed via official readthedocs |
| Pitfalls | HIGH | All critical pitfalls confirmed via official docs, Python bug tracker, IA forums, or GitHub issues -- not inferred |

**Overall confidence:** HIGH

### Open Questions (Decisions Needed Before or During Planning)

1. **Manual drop metadata quality:** When yt-dlp fails and user drops an MP4, no .info.json exists. Decision: prompt user for title/date, or accept degraded metadata silently? Recommend: accept silently for v1, log a warning.

2. **IA existence check behavior:** ia.get_item(identifier).exists returns True for items owned by any IA user; ownership cannot be checked cheaply. Decision: warn-and-proceed (user confirms overwrite) or warn-and-block? Recommend: warn-and-proceed with confirmation dialog.

3. **Credential entry UI -- S3 keys vs email/password:** Recommend S3 keys (access key + secret from archive.org/account/s3.php) -- simpler, more transparent; write ia.ini directly via configparser.

4. **ffmpeg bundling for packaged exe:** Bundle inside exe (large artifact), require on PATH (user friction), or provide a separate installer? Decide in Phase 6 planning.

5. **reduced_priority=True trade-off:** Slows IA processing queue but avoids rate limiting. Correct default for a single-video personal tool -- document for users why items may appear unprocessed after upload reports success.

---

## Sources

### Primary (HIGH confidence)
- yt-dlp PyPI + YoutubeDL.py source: https://pypi.org/project/yt-dlp/
- internetarchive readthedocs: https://internetarchive.readthedocs.io/en/stable/
- IA S3 API docs (rate limiting, reduced_priority): https://archive.org/developers/ias3.html
- IA metadata docs (mediatype write-once, identifier naming): https://internetarchive.readthedocs.io/en/stable/metadata.html
- PyInstaller docs: https://pyinstaller.org/en/stable/
- Python bug tracker -- tkinter thread safety: https://bugs.python.org/issue11077, https://bugs.python.org/issue33412
- TubeUp source -- info.json to IA metadata mapping: https://github.com/bibanon/tubeup/blob/master/tubeup/TubeUp.py

### Secondary (MEDIUM confidence)
- yt-dlp GitHub issues -- Wayback Machine CDX timeouts (#15233), UnsupportedURL (#13193), youtu.be in WM (#7587)
- IA forums -- 503 SlowDown and rate limit lock: https://archive.org/post/1111548/
- customtkinter maintenance: https://github.com/TomSchimansky/CustomTkinter/discussions/2343
- tkdocs threading model: https://tkdocs.com/tutorial/eventloop.html
- ArchiveTeam wiki -- collection identifiers: https://internetarchive.archiveteam.org/index.php/Uploading_With_Python

---
*Research completed: 2026-05-30*
*Ready for roadmap: yes*
