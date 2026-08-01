# Layered Video Analysis Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Add a manually started, independently cancellable local analysis layer after Converter downloads a video, producing timestamped transcript, stable-slide timeline, OCR, aligned JSON, and readable notes.

**Architecture:** Keep `DownloadModel` responsible only for `yt-dlp`, but make it publish exact completed paths. A separate `AnalysisModel` drives an actor-based `AnalysisPipeline` composed from media validation, local speech, lightweight scene detection, Vision OCR, deterministic alignment, local digest generation, and atomic export services. Pure logic lives in a Swift package-backed core so it can be developed test-first while the same files compile into the macOS app target.

**Tech Stack:** Swift 5, SwiftUI, AVFoundation, Accelerate/CoreGraphics, SpeechAnalyzer/SpeechTranscriber, Vision, Foundation Models, FFmpeg, XCTest, Xcode 26; macOS 13 downloader with analysis gated to macOS 26.

## Global Constraints

- Downloading never starts analysis automatically.
- Analysis reuses the completed local file and never invokes `yt-dlp`.
- Download and analysis jobs have independent state and cancellation.
- Preserve current MP3/MP4, quality, playlist, metadata, thumbnail, and output-folder behavior.
- Analyze at one low-resolution frame per second and OCR accepted representatives only.
- Use the exact thresholds and debounce rules from `docs/superpowers/specs/2026-08-01-layered-video-analysis-design.md`.
- Keep transcript, frame, OCR, prompt, and summary data on-device.
- Every completed analysis writes the schema-version-1 export set atomically.

---

## File structure

- `Package.swift`: SwiftPM test harness over app sources.
- `.gitignore`: excludes DerivedData, `.build`, and local smoke artifacts.
- `Converter/DownloadCommand.swift`: download argument creation and final-path markers.
- `Converter/AnalysisTypes.swift`: Codable/sendable values, stage progress, settings, and errors.
- `Converter/TranscriptAligner.swift`: transcript cleanup and interval assignment.
- `Converter/SlideChangeDetector.swift`: signatures, distances, thresholding, and debounce state machine.
- `Converter/DigestGenerator.swift`: deterministic digest and optional Foundation Models enhancement.
- `Converter/AnalysisExporter.swift`: SRT/JSON/Markdown encoding and atomic directory publication.
- `Converter/ProcessRunner.swift`: streamed cancellable subprocesses.
- `Converter/MediaInspector.swift`: AVFoundation media validation and FFmpeg audio preparation.
- `Converter/LocalTranscriber.swift`: macOS 26 Speech framework adapter.
- `Converter/SlideDetector.swift`: AVFoundation sampling and representative JPEG writing.
- `Converter/FrameOCRService.swift`: Vision OCR for representative JPEGs.
- `Converter/AnalysisPipeline.swift`: staged orchestration.
- `Converter/AnalysisModel.swift`: main-actor analysis state and user actions.
- `Converter/DownloadModel.swift`: delegates command creation and publishes completed artifacts.
- `Converter/ContentView.swift`: distinct download and analysis UI layers.
- `Converter/ConverterApp.swift`: injects both models and increases window height.
- `Converter.xcodeproj/project.pbxproj`: compiles new app sources and adds speech usage text.
- `ConverterCoreTests/*.swift`: unit and integration tests.
- `scripts/make_sample_video.sh`: deterministic four-slide narrated fixture.
- `README.md`: setup, workflow, exports, privacy, and compatibility.

---

### Task 1: Test harness and exact download handoff

**Files:**
- Create: `Package.swift`
- Create: `.gitignore`
- Create: `Converter/DownloadCommand.swift`
- Create: `ConverterCoreTests/DownloadCommandTests.swift`
- Modify: `Converter/DownloadModel.swift:1-150`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: existing `OutputFormat`, `AudioQuality`, and `VideoQuality` values.
- Produces: `DownloadedArtifact`, `DownloadOptions`, `DownloadCommandBuilder.arguments(options:)`, and `DownloadOutputParser.finalPath(from:)`.

- [ ] **Step 1: Add the SwiftPM harness and failing command tests**

```swift
func testMP4ArgumentsPreserveQualityAndPrintFinalPath() {
    let args = DownloadCommandBuilder.arguments(options: .fixture(format: .mp4))
    XCTAssertTrue(args.contains("--merge-output-format"))
    XCTAssertTrue(args.contains("after_move:__CONVERTER_FILE__%(filepath)s"))
}

func testFinalPathMarkerPreservesSpaces() {
    XCTAssertEqual(
        DownloadOutputParser.finalPath(from: "__CONVERTER_FILE__/tmp/My Talk [abc].mp4"),
        "/tmp/My Talk [abc].mp4"
    )
}
```

- [ ] **Step 2: Run the tests and verify the missing builder/parser failure**

Run: `swift test --filter DownloadCommandTests`

Expected: FAIL because `DownloadCommandBuilder` and `DownloadOutputParser` do not exist.

- [ ] **Step 3: Implement command creation and final-path parsing**

```swift
enum DownloadOutputParser {
    static let marker = "__CONVERTER_FILE__"
    static func finalPath(from line: String) -> String? {
        guard line.hasPrefix(marker) else { return nil }
        let path = String(line.dropFirst(marker.count))
        return path.isEmpty ? nil : path
    }
}
```

Add `--print`, `after_move:__CONVERTER_FILE__%(filepath)s` to the existing argument set. Refactor `DownloadModel` to call the builder, collect every marked path, verify it exists when the process exits successfully, and publish `[DownloadedArtifact]` without changing progress parsing.

- [ ] **Step 4: Run focused and full tests**

Run: `swift test --filter DownloadCommandTests && swift test`

Expected: PASS with the MP3/MP4/playlist/marker test matrix green.

- [ ] **Step 5: Commit**

```bash
git add Package.swift .gitignore Converter/DownloadCommand.swift Converter/DownloadModel.swift ConverterCoreTests/DownloadCommandTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: expose completed download artifacts"
```

---

### Task 2: Domain model and transcript-to-slide alignment

**Files:**
- Create: `Converter/AnalysisTypes.swift`
- Create: `Converter/TranscriptAligner.swift`
- Create: `ConverterCoreTests/TranscriptAlignerTests.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: finite seconds from Speech and AVFoundation adapters.
- Produces: `TranscriptSegment`, `SlideFrame`, `AlignedSection`, `DigestSection`, `VideoDigest`, `DigestGenerationMode`, `AnalysisResult`, `AnalysisCompletion`, `AnalysisWarning`, `AnalysisProgress`, and `TranscriptAligner.align(transcript:slides:duration:)`.

- [ ] **Step 1: Write failing interval tests**

```swift
func testBoundarySegmentBelongsToFollowingSlide() throws {
    let slides = [slide(0, 10), slide(10, 20)]
    let transcript = [segment(10, 12, "Second slide")]
    let aligned = try TranscriptAligner.align(transcript: transcript, slides: slides, duration: 20)
    XCTAssertEqual(aligned.map { $0.transcriptSegments.count }, [0, 1])
}

func testEverySegmentIsAssignedExactlyOnce() throws {
    let aligned = try TranscriptAligner.align(
        transcript: [segment(8, 12, "Across boundary")],
        slides: [slide(0, 10), slide(10, 20)],
        duration: 20
    )
    XCTAssertEqual(aligned.flatMap(\.transcriptSegments).map(\.id), [0])
}
```

- [ ] **Step 2: Verify RED**

Run: `swift test --filter TranscriptAlignerTests`

Expected: FAIL because the domain types and aligner are missing.

- [ ] **Step 3: Implement validation and greatest-overlap assignment**

```swift
let winner = slides.indices.max { lhs, rhs in
    overlap(segment, slides[lhs]) < overlap(segment, slides[rhs])
} ?? 0
buckets[winner].append(segment)
```

Reject nonfinite/negative duration data with `AnalysisError.invalidTimeline`. Normalize transcript order and clamp end times before assigning. Include a synthetic interval factory for audio-only inputs.

- [ ] **Step 4: Verify GREEN**

Run: `swift test --filter TranscriptAlignerTests && swift test`

Expected: PASS, including exact-boundary, overlap, final-end, empty-transcript, and audio-only tests.

- [ ] **Step 5: Commit**

```bash
git add Converter/AnalysisTypes.swift Converter/TranscriptAligner.swift ConverterCoreTests/TranscriptAlignerTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: align timestamped speech with slide intervals"
```

---

### Task 3: Lightweight slide-change state machine

**Files:**
- Create: `Converter/SlideChangeDetector.swift`
- Create: `ConverterCoreTests/SlideChangeDetectorTests.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `FrameSample(time:signature:)` from the AVFoundation sampler.
- Produces: `FrameSignature`, `SlideDetectionConfiguration.standard`, `VisualChangeMetrics`, and `StableSlideDetector.detect(samples:duration:)`.

- [ ] **Step 1: Write failing threshold and debounce tests**

```swift
func testStableChangeRequiresTwoMatchingCandidates() throws {
    let result = try StableSlideDetector().detect(
        samples: [sample(0, .a), sample(5, .transition), sample(6, .b), sample(7, .b)],
        duration: 12
    )
    XCTAssertEqual(result.map(\.startTime), [0, 6])
    XCTAssertEqual(result.map(\.representativeTime), [0, 7])
}

func testOneStaticSlideProducesOneInterval() throws {
    let result = try StableSlideDetector().detect(samples: [sample(0, .a), sample(1, .a), sample(2, .a)], duration: 9)
    XCTAssertEqual(result.count, 1)
    XCTAssertEqual(result[0].endTime, 9)
}
```

- [ ] **Step 2: Verify RED**

Run: `swift test --filter SlideChangeDetectorTests`

Expected: FAIL because signature metrics and stable detection do not exist.

- [ ] **Step 3: Implement signature comparison and debounce**

```swift
let score = 0.45 * metrics.normalizedHash
          + 0.30 * metrics.histogramDistance
          + 0.25 * metrics.pixelDifference
let changed = (metrics.hamming >= 2 && metrics.histogramDistance >= 0.012)
           || (metrics.hamming >= 2 && metrics.pixelDifference >= 0.008)
           || score >= 0.08
```

Track `accepted`, `pending`, and `pendingCount`. Accept only two candidate samples similar to each other, different from `accepted`, and at least `2.5` seconds after the last boundary. Preserve first and final intervals.

- [ ] **Step 4: Verify GREEN and mutation cases**

Run: `swift test --filter SlideChangeDetectorTests && swift test`

Expected: PASS for static, genuine change, one-frame animation, fade, minimum-duration, and final-duration cases.

- [ ] **Step 5: Commit**

```bash
git add Converter/SlideChangeDetector.swift ConverterCoreTests/SlideChangeDetectorTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: detect debounced visual section changes"
```

---

### Task 4: Digest fallback and portable exports

**Files:**
- Create: `Converter/DigestGenerator.swift`
- Create: `Converter/AnalysisExporter.swift`
- Create: `ConverterCoreTests/DigestGeneratorTests.swift`
- Create: `ConverterCoreTests/AnalysisExporterTests.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `[AlignedSection]`, source metadata, warnings, and representative JPEG URLs.
- Produces: `DigestGenerating.generate(from:title:)`, `AnalysisExporter.export(result:stagedSlides:beside:)`, and the complete portable export directory.

- [ ] **Step 1: Write failing fallback and encoding tests**

```swift
func testFallbackUsesSlideHeadingAndSpeech() async throws {
    let digest = try await DeterministicDigestGenerator().generate(from: [.fixture], title: "Demo")
    XCTAssertEqual(digest.generationMode, .deterministic)
    XCTAssertTrue(digest.sections[0].title.contains("Architecture"))
    XCTAssertFalse(digest.overview.isEmpty)
}

func testSRTUsesCommaMilliseconds() {
    XCTAssertEqual(SRTEncoder.timestamp(3661.25), "01:01:01,250")
}
```

- [ ] **Step 2: Verify RED**

Run: `swift test --filter DigestGeneratorTests && swift test --filter AnalysisExporterTests`

Expected: FAIL because digest and export encoders are missing.

- [ ] **Step 3: Implement deterministic digest and atomic export**

Use `NLTokenizer(unit: .sentence)` plus a fixed stop-word set and hand-derived term weights. Add `AppleFoundationModelDigestGenerator`, annotated `@available(macOS 26.0, *)`, which checks `SystemLanguageModel.default.availability`, generates notes per aligned section, reduces those notes into the final digest, and catches model errors by calling the deterministic generator while appending a warning. Export with `JSONEncoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]`. Stage into `.converter-analysis-<UUID>` beside the source, validate decoded JSON files, and publish with `FileManager.moveItem`.

```swift
static func timestamp(_ seconds: Double) -> String {
    let milliseconds = Int((max(0, seconds) * 1000).rounded())
    return String(format: "%02d:%02d:%02d,%03d", hours, minutes, secs, millis)
}
```

- [ ] **Step 4: Verify GREEN**

Run: `swift test --filter DigestGeneratorTests && swift test --filter AnalysisExporterTests && swift test`

Expected: PASS for empty OCR, empty transcript, portable Markdown paths, valid JSON, collision-safe naming, and staged-directory cleanup.

- [ ] **Step 5: Commit**

```bash
git add Converter/DigestGenerator.swift Converter/AnalysisExporter.swift ConverterCoreTests/DigestGeneratorTests.swift ConverterCoreTests/AnalysisExporterTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: generate and export structured video notes"
```

---

### Task 5: Native media, speech, and OCR adapters

**Files:**
- Create: `Converter/ProcessRunner.swift`
- Create: `Converter/MediaInspector.swift`
- Create: `Converter/LocalTranscriber.swift`
- Create: `Converter/SlideDetector.swift`
- Create: `Converter/FrameOCRService.swift`
- Create: `ConverterCoreTests/MediaAdapterTests.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: a readable source `URL`, FFmpeg path, temporary directory, configuration, and progress callback.
- Produces: `MediaInspecting.inspect(_:)`, `AudioPreparing.prepare(source:destination:)`, `Transcribing.transcribe(audioURL:duration:)`, `SlideDetecting.detect(videoURL:duration:framesDirectory:)`, and `FrameOCRing.recognize(slides:in:)`.

- [ ] **Step 1: Write failing real-media adapter tests**

Generate three colored/text images inside the test temporary directory, assemble a 12-second video with `/opt/homebrew/bin/ffmpeg`, then assert:

```swift
func testSlideDetectorFindsStableFixtureSlides() async throws {
    let slides = try await AVSlideDetector().detect(videoURL: fixture, duration: 12, framesDirectory: frames)
    XCTAssertEqual(slides.count, 3)
    XCTAssertTrue(slides.allSatisfy { FileManager.default.fileExists(atPath: frames.appendingPathComponent($0.imageFilename).path) })
}
```

Also test streamed process cancellation and OCR of a generated high-contrast `CGImage` containing `ARCHITECTURE`.

- [ ] **Step 2: Verify RED**

Run: `swift test --filter MediaAdapterTests`

Expected: FAIL because process, slide, and OCR adapters are missing.

- [ ] **Step 3: Implement the adapters**

- `CancellableProcessRunner` owns a locked `Process?`, reads newline output asynchronously, and terminates on task cancellation.
- `AVSlideDetector` samples transformed 320×180 frames at one-second cadence, creates 160×90 grayscale signatures, passes samples to `StableSlideDetector`, and writes only accepted JPEGs.
- `VisionFrameOCRService` uses accurate recognition, language correction, automatic language detection, and reading-order sorting.
- `AppleSpeechTranscriber` is annotated `@available(macOS 26.0, *)`, checks authorization, resolves/installs a supported locale asset, consumes `.timeIndexedTranscriptionWithAlternatives` results, and returns normalized timestamped segments.

- [ ] **Step 4: Verify GREEN**

Run: `swift test --filter MediaAdapterTests && swift test`

Expected: PASS for media inspection, stable slide count, JPEG creation, OCR text, process output, and cancellation. Speech asset execution remains the end-to-end smoke check because it is permission-controlled.

- [ ] **Step 5: Commit**

```bash
git add Converter/ProcessRunner.swift Converter/MediaInspector.swift Converter/LocalTranscriber.swift Converter/SlideDetector.swift Converter/FrameOCRService.swift ConverterCoreTests/MediaAdapterTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: add native transcription slide and OCR services"
```

---

### Task 6: Independently cancellable analysis pipeline

**Files:**
- Create: `Converter/AnalysisPipeline.swift`
- Create: `Converter/AnalysisModel.swift`
- Create: `ConverterCoreTests/AnalysisPipelineTests.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: service protocols from Tasks 2–5 and a source media URL.
- Produces: `AnalysisPipeline.run(source:progress:) async throws -> AnalysisCompletion` with a no-op default progress closure, `AnalysisPipeline.cancel()`, and main-actor `AnalysisModel.start(url:)`/`cancel()`.

- [ ] **Step 1: Write failing orchestration tests with value fakes**

```swift
func testPipelineRunsStagesInOrderAndProgressIsMonotonic() async throws {
    let recorder = StageRecorder()
    let completion = try await makePipeline(recorder: recorder).run(source: fixtureURL) { values.append($0.fraction) }
    XCTAssertEqual(await recorder.stages, [.validate, .prepareAudio, .transcribe, .detectSlides, .ocr, .align, .digest, .export])
    XCTAssertEqual(values, values.sorted())
    XCTAssertTrue(FileManager.default.fileExists(atPath: completion.exportURL.path))
}
```

Add a cancellation test whose fake transcriber suspends until cancellation; assert later stages are never called and `AnalysisModel` ends in `.cancelled` without changing a `DownloadModel` fixture.

- [ ] **Step 2: Verify RED**

Run: `swift test --filter AnalysisPipelineTests`

Expected: FAIL because pipeline and analysis model are missing.

- [ ] **Step 3: Implement weighted stage orchestration**

Call `Task.checkCancellation()` before and inside each stage. Map local progress into the fixed ranges `0...0.10`, `0.10...0.45`, `0.45...0.70`, `0.70...0.80`, `0.80...0.95`, and `0.95...1`. Treat missing audio/video and Foundation Models unavailability as warnings defined in the spec; all other stage failures map to actionable `AnalysisError` values.

- [ ] **Step 4: Verify GREEN**

Run: `swift test --filter AnalysisPipelineTests && swift test`

Expected: PASS with ordered stages, monotonic progress, independent state, warning continuation, failure propagation, and cancellation cleanup.

- [ ] **Step 5: Commit**

```bash
git add Converter/AnalysisPipeline.swift Converter/AnalysisModel.swift ConverterCoreTests/AnalysisPipelineTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: orchestrate cancellable layered analysis"
```

---

### Task 7: Layered SwiftUI workflow

**Files:**
- Create: `ConverterCoreTests/AnalysisModelTests.swift`
- Modify: `Converter/ContentView.swift:1-205`
- Modify: `Converter/ConverterApp.swift:1-13`
- Modify: `Converter/DownloadModel.swift:1-150`
- Modify: `Converter.xcodeproj/project.pbxproj`

**Interfaces:**
- Consumes: `DownloadModel.completedArtifacts` and `AnalysisModel` state.
- Produces: separate Download and Analyze groups with independent controls, progress, logs, alerts, local-media picker, and export reveal.

- [ ] **Step 1: Write failing model-state tests**

```swift
@MainActor
func testCompletedDownloadCanBeSelectedWithoutStartingAnalysis() {
    let model = AnalysisModel(pipelineFactory: .fake)
    model.select(.fixtureVideo)
    XCTAssertEqual(model.state, .ready)
    XCTAssertFalse(model.isRunning)
}
```

Test that `start` is explicit, a second download can remain enabled, audio-only copy is accurate, and reveal is available only after success.

- [ ] **Step 2: Verify RED**

Run: `swift test --filter AnalysisModelTests`

Expected: FAIL until the model exposes the required ready/running/completed state contract.

- [ ] **Step 3: Implement the layered UI**

Use two `@StateObject` models in `ContentView`. Keep existing download views and add an `analysisSection` beneath them. The primary action remains **Download MP3/MP4**; the second group says **Step 2 — Analyze the downloaded file** and never calls `start` from `onChange` or the download completion handler.

Add generated Info.plist key:

```text
INFOPLIST_KEY_NSSpeechRecognitionUsageDescription = "Converter transcribes media you choose using on-device speech recognition."
```

- [ ] **Step 4: Verify tests and app compilation**

Run: `swift test && xcodebuild -project Converter.xcodeproj -scheme Converter -configuration Debug -derivedDataPath build CODE_SIGNING_ALLOWED=NO build`

Expected: all tests PASS and Xcode ends with `** BUILD SUCCEEDED **`.

- [ ] **Step 5: Commit**

```bash
git add Converter/ContentView.swift Converter/ConverterApp.swift Converter/DownloadModel.swift ConverterCoreTests/AnalysisModelTests.swift Converter.xcodeproj/project.pbxproj
git commit -m "feat: add explicit second-step analysis UI"
```

---

### Task 8: Sample flow, release artifact, and documentation

**Files:**
- Create: `scripts/make_sample_video.sh`
- Create: `samples/README.md`
- Create: `ConverterCoreTests/MediaAnalysisSmokeTests.swift`
- Modify: `README.md`
- Modify: `setup.command`
- Modify: `build_app.command`

**Interfaces:**
- Consumes: installed FFmpeg, macOS `say`, the completed app pipeline, and the approved export schema.
- Produces: deterministic `samples/Four-Slide-Demo.mp4`, verified release `Converter.app`, verification log, and user instructions.

- [ ] **Step 1: Generate the four-slide fixture**

The script creates 1280×720 title/bullet cards for Introduction, Architecture, Processing, and Exports, synthesizes matching narration with `say`, and combines each eight-second section with FFmpeg. It verifies the final duration with `ffprobe` and exits nonzero outside `31...34` seconds.

- [ ] **Step 2: Run the complete test and build matrix**

Run:

```bash
swift test
xcodebuild -project Converter.xcodeproj -scheme Converter -configuration Debug -derivedDataPath build-debug CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Converter.xcodeproj -scheme Converter -configuration Release -derivedDataPath build-release CODE_SIGNING_ALLOWED=NO build
```

Expected: zero test failures and both builds end with `** BUILD SUCCEEDED **`.

- [ ] **Step 3: Exercise analysis on the fixture**

Run `CONVERTER_RUN_SMOKE=1 swift test --filter MediaAnalysisSmokeTests` against `samples/Four-Slide-Demo.mp4`. The test constructs `AnalysisPipeline` with production media, slide, OCR, alignment, fallback-digest, and export services; it uses production speech when authorization is already granted and an empty-transcript adapter otherwise. Assert 3–5 slide intervals, one JPEG per interval, nonempty OCR on at least three intervals, timestamped transcript JSON when speech permission is available, unique transcript assignment, valid JSON exports, and nonempty `notes.md`. A second smoke test cancels during sampling and compares the fixture SHA-256 before and after.

- [ ] **Step 4: Document the user workflow and package the app**

Update README with:

1. download media,
2. press **Analyze Video** or choose local media,
3. approve local speech access/model installation if prompted,
4. reveal the export directory,
5. inspect transcript, slide JPEGs, aligned JSON, and notes.

Copy the verified Release app to `dist/Converter.app` and preserve the source project beside it.

- [ ] **Step 5: Final verification and commit**

Run: `git diff --check && git status --short && swift test`

Expected: no whitespace errors, only intentionally generated ignored build products, and all tests pass.

```bash
git add README.md setup.command build_app.command scripts/make_sample_video.sh samples/README.md ConverterCoreTests/MediaAnalysisSmokeTests.swift
git commit -m "docs: verify and package layered video analysis"
```

---

## Plan self-review

- Every product requirement in the approved design maps to Tasks 1–8.
- Exact domain names, stage names, thresholds, progress weights, file paths, and output names are consistent across tasks.
- The plan contains no deferred implementation markers.
- Speech permission/model installation is isolated to the real smoke check; deterministic core behavior remains fully testable.
- The original downloader has both regression tests and a baseline successful Xcode build before modification.
