<!-- GSD:project-start source:PROJECT.md -->
## Project

**ytdlp-to-internet-archive GUI**

A cross-platform Python GUI app for uploading videos to Internet Archive. The user pastes a URL (YouTube or Wayback Machine archived YouTube link), the app downloads the video via yt-dlp, organizes files per-video, and uploads everything to IA as a new archive item with full metadata. Built as a personal tool — simpler and more Windows-friendly than TubeUp, with first-class support for Wayback Machine URLs that TubeUp rejects.

**Core Value:** User pastes any YouTube or Wayback Machine URL → video ends up as a proper archive.org item with metadata, without touching a terminal.

### Constraints

- **Tech Stack**: Python — best yt-dlp integration (it's a Python library), solid cross-platform GUI options
- **Compatibility**: Cross-platform (Windows, macOS, Linux) — must not require Linux-only tools
- **Scope**: Personal tool — no auth system, no multi-user, no web server
- **Dependencies**: yt-dlp, internetarchive Python package — app should detect and guide installation, not assume they exist
<!-- GSD:project-end -->

<!-- GSD:stack-start source:research/STACK.md -->
## Technology Stack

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
## GUI Framework Decision: tkinter (not PySide6, not customtkinter)
### Why tkinter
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
## yt-dlp Python API: Key Usage Patterns
- `info['id']` → video ID (used as IA identifier: `youtube-{id}`)
- `info['title']` → IA title
- `info['upload_date']` → `YYYYMMDD` string, convert to `YYYY-MM-DD` for IA
- `info['description']` → IA description
- `info['channel']` or `info['uploader']` → IA creator
- `info['webpage_url']` → original URL for IA `source` field
- `yt_dlp.utils.DownloadError` — URL not supported or download failed
- `yt_dlp.utils.ExtractorError` — extractor-specific failure (subclass of DownloadError)
## internetarchive Python API: Key Usage Patterns
# Check if credentials exist (reads ~/.config/ia.ini or ~/.ia automatically)
# The library raises an error on upload if not configured
# One-shot upload with metadata (item created automatically if new):
# responses is a list of requests.Response objects
## Packaging Strategy
# Install
# Build single-file executable (Windows)
# --windowed suppresses the console window on Windows
# Add --icon=app.ico if an icon is provided
- PyInstaller does not cross-compile: build `.exe` on Windows, `.app` on macOS
- Antivirus (especially Windows Defender) will scan large `.exe` on first run — startup appears slow; this is normal
- yt-dlp and internetarchive must be `pip install`-ed into the build environment before running PyInstaller (they get bundled automatically)
- `--onefile` mode extracts to `%TEMP%` on each run; `--onedir` is faster to launch but produces a folder instead of a single file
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
## Complete Dependency List
- `ffmpeg` — required by yt-dlp to merge bestvideo+bestaudio streams into mp4
- `yt-dlp` and `internetarchive` — app should detect if not installed and show setup instructions (the PROJECT.md requirement explicitly calls for this)
## Version Currency Notes
- yt-dlp: `2026.3.17` (PyPI) — Python >=3.10 required
- internetarchive: `5.9.0` (PyPI, released 2026-05-28) — Python >=3.9; upgrade past 5.4.2 mandatory (directory traversal CVE in older versions)
- PyInstaller: `6.20.0` (PyPI, released 2026-04-22) — Python 3.8-3.14
- PySide6: `6.11.1` (PyPI, released 2026-05-13) — NOT chosen, listed for reference
- customtkinter: `5.2.2` (PyPI, released 2024-01-10) — NOT chosen; effectively unmaintained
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
<!-- GSD:stack-end -->

<!-- GSD:conventions-start source:CONVENTIONS.md -->
## Conventions

Conventions not yet established. Will populate as patterns emerge during development.
<!-- GSD:conventions-end -->

<!-- GSD:architecture-start source:ARCHITECTURE.md -->
## Architecture

Architecture not yet mapped. Follow existing patterns found in the codebase.
<!-- GSD:architecture-end -->

<!-- GSD:skills-start source:skills/ -->
## Project Skills

No project skills found. Add skills to any of: `.claude/skills/`, `.agents/skills/`, `.cursor/skills/`, `.github/skills/`, or `.codex/skills/` with a `SKILL.md` index file.
<!-- GSD:skills-end -->

<!-- GSD:workflow-start source:GSD defaults -->
## GSD Workflow Enforcement

Before using Edit, Write, or other file-changing tools, start work through a GSD command so planning artifacts and execution context stay in sync.

Use these entry points:
- `/gsd-quick` for small fixes, doc updates, and ad-hoc tasks
- `/gsd-debug` for investigation and bug fixing
- `/gsd-execute-phase` for planned phase work

Do not make direct repo edits outside a GSD workflow unless the user explicitly asks to bypass it.
<!-- GSD:workflow-end -->



<!-- GSD:profile-start -->
## Developer Profile

> Profile not yet configured. Run `/gsd-profile-user` to generate your developer profile.
> This section is managed by `generate-claude-profile` -- do not edit manually.
<!-- GSD:profile-end -->
