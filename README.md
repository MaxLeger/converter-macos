# Converter for macOS

Converter downloads permitted media as MP3 or MP4, then lets you analyze the saved file as a separate, optional step. The download remains reusable immediately; analysis never starts automatically and does not block another download.

## Requirements

- macOS 13 or newer for MP3/MP4 downloading
- macOS 26 or newer for local transcription, slide analysis, OCR, and digest generation
- Xcode 26 to build the current project
- `yt-dlp` and FFmpeg, installed by `setup.command`

## Run

1. Double-click `setup.command` once.
2. Open `Converter.xcodeproj` in Xcode.
3. Press Command-R.

To make a standalone archive, double-click `build_app.command`. It creates `dist/Converter-macOS.zip`.

## Two-layer workflow

### Step 1 — Download

Paste a YouTube URL, choose MP3 or MP4 and the quality, then download as before. Converter captures the exact final local path reported by `yt-dlp`. Playlist, metadata, thumbnail, progress, cancellation, and format behavior are preserved.

### Step 2 — Analyze

After a download completes, press **Use for Analysis**, then **Analyze Selected Media**. You can also choose an existing local audio or video file. This is an independent task with its own progress, cancel button, errors, and result folder. You may begin another download while it runs.

The first transcription may ask for Speech Recognition permission and may download Apple's matching on-device speech asset. Media and analysis data stay local.

## How analysis works

- FFmpeg prepares a mono 16 kHz speech track from the existing media file.
- Apple's local Speech framework produces a time-indexed transcript.
- Video is sampled at one small frame per second, not continuously.
- A 64-bit perceptual hash, 32-bin luminance histogram, and 32×18 luma difference are combined into a change score.
- A new slide must remain stable for two samples and respect a 2.5-second minimum interval, filtering out brief animations and transitions.
- Only accepted representative slides are saved and sent to Apple's local Vision OCR.
- Transcript segments are assigned to the slide interval with the greatest time overlap.
- Apple's on-device language model writes combined notes when available. A deterministic extractive digest is always available as a fallback.

## Export bundle

Analysis is written beside the source media in a timestamped folder:

- `manifest.json` — schema, source, warnings, and file inventory
- `analysis.json` — complete machine-readable result
- `transcript.json`, `transcript.txt`, `transcript.srt` — timestamped transcript
- `slides.json` and `slides/slide-###.jpg` — visual timeline, OCR, and representative images
- `aligned.json` — transcript grouped by active slide interval
- `notes.md` — readable combined summary with timestamps and slide images

The exporter stages and validates the complete bundle before publishing it, and adds a suffix instead of overwriting an existing result.

## Sample slide-deck video

`samples/slide-deck-demo.mp4` is a deterministic four-slide, narrated test video. Regenerate it by double-clicking `scripts/make_sample_video.command`. A successful visual pass should produce approximately four representative sections rather than one frame per second.

## Tests

Run:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox
```

The suite covers download argument compatibility and final-path handoff, slide-change thresholds and debounce, timestamp alignment, digest fallback, complete atomic exports, cancellation, monotonic progress, and the separate explicit-start analysis state.

Use only with media you own, public-domain media, or content you have permission to download.
