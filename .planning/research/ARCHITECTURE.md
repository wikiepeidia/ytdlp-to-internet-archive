# Architecture Patterns

**Domain:** Python desktop GUI app — yt-dlp download + Internet Archive upload
**Researched:** 2026-05-30
**Confidence:** HIGH (yt-dlp and internetarchive APIs verified; threading model verified)

---

## Recommended Architecture

A single-process, multi-threaded desktop application with a strict boundary between the GUI
thread and background worker threads. Communication across that boundary happens exclusively
through `queue.Queue` objects, polled by the GUI via `tkinter.after()`.

```
┌─────────────────────────────────────────────────────────┐
│                    MainWindow (GUI thread)               │
│                                                         │
│  [URL input]  [Action button]  [Status log]  [Progress] │
│        │               │                                 │
│        └───────────────┴──────── enqueues Job           │
│                                                         │
│   after(100ms) ◄─── polls ──── msg_queue (Queue)        │
└──────────────────────┬──────────────────────────────────┘
                       │ reads/writes
          ┌────────────▼────────────┐
          │      msg_queue          │  thread-safe Queue[Message]
          └────────────┬────────────┘
                       │
          ┌────────────▼────────────┐
          │    WorkerThread         │  daemon=True, one at a time
          │                         │
          │  DownloadWorker         │  calls yt-dlp Python API
          │    └─ progress_hook ───►│──► puts ProgressMsg on queue
          │    └─ postprocessor_hook│
          │                         │
          │  UploadWorker           │  calls internetarchive API
          │    └─ polls upload resp ►│──► puts ProgressMsg on queue
          └────────────┬────────────┘
                       │ reads/writes
          ┌────────────▼────────────┐
          │    VideoFolder          │  file system abstraction
          │    (per-video dir)      │
          └─────────────────────────┘
```

---

## Component Boundaries

| Component | Responsibility | Communicates With |
|-----------|---------------|-------------------|
| `MainWindow` | All GUI rendering, event loop, polling queue | WorkerThread (via Queue), VideoFolder (read-only) |
| `WorkerThread` | Runs download + upload in background; never touches GUI | MainWindow (via Queue), VideoFolder, yt-dlp API, IA API |
| `DownloadWorker` | Wraps `yt_dlp.YoutubeDL`; captures progress hooks | WorkerThread orchestrates it; puts msgs on Queue |
| `UploadWorker` | Wraps `internetarchive.upload()`; reports file-by-file progress | WorkerThread orchestrates it; puts msgs on Queue |
| `VideoFolder` | Creates/reads per-video directory structure; finds files by pattern | DownloadWorker, UploadWorker, MainWindow (for file drop detection) |
| `MetadataReader` | Loads `.info.json`, validates fields, builds IA metadata dict | UploadWorker |
| `CredentialManager` | Reads `ia.ini`, detects presence, returns access/secret | MainWindow (on startup), UploadWorker |
| `URLParser` | Distinguishes YouTube vs Wayback Machine URL; extracts video ID | MainWindow (immediately on paste) |
| `DependencyChecker` | Verifies yt-dlp and internetarchive are importable | MainWindow (on startup) |

---

## Data Flow

### Flow 1: YouTube URL — Happy Path

```
User pastes URL
    │
    ▼
URLParser.parse(url)
    ├─ type = "youtube"
    └─ video_id = "aQvGIIdgFDM"
    │
    ▼
MainWindow enables [Download] button
    │
User clicks [Download & Upload]
    │
    ▼
VideoFolder.create(video_id)
    └─ creates: downloads/youtube-aQvGIIdgFDM/
    │
    ▼
WorkerThread starts (daemon=True)
    │
    ├─► DownloadWorker.run(url, output_dir)
    │       yt_dlp.YoutubeDL(opts).download([url])
    │       opts include:
    │         outtmpl:       downloads/youtube-{id}/%(id)s.%(ext)s
    │         writeinfojson: True
    │         writethumbnail: True
    │         writedescription: True
    │         progress_hooks: [self._on_progress]
    │
    │   _on_progress(d) fires on each chunk:
    │       queue.put(ProgressMessage(
    │           stage="download",
    │           status=d["status"],           # "downloading"|"finished"|"error"
    │           downloaded=d.get("downloaded_bytes"),
    │           total=d.get("total_bytes") or d.get("total_bytes_estimate"),
    │           speed=d.get("speed"),
    │           eta=d.get("eta"),
    │           filename=d.get("filename"),
    │       ))
    │
    ├─► MetadataReader.load(video_folder)
    │       glob for *.info.json in folder
    │       parse JSON → build IA metadata dict:
    │         title       ← info["title"]
    │         creator     ← info["uploader"] or info["channel"]
    │         date        ← info["upload_date"] (YYYYMMDD → YYYY-MM-DD)
    │         description ← info["description"]
    │         originalurl ← info["webpage_url"]
    │         mediatype   = "movies"
    │         collection  = "opensource_movies"
    │         subject     ← info["tags"] joined by ";"  (cap at 255 bytes)
    │         identifier  = "youtube-" + info["id"]
    │
    ├─► UploadWorker.run(identifier, files, metadata)
    │       item = internetarchive.get_item(identifier)
    │       responses = item.upload(
    │           files=file_list,
    │           metadata=metadata,
    │           queue_derive=False,
    │           retries=5,
    │           verbose=False,        # suppress stdout; we handle progress
    │       )
    │       for each response → queue.put(UploadMessage(...))
    │
    └─► queue.put(DoneMessage(success=True, identifier=identifier))

MainWindow.after(100) polls queue → updates log + progress bar
```

### Flow 2: Wayback Machine URL — yt-dlp Attempt

```
User pastes WM URL
    │
    ▼
URLParser.parse(url)
    ├─ type = "wayback"
    ├─ original_url = "https://www.youtube.com/watch?v=aQvGIIdgFDM"
    └─ video_id = "aQvGIIdgFDM"   (extracted from original_url segment)
    │
    ▼
MainWindow shows: "Wayback Machine URL detected — trying yt-dlp first"
Enables [Try Download] button
    │
User clicks [Try Download]
    │
    ▼
WorkerThread: DownloadWorker.run(wm_url, output_dir)
    │
    ├─ SUCCESS → same as Flow 1 from "MetadataReader" step onward
    │
    └─ FAILURE (yt-dlp raises DownloadError)
           queue.put(ErrorMessage(
               stage="download",
               error=str(e),
               recovery="manual",
               video_id=video_id,
           ))
           │
           ▼
       MainWindow receives ErrorMessage
           shows: "yt-dlp could not download this video."
           shows link: findyoutubevideo.thetechrobo.ca/?id=aQvGIIdgFDM
           shows: "Download the MP4, place it in:"
                  "  downloads/youtube-aQvGIIdgFDM/"
           enables [I've added the file — check folder] button
```

### Flow 3: Manual Drop Workflow

```
User clicked [I've added the file — check folder]
    │
    ▼
VideoFolder.scan(video_id)
    ├─ looks for: *.mp4 | *.mkv | *.webm   (video file)
    ├─ looks for: *.info.json               (may not exist)
    └─ returns: FileSetStatus

    ├─ video found, info.json PRESENT  →  enable [Upload] button
    │                                      (normal upload path)
    │
    ├─ video found, info.json MISSING  →  synthesize minimal info.json
    │       {
    │         "id": video_id,
    │         "title": "(unknown — manually retrieved)",
    │         "uploader": "(unknown)",
    │         "upload_date": None,
    │         "webpage_url": original_youtube_url,
    │         "description": "",
    │       }
    │       write to folder, then enable [Upload]
    │
    └─ no video found → show "No video file found. Add an MP4/MKV/WebM."
```

### Flow 4: IA Credentials Check

```
App startup
    │
    ▼
CredentialManager.check()
    paths tried (in order):
      %XDG_CONFIG_HOME%/internetarchive/ia.ini
      ~\.config\internetarchive\ia.ini
      ~\.config\ia.ini
      ~\.ia
    │
    ├─ found + [s3] section present → status: CONFIGURED
    │
    └─ not found → status: MISSING
           MainWindow shows credential prompt:
             [Access Key:  ___________]
             [Secret Key:  ___________]
             [Save config]  (writes ia.ini via internetarchive.configure())
```

---

## Thread Safety Rules — Non-Negotiable

1. **No GUI widget is touched from the worker thread.** Ever. Not even `label.config()`.
2. **All cross-thread communication goes through `queue.Queue`** (it is thread-safe by design).
3. **`MainWindow.after(100, self._poll_queue)`** runs in the GUI thread and drains the queue.
   It reschedules itself unconditionally so polling never stops.
4. **Worker thread is `daemon=True`** — it dies when the main window closes.
5. **Only one WorkerThread runs at a time.** The UI disables action buttons while a job is active.

### Message Types on the Queue

```python
# All are simple dataclasses — no widget references, no locks needed

@dataclass
class ProgressMessage:
    stage: str          # "download" | "upload"
    status: str         # "downloading" | "finished" | "error" | "processing"
    downloaded: int | None
    total: int | None
    speed: float | None  # bytes/sec
    eta: int | None      # seconds
    filename: str | None

@dataclass
class LogMessage:
    level: str          # "info" | "warning" | "error"
    text: str

@dataclass
class DoneMessage:
    success: bool
    identifier: str     # "youtube-aQvGIIdgFDM"
    error: str | None

@dataclass
class RecoveryNeededMessage:
    video_id: str
    original_youtube_url: str
    folder_path: str
```

---

## File System Structure

```
downloads/
└── youtube-aQvGIIdgFDM/          ← VideoFolder root; named after IA identifier
    ├── aQvGIIdgFDM.info.json     ← written by yt-dlp (writeinfojson=True)
    ├── aQvGIIdgFDM.mp4           ← video file (or .mkv, .webm)
    ├── aQvGIIdgFDM.jpg           ← thumbnail (writethumbnail=True)
    └── aQvGIIdgFDM.description   ← plaintext description (writedescription=True)
```

**Naming convention:** Use `outtmpl = "%(id)s.%(ext)s"` inside the video folder.
This makes the video ID the filename stem for every file, which lets `VideoFolder.scan()`
find all associated files with a single `glob(f"{video_id}.*")`.

**Finding the info.json:** After download, glob `{folder}/*.info.json`. There will be
exactly one (or none in the manual-drop case). Do not rely on a fixed filename — yt-dlp
can append `.info.json` after the full output template with extension in some configurations.

---

## IA Metadata Mapping

Derived from `ia.sh` + tubeup source. All fields are HIGH confidence.

| `.info.json` key | IA metadata field | Transform |
|---|---|---|
| `id` | identifier (prefix) | `"youtube-" + id` |
| `title` | `title` | Direct |
| `uploader` or `channel` | `creator` | Fallback chain: uploader → channel → "Unknown" |
| `upload_date` | `date` | `"20220807"` → `"2022-08-07"` |
| `description` | `description` | Direct (IA accepts HTML; no transform needed) |
| `webpage_url` | `originalurl` | Direct |
| `tags` (list) | `subject` | `"; ".join(tags)`; truncate to 255 bytes |
| — | `mediatype` | Hardcoded `"movies"` |
| — | `collection` | Hardcoded `"opensource_movies"` |

**Upload call:**
```python
import internetarchive as ia

item = ia.get_item(identifier)
responses = item.upload(
    files=file_list,          # [mp4, info.json, jpg, description]
    metadata=metadata_dict,
    queue_derive=False,       # skip IA's slow derive step for this tool
    retries=5,
    verbose=False,
)
# responses is List[requests.Response]; check r.status_code == 200 for each
```

**Progress during upload:** The `internetarchive` library has no callback API for upload
progress — it only supports `verbose=True` which writes to stdout. For the GUI, report
per-file granularity: put a `LogMessage` before and after each file upload, and check
the `Response` object's status code to report success/failure.

---

## yt-dlp Python API Usage

```python
import yt_dlp

def _on_progress(d: dict) -> None:
    # called from yt-dlp's internal thread — put to queue, never touch GUI
    queue.put(ProgressMessage(
        stage="download",
        status=d["status"],
        downloaded=d.get("downloaded_bytes"),
        total=d.get("total_bytes") or d.get("total_bytes_estimate"),
        speed=d.get("speed"),
        eta=d.get("eta"),
        filename=d.get("filename"),
    ))

ydl_opts = {
    "outtmpl": str(output_dir / "%(id)s.%(ext)s"),
    "writeinfojson": True,
    "writethumbnail": True,
    "writedescription": True,
    "nooverwrites": True,
    "progress_hooks": [_on_progress],
    "quiet": True,          # suppress stdout; we handle all output
    "no_warnings": False,   # still capture warnings via logger
}

with yt_dlp.YoutubeDL(ydl_opts) as ydl:
    try:
        ydl.download([url])
    except yt_dlp.utils.DownloadError as e:
        queue.put(ErrorMessage(...))
```

**Key progress_hook keys** (HIGH confidence, from YoutubeDL.py source):

| Key | When present | Type |
|-----|-------------|------|
| `status` | always | `"downloading"` \| `"finished"` \| `"error"` |
| `downloaded_bytes` | downloading | int |
| `total_bytes` | downloading (if known) | int \| None |
| `total_bytes_estimate` | downloading (if total unknown) | int \| None |
| `speed` | downloading | float \| None (bytes/sec) |
| `eta` | downloading | int \| None (seconds) |
| `filename` | always | str |
| `tmpfilename` | downloading | str |
| `fragment_index` | DASH/HLS only | int |
| `fragment_count` | DASH/HLS only | int |

**Detecting Wayback Machine failure:** yt-dlp raises `yt_dlp.utils.DownloadError`.
Catch this specifically; do not catch `Exception` broadly.

---

## Component Build Order

Dependencies flow upward — build lower layers first.

```
Layer 0 (no dependencies):
  URLParser          — pure function, no I/O
  DependencyChecker  — import check only

Layer 1 (depends on Layer 0):
  VideoFolder        — file system; needs video_id from URLParser
  CredentialManager  — reads ia.ini; standalone

Layer 2 (depends on Layer 1):
  MetadataReader     — reads info.json from VideoFolder
  DownloadWorker     — writes into VideoFolder; uses yt-dlp API
  UploadWorker       — reads from VideoFolder + MetadataReader; uses IA API

Layer 3 (depends on Layer 2):
  WorkerThread       — orchestrates DownloadWorker + UploadWorker sequentially
  Queue + Message types — define before WorkerThread

Layer 4 (depends on all):
  MainWindow         — wires everything together; owns the queue and polling loop
```

**Recommended build sequence for phases:**

1. `URLParser` + `DependencyChecker` — proves the URL classification logic; no GUI needed
2. `VideoFolder` + `MetadataReader` — proves file layout; testable with real yt-dlp output
3. `DownloadWorker` — proves yt-dlp integration; run headlessly first
4. `UploadWorker` — proves IA integration against a test item; run headlessly first
5. Queue/Message dataclasses + `WorkerThread` — wires download→upload pipeline
6. `MainWindow` skeleton with queue polling — proves thread safety pattern
7. `CredentialManager` + startup checks — credential UI
8. Full UI: progress display, log view, Wayback Machine recovery flow

---

## Anti-Patterns to Avoid

### Anti-Pattern 1: Calling yt-dlp or IA from the GUI thread
**What:** `download_button_click()` calls `ydl.download()` directly.
**Why bad:** Blocks `tkinter.mainloop()` entirely — window freezes, OS marks it "not responding."
**Instead:** Always dispatch to a daemon WorkerThread.

### Anti-Pattern 2: Updating widgets from the worker thread
**What:** Worker calls `self.progress_label.config(text="50%")` directly.
**Why bad:** tkinter is not thread-safe; produces silent corruption or crashes (especially on Windows).
**Instead:** Worker puts a message on the queue; GUI thread reads it in `after()` poll.

### Anti-Pattern 3: Using `threading.Event` or shared mutable state for progress
**What:** Worker writes to a shared dict; GUI reads it on a timer.
**Why bad:** Requires explicit locking; race conditions are easy; harder to reason about.
**Instead:** `queue.Queue` is thread-safe by design and provides natural backpressure.

### Anti-Pattern 4: Parsing info.json by filename assumption
**What:** `open(f"{video_id}.info.json")` hardcoded.
**Why bad:** yt-dlp can produce `{video_id}.mp4.info.json` depending on outtmpl config.
**Instead:** `glob(f"{folder}/*.info.json")` — take the first result.

### Anti-Pattern 5: Running multiple concurrent workers
**What:** User clicks download again while one is running; two WorkerThreads start.
**Why bad:** yt-dlp writes to the same folder; IA upload conflicts; log output interleaves.
**Instead:** Disable all action buttons while a worker is active. Re-enable on `DoneMessage`.

### Anti-Pattern 6: Expecting real-time bytes-sent from internetarchive upload
**What:** Trying to show a smooth progress bar during IA upload.
**Why bad:** The `internetarchive` library has no progress callback API — only `verbose=True`
    which prints to stdout. There is no hook equivalent to yt-dlp's `progress_hooks`.
**Instead:** Show per-file progress (file 1 of 4, file 2 of 4) rather than byte-level progress.
    Use an indeterminate progress bar (spinner/pulse) during upload.

---

## Scalability Considerations

This is a personal tool. Scale concerns are minimal. The only relevant concern:

| Concern | Approach |
|---------|----------|
| Large video files (>4 GB) | IA S3 supports large files natively; no chunking needed in Python |
| IA rate limiting (503 SlowDown) | Pass `retries=5` to `item.upload()`; library handles exponential backoff |
| yt-dlp network errors | `DownloadError` is caught; surfaced to GUI as a recoverable error |
| App crash mid-download | `nooverwrites=True` lets user restart; partial `.part` files are cleaned by yt-dlp |
| Windows path length limits | Keep `downloads/` folder close to project root; avoid deep nesting |

---

## Sources

- yt-dlp `YoutubeDL.py` source — progress_hooks and info_dict keys: https://github.com/yt-dlp/yt-dlp/blob/master/yt_dlp/YoutubeDL.py
- internetarchive Python library — upload method signature: https://archive.org/developers/internetarchive/python-lib.html
- internetarchive configuration — ia.ini paths and structure: https://archive.org/developers/internetarchive/configuration.html
- tubeup source — info.json → IA metadata mapping reference: https://github.com/bibanon/tubeup/blob/master/tubeup/TubeUp.py
- tkinter threading pattern — queue.Queue + after(): https://runebook.dev/en/docs/python/library/tkinter/threading-model
- watchdog library (considered but not recommended for this scope — polling on button click is simpler): https://pypi.org/project/watchdog/
