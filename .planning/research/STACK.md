# Technology Stack

**Project:** ytdlp-to-internet-archive GUI
**Researched:** 2026-05-30
**Confidence:** HIGH (all core libraries verified against PyPI and official docs)

---

## Recommended Stack

### Core Framework

| Technology | Version | Purpose | Why |
|------------|---------|---------|-----|
| Python | 3.11+ | Host language | yt-dlp requires >=3.10; 3.11 is the sweet spot — widely available, well-supported by PyInstaller 6.x, stable ABI |
| tkinter | stdlib (no version pin) | GUI framework | See rationale below — chosen over PySide6 for this project's constraints |

### Download Engine

| Technology | Version | Purpose | Why |
|------------|---------|---------|-----|
| yt-dlp | 2026.3.17 (latest) | Video download, metadata extraction | Official Python library, no subprocess needed; `YoutubeDL` class accepts options dict and progress hooks natively; the only tool that attempts Wayback Machine URLs |

### Upload Engine

| Technology | Version | Purpose | Why |
|------------|---------|---------|-----|
| internetarchive | 5.9.0 (latest) | Upload files to archive.org, set metadata | Official IA Python library; `upload()` accepts files + metadata dict in one call; reads `~/.config/ia.ini` automatically; actively maintained (released 2026-05-28) |

### Packaging

| Technology | Version | Purpose | Why |
|------------|---------|---------|-----|
| PyInstaller | 6.20.0 (latest) | Bundle into standalone executable | Industry standard; officially supports Python 3.8-3.14; cross-platform (must build per-target OS); tkinter bundles cleanly with `--onefile` |

---

## GUI Framework Decision: tkinter (not PySide6, not customtkinter)

This is the most consequential decision. The rationale is project-specific.

### Why tkinter

**Packaging is trivial.** tkinter is bundled with CPython — PyInstaller's `--onefile` mode works without any `--add-data` flags or special hooks. A PySide6 build balloons to 120-460 MB before compression and requires the Qt runtime. For a personal tool distributed as a single `.exe`, tkinter produces a far smaller and simpler artifact.

**Zero install surface.** No `pip install` step for the GUI layer. yt-dlp and internetarchive are already required installs; adding a 60 MB Qt download just for widgets adds friction for no functional gain.

**The UI is deliberately minimal.** PROJECT.md specifies: single window, URL input, upload button, status log. This is a form + scrolled text widget — there is nothing in the UI specification that requires Qt's advanced widget set.

**Windows-first audience.** The primary user (project author) is on Windows. tkinter on Windows uses the native Windows TTK theme and looks acceptable. The "dated look" critique of tkinter applies mainly to macOS.

**Long-term stability.** tkinter is part of the Python standard library and will not be abandoned. customtkinter (version 5.2.2, last released January 2024) has stalled development — the maintainer has been absent and the community considers it "maintenance limbo" as of 2025. PySide6 is excellent but overengineered for this scope.

### Why NOT PySide6 / PyQt6

- Bundle size: 120–460 MB for a tool whose core work is network I/O
- PyInstaller + PySide6 works, but requires more `.spec` customization
- Licensing: PySide6 is LGPL (fine), PyQt6 requires GPL or paid license (avoid)
- No UI features in scope that justify the dependency weight

### Why NOT customtkinter

- Last PyPI release: January 10, 2024 (version 5.2.2) — **no releases in 16+ months**
- GitHub discussion thread explicitly describes project as "most likely dead" (2025)
- Snyk rates maintenance status as **Inactive**
- Packaging requires `--onedir` (not `--onefile`) plus manual `--add-data` flags
- Cosmetically nicer, but a liability as a dependency for a tool meant to last

### Why NOT wxPython

- Requires a C compiler and platform-specific build at install time on some platforms
- Much smaller ecosystem than Qt; fewer packaging resources
- No advantage over tkinter for this scope

---

## Supporting Libraries

| Library | Version | Purpose | When to Use |
|---------|---------|---------|-------------|
| `threading` | stdlib | Run downloads/uploads off the GUI thread | Always — yt-dlp and IA uploads are blocking; must run in background thread to keep UI responsive |
| `queue` | stdlib | Thread-safe communication from worker to GUI | Use `queue.Queue` to pass status messages from worker thread to tkinter's main loop via `after()` polling |
| `pathlib` | stdlib | File path manipulation | Preferred over `os.path` for per-video folder creation and file management |
| `json` | stdlib | Read yt-dlp `.info.json` files | Parse metadata for IA upload; mirrors the existing `ia.sh` logic |
| `webbrowser` | stdlib | Open findyoutubevideo.thetechrobo.ca in browser | Used for the Wayback Machine fallback flow; no external dep needed |
| `configparser` | stdlib | Read `~/.config/internetarchive/ia.ini` | Check for existing IA credentials before prompting user |
| `re` | stdlib | Extract YouTube video ID from Wayback Machine URLs | Parse `web.archive.org/web/TIMESTAMP/https://www.youtube.com/watch?v=ID` |

All of the above are Python standard library — no additional installs.

---

## yt-dlp Python API: Key Usage Patterns

**Confidence: HIGH** (verified against official docs and community examples)

```python
import yt_dlp

def my_progress_hook(d):
    if d['status'] == 'downloading':
        pct = d.get('_percent_str', '?')
        # post to GUI via queue
    elif d['status'] == 'finished':
        # download complete; d['filename'] has the local path
    elif d['status'] == 'error':
        # handle error

ydl_opts = {
    'format': 'bestvideo[ext=mp4]+bestaudio[ext=m4a]/best[ext=mp4]/best',
    'outtmpl': '/path/to/per-video-folder/%(id)s.%(ext)s',
    'writethumbnail': True,      # saves thumbnail alongside video
    'writeinfojson': True,       # saves .info.json (used for IA metadata)
    'progress_hooks': [my_progress_hook],
    'quiet': True,               # suppress CLI output; rely on hooks
    'no_warnings': True,
    'merge_output_format': 'mp4',
}

with yt_dlp.YoutubeDL(ydl_opts) as ydl:
    try:
        info = ydl.extract_info(url, download=True)
        # info['id'], info['title'], info['upload_date'], info['description']
        # info['channel'], info['webpage_url'] all available after extraction
    except yt_dlp.utils.DownloadError as e:
        # URL unsupported or download failed
        pass
```

**Info extraction without downloading** (used to validate URL before starting):
```python
with yt_dlp.YoutubeDL({'quiet': True}) as ydl:
    info = ydl.extract_info(url, download=False)
```

**Key info_dict fields for IA metadata:**
- `info['id']` → video ID (used as IA identifier: `youtube-{id}`)
- `info['title']` → IA title
- `info['upload_date']` → `YYYYMMDD` string, convert to `YYYY-MM-DD` for IA
- `info['description']` → IA description
- `info['channel']` or `info['uploader']` → IA creator
- `info['webpage_url']` → original URL for IA `source` field

**Error types to handle:**
- `yt_dlp.utils.DownloadError` — URL not supported or download failed
- `yt_dlp.utils.ExtractorError` — extractor-specific failure (subclass of DownloadError)

---

## internetarchive Python API: Key Usage Patterns

**Confidence: HIGH** (verified against official readthedocs and PyPI)

```python
from internetarchive import upload, get_item, configure

# Check if credentials exist (reads ~/.config/ia.ini or ~/.ia automatically)
# The library raises an error on upload if not configured

# One-shot upload with metadata (item created automatically if new):
metadata = {
    'mediatype':   'movies',
    'collection':  'opensource_movies',  # or user's chosen collection
    'title':       'Video Title Here',
    'creator':     'Channel Name',
    'date':        '2021-08-07',         # YYYY-MM-DD
    'description': 'Original description...',
    'subject':     ['YouTube', 'video-id'],
    'source':      'https://www.youtube.com/watch?v=VIDEO_ID',
    'language':    'eng',
}

identifier = f'youtube-{video_id}'
files_to_upload = ['/path/to/video.mp4', '/path/to/video.info.json', '/path/to/thumb.jpg']

responses = upload(identifier, files=files_to_upload, metadata=metadata)
# responses is a list of requests.Response objects
```

**Credential handling strategy for this app:**
1. Check if `~/.config/internetarchive/ia.ini` exists and is non-empty — if yes, library auto-authenticates
2. If missing, surface a dialog prompting for IA S3 access key + secret key (obtainable from https://archive.org/account/s3.php)
3. Call `configure(email, password)` programmatically to write the ini file, OR accept S3 keys directly via environment or config

**Configparser approach to check existing credentials:**
```python
import configparser, pathlib

ia_config = pathlib.Path.home() / '.config' / 'internetarchive' / 'ia.ini'
configured = ia_config.exists() and ia_config.stat().st_size > 0
```

---

## Packaging Strategy

**Tool:** PyInstaller 6.20.0  
**Mode:** `--onefile` for Windows distribution (works cleanly with tkinter)  
**Build must happen on target OS** — Windows `.exe` must be built on Windows; no cross-compilation

```bash
# Install
pip install pyinstaller

# Build single-file executable (Windows)
pyinstaller --onefile --windowed --name ytdlp-to-ia main.py

# --windowed suppresses the console window on Windows
# Add --icon=app.ico if an icon is provided
```

**Known gotchas:**
- PyInstaller does not cross-compile: build `.exe` on Windows, `.app` on macOS
- Antivirus (especially Windows Defender) will scan large `.exe` on first run — startup appears slow; this is normal
- yt-dlp and internetarchive must be `pip install`-ed into the build environment before running PyInstaller (they get bundled automatically)
- `--onefile` mode extracts to `%TEMP%` on each run; `--onedir` is faster to launch but produces a folder instead of a single file

**Alternative considered: `pyside6-deploy`** — Qt's own deployment tool, simpler for PySide6 apps but irrelevant since we chose tkinter.

---

## Alternatives Considered

| Category | Recommended | Alternative | Why Not |
|----------|-------------|-------------|---------|
| GUI | tkinter | PySide6 | 120-460 MB bundle vs ~15 MB; Qt is overengineered for a form + log widget |
| GUI | tkinter | customtkinter | Inactive maintenance since Jan 2024; packaging requires `--onedir` + manual `--add-data` |
| GUI | tkinter | PyQt6 | GPL license trap; same bundle-size problem as PySide6 |
| GUI | tkinter | wxPython | Smaller ecosystem; no packaging advantage; build complexity on some platforms |
| Download | yt-dlp (library) | yt-dlp (subprocess) | Library call gives progress hooks, structured info_dict, proper error types — subprocess gives only stdout text |
| Download | yt-dlp | pytube | pytube is unmaintained; frequently broken by YouTube changes; yt-dlp has 100x the extractor coverage |
| Packaging | PyInstaller | cx_Freeze | PyInstaller has larger community, better tkinter support, clearer documentation |
| Packaging | PyInstaller | Nuitka | Nuitka compiles to C (smaller, faster) but complex setup; overkill for a personal tool |

---

## Complete Dependency List

**Runtime dependencies (pip install these):**
```
yt-dlp>=2026.3.17
internetarchive>=5.9.0
```

**Dev / build dependencies:**
```
pyinstaller>=6.20.0
```

**stdlib only (no install needed):**
```
tkinter, threading, queue, pathlib, json, webbrowser, configparser, re, os, sys
```

**System requirements (users must have these — app should detect and warn):**
- `ffmpeg` — required by yt-dlp to merge bestvideo+bestaudio streams into mp4
- `yt-dlp` and `internetarchive` — app should detect if not installed and show setup instructions (the PROJECT.md requirement explicitly calls for this)

---

## Version Currency Notes

All versions verified against PyPI as of 2026-05-30:
- yt-dlp: `2026.3.17` (PyPI) — Python >=3.10 required
- internetarchive: `5.9.0` (PyPI, released 2026-05-28) — Python >=3.9; upgrade past 5.4.2 mandatory (directory traversal CVE in older versions)
- PyInstaller: `6.20.0` (PyPI, released 2026-04-22) — Python 3.8-3.14
- PySide6: `6.11.1` (PyPI, released 2026-05-13) — NOT chosen, listed for reference
- customtkinter: `5.2.2` (PyPI, released 2024-01-10) — NOT chosen; effectively unmaintained

---

## Sources

- yt-dlp PyPI: https://pypi.org/project/yt-dlp/
- internetarchive PyPI: https://pypi.org/project/internetarchive/
- internetarchive readthedocs: https://internetarchive.readthedocs.io/en/stable/
- PyInstaller PyPI / docs: https://pyinstaller.org/en/stable/
- PySide6 PyPI: https://pypi.org/project/PySide6/
- customtkinter PyPI: https://pypi.org/project/customtkinter/
- customtkinter maintenance discussion: https://github.com/TomSchimansky/CustomTkinter/discussions/2343
- TubeUp (reference implementation): https://github.com/bibanon/tubeup
- Python GUI library guide (pythonguis.com): https://www.pythonguis.com/faq/which-python-gui-library/
- PyInstaller + PySide6 packaging guide: https://www.pythonguis.com/tutorials/packaging-pyside6-applications-windows-pyinstaller-installforge/
- yt-dlp Python API usage notes: https://notes.nicolasdeville.com/python/library-yt-dlp/
