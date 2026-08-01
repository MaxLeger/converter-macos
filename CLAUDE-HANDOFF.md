# Agent handoff

For a coding agent picking up Converter with no prior context. Everything here
is checkable against the repository.

## What this project is

A macOS SwiftUI app with two independent layers:

1. **Download** — permitted media to MP3/MP4 via `yt-dlp` and FFmpeg. macOS 13+.
2. **Analysis** — a local, manually started pipeline that turns a media file into
   a comprehension package: `transcript.json`, `aligned.json`, and images under
   `slides/`. macOS 26+.

The product thesis is that the export is an **interchange format for another
program**, not a viewer for a human, and that it is **evidence rather than
interpretation**. Read [docs/PRODUCT-THESIS.md](docs/PRODUCT-THESIS.md) before
proposing features.

## Repository

- Public: <https://github.com/MaxLeger/converter-macos>
- Default branch: `main`
- Local working copy:
  `~/Documents/Codex/2026-08-01/referenced-chatgpt-conversation-this-is-an/outputs/Converter-Swift`

The local path is a Codex agent output directory, not a conventional project
location. Moving the working copy elsewhere is safe — nothing depends on the
path.

## Current behavior

Pipeline stages, in order, from `AnalysisStage` in `Converter/AnalysisTypes.swift`:

```
idle → validate → prepareAudio → transcribe → detectSlides → ocr → align → export → complete
```

- Analysis never auto-starts. `AnalysisModel.start()` requires an explicit call.
- Analysis and download never share a task, progress value, or cancel path.
- Progress is monotonic — `AnalysisProgressRelay` clamps to `max(lastFraction, …)`.
- Detection samples one frame per second and requires two stable samples plus a
  2.5-second minimum interval before opening a new visual state.
- Alignment assigns every transcript segment to exactly one interval by greatest
  time overlap, with a start-time containment fallback.
- Export stages into a temporary directory, validates, then publishes with a
  single atomic move. It never overwrites an existing result; it suffixes ` 2`,
  ` 3`, and so on.

Full detail in [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) and
[docs/EXPORT-FORMAT.md](docs/EXPORT-FORMAT.md).

## Decisions that must not be silently reverted

| Decision | Commit | Why |
|---|---|---|
| No generated summaries or notes | `7ed709b` | A summary is an unauditable interpretation made before the question is known. The export is evidence. |
| Export only evidence artifacts | `95ab710` | Exactly three artifacts. No manifest, `slides.json`, `analysis.json`, SRT, TXT, or copied video. |
| OCR is optional metadata | `d10aebe` | OCR failure is nonfatal. The image and aligned speech are authoritative. |
| Cancellation and export hardening | `df63870` | The atomic move is the commit point. A cancellation arriving after it must not hide a published export. |
| Cancelled downloads are awaited | `6ed37bc` | Prevents orphaned subprocesses. |

If a task appears to require adding a summary file, stop and confirm — that
reverses the central product decision.

## Verified state

Verified on 2026-08-01, on macOS 26 (Darwin 25) with Xcode 26, on an Apple
Silicon machine:

| Check | Result |
|---|---|
| `swift test --disable-sandbox` | **40 tests, 0 failures, 0 skips** |
| `SampleDeckIntegrationTests` | 2 tests pass in ~2.1s against the real AVFoundation/Vision path |
| Deterministic sample | Produces four stable visual intervals, not one per second |
| Release build | `** BUILD SUCCEEDED **` |
| `lipo -archs …/Converter.app/Contents/MacOS/Converter` | `x86_64 arm64` |
| `dist/Converter-macOS.zip` | ~1.1 MB, `unzip -t` reports no errors |
| Secret scan across all 23 commits | No matches for Anthropic, OpenAI, Google, AWS, GitHub, or private-key patterns |
| Tracked files | 53, `.git` ~1.7 MB, no build artifacts tracked |

The implementation was completed at commit `ffc4cd0` ("fix: close lecture export
final review"). Documentation was added afterwards.

## Known environmental limitations

**Three AVFoundation/Vision tests skip under a restricted sandbox.** In Codex's
runtime, `SampleDeckIntegrationTests` and the Vision-dependent cases skip because
the framework access is unavailable. They are not broken — on real macOS 26 all
40 tests execute and pass, as recorded above. Do not "fix" a skip you observe in
a sandbox.

**SwiftPM module cache.** Tests need these environment variables in restricted
environments, or SwiftPM tries to write to a shared cache location it cannot
reach:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache"
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache"
```

**Builds are unsigned.** `build_app.command` sets `CODE_SIGNING_ALLOWED=NO`.
Recipients get a Gatekeeper prompt on first launch. Signing and notarization are
not configured.

**`perceptualHash` exceeds JavaScript's safe integer range.** It is a UInt64
written as a bare JSON number. A JS consumer will silently round it. Documented
in [docs/EXPORT-FORMAT.md](docs/EXPORT-FORMAT.md).

**No schema version in the exported files.** `AnalysisResult.schemaVersion` is 1
but that structure is not exported. Adding an explicit version to
`transcript.json` and `aligned.json` is the obvious next format change and has
not been made.

## File map

| Path | Role |
|---|---|
| `Converter/AnalysisPipeline.swift` | Stage sequencing, progress, cancellation fan-out |
| `Converter/AnalysisModel.swift` | UI state, run identity, cancel |
| `Converter/AnalysisTypes.swift` | Data model and error cases |
| `Converter/SlideChangeDetector.swift` | Change rule, thresholds, debounce |
| `Converter/SlideDetector.swift` | Frame sampling, representative JPEGs |
| `Converter/TranscriptAligner.swift` | Overlap assignment, synthetic slide |
| `Converter/AnalysisExporter.swift` | Staging, invariants, atomic publish |
| `Converter/LocalTranscriber.swift` | Apple Speech |
| `Converter/FrameOCRService.swift` | Vision OCR |
| `Converter/MediaInspector.swift` | Duration and track presence |
| `Converter/DownloadModel.swift`, `DownloadCommand.swift`, `ProcessRunner.swift` | Download layer |
| `ConverterCoreTests/` | 40 tests |
| `docs/superpowers/` | Historical design specs and plans — engineering records, not current docs |

Every analysis stage sits behind a protocol, so tests inject fakes rather than
touching real media. Preserve that when adding stages.

## Republishing or re-pointing the remote

The repository is already published. These commands are non-destructive and
refuse to clobber an existing remote.

Confirm the current state:

```sh
git remote -v
git status --porcelain
git log --oneline -3
```

Add a remote only if none exists:

```sh
if git remote get-url origin >/dev/null 2>&1; then
  echo "origin already exists: $(git remote get-url origin) — not modifying"
else
  git remote add origin https://github.com/MaxLeger/converter-macos.git
fi
```

Create the GitHub repository only if it does not already exist:

```sh
if gh repo view MaxLeger/converter-macos >/dev/null 2>&1; then
  echo "repository already exists — not creating"
else
  gh repo create MaxLeger/converter-macos --public \
    --description "Turn a lecture recording into a portable, auditable multimodal document for LLMs. Local macOS app."
fi
```

Push:

```sh
git push -u origin main
```

Never use `--force` on `main` here. The history is the engineering record and
several commits are cited by hash in this document and in the docs.

## Next actions

No work is in progress and the tree is clean. If you were given no other task,
the highest-value next steps, in order:

1. **Add a schema version to the exported JSON files.** The format is otherwise
   stable and this is its one known weakness. It requires a decision about
   whether to wrap the top-level arrays in an object.
2. **Add CI.** There is no GitHub Actions workflow. A macOS runner can execute
   the full 40-test suite; note that AVFoundation/Vision tests need a real macOS
   image, not a container.
3. **Consider signing and notarization** if the ZIP is going to be distributed to
   anyone who is not comfortable clearing quarantine manually.

Do not start any of these without confirming which one is wanted.
