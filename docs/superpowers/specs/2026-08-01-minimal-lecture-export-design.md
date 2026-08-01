# Minimal Lecture Export Design

## Goal

Converter’s post-download analysis should produce only the evidence a program needs to understand a lecture-style video:

1. the complete chronological transcript;
2. one representative image for each stable slide or major visual section; and
3. an aligned timeline connecting each slide to the transcript spoken while it was visible.

The slide image and its associated transcript are authoritative. OCR is optional, best-effort metadata that improves search and indexing but is never treated as ground truth.

## Canonical Export Contract

Every successful analysis publishes one collision-safe folder beside the selected media:

```text
Lecture Analysis 2026-.../
├── transcript.json
├── aligned.json
└── slides/
    ├── slide-001.jpg
    ├── slide-002.jpg
    └── ...
```

No original video is copied into the export.

### `transcript.json`

This file is a JSON array of every recognized transcript segment in chronological order. Each segment retains its identifier, start time, end time, text, and optional recognition confidence.

### `aligned.json`

This file remains a JSON array of `AlignedSection` values. Each value contains:

- the stable slide interval and representative timestamp;
- the relative image filename under `slides/`;
- the slide’s perceptual-change metadata;
- optional OCR text and confidence; and
- the complete ordered list of transcript segments assigned to that interval.

Every transcript segment must appear in exactly one aligned section. Exact-boundary segments belong to the following interval, except the final media endpoint belongs to the last interval.

### `slides/`

Only representative images referenced by `aligned.json` are copied. The exporter validates that every referenced image exists and is readable. A missing referenced image fails the export before publication.

## Processing Pipeline

The two-layer product flow remains unchanged:

1. Download or convert media using the existing MP3/MP4 process.
2. Explicitly select a completed download or other local media file.
3. Prepare audio and create the complete timestamped local transcript.
4. Sample one lightweight frame per second and detect stable visual changes using perceptual hash, histogram, block-luma differences, two-sample debounce, and minimum-duration logic.
5. Save one full-resolution representative image per accepted interval.
6. Attempt one local OCR request per representative image.
7. Align transcript segments to visual intervals by greatest timestamp overlap.
8. Atomically publish the canonical three-part export.

Digest generation is removed from the active pipeline. Converter does not invoke Foundation Models or generate extractive summaries, section notes, or key points.

## OCR Failure Policy

OCR is attempted once per representative image. If Vision cannot recognize text for an individual slide, analysis continues with an empty OCR string and no confidence value for that slide. Cancellation remains fatal and stops the job. Missing or unreadable representative images remain fatal because the images are authoritative evidence.

## Removed Outputs

Converter no longer publishes:

- `manifest.json`
- `analysis.json`
- `transcript.txt`
- `transcript.srt`
- `slides.json`
- `notes.md`
- AI-generated summaries, section summaries, or key points

The corresponding digest stage and note-count interface are removed. “Show Export” continues to reveal the completed analysis folder.

## Progress, Cancellation, and Errors

Progress covers validation, audio preparation, transcription, slide detection, OCR, alignment, and export. It remains monotonic. Download and analysis cancellation remain independent. Export staging checks cancellation and only moves the staging directory into its final location after both JSON files and every referenced image have been written and validated.

## Verification

Automated tests must prove:

- the export contains exactly `transcript.json`, `aligned.json`, and `slides/` with referenced images;
- removed files are absent;
- `transcript.json` is chronological and complete;
- every transcript segment occurs exactly once in `aligned.json`;
- every image reference resolves inside `slides/`;
- a missing referenced image prevents publication;
- a per-slide OCR recognition failure leaves empty optional metadata and does not fail analysis;
- cancellation prevents final export publication;
- the sample lecture still produces approximately one representative image per slide; and
- the Swift package tests and universal macOS Release build pass.
