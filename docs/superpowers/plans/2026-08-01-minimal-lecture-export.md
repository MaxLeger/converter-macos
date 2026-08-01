# Minimal Lecture Export Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Replace Converter’s summary-heavy analysis output with the minimal lecture-comprehension package: `transcript.json`, `aligned.json`, and referenced images under `slides/`.

**Architecture:** Keep the existing download, local transcription, lightweight visual-change detection, full-resolution representative frames, alignment, progress, and independent cancellation. Make OCR a nonfatal best-effort adapter, remove digest generation from the active pipeline and data model, and make the atomic exporter enforce an exact three-part output contract.

**Tech Stack:** Swift 5, SwiftUI, Swift Concurrency, AVFoundation, Speech, Vision, XCTest, Swift Package Manager, Xcode 26.

## Global Constraints

- Downloading and MP3/MP4 conversion continue to support macOS 13 or newer.
- Local lecture analysis continues to require macOS 26 or newer.
- Analysis starts only after an explicit user action and remains independent from downloading.
- The slide image plus its associated transcript are authoritative; OCR is optional metadata.
- The export contains no original video, notes, summaries, key points, manifest, TXT, SRT, standalone slide inventory, or full analysis document.
- Every referenced slide image must exist before the staged export is published.
- Cancellation must prevent final export publication.

---

### Task 1: Enforce the exact three-part export contract

**Files:**
- Modify: `ConverterCoreTests/AnalysisExporterTests.swift`
- Modify: `ConverterCoreTests/TestFixtures.swift`
- Modify: `Converter/AnalysisExporter.swift`

**Interfaces:**
- Consumes: `AnalysisResult.transcript`, `AnalysisResult.alignedSections`, and staged representative image URLs.
- Produces: `AnalysisExporter.export(result:stagedSlides:beside:now:) throws -> URL`, whose published directory contains exactly `transcript.json`, `aligned.json`, and `slides/`.

- [ ] **Step 1: Rewrite the complete-artifact test to specify the minimal directory exactly**

Replace the broad expected-file assertions with an exact root inventory and decoded-content checks:

```swift
let rootEntries = try FileManager.default.contentsOfDirectory(
    at: output,
    includingPropertiesForKeys: nil
).map(\.lastPathComponent).sorted()
XCTAssertEqual(rootEntries, ["aligned.json", "slides", "transcript.json"])

let transcript = try JSONDecoder.converter.decode(
    [TranscriptSegment].self,
    from: Data(contentsOf: output.appendingPathComponent("transcript.json"))
)
let aligned = try JSONDecoder.converter.decode(
    [AlignedSection].self,
    from: Data(contentsOf: output.appendingPathComponent("aligned.json"))
)
XCTAssertEqual(transcript.map(\.id), [0])
XCTAssertEqual(aligned.flatMap(\.transcriptSegments).map(\.id), [0])
XCTAssertTrue(FileManager.default.fileExists(
    atPath: output.appendingPathComponent("slides/slide-001.jpg").path
))
```

Add explicit absence assertions for `manifest.json`, `analysis.json`, `transcript.txt`, `transcript.srt`, `slides.json`, and `notes.md`.

- [ ] **Step 2: Add transcript-order and alignment-completeness tests**

Create an `AnalysisResult` fixture whose transcript input order is `[id: 2, id: 0, id: 1]`, while aligned sections contain all three segments. Assert exported `transcript.json` is `[0, 1, 2]` by `startTime`, and add a second test where one segment is absent from `alignedSections`:

```swift
XCTAssertThrowsError(
    try AnalysisExporter.export(
        result: incompleteResult,
        stagedSlides: [stagedSlide],
        beside: source
    )
) { error in
    XCTAssertEqual(
        error as? AnalysisError,
        .exportFailed("The aligned timeline does not contain every transcript segment exactly once.")
    )
}
```

- [ ] **Step 3: Run the exporter tests and verify RED**

Run:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox --filter AnalysisExporterTests
```

Expected: FAIL because the current exporter publishes eight metadata/text files, does not canonicalize the transcript order, and does not reject incomplete alignment.

- [ ] **Step 4: Implement the minimal atomic exporter**

Delete `SRTEncoder`, `AnalysisManifest`, transcript-text rendering, Markdown rendering, and their write paths. In `export`, sort transcript segments by `startTime`, then `endTime`, then `id`; verify unique transcript IDs exactly match the IDs flattened from `alignedSections`; derive expected image filenames from `alignedSections.map(\.slide.imageFilename)`; validate and copy those images; write and JSON-validate only:

```swift
try writeJSON(chronologicalTranscript, named: "transcript.json", in: staging)
try writeJSON(result.alignedSections, named: "aligned.json", in: staging)
```

Preserve path-traversal protection, collision-safe destination naming, staging cleanup, `Task.checkCancellation()` calls, and the final atomic move.

- [ ] **Step 5: Run exporter tests and the full Swift suite**

Run the filtered command from Step 3, then:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox
```

Expected: exporter tests and the full suite PASS; restricted AVFoundation/Vision tests may report their existing explicit skips.

- [ ] **Step 6: Commit the minimal exporter**

```sh
git add Converter/AnalysisExporter.swift ConverterCoreTests/AnalysisExporterTests.swift ConverterCoreTests/TestFixtures.swift
git commit -m "feat: export only lecture comprehension evidence"
```

---

### Task 2: Make slide OCR explicitly best-effort

**Files:**
- Modify: `Converter/FrameOCRService.swift`
- Modify: `ConverterCoreTests/MediaAdapterTests.swift`

**Interfaces:**
- Produces: `FrameTextRecognition { text: String, confidence: Double? }`.
- Produces: `FrameTextRecognizing.recognizeText(at:) throws -> FrameTextRecognition` for dependency injection.
- Preserves: `VisionFrameOCRService.recognize(slides:in:progress:) async throws -> [SlideFrame]`.

- [ ] **Step 1: Add a failing nonfatal-OCR test**

Add a test performer that throws for the first image and returns text for the second. Construct two `SlideFrame` values and assert the service returns both:

```swift
let result = try await VisionFrameOCRService(
    textRecognizer: SelectiveTextRecognizer()
).recognize(slides: slides, in: root) { _ in }

XCTAssertEqual(result[0].ocrText, "")
XCTAssertNil(result[0].ocrConfidence)
XCTAssertEqual(result[1].ocrText, "SEARCHABLE TITLE")
XCTAssertEqual(result[1].ocrConfidence, 0.91)
```

Also assert progress reaches `1.0` despite the first recognition failure.

- [ ] **Step 2: Run the focused test and verify RED**

Run:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox --filter MediaAdapterTests/testOCRFailureIsNonfatalPerSlide
```

Expected: FAIL to compile because injectable `FrameTextRecognizing` and the initializer do not exist.

- [ ] **Step 3: Extract the Vision request performer and implement the failure policy**

Move request creation, `handler.perform`, reading-order sorting, text joining, and mean confidence into `VisionTextRecognizer.recognizeText(at:)`. Give `VisionFrameOCRService` a defaulted `any FrameTextRecognizing` dependency. Around each slide’s recognition call:

```swift
do {
    let value = try textRecognizer.recognizeText(at: imageURL)
    slide.ocrText = value.text
    slide.ocrConfidence = value.confidence
} catch is CancellationError {
    throw CancellationError()
} catch {
    slide.ocrText = ""
    slide.ocrConfidence = nil
}
```

Keep `Task.checkCancellation()` before each slide and continue reporting per-slide progress.

- [ ] **Step 4: Run the OCR tests and full Swift suite**

Run the focused command from Step 2, then the full Swift command from Task 1 Step 5.

Expected: PASS, including existing reading-order coverage. Native Vision execution may retain its restricted-runtime skip.

- [ ] **Step 5: Commit best-effort OCR**

```sh
git add Converter/FrameOCRService.swift ConverterCoreTests/MediaAdapterTests.swift
git commit -m "fix: treat slide OCR as optional metadata"
```

---

### Task 3: Remove digest generation from the data model, pipeline, and interface

**Files:**
- Modify: `Converter/AnalysisTypes.swift`
- Modify: `Converter/AnalysisPipeline.swift`
- Delete: `Converter/DigestGenerator.swift`
- Modify: `Converter/ContentView.swift`
- Modify: `Converter.xcodeproj/project.pbxproj`
- Modify: `ConverterCoreTests/AnalysisPipelineTests.swift`
- Modify: `ConverterCoreTests/AnalysisModelTests.swift`
- Modify: `ConverterCoreTests/TestFixtures.swift`
- Delete: `ConverterCoreTests/DigestGeneratorTests.swift`

**Interfaces:**
- Changes: `AnalysisResult` no longer has `digest: VideoDigest`.
- Changes: `AnalysisPipeline.init` no longer accepts `digestGenerator`.
- Changes: `AnalysisStage` no longer includes `.digest`.
- Preserves: `AnalysisCompletion`, aligned data, warnings for missing audio/video, and the existing analysis-model state machine.

- [ ] **Step 1: Change pipeline tests to require no digest stage**

Update the expected stage order to:

```swift
[
    .validate, .prepareAudio, .transcribe,
    .detectSlides, .ocr, .align, .export
]
```

Remove `FakeDigestGenerator` from test construction and add a result assertion that only transcript, slides, and aligned sections feed the completion. Keep the monotonic-progress, cancellation, and no-audio tests.

- [ ] **Step 2: Run pipeline tests and verify RED**

Run:

```sh
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox --filter AnalysisPipelineTests
```

Expected: FAIL because `AnalysisPipeline.init` still requires `digestGenerator` and reports `.digest`.

- [ ] **Step 3: Remove digest types and pipeline work**

Delete `DigestGenerationMode`, `DigestSection`, and `VideoDigest`; remove `.digest` from `AnalysisStage`; remove `digest` from `AnalysisResult`. Remove the digest dependency, live construction, generation calls, deterministic-digest warning, and 11% digest progress range from `AnalysisPipeline`. After alignment, construct the result and report export starting at `0.92`:

```swift
await relay.report(.align, fraction: 0.86, message: "Aligning speech and visuals…")
// align
await relay.report(.export, fraction: 0.92, message: "Exporting comprehension package…")
```

Delete `Converter/DigestGenerator.swift` and `ConverterCoreTests/DigestGeneratorTests.swift`. Remove the digest file reference and build-file entries from the Xcode project.

- [ ] **Step 4: Keep the interface consistent with the minimal result**

In `ContentView`, remove the note-section result label and `.digest` stage label. Retain only transcript-segment and visual-section counts, and use “Packaging lecture” for the export stage. Update fixtures and model tests to construct `AnalysisResult` without a digest.

- [ ] **Step 5: Run Swift tests and build the macOS Debug target**

Run the full Swift test command, then:

```sh
xcodebuild \
  -project Converter.xcodeproj \
  -scheme Converter \
  -configuration Debug \
  -derivedDataPath build-minimal-debug \
  CODE_SIGNING_ALLOWED=NO \
  build
```

Expected: all Swift tests PASS and Xcode ends with `** BUILD SUCCEEDED **`.

- [ ] **Step 6: Commit digest removal**

```sh
git add -A Converter Converter.xcodeproj ConverterCoreTests
git commit -m "refactor: remove generated lecture summaries"
```

---

### Task 4: Document and package the minimal lecture build

**Files:**
- Modify: `README.md`
- Modify: `docs/superpowers/specs/2026-08-01-layered-video-analysis-design.md`
- Regenerate ignored artifact: `dist/Converter-macOS.zip`

**Interfaces:**
- Documents the exact on-disk contract consumed by downstream programs.
- Produces the refreshed universal Converter 2.0 archive.

- [ ] **Step 1: Update user documentation**

Replace the previous export and digest sections in `README.md` with the exact tree:

```text
Lecture Analysis 2026-.../
├── transcript.json
├── aligned.json
└── slides/
    └── slide-###.jpg
```

State that OCR inside `aligned.json` is optional metadata, that images plus associated transcript are authoritative, and that no summaries or original video are exported. Add a supersession note at the top of the original layered-analysis design linking to `2026-08-01-minimal-lecture-export-design.md`.

- [ ] **Step 2: Run the complete verification suite**

Run:

```sh
git diff --check
CLANG_MODULE_CACHE_PATH="$PWD/.build/clang-cache" \
SWIFTPM_MODULECACHE_OVERRIDE="$PWD/.build/swiftpm-cache" \
swift test --disable-sandbox
./scripts/make_sample_video.command
```

Expected: no whitespace errors; all Swift tests PASS with only documented restricted-runtime skips; the narrated sample regenerates successfully and its integration test still detects four stable intervals.

- [ ] **Step 3: Build and package the universal Release app**

Run:

```sh
./build_app.command
unzip -t dist/Converter-macOS.zip
lipo -archs build/Build/Products/Release/Converter.app/Contents/MacOS/Converter
```

Expected: Xcode ends with `** BUILD SUCCEEDED **`; zip validation reports no errors; architectures are `x86_64 arm64`.

- [ ] **Step 4: Commit documentation and record final status**

```sh
git add README.md docs/superpowers/specs/2026-08-01-layered-video-analysis-design.md
git commit -m "docs: describe minimal lecture comprehension export"
git status --short
```

Expected: clean git status; `dist/Converter-macOS.zip` remains available as the ignored user-facing archive.
