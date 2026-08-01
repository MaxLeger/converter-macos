# Layered Video Analysis Design

> Superseded by [Minimal Lecture Export Design](2026-08-01-minimal-lecture-export-design.md).

## Goal

Upgrade Converter without disturbing its existing MP3/MP4 workflow. A successful video download becomes an input to a separate, explicitly started analysis job that transcribes the complete recording, identifies stable visual sections, OCRs representative frames, aligns speech to those sections, and exports a combined digest.

## Product contract

### Layer 1: Download

- The existing URL, format, quality, playlist, metadata, thumbnail, folder, progress, log, and cancellation behavior remains available.
- Converter obtains the exact final path from `yt-dlp` by adding a machine-readable `after_move:filepath` print marker. It does not guess the filename from the URL or title.
- Every successfully completed MP4/video download becomes a `DownloadedArtifact` in a completed-download panel.
- An MP3 result remains a valid download. It can be transcribed if selected as local media, but visual analysis requires a video track and the UI explains that limitation.
- A failed or cancelled download never starts analysis and never creates an analysis job.

### Layer 2: Analyze

- Analysis starts only when the user presses **Analyze Video** for a completed video or chooses **Analyze Local Media…**.
- Download and analysis have separate observable models, progress, status, logs, process handles, tasks, and cancel buttons. Starting or cancelling one does not mutate the other.
- A user may begin another download while a completed video is being analyzed.
- Analysis always reads the already-downloaded local file. It never calls `yt-dlp` or fetches the media again.
- Re-analysis is supported. Each successful job writes a distinct collision-safe export directory.

## Platform and privacy

- The downloader keeps the current macOS 13 deployment target.
- The analysis controls are available on macOS 26 or newer. On older macOS versions, Converter continues to download normally and explains that local analysis requires macOS 26.
- Speech transcription uses `SpeechAnalyzer` and `SpeechTranscriber`; required language assets may be installed by macOS on first use. Audio is then analyzed on-device.
- OCR uses Vision. Digest generation uses the on-device Foundation Models framework only when `SystemLanguageModel.default.availability == .available`.
- No transcript, frame, OCR result, prompt, or summary is sent to a network service.
- If Apple Intelligence is unavailable, the job still succeeds using the deterministic digest fallback.

## Architecture

```text
DownloadModel ── successful final path ──> DownloadedArtifact
                                              │ user starts
                                              ▼
                                      AnalysisModel
                                              │
                                      AnalysisPipeline
                         ┌────────────────────┼────────────────────┐
                         ▼                    ▼                    ▼
                  LocalTranscriber     SlideDetector        FrameOCRService
                         └────────────────────┼────────────────────┘
                                              ▼
                                      TranscriptAligner
                                              ▼
                                       DigestGenerator
                                              ▼
                                        AnalysisExporter
```

`AnalysisPipeline` is an actor and is the sole owner of the active analysis task. Each service has a small protocol so pure logic can be tested without invoking speech models or video decoding. UI updates arrive through a `Sendable` progress callback and are applied by `AnalysisModel` on the main actor.

The production units are:

- `AnalysisTypes.swift`: Codable/sendable domain values and errors.
- `ProcessRunner.swift`: reusable asynchronous subprocess execution, streamed output, termination, and cancellation.
- `AnalysisModel.swift`: analysis UI state, file selection, job lifecycle, and export reveal actions.
- `LocalTranscriber.swift`: Speech framework asset preparation and timestamped file transcription.
- `SlideDetector.swift`: low-rate frame sampling, lightweight signatures, stable-change detection, and representative JPEG creation.
- `FrameOCRService.swift`: Vision text recognition on accepted representative frames only.
- `TranscriptAligner.swift`: deterministic interval overlap and boundary handling.
- `DigestGenerator.swift`: Foundation Models map/reduce notes with an extractive fallback.
- `AnalysisExporter.swift`: atomic JSON, SRT, text, JPEG, manifest, and Markdown output.
- `AnalysisPipeline.swift`: stage orchestration, weighted progress, cancellation checks, and cleanup.

## Data model

All time values are seconds from the start of the source media and are encoded as finite `Double` values.

```swift
struct TranscriptSegment: Codable, Sendable, Identifiable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let text: String
    let confidence: Double?
}

struct SlideFrame: Codable, Sendable, Identifiable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let representativeTime: Double
    let imageFilename: String
    let perceptualHash: UInt64
    let changeScore: Double
    var ocrText: String
    var ocrConfidence: Double?
}

struct AlignedSection: Codable, Sendable, Identifiable {
    let id: Int
    let slide: SlideFrame
    let transcriptSegments: [TranscriptSegment]
}

struct VideoDigest: Codable, Sendable {
    let title: String
    let overview: String
    let keyPoints: [String]
    let sections: [DigestSection]
    let generationMode: DigestGenerationMode
}
```

The combined `AnalysisResult` also records the source filename, source path, media duration, creation date, detected language, warnings, and schema version `1`.

## Analysis stages

### 1. Validate media

AVFoundation loads the local asset and checks that it is readable, has a positive finite duration, and includes audio or video. Audio-only input continues through transcription and produces one synthetic full-duration visual interval with no image. A video without an audio track continues through slide/OCR processing and emits an empty transcript plus a warning.

### 2. Prepare audio and transcribe

- FFmpeg extracts a temporary mono 16 kHz PCM WAV from the existing source. This normalizes formats for the Speech framework and gives cancellation/progress a concrete first step.
- The app requests speech-recognition authorization with `NSSpeechRecognitionUsageDescription` before model preparation.
- `SpeechTranscriber` uses `.timeIndexedTranscriptionWithAlternatives` for the current locale or the closest supported locale.
- `AssetInventory.assetInstallationRequest(supporting:)` installs a missing local language asset after the user has initiated analysis.
- Each final result uses its time-indexed range. Adjacent results are merged into readable segments when the gap is at most `0.8` seconds and the accumulated segment is under `18` seconds; terminal punctuation also closes a segment.
- Duplicate volatile/final results are removed by timestamp and normalized text. Exported segments are ordered, nonempty, clamped to media duration, and nonoverlapping.

### 3. Detect stable visual changes

The detector intentionally avoids inference on every frame:

1. `AVAssetImageGenerator` samples at one frame per second, with transform applied and a maximum decode size of 320×180.
2. Each sample is normalized to 160×90 and converted into:
   - a 64-bit difference hash,
   - a normalized 32-bin luminance histogram,
   - a normalized 32×18 block-averaged luma plane for a structural/MSE-style comparison.
3. A sample is materially different from the accepted slide when either:
   - Hamming distance is at least `2` and histogram distance is at least `0.012`, or
   - Hamming distance is at least `2` and normalized pixel difference is at least `0.008`, or
   - the weighted score `0.45*hash + 0.30*histogram + 0.25*pixel` is at least `0.08`.
4. A possible new slide is accepted only after two consecutive samples are similar to each other but materially different from the prior accepted slide.
5. Accepted slide boundaries must be at least `2.5` seconds apart. Shorter changes are treated as animation, cursor movement, or transition noise.
6. The first stable sample is always retained. A video with no accepted changes yields exactly one interval. The final interval ends at media duration.

The first candidate timestamp becomes the new interval start; the second stable candidate is its representative image. This avoids exporting a fade or half-rendered transition. Thresholds are named settings in `SlideDetectionConfiguration` and are covered by synthetic-signature and narrated four-slide sample tests. The sample calibration deliberately pairs hash changes with histogram or block-luma changes, so codec noise in a single metric does not create a boundary.

### 4. OCR representative frames

Vision runs one accurate `VNRecognizeTextRequest` per accepted frame, with automatic language detection and language correction. Results preserve reading order by sorting observations from top-to-bottom and left-to-right. OCR stores joined text plus mean confidence. A frame with no recognized text remains a valid visual interval.

### 5. Align transcript and visuals

A transcript segment belongs to the slide interval with the greatest overlap. A zero-duration/boundary segment belongs to the interval satisfying `start <= timestamp < end`; the last interval includes the exact media end. Every transcript segment appears in exactly one aligned section. Audio-only media uses its synthetic interval, so alignment and export formats remain consistent.

### 6. Generate the digest

The digest input is the aligned timeline, not the raw video. Each section contains its timestamps, OCR text, and transcript text.

When the on-device language model is available, the generator first creates concise notes per aligned section, then produces a final overview and deduplicated key points from those notes. Chunking by section keeps prompts under the model context limit. Generated content is treated as an enhancement: model unavailability, context overflow, refusal, or generation error adds a warning and switches to the deterministic fallback.

The fallback uses OCR headings, sentence boundaries, term frequency with stop-word removal, and the earliest high-scoring sentences from each section. It always produces a readable overview, section notes, and key points without network or model availability.

### 7. Export atomically

The pipeline writes to a temporary job directory, validates every encoded artifact, then moves it to a sibling directory named `<video name> Analysis <timestamp>`. Cancellation or failure removes only that job's temporary directory and never touches the source media or an earlier export.

The final directory contains:

```text
<video name> Analysis <timestamp>/
├── manifest.json
├── analysis.json
├── transcript.json
├── transcript.txt
├── transcript.srt
├── slides.json
├── aligned.json
├── notes.md
└── slides/
    ├── slide-001.jpg
    └── ...
```

`manifest.json` records schema version, source path, duration, stage warnings, file names, and whether the digest used Foundation Models or the fallback. JSON uses sorted keys and pretty printing. SRT timestamps use `HH:MM:SS,mmm`. Markdown links to relative slide images so the export folder is portable.

## Progress and cancellation

Analysis progress is monotonic and stage-weighted:

- validation/audio preparation: 10%
- transcription: 35%
- visual sampling/change detection: 25%
- OCR: 10%
- alignment/digest: 15%
- export: 5%

The UI shows the current stage, overall percentage, source filename, elapsed time, and an activity log. Speech result consumption, frame sampling, OCR iteration, digest chunking, and export all call `Task.checkCancellation()`. Cancellation also terminates an active FFmpeg process and asks `SpeechAnalyzer` to finish immediately. The job then returns to a reusable cancelled state.

## Error behavior

- Missing `yt-dlp` still blocks download only; missing FFmpeg blocks both conversion and analysis preparation with the existing setup guidance.
- Unsupported, missing, or unreadable local files fail before expensive work starts.
- Speech permission denial, unsupported locale, or model installation failure stops a requested transcription job with a specific recovery message.
- A missing audio track and empty OCR are nonfatal warnings.
- A missing video track is nonfatal for audio-only transcription but is clearly represented in the manifest.
- Foundation Models failures are nonfatal because the deterministic digest is always available.
- Export encoding or move failures retain an actionable error and source path. They never report the analysis as complete.

## UI

The existing download form stays at the top of the window. Beneath it, a distinct **Analyze** group contains:

- the most recent completed local file and an **Analyze Video** button,
- **Choose Local Media…** for an earlier download,
- a separate analysis status/progress area,
- **Cancel Analysis** while running,
- **Reveal Export** after success.

Download controls depend only on download state; analysis controls depend only on analysis state. The window grows vertically and remains usable at its current minimum width. Copy explicitly describes analysis as a second step.

## Verification strategy

### Automated tests

An XCTest target covers behavior whose regression would break the feature:

- exact final-path marker parsing, including spaces and playlist output,
- scene signature distance and weighted score calculations,
- debounce, minimum-duration, fade rejection, one-slide, and final-interval behavior,
- transcript merging and duplicate removal,
- interval overlap and exact-boundary alignment,
- SRT timestamp formatting and export filenames,
- deterministic digest content when the on-device model is unavailable,
- cancellation state and temporary-directory cleanup.

### Sample end-to-end check

A deterministic local fixture is generated with FFmpeg from four visually distinct title/bullet slides and macOS synthesized narration. Each slide remains on screen long enough to satisfy debounce and minimum-duration rules. Verification checks that:

1. the app builds in Debug and Release,
2. the original MP3/MP4 argument generation tests remain green,
3. the fixture yields approximately four intervals rather than one frame per second,
4. representative JPEGs and nonempty OCR are produced,
5. timestamped transcript data is produced when speech authorization/assets are available,
6. every transcript segment occurs in exactly one aligned section,
7. all declared exports decode or open successfully,
8. cancellation leaves the source fixture unchanged.

If the macOS speech permission dialog requires user interaction during the smoke check, visual detection/OCR/alignment/export are still exercised automatically and the exact remaining permission action is reported rather than silently substituting a remote service.

## Out of scope

- Continuous per-frame object detection or image captioning.
- Uploading media or analysis to cloud APIs.
- A persistent multi-video library or database.
- Editing transcript or slide boundaries inside Converter.
- Automatically analyzing every download without user initiation.
