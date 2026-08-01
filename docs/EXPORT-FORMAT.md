# Export format

The analysis layer writes exactly one folder per run. This document defines its
contents precisely enough to write a consumer without reading Swift.

## The folder

```
<source basename> Analysis <yyyy-MM-dd HHmmss>/
├── transcript.json
├── aligned.json
└── slides/
    ├── slide-001.jpg
    ├── slide-002.jpg
    └── …
```

The folder is created beside the media file that was analyzed. The timestamp is
UTC, formatted with the `en_US_POSIX` locale so it never varies by region. If a
folder of that name already exists, Converter appends ` 2`, ` 3`, and so on. **An
existing result is never overwritten.**

Three files, and nothing else. There is no manifest, no `slides.json`, no
`analysis.json`, no SRT or TXT, no summary or notes file, and no copy of the
original video. If you are looking for a summary, it is deliberately absent —
see [PRODUCT-THESIS.md](PRODUCT-THESIS.md).

## `transcript.json`

A JSON array of transcript segments in chronological order.

| Field | Type | Notes |
|---|---|---|
| `id` | integer | Stable within the run. Used to join against `aligned.json`. |
| `startTime` | number | Seconds from the start of the media. `0 ≤ startTime ≤ duration`. |
| `endTime` | number | Seconds. `startTime ≤ endTime ≤ duration`. |
| `text` | string | Trimmed. Never empty — blank segments are dropped before export. |
| `confidence` | number | **Optional.** Omitted entirely when the recognizer did not supply one. |

Segments are sorted by `startTime`, then by `id` to break ties.

## `aligned.json`

A JSON array of aligned sections — one per detected visual interval, in
chronological order. This is the file most consumers want.

| Field | Type | Notes |
|---|---|---|
| `id` | integer | Matches `slide.id`. |
| `slide` | object | The visual interval. See below. |
| `transcriptSegments` | array | The segments spoken during this interval, in order. |

### The `slide` object

| Field | Type | Notes |
|---|---|---|
| `id` | integer | Zero-based index in chronological order. |
| `startTime` | number | Seconds. Interval start. |
| `endTime` | number | Seconds. Interval end. |
| `representativeTime` | number | The timestamp the exported image was taken from. |
| `imageFilename` | string | **Optional.** Bare filename inside `slides/`, e.g. `slide-001.jpg`. Omitted for audio-only media. |
| `perceptualHash` | integer | 64-bit unsigned. See the interop warning below. |
| `changeScore` | number | The weighted difference score that opened this interval. `0` for the first interval and for synthetic ones. |
| `ocrText` | string | Text read from the representative image. **May be empty** — OCR is optional metadata. |
| `ocrConfidence` | number | **Optional.** Omitted when OCR produced nothing or failed. |

## Invariants

A consumer may rely on all of these. Converter validates them before publishing
and refuses to export if any is violated.

1. **Every transcript segment appears exactly once across `aligned.json`.** The
   union of all `transcriptSegments[].id` equals the set of `id` values in
   `transcript.json`, with no duplicates on either side. This is enforced at
   export time and fails the run if broken.
2. **Every referenced image exists.** For each section with an `imageFilename`,
   that file is present and readable under `slides/`. A missing authoritative
   image fails the run.
3. **`imageFilename` is always a bare filename**, never a path. Values
   containing directory separators are rejected, so a consumer can join it to
   `slides/` without sanitizing.
4. **Sections are chronological and cover the media.** Sorted by `startTime`,
   each within `[0, duration]`.
5. **Both JSON files parse.** Converter re-reads and re-parses each file after
   writing it and before publishing.
6. **Publication is atomic.** The folder is assembled in a temporary staging
   directory and moved into place in a single operation. You will never observe
   a partially written result.

## Edge cases

**Audio-only media.** One synthetic section spans the entire duration. It has no
`imageFilename`, a `perceptualHash` of `0`, and a `changeScore` of `0`. The
`slides/` directory is created but stays empty. The run records a `no-video`
warning internally.

**Video with no audio.** Sections are detected normally and every
`transcriptSegments` array is empty. `transcript.json` is `[]`.

**A segment that overlaps no interval.** It is assigned to the interval
containing its start time; a segment starting exactly at the media end goes to
the final interval. Nothing is dropped.

## Interop warning: `perceptualHash`

`perceptualHash` is an unsigned 64-bit integer and is written as a bare JSON
number. Values above 2^53 cannot be represented exactly by IEEE-754 doubles, so
JavaScript's `JSON.parse`, and any consumer using double-backed numbers, will
silently round it. Python's `json` and Swift's `JSONDecoder` handle it exactly.

If you need the hash, parse it with a big-integer-aware reader. If you only need
alignment and text — which is the common case — ignore the field.

## A note on versioning

`transcript.json` and `aligned.json` carry no schema version field today. The
in-memory `AnalysisResult` has `schemaVersion: 1`, but that structure is not
exported. A consumer should therefore key on the file names and shapes described
here, and treat unknown extra fields as forward-compatible rather than fatal.

Adding an explicit version to the exported files is the obvious next change to
this format, and it is not yet made.

## Compact example

`transcript.json`:

```json
[
  {
    "confidence" : 0.92,
    "endTime" : 4.2,
    "id" : 0,
    "startTime" : 0.4,
    "text" : "Today we are looking at the orange section of this diagram."
  },
  {
    "endTime" : 11.8,
    "id" : 1,
    "startTime" : 4.6,
    "text" : "Notice how this level feeds the one below it."
  }
]
```

The second segment has no `confidence` key — that is the optional field being
omitted, not a null.

`aligned.json`:

```json
[
  {
    "id" : 0,
    "slide" : {
      "changeScore" : 0,
      "endTime" : 12.0,
      "id" : 0,
      "imageFilename" : "slide-001.jpg",
      "ocrConfidence" : 0.71,
      "ocrText" : "System Overview",
      "perceptualHash" : 9223372036854775807,
      "representativeTime" : 0,
      "startTime" : 0
    },
    "transcriptSegments" : [
      {
        "confidence" : 0.92,
        "endTime" : 4.2,
        "id" : 0,
        "startTime" : 0.4,
        "text" : "Today we are looking at the orange section of this diagram."
      },
      {
        "endTime" : 11.8,
        "id" : 1,
        "startTime" : 4.6,
        "text" : "Notice how this level feeds the one below it."
      }
    ]
  }
]
```

Keys are sorted alphabetically and the output is pretty-printed. Dates elsewhere
in the codebase use ISO-8601. Slashes are not escaped.

## Reading it

The transcript carries most of the teaching. The images resolve the deictic
references the transcript cannot — "here", "this level", "the orange section".
OCR is a search and indexing aid layered on top.

When OCR and the image disagree, **the image and the aligned speech are
authoritative.** OCR is a convenience, and it is allowed to be wrong or empty.
