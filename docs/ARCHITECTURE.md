# Architecture

Converter is two products sharing one window. Understanding that split explains
almost every design decision in the codebase.

## The two layers

**Layer 1 — Download.** Fetches permitted media as MP3 or MP4 using `yt-dlp` and
FFmpeg. Runs on macOS 13 or newer. It is complete on its own: when a download
finishes, the file is immediately usable and nothing else has to happen.

**Layer 2 — Analysis.** Turns a local media file into a comprehension package.
Requires macOS 26 or newer. It **never starts automatically.** The user presses
a button, and it operates on a file that already exists on disk.

The layers do not share a task, a progress bar, a cancel button, or an error
path. A running analysis does not block a new download, and cancelling one does
not touch the other. Layer 2 takes a file path as input, which means it works
equally well on a file Converter downloaded and on one the user picked from
their own disk.

```
┌── Layer 1 ─────────────┐      ┌── Layer 2 ─────────────────────────┐
│ link → yt-dlp/FFmpeg   │      │ local file → analysis pipeline     │
│ → MP3 or MP4 on disk   │ ───▶ │ → comprehension package on disk    │
│ macOS 13+              │      │ macOS 26+, entirely local          │
└────────────────────────┘      └────────────────────────────────────┘
        independent                     manually started
```

## Analysis stages

`AnalysisStage` in `Converter/AnalysisTypes.swift` is the authoritative list:

```
idle → validate → prepareAudio → transcribe → detectSlides → ocr → align → export → complete
```

| Stage | Work | Progress |
|---|---|---|
| `validate` | Inspect duration and which tracks exist | 0 → 0.05 |
| `prepareAudio` | FFmpeg writes a mono 16 kHz `speech.wav` | 0.05 → 0.10 |
| `transcribe` | Apple Speech produces timestamped segments | 0.10 → 0.45 |
| `detectSlides` | Sample frames, find stable visual intervals | 0.45 → 0.70 |
| `ocr` | Vision reads the representative images | 0.70 → 0.80 |
| `align` | Assign every segment to an interval | 0.86 |
| `export` | Stage and atomically publish | 0.92 → 1.0 |

Progress is monotonic by construction. `AnalysisProgressRelay` in
`AnalysisPipeline.swift` clamps every report to `max(lastFraction, …)`, so the
bar can never move backwards even if a stage reports out of order.

## Components and ownership

| File | Type | Owns |
|---|---|---|
| `Converter/AnalysisPipeline.swift` | `actor AnalysisPipeline` | Stage sequencing, progress relay, cancellation fan-out |
| `Converter/AnalysisModel.swift` | `@MainActor ObservableObject` | UI state, run identity, cancel, reveal-in-Finder |
| `Converter/MediaInspector.swift` | `AVMediaInspector` | Duration, `hasAudio`, `hasVideo` |
| `Converter/LocalTranscriber.swift` | `AppleSpeechTranscriber` | Apple Speech, permission, locale |
| `Converter/SlideDetector.swift` | `AVSlideDetector` | Frame sampling, representative JPEGs |
| `Converter/SlideChangeDetector.swift` | `StableSlideDetector` | The change rule, debounce, minimum interval |
| `Converter/FrameOCRService.swift` | `VisionFrameOCRService` | Vision text recognition |
| `Converter/TranscriptAligner.swift` | `TranscriptAligner` | Overlap assignment, synthetic slide |
| `Converter/AnalysisExporter.swift` | `AnalysisExporter` | Staging, invariants, atomic publish |
| `Converter/AnalysisTypes.swift` | value types | The data model and error cases |
| `Converter/DownloadModel.swift`, `DownloadCommand.swift`, `ProcessRunner.swift` | — | Layer 1 |

Every stage sits behind a protocol — `MediaInspecting`, `AudioPreparing`,
`Transcribing`, `SlideDetecting`, `FrameOCRing`, `TranscriptAligning`,
`AnalysisExporting`. `AnalysisPipeline.live(ffmpegPath:)` wires the real
implementations; tests inject fakes. This is why 40 tests can cover the pipeline
without touching a real video.

## How visual states are found

Continuous frame comparison is expensive and unnecessary for lecture material,
so detection is deliberately sparse.

**Sampling.** One frame per second — `max(1, ceil(duration))` samples — pulled at
a maximum of 320×180. Representative images are pulled separately at full
resolution.

**Signature.** Each sample is normalized to 160×90 greyscale, then reduced to
three descriptors:

- a 64-bit perceptual hash, from an 8×8 grid of left/right neighbour comparisons;
- a 32-bin luminance histogram, normalized;
- a 32×18 downscaled luma grid.

**Difference.** Between consecutive samples:

```
weightedScore = 0.45 · (hammingDistance / 64)
              + 0.30 · histogramDistance
              + 0.25 · pixelDifference
```

A pair is materially different when the hash *and* the histogram both move, or
the hash *and* the pixel grid both move, or the weighted score alone crosses its
threshold. Requiring two agreeing signals for the cheaper paths is what keeps
compression noise and lighting drift from registering as slide changes.

Defaults live in `SlideDetectionConfiguration.standard`:

| Constant | Value |
|---|---|
| `minimumHammingDistance` | 2 |
| `minimumHistogramDistance` | 0.012 |
| `minimumPixelDifference` | 0.008 |
| `minimumWeightedScore` | 0.08 |
| `minimumSlideDuration` | 2.5 s |
| `requiredStableSamples` | 2 |

**Stability.** A candidate change must persist across two consecutive samples
before it opens a new interval, and no interval may be shorter than 2.5 seconds.
Together these discard build animations, transitions, a presenter walking
through frame, and cursor movement. The deterministic sample video yields four
intervals rather than one per second, which is the behaviour these constants
exist to produce.

Each accepted interval is saved as a full-resolution JPEG at quality 0.88, named
`slide-001.jpg` upward.

## How speech is attached to visuals

`TranscriptAligner.align` assigns **every** segment to exactly one interval:

1. Slides are sorted and validated; an empty set becomes one synthetic interval
   spanning the whole duration.
2. Segments are trimmed, dropped if empty, clamped into `[0, duration]`, and
   sorted by start time then id.
3. Each segment goes to the interval with the greatest time overlap.
4. A segment overlapping nothing goes to the interval containing its start time.
   A segment starting exactly at the media end goes to the final interval.

Ties resolve to the earlier interval. Nothing is dropped and nothing is
duplicated — the export refuses to publish if that is ever untrue.

## Failure rules

The pipeline distinguishes sharply between what may degrade and what must stop.

**Nonfatal — the run continues:**

- OCR producing nothing, or failing outright. `ocrText` is left empty and
  `ocrConfidence` omitted. OCR is optional metadata by design.
- Media with no audio: a `no-audio` warning, an empty transcript.
- Media with no video: a `no-video` warning and one synthetic interval.

**Fatal — the run stops and nothing is published:**

- Cancellation, at any checkpoint before the publication commit.
- A referenced representative image that is missing or unreadable.
- An aligned timeline that does not contain every transcript segment exactly
  once.
- Either JSON file failing to re-parse after being written.
- Invalid timeline geometry — non-finite times, negative starts, ends beyond
  duration.

## Cancellation and the commit point

Cancellation is cooperative, checked between and inside stages via
`Task.checkCancellation()`, and fanned out to the two subprocess-backed stages
(`audioPreparer.cancel()`, `transcriber?.cancel()`).

The subtle part is the boundary. `AnalysisExporter.commitPublication` makes one
final cancellation check and then performs a single atomic directory move. That
move **is** the commit point:

- Cancel before it: the staging directory is deleted, nothing is published.
- Cancel after it: the export exists, and the app must report success.

`AnalysisModel` honours this. A returned `AnalysisCompletion` proves the move
succeeded, so a cancellation arriving afterwards cannot rewrite the outcome into
"cancelled". Run identity (`activeRunID` / `cancelledRunID`) keeps a late result
from a superseded run from touching current state.

## Data flow

```
source file
   │
   ├─ AVMediaInspector ──────────▶ duration, hasAudio, hasVideo
   │
   ├─ FFmpegAudioPreparer ───────▶ speech.wav (mono 16 kHz)
   │        └─ AppleSpeechTranscriber ──▶ [TranscriptSegment]
   │
   ├─ AVSlideDetector ───────────▶ [SlideFrame] + staged JPEGs
   │        └─ VisionFrameOCRService ──▶ ocrText, ocrConfidence
   │
   └─ TranscriptAligner ─────────▶ [AlignedSection]
                │
                ▼
        AnalysisExporter
          stage → validate → atomic move
                │
                ▼
     <name> Analysis <timestamp>/
       transcript.json, aligned.json, slides/
```

Intermediate artifacts — `speech.wav`, the frames directory, the staging
directory — live in a temporary work directory and do not survive the run.

## What the app deliberately does not do

No summaries. No notes. No SRT or TXT. No manifest, `slides.json`, or
`analysis.json`. No copy of the source video. Summary generation existed earlier
and was removed in `7ed709b`; the reasoning is in
[PRODUCT-THESIS.md](PRODUCT-THESIS.md).
