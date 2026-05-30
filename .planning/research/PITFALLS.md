# Domain Pitfalls

**Domain:** Python GUI app — yt-dlp download + Internet Archive upload
**Researched:** 2026-05-30
**Overall confidence:** HIGH (yt-dlp exceptions, IA identifier rules, tkinter threading confirmed via official sources and GitHub issues)

---

## Critical Pitfalls

Mistakes that cause rewrites, data corruption, or permanent account/item damage.

---

### Pitfall 1: Blocking the GUI Thread with yt-dlp Calls

**What goes wrong:** `YoutubeDL.download()` and `extract_info()` are synchronous, blocking calls. They make network requests, parse responses, run ffmpeg post-processing, and write files — all in the calling thread. If called directly from a tkinter button handler or any other code on the main thread, the entire GUI freezes until the operation completes. The window stops responding, progress can never be shown, and on Windows the OS may display the "Not Responding" title bar and gray out the window.

**Why it happens:** yt-dlp has no async interface. Its Python API is a thin wrapper around its CLI logic — designed to be run in a script's main thread, not in a GUI event loop.

**Consequences:** Completely unusable UI during downloads. No way to show progress. No ability to cancel. On long videos (>5 min) or slow connections, the app appears crashed to the user.

**Prevention:**
- Run `ydl.download()` and `extract_info()` in a `threading.Thread` (or `concurrent.futures.ThreadPoolExecutor`), never in the main thread.
- Use `queue.Queue` to send progress updates from the worker thread to the GUI. The main thread polls the queue with `root.after(100, check_queue)`.
- Never touch any tkinter widget from inside the worker thread — only put messages onto the queue.

**Warning signs:**
- Button click causes the window to stop responding.
- Progress hook is defined but the progress bar never updates while download runs.
- The window only redraws after the download finishes.

**Phase to address:** Phase 1 (core download flow) — establish the threading pattern before building any UI around it. Retrofitting threading later is painful.

---

### Pitfall 2: Calling tkinter Widgets Directly from Worker Threads

**What goes wrong:** tkinter is not thread-safe. Python's own bug tracker (issues #11077, #16823, #33412) documents that calling widget methods from any thread other than the one that created the root window causes silent crashes, hanged processes, or corrupted internal state — with no error message. This includes seemingly harmless calls like `text_widget.insert()`, `label.config()`, or `progressbar.step()`.

**Why it happens:** tkinter's C extension (Tcl/Tk) maintains global interpreter state that is not protected by Python's GIL. Cross-thread widget access bypasses Tcl's internal event loop.

**Consequences:** The process silently hangs or crashes with no traceback. Hard to reproduce deterministically. Symptoms resemble random memory corruption.

**Prevention:**
- The only safe cross-thread GUI operation is `root.after(0, callable)` — which schedules the callable on the main thread's event loop.
- The standard pattern: worker thread → `queue.Queue.put(message)` → main thread polls with `root.after(100, self._check_queue)` → main thread updates widgets.
- Never call `StringVar.set()`, `Label.config()`, `Text.insert()`, or any other widget method from a worker thread.

**Warning signs:**
- Progress callbacks that directly update labels or text areas.
- Any `widget.method()` call inside a function passed as `progress_hooks` to `YoutubeDL`.

**Phase to address:** Phase 1 — define the queue/after pattern as the architecture from the start.

---

### Pitfall 3: Internet Archive mediatype Defaults to "data" and Cannot Be Changed

**What goes wrong:** If a new IA item is created without explicitly setting `mediatype=movies`, the item defaults to `mediatype=data`. The mediatype field is effectively write-once for regular users — Internet Archive staff are required to change it after creation. An item uploaded as `data` will not display with a video player on archive.org and will not appear in video search results.

**Why it happens:** The `internetarchive` library creates the item on first `upload()` call using whatever metadata is provided at that moment. If `mediatype` is omitted from the metadata dict, IA silently uses the default.

**Consequences:** Uploaded videos are permanently miscategorized. Item must be deleted and re-uploaded (which may not be immediately possible and burns another identifier attempt), or requires contacting IA staff.

**Prevention:**
- Always include `mediatype: movies` in the metadata dict passed to every upload.
- Assert that `metadata['mediatype']` is set before calling `upload()`. Fail loudly if it is missing.
- Similarly, `collection: opensource_movies` should be set explicitly; defaulting to `opensource` (non-video) is also wrong.

**Warning signs:**
- Metadata dict assembled from yt-dlp `info.json` without an explicit mediatype override.
- Upload function that builds metadata dict from a template without validating required fields.

**Phase to address:** Phase 2 (upload integration) — validate required IA metadata fields before any upload attempt.

---

### Pitfall 4: Internet Archive Identifier Conflicts — Silent File Overwrite

**What goes wrong:** IA identifiers are globally unique across the entire archive (not scoped to user or collection). If `youtube-XXXXXXXXXXX` already exists (uploaded by someone else, or by a prior failed run), `upload()` does not raise an error — it silently overwrites the files in that item. The original uploader's content is not deleted but is moved to `history/files/` by default, creating a confusing state. Ownership of the item is not transferred.

**Why it happens:** The `internetarchive` library's `upload()` method creates the item if it does not exist and appends/overwrites if it does. There is no conflict-detection by default.

**Consequences:** Uploading to someone else's item. Corrupting a previously good archive. User may not realize the upload "worked" but went to the wrong item.

**Prevention:**
- Before upload, call `ia.get_item(identifier).exists` or `internetarchive.get_session().get_item(identifier).exists` to check whether the identifier already exists.
- If the item exists and does not belong to the current authenticated user, prompt the user with a warning before proceeding.
- The `internetarchive` library provides `identifier_available()` — use it.

**Warning signs:**
- Upload completes with status 200 but no item was created (item already existed under another account).
- No pre-upload existence check in the code.

**Phase to address:** Phase 2 (upload integration) — add existence check before every upload.

---

### Pitfall 5: IA Rate Limiting — Account Upload Lock

**What goes wrong:** The Internet Archive S3-like upload API enforces rate limits. Exceeding the limit triggers 503 SlowDown responses, and prolonged violations can result in the account's upload API access being permanently locked. Unlike typical rate limits that lift automatically, IA's block reportedly does not auto-lift and requires manual intervention by emailing info@archive.org.

**Why it happens:** The `internetarchive` library has no built-in rate limiting. It fires requests as fast as the network allows. Multi-file uploads (video + thumbnail + description + info.json) for a single item generate multiple S3 PUT requests in rapid succession.

**Consequences:** Account locked from API uploads. Manual email to IA required to restore. No uploads possible until resolved.

**Prevention:**
- Pass `retries=5, retries_sleep=10` to `item.upload()` to handle transient 503s with exponential-like backoff.
- Check `s3_is_overloaded()` before initiating an upload session; delay if overloaded.
- Use `reduced_priority=True` in upload calls — this is specifically documented as helping avoid rate limiting.
- For this project (personal tool, single video at a time), the risk is low, but the retry pattern must still be in place.

**Warning signs:**
- HTTP 503 response during upload with body containing "SlowDown".
- Multiple files uploaded to the same item in rapid sequence without any sleep/retry logic.

**Phase to address:** Phase 2 (upload integration) — implement retry with backoff from the start.

---

## Moderate Pitfalls

---

### Pitfall 6: yt-dlp info.json Fields Are Not Guaranteed to Exist

**What goes wrong:** When reading a yt-dlp-generated `.info.json` to build IA metadata, fields like `upload_date`, `description`, `uploader`, `channel`, and `view_count` are not guaranteed to be present or non-None. YouTube may not expose them for certain videos (private-then-public, geo-restricted, age-gated, deleted-but-cached). Accessing `info['description']` when `description` is absent raises `KeyError`; accessing it when `None` and passing to IA metadata causes unexpected behavior.

**Why it happens:** yt-dlp's info dict is best-effort — it reflects what YouTube's API returned, which varies by video state and extractor version. GitHub issue #7136 confirms `upload_date` can be missing even for normal videos.

**Consequences:** `KeyError` crash during metadata assembly. Or `None` values passed to IA metadata, resulting in the field being stored as the string `"None"` — a silent data quality bug.

**Prevention:**
- Always use `info.get('field', fallback)` rather than `info['field']` when reading info.json.
- Define a metadata assembly function that explicitly handles each field with appropriate fallbacks (e.g., `description=''`, `upload_date='unknown'`).
- Log a warning when key fields are absent so the user is informed.

**Warning signs:**
- Direct `dict['key']` access on info.json data without `.get()`.
- No None/missing-field handling in the metadata assembly function.

**Phase to address:** Phase 2 (upload integration) — write a dedicated info.json → IA metadata mapping function with explicit fallbacks.

---

### Pitfall 7: yt-dlp Exception Handling — Catching Too Broadly or Too Narrowly

**What goes wrong:** yt-dlp raises a rich hierarchy of exceptions (`DownloadError`, `ExtractorError`, `UnsupportedURLIE`, `LoginRequiredError`, `GeoRestrictedError`, `PostProcessingError`, etc.), all descending from `YoutubeDLError`. Catching only `Exception` loses information needed to give the user actionable feedback. Catching only `DownloadError` misses extraction failures, which are common for Wayback Machine URLs.

The specific exception `UnsupportedURLIE` is raised when yt-dlp has no extractor for a URL — this is the expected failure mode for ~99% of Wayback Machine URLs, and should trigger the "fallback to findyoutubevideo.thetechrobo.ca" flow, not a generic error dialog.

`PostProcessingError` typically means ffmpeg is missing or broken — it requires a different user message than a network error.

**Why it happens:** The exception type encodes the failure reason, but developers default to `except Exception`.

**Consequences:** Users see generic "an error occurred" messages with no guidance. The Wayback Machine fallback flow never triggers because the `UnsupportedURLIE` exception is treated the same as a network error.

**Prevention:**
```python
from yt_dlp.utils import (
    DownloadError, ExtractorError, UnsupportedURLIE,
    GeoRestrictedError, LoginRequiredError, PostProcessingError
)

try:
    ydl.download([url])
except UnsupportedURLIE:
    # Trigger Wayback Machine fallback flow
    trigger_wayback_fallback(url)
except GeoRestrictedError:
    show_error("Video is geo-restricted in your region.")
except LoginRequiredError:
    show_error("Video requires YouTube login.")
except PostProcessingError:
    show_error("ffmpeg error — check ffmpeg is installed and on PATH.")
except (DownloadError, ExtractorError) as e:
    show_error(f"Download failed: {e}")
```

**Warning signs:**
- `except Exception` wrapping yt-dlp calls.
- No special handling for `UnsupportedURLIE` when Wayback Machine URLs are possible input.

**Phase to address:** Phase 1 (download flow) — define exception handling policy before writing URL dispatch logic.

---

### Pitfall 8: Wayback Machine URL Parsing Edge Cases

**What goes wrong:** The Wayback Machine URL format is not as uniform as it appears. The canonical form `https://web.archive.org/web/20220807010450/https://www.youtube.com/watch?v=XXXXXXXXXXX` has several edge cases that naive regex can misparse:

- **Playback modifiers:** URLs may include `id_`, `if_`, `im_`, `cs_` flags between the timestamp and the archived URL (e.g., `https://web.archive.org/web/20180816111911id_/http://...`). These modifiers must be stripped to extract the original URL.
- **Truncated timestamps:** Timestamps can be 4–14 digits (year-only through full datetime). A regex requiring exactly 14 digits will miss year-only captures.
- **HTTP vs HTTPS archived URL:** The embedded YouTube URL may be `http://` rather than `https://`. The YouTube video ID is still valid; the scheme difference should not cause a parse failure.
- **youtu.be short links:** `https://web.archive.org/web/20180101000000/https://youtu.be/XXXXXXXXXXX` — yt-dlp issue #7587 confirms these are reported as Unsupported. Video ID extraction must handle the `youtu.be` domain, not just `youtube.com/watch?v=`.
- **YouTube Shorts URLs:** `/shorts/XXXXXXXXXXX` URL format in Wayback Machine is a separate known issue (#15378).
- **Archive-It URLs:** `https://wayback.archive-it.org/org-NNN/TIMESTAMP/...` — a different domain but the same concept. The project spec only mentions `web.archive.org`, but users may paste Archive-It URLs.

**Prevention:**
- Use a regex that handles optional modifiers and variable-length timestamps:
  `r'web\.archive\.org/web/(\d{4,14})[a-z_]*/(.+)'`
- After extracting the embedded URL, run a second regex to extract the YouTube video ID from both `youtube.com/watch?v=` and `youtu.be/` forms.
- Validate the extracted video ID matches `[a-zA-Z0-9_-]{11}`.
- If either regex fails, surface a clear parse error rather than passing a malformed URL to yt-dlp.

**Warning signs:**
- Regex requiring exactly 14-digit timestamp (`\d{14}`).
- No handling for `id_` / `if_` playback modifier flags.
- YouTube ID extraction only handles `watch?v=` and not `youtu.be/`.

**Phase to address:** Phase 1 (URL parsing / input handling) — write and unit-test URL parsing separately from download logic.

---

### Pitfall 9: IA Credentials Config File — Path Differs by OS and ia Version

**What goes wrong:** The `internetarchive` library config file path is not consistent across OS and library versions:

| OS | Path |
|----|------|
| Linux/macOS (current) | `~/.config/internetarchive/ia.ini` |
| Linux/macOS (legacy) | `~/.config/ia.ini` or `~/.ia` |
| Windows | `%USERPROFILE%\.config\internetarchive\ia.ini` |

The project spec notes `~/.config/internetarchive/ia.ini` — this is correct for the current library version. However:
- Older installs may have `~/.config/ia.ini` (legacy path from pre-1.x library).
- Windows users may not have a `.config` directory at all, causing `ia configure` to fail silently or write to an unexpected location.
- The `IA_CONFIG_FILE` environment variable overrides all of the above — users who set it will have credentials in a completely different location.

**Consequences:** App reports "not configured" even when the user has previously run `ia configure`. Credentials check passes on one OS but fails on another.

**Prevention:**
- Use `internetarchive.get_session().config` to read the active config — the library resolves the correct path internally, including environment variable overrides.
- Do not hardcode the config file path. Use the library's own config-reading functions.
- Check `session.access_key` and `session.secret_key` to determine if credentials are loaded, rather than checking for file existence at a specific path.
- To check if credentials exist: `ia.get_session().access_key is not None`.

**Warning signs:**
- Code that does `os.path.exists(Path.home() / '.config' / 'internetarchive' / 'ia.ini')` to test for configuration.
- Hardcoded config file path in the credential-check function.

**Phase to address:** Phase 2 (IA credential handling UI) — use the library's session API for config detection, not filesystem checks.

---

### Pitfall 10: ffmpeg Not on PATH — Silent Post-Processing Failure

**What goes wrong:** yt-dlp requires ffmpeg for format merging when downloading separate video/audio streams (the default for YouTube — best video + best audio are usually separate streams). If ffmpeg is not installed or not on `PATH`, yt-dlp will either:
(a) Silently fall back to a lower-quality single-stream format, or
(b) Raise `PostProcessingError` with a message that may be cryptic to a non-technical user.

On Windows, ffmpeg is not pre-installed, and PATH management is notoriously unreliable — users may install ffmpeg but forget to add it to PATH, or install it for a specific user account that doesn't match the one running the app.

**Consequences:** Videos downloaded in 360p when 1080p was available (silent quality degradation). Or cryptic ffmpeg errors that users cannot interpret.

**Prevention:**
- On app startup, run `shutil.which('ffmpeg')` to detect ffmpeg presence.
- If missing, surface a setup guidance message (not a hard error) explaining where to download ffmpeg and how to add it to PATH. The app spec already requires this check.
- Consider using `yt-dlp`'s `ffmpeg_location` option to accept a user-specified path if the binary is not on PATH.
- Log the ffmpeg binary path detected (or "not found") to the status log on startup.

**Warning signs:**
- No ffmpeg detection on startup.
- `PostProcessingError` in the exception handler that shows a generic "error" instead of "ffmpeg not found" message.
- Downloads always produce `.webm` or `.mp4` single-stream despite format selector requesting merge.

**Phase to address:** Phase 1 (app startup / dependency checking) — the spec already requires this; implement it first.

---

### Pitfall 11: yt-dlp Wayback Machine Extractor Reliability — CDX API Timeouts

**What goes wrong:** yt-dlp's `web.archive:youtube` extractor works for only a small fraction of Wayback Machine YouTube URLs. Even when the extractor is invoked (URL is recognized), it queries the CDX API to enumerate available snapshots. GitHub issue #15233 documents: CDX API timeout (`Read timed out after 20.0s`), failed JSON parsing of CDX responses, and the extractor returning "No video formats found!" even when the video plays fine in a browser.

The project spec acknowledges this (~1% success rate), but the error handling for the other ~99% must be robust and not leave the user confused.

**Consequences:** User pastes a valid Wayback Machine URL, gets an opaque error, and doesn't know to use the findyoutubevideo.thetechrobo.ca fallback flow.

**Prevention:**
- Treat `UnsupportedURLIE`, `ExtractorError` with "No video formats found", and `DownloadError` on Wayback Machine URLs as expected outcomes, not surprising failures.
- After any yt-dlp failure on a `web.archive.org` URL, automatically extract the YouTube video ID from the URL and route the user to the fallback flow.
- Do not show a generic "download failed" dialog for Wayback Machine failures — show the purpose-built guidance: "yt-dlp could not retrieve this archived video. Use findyoutubevideo.thetechrobo.ca with video ID: [extracted ID]."

**Warning signs:**
- `UnsupportedURLIE` exception for Wayback Machine URLs routed to the same generic error handler as YouTube download failures.
- No YouTube video ID extraction from the Wayback Machine URL after yt-dlp failure.

**Phase to address:** Phase 1 (URL dispatch and download flow) — the fallback flow is a first-class feature, not an afterthought.

---

## Minor Pitfalls

---

### Pitfall 12: IA Upload Metadata — All-or-Nothing Behavior

**What goes wrong:** The IA S3 API processes metadata headers atomically during item creation. If any metadata header is malformed (invalid XML field name, excessively long value, unsupported character set encoding), the API may reject the entire metadata set and fall back to auto-populated defaults — without returning an explicit error. The item is created but with no user-supplied metadata.

**Prevention:**
- Validate field names against XML naming rules before upload (no spaces, no leading digits, no special characters other than `_` and `-`).
- Truncate long text fields (description) to a safe limit (e.g., 10,000 characters) rather than sending multi-megabyte descriptions.
- Use UTF-8 encoding for all metadata values; do not pass raw bytes.

**Phase to address:** Phase 2 — metadata validation step before upload call.

---

### Pitfall 13: Windows Path Encoding in OneDrive / Unicode Directories

**What goes wrong:** This project lives in `C:\Users\wikiepeidia\OneDrive - caugiay.edu.vn\bài tập\tin học\ytdlp-to-internet-archive`, a path that contains Vietnamese characters (`bài tập`, `tin học`). Python handles this correctly via `pathlib.Path`, but any code that passes paths to subprocesses via string concatenation (e.g., `subprocess.run('ffmpeg -i ' + path)`) will fail on Windows if the path contains non-ASCII characters and the subprocess encoding is not UTF-8.

yt-dlp's Python API (`YoutubeDL`) passes paths internally and handles them correctly via `pathlib`. The risk is in any code that shells out (e.g., calling `ia` CLI as a subprocess rather than using the Python library).

**Prevention:**
- Use the `internetarchive` Python library for uploads, not `subprocess(['ia', 'upload', ...])`.
- When passing file paths to any subprocess, always use `str(path)` with `pathlib.Path` objects and pass as a list argument to `subprocess.run()` (not a shell string).
- Set `sys.stdout` encoding to UTF-8 on Windows via `PYTHONIOENCODING=utf-8` in the process environment.

**Phase to address:** Phase 1 — establish pathlib-only path handling as a convention before any file I/O code is written.

---

### Pitfall 14: IA Identifier Naming — Characters Not Allowed

**What goes wrong:** IA identifiers must contain only alphanumeric characters, underscores (`_`), and hyphens (`-`). Length should be 5–80 characters. The `youtube-[ID]` pattern is safe since YouTube IDs use `[a-zA-Z0-9_-]{11}`. However, if the identifier-generation logic ever incorporates video titles or other user-visible text, characters like spaces, slashes, dots, or Unicode will cause item creation to fail or produce an invalid identifier.

**Prevention:**
- Generate identifiers deterministically from the YouTube video ID only: `f"youtube-{video_id}"`.
- Validate the generated identifier against `re.fullmatch(r'[a-zA-Z0-9_-]{5,80}', identifier)` before use.
- Never construct identifiers from video titles, channel names, or other free-text fields.

**Phase to address:** Phase 2 — identifier generation is a one-liner but must be validated.

---

### Pitfall 15: PyInstaller Packaging — yt-dlp Hidden Imports and ffmpeg Bundling

**What goes wrong:** If the app is ever packaged as a standalone executable with PyInstaller, yt-dlp uses dynamic imports and plugin-style extractors that PyInstaller's static analysis cannot detect. The resulting executable will fail at runtime with `ModuleNotFoundError` for yt-dlp extractor modules. Additionally, ffmpeg must be bundled separately — PyInstaller does not package binaries that are found on PATH.

**Prevention:**
- Add yt-dlp's extractor package to `hiddenimports` in the PyInstaller spec file.
- Use `--collect-all yt_dlp` to include all yt-dlp submodules.
- Bundle the ffmpeg binary as a data file and set `ffmpeg_location` in `YDL_OPTS` to point to the bundled path using `sys._MEIPASS` at runtime.
- Run PyInstaller from a clean virtual environment with only the required dependencies installed.

**Warning signs:**
- `ModuleNotFoundError: No module named 'yt_dlp.extractor'` when running the packaged exe.
- ffmpeg missing in the packaged app even though it was on PATH during development.

**Phase to address:** Final packaging phase (not core build phases) — address only if distributable exe is in scope.

---

### Pitfall 16: IA Credentials Stored in Plaintext in ia.ini

**What goes wrong:** The `ia.ini` config file stores S3 access and secret keys as plaintext. There is no OS keychain integration. On a shared machine or a machine with cloud-synced home directories (OneDrive, Google Drive), these credentials may be synced to the cloud or accessible to other users.

**Prevention:**
- For this personal-tool scope, plaintext `ia.ini` is acceptable — document this limitation.
- Do not store credentials in the project directory or any version-controlled path.
- Do not re-implement credential storage; rely on the `internetarchive` library's config path, which is in the user's home directory (not the project directory).
- The app should never log or display the secret key value.

**Phase to address:** Phase 2 — credential UI should read from the library config, not implement its own storage.

---

## Phase-Specific Warnings

| Phase Topic | Likely Pitfall | Mitigation |
|-------------|---------------|------------|
| Download flow wiring | GUI thread blocking (Pitfall 1, 2) | Establish threading + queue pattern before any download code |
| URL input handling | Wayback Machine regex edge cases (Pitfall 8) | Unit-test URL parser against 10+ URL variants before integration |
| Wayback Machine failure path | UnsupportedURLIE treated as generic error (Pitfall 7, 11) | Handle Wayback failures as expected, route to fallback flow |
| IA metadata assembly | Missing info.json fields (Pitfall 6), mediatype default (Pitfall 3) | Validation function with explicit defaults before any upload |
| IA upload call | Identifier conflicts (Pitfall 4), rate limiting (Pitfall 5) | Pre-upload existence check + retry/backoff wrapper |
| IA credential check | Hardcoded config path (Pitfall 9) | Use library session API, not file existence checks |
| Startup dependency check | ffmpeg absent, silent quality degradation (Pitfall 10) | shutil.which() on startup, surface clear setup guidance |
| File I/O on Windows | Unicode path encoding (Pitfall 13) | pathlib everywhere, no string path concatenation |
| Packaging (if in scope) | yt-dlp hidden imports, ffmpeg not bundled (Pitfall 15) | --collect-all yt_dlp, bundle ffmpeg binary |

---

## Sources

- yt-dlp exception hierarchy: https://tessl.io/registry/tessl/pypi-yt-dlp/2024.12.0/files/docs/exceptions.md (HIGH confidence — official package docs)
- yt-dlp Wayback Machine CDX timeout issue: https://github.com/yt-dlp/yt-dlp/issues/15233 (HIGH — confirmed GitHub issue)
- yt-dlp Wayback Machine unsupported URL: https://github.com/yt-dlp/yt-dlp/issues/13193 (HIGH — confirmed GitHub issue)
- yt-dlp youtu.be in Wayback Machine: https://github.com/yt-dlp/yt-dlp/issues/7587 (HIGH — confirmed GitHub issue)
- IA mediatype write-once behavior: https://internetarchive.readthedocs.io/en/stable/metadata.html (HIGH — official docs)
- IA identifier uniqueness and naming: https://internetarchive.readthedocs.io/en/stable/metadata.html + ArchiveTeam wiki (HIGH)
- IA 503 SlowDown and rate limit lock: https://archive.org/post/1111548/ and https://archive.org/post/1115083/ (HIGH — IA official forums)
- IA configuration file paths: https://archive.org/developers/internetarchive/configuration.html (HIGH — official docs)
- IA S3 API check_limit and reduced_priority: https://archive.org/developers/ias3.html (HIGH — official docs)
- tkinter thread safety (not thread-safe): https://bugs.python.org/issue11077, https://bugs.python.org/issue33412 (HIGH — Python bug tracker)
- tkinter queue+after pattern: https://tkdocs.com/tutorial/eventloop.html (HIGH — official Tcl/Tk docs site)
- PyInstaller hidden imports: https://pyinstaller.org/en/stable/when-things-go-wrong.html (HIGH — official PyInstaller docs)
- IA identifier overwrite behavior: https://help.archive.org/help/managing-and-editing-your-items-tips-troubleshooting/ (HIGH — IA help center)
- IA credentials (S3 keys vs login): https://archive.org/developers/tutorial-get-ia-credentials.html (HIGH — official docs)
