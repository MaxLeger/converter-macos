# Converter

**A macOS app that turns a lecture recording into something another program can
actually read.**

Converter does two separate things. It downloads permitted media as MP3 or MP4.
Then, if you ask it to, it translates a downloaded lecture into a compact
multimodal document: a timestamped transcript, one image per visual state, and an
explicit statement of which speech goes with which image.

That second part exists because a link is only a locator. Hand a language model a
lecture URL and it gets, at best, a wall of caption text — which preserves the
words and throws away what was on screen while they were spoken. Teaching is full
of references that only resolve visually: *here*, *this level*, *the orange
section*. Converter keeps them attached.

Converter helps a lecture hold still long enough to understand it.

```text
lecture video
→ ordered visual states
+ timestamped transcript
+ explicit alignment
+ optional OCR
→ portable LLM-readable multimodal document
```

Everything runs locally. No account, no cloud, no telemetry.

## Workflow

**1 — Download.** Paste a link, choose MP3 or MP4, pick a folder. Works on macOS
13 or newer. The file is usable the moment it finishes.

**2 — Analyze.** Press **Use for Analysis**, then **Analyze Selected Media**.
Requires macOS 26 or newer. This never starts on its own, runs as an independent
task with its own cancel button, and works on any local media file — not just
ones Converter downloaded.

## Quick start

```sh
# 1. Install yt-dlp and FFmpeg (requires Homebrew)
./setup.command

# 2. Open the project, then press Command-R
open Converter.xcodeproj
```

To build a standalone app, run `./build_app.command`. It produces
`dist/Converter-macOS.zip`.

## What comes out

One folder per analysis, written beside the media file:

```text
Lecture 04 Analysis 2026-08-01 143012/
├── transcript.json     timestamped speech
├── aligned.json        each segment attached to the visual state it belongs to
└── slides/
    ├── slide-001.jpg
    └── slide-002.jpg
```

A fragment of `aligned.json`:

```json
{
  "id" : 0,
  "slide" : {
    "endTime" : 12.0,
    "id" : 0,
    "imageFilename" : "slide-001.jpg",
    "ocrText" : "System Overview",
    "startTime" : 0
  },
  "transcriptSegments" : [
    {
      "endTime" : 4.2,
      "id" : 0,
      "startTime" : 0.4,
      "text" : "Today we are looking at the orange section of this diagram."
    }
  ]
}
```

Three artifacts, plain JSON and JPEG. Anything that can read a file can consume
it.

**No summaries or notes are produced, on purpose.** The export is evidence, not
an AI-generated interpretation — every claim a downstream model makes traces back
to a timestamp and a picture. Reasoning is the consumer's job, best done with the
question already in hand.

## How the analysis works

- FFmpeg extracts a mono 16 kHz speech track from the existing file.
- Apple's local Speech framework produces a timestamped transcript.
- Video is sampled one small frame per second, not continuously.
- A 64-bit perceptual hash, a 32-bin luminance histogram, and a 32×18 luma grid
  combine into a change score.
- A new visual state must stay stable for two samples and last at least 2.5
  seconds, which filters out animations, transitions, and someone walking through
  frame.
- Only accepted representative frames are saved and passed to local Vision OCR.
- Each transcript segment is assigned to the visual interval it overlaps most,
  exactly once.

OCR is optional metadata and may be empty. When OCR and the picture disagree, the
image and the aligned speech are authoritative.

## Sample video

`samples/slide-deck-demo.mp4` is a deterministic four-slide narrated test video.
Regenerate it with `scripts/make_sample_video.command`. A correct visual pass
produces roughly four representative sections rather than one per second.

## Documentation

| Document | What it covers |
|---|---|
| [docs/PRODUCT-THESIS.md](docs/PRODUCT-THESIS.md) | Why this exists, prior art, and the product claim |
| [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md) | The two layers, stages, components, cancellation, failure rules |
| [docs/EXPORT-FORMAT.md](docs/EXPORT-FORMAT.md) | The output contract, fields, and invariants |
| [docs/OPERATIONS.md](docs/OPERATIONS.md) | Setup, permissions, tests, packaging, troubleshooting, privacy |
| [CLAUDE-HANDOFF.md](CLAUDE-HANDOFF.md) | Agent-oriented state summary |

Historical design specs and implementation plans live under
[docs/superpowers/](docs/superpowers) as engineering records.

## Prior art, honestly

Aligning slides with transcripts is established work. Lecture-capture platforms
such as [Panopto](https://www.panopto.com/), [Echo360](https://echo360.com/), and
[Kaltura](https://www.kaltura.com/) have shipped slide detection and in-video
text search for years, and the techniques here — perceptual hashing, histogram
comparison, temporal debouncing — are ordinary primitives.

The claim is not the algorithm. It is the shape of the output: minimal, portable,
auditable, local, and built as an interchange format for another program rather
than as a viewer for a human. See
[docs/PRODUCT-THESIS.md](docs/PRODUCT-THESIS.md).

## Requirements

- macOS 13 or newer to download
- macOS 26 or newer for transcription, slide analysis, and OCR
- Xcode 26 to build
- `yt-dlp` and FFmpeg, installed by `setup.command`

## Tests

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox
```

40 tests, covering download argument handling, slide-change thresholds and
debounce, alignment, atomic export invariants, cancellation, and monotonic
progress.

## Legal use

Use only with media you own, public-domain media, or content you have permission
to download. Converter does not circumvent access controls and is not intended
to. See [docs/OPERATIONS.md](docs/OPERATIONS.md).
