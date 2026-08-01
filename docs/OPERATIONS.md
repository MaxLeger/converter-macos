# Operations

Everything needed to install, run, build, test, package, and troubleshoot
Converter.

## Requirements

| Need | Requirement |
|---|---|
| Downloading MP3/MP4 | macOS 13 or newer |
| Local transcription, slide analysis, OCR | **macOS 26 or newer** |
| Building from source | Xcode 26 |
| Runtime tools | `yt-dlp` and FFmpeg |

The deployment target is macOS 13. The analysis layer is gated at runtime:
`AnalysisPipeline.live` is annotated `@available(macOS 26.0, *)` and
`AnalysisModel.isAnalysisSupported` checks the same version. On macOS 13–25 the
app downloads normally and refuses to start an analysis with a clear message
rather than crashing.

## Setup

Double-click `setup.command`. It requires [Homebrew](https://brew.sh), installs
`yt-dlp` and FFmpeg, and opens the Xcode project.

```sh
brew install yt-dlp ffmpeg
```

That is the whole dependency list. There is no package manifest to resolve for
the app target and no third-party Swift dependencies.

## Running

1. Run `setup.command` once.
2. Open `Converter.xcodeproj`.
3. Press Command-R.

### Download

Paste a link, choose MP3 (128–320 kbps) or MP4 (Best/1080p/720p/480p), pick a
folder, start. Playlists, metadata, and thumbnail embedding are supported.

### Analyze

After a download completes, press **Use for Analysis**, then **Analyze Selected
Media**. Or choose any local audio or video file — the analysis layer only needs
a path.

Analysis is a separate task with its own progress, cancel button, errors, and
result folder. Starting one does not block a new download.

## Permissions

The first transcription triggers a macOS Speech Recognition prompt. The app
declares its purpose via `NSSpeechRecognitionUsageDescription`:

> Converter transcribes media you choose using on-device speech recognition.

macOS may also download Apple's on-device speech asset for the detected
language on first use. That is a one-time system-level download; the media
itself is never uploaded.

If permission is denied, analysis fails with a message naming the cause. Grant
it in **System Settings → Privacy & Security → Speech Recognition**.

## Tests

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox
```

The cache overrides matter: without them, SwiftPM writes module caches to a
shared location that sandboxed or restricted environments refuse.

The suite covers download argument compatibility and final-path handoff,
slide-change thresholds and debounce, timestamp alignment, minimal atomic
exports, cancellation, monotonic progress, and the separate explicit-start
analysis state.

`ConverterCoreTests/SampleDeckIntegrationTests` runs the real AVFoundation and
Vision path against `samples/slide-deck-demo.mp4`, a deterministic four-slide
narrated video. A correct visual pass yields roughly four representative
sections rather than one per second. Regenerate the sample by double-clicking
`scripts/make_sample_video.command`.

## Release packaging

Double-click `build_app.command`, or run it directly:

```sh
xcodebuild -project Converter.xcodeproj -scheme Converter \
  -configuration Release -derivedDataPath "$PWD/build" \
  CODE_SIGNING_ALLOWED=NO build
```

It builds Release into `build/`, then packages
`build/Build/Products/Release/Converter.app` into `dist/Converter-macOS.zip`
with `ditto -c -k --sequesterRsrc --keepParent`.

Verify the result:

```sh
lipo -archs build/Build/Products/Release/Converter.app/Contents/MacOS/Converter
unzip -t dist/Converter-macOS.zip
```

The binary should report `x86_64 arm64`. The archive is roughly 1.1 MB.

Builds are unsigned (`CODE_SIGNING_ALLOWED=NO`). A recipient will need to
right-click → Open, or clear the quarantine attribute, on first launch. Signing
and notarization are not configured.

`build/`, `build-*/`, `.build/`, `DerivedData/`, and `dist/` are all gitignored.

## Where results go

Analysis writes a folder beside the media file it analyzed:

```
<source basename> Analysis <yyyy-MM-dd HHmmss>/
```

The timestamp is UTC. An existing folder is never overwritten — Converter
appends ` 2`, ` 3`, and so on. Full contract in
[EXPORT-FORMAT.md](EXPORT-FORMAT.md).

## Troubleshooting

**"`yt-dlp` was not found" or "FFmpeg was not found."** Run `setup.command`,
then reopen Converter. The app resolves these at launch.

**"Local analysis requires macOS 26 or newer."** Expected on macOS 13–25.
Downloading still works.

**"Speech recognition permission is required."** Grant it in System Settings, as
above.

**"The current language is not supported by the local speech model."** Apple's
on-device recognizer has no model for the detected language. There is no
fallback — transcription is local by design.

**Analysis produces one giant section.** The media had no video track, or the
visuals genuinely never changed for 2.5 seconds at a time. Check for a
`no-video` warning.

**Analysis produces a section every second or two.** The source has continuous
motion — a talking-head recording rather than slides. The detector is tuned for
static visual states.

**A download fails but the app seems fine.** The two layers are independent by
design. Download errors surface in the download pane only.

**Tests fail to build in a restricted environment.** Use the two cache
environment variables above. In sandboxes without AVFoundation or Vision access,
three tests skip rather than fail.

## Privacy

Analysis is entirely local. FFmpeg, Apple's Speech framework, AVFoundation, and
Vision all run on the machine. No media, transcript, image, or text is uploaded,
and the app has no telemetry, analytics, or accounts.

Two network interactions exist, both outside the analysis layer:

1. `yt-dlp` contacts the host you asked it to download from.
2. macOS may fetch an on-device speech model the first time a language is used.

Intermediate artifacts — the extracted `speech.wav`, sampled frames, and the
export staging directory — are written to a temporary work directory and do not
survive the run. Only the final folder persists.

## Legal use

Use Converter only with media you own, media in the public domain, or content
you have permission to download.

Converter does not circumvent access controls, DRM, or paywalls, and it is not
intended to. Downloading copyrighted lecture material you have not been granted
access to may violate the platform's terms of service and your local copyright
law. Institutional recordings are frequently licensed to enrolled students for
personal study only, and redistributing an exported package may breach that
licence even when your own access is legitimate.

Responsibility for lawful use rests with the operator.
