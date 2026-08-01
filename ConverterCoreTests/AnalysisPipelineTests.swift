import Foundation
import XCTest
@testable import ConverterCore

final class AnalysisPipelineTests: XCTestCase {
    func testPipelineRunsStagesInOrderAndProgressIsMonotonic() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data("video".utf8).write(to: source)
        let recorder = PipelineStageRecorder()
        let progress = ProgressCollector()
        let pipeline = makePipeline(recorder: recorder)

        let completion = try await pipeline.run(source: source) { value in
            await progress.append(value)
        }

        let stages = await recorder.stages
        XCTAssertEqual(
            stages,
            [.validate, .prepareAudio, .transcribe, .detectSlides, .ocr, .align, .digest, .export]
        )
        let fractions = await progress.values.map(\.fraction)
        XCTAssertEqual(fractions, fractions.sorted())
        XCTAssertEqual(fractions.last, 1)
        XCTAssertEqual(completion.result.transcript.count, 1)
        XCTAssertEqual(completion.result.alignedSections.count, 1)
        XCTAssertTrue(FileManager.default.fileExists(atPath: completion.exportURL.path))
    }

    func testPipelineCancellationStopsBeforeLaterStages() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data("video".utf8).write(to: source)
        let recorder = PipelineStageRecorder()
        let pipeline = AnalysisPipeline(
            inspector: FakeInspector(recorder: recorder),
            audioPreparer: FakeAudioPreparer(recorder: recorder),
            transcriber: SuspendingTranscriber(recorder: recorder),
            slideDetector: FakeSlideDetector(recorder: recorder),
            ocrService: FakeOCRService(recorder: recorder),
            alignmentService: FakeAlignmentService(recorder: recorder),
            digestGenerator: FakeDigestGenerator(recorder: recorder),
            exporter: FakePipelineExporter(recorder: recorder)
        )

        let task = Task {
            try await pipeline.run(source: source)
        }
        try await Task.sleep(for: .milliseconds(80))
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            let stages = await recorder.stages
            XCTAssertTrue(stages.contains(.transcribe))
            XCTAssertFalse(stages.contains(.digest))
            XCTAssertFalse(stages.contains(.export))
        }
    }

    func testMissingAudioContinuesWithWarningAndEmptyTranscript() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Silent.mp4")
        try Data("video".utf8).write(to: source)
        let recorder = PipelineStageRecorder()
        let pipeline = makePipeline(
            recorder: recorder,
            info: MediaInfo(duration: 12, hasAudio: false, hasVideo: true)
        )

        let completion = try await pipeline.run(source: source)

        XCTAssertTrue(completion.result.transcript.isEmpty)
        XCTAssertTrue(completion.result.warnings.contains { $0.code == "no-audio" })
        let stages = await recorder.stages
        XCTAssertFalse(stages.contains(.prepareAudio))
        XCTAssertFalse(stages.contains(.transcribe))
        XCTAssertTrue(stages.contains(.export))
    }

    private func makePipeline(
        recorder: PipelineStageRecorder,
        info: MediaInfo = MediaInfo(duration: 12, hasAudio: true, hasVideo: true)
    ) -> AnalysisPipeline {
        AnalysisPipeline(
            inspector: FakeInspector(recorder: recorder, info: info),
            audioPreparer: FakeAudioPreparer(recorder: recorder),
            transcriber: FakeTranscriber(recorder: recorder),
            slideDetector: FakeSlideDetector(recorder: recorder),
            ocrService: FakeOCRService(recorder: recorder),
            alignmentService: FakeAlignmentService(recorder: recorder),
            digestGenerator: FakeDigestGenerator(recorder: recorder),
            exporter: FakePipelineExporter(recorder: recorder)
        )
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterPipelineTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}

private actor PipelineStageRecorder {
    private(set) var stages: [AnalysisStage] = []

    func record(_ stage: AnalysisStage) {
        stages.append(stage)
    }
}

private actor ProgressCollector {
    private(set) var values: [AnalysisProgress] = []

    func append(_ value: AnalysisProgress) {
        values.append(value)
    }
}

private struct FakeInspector: MediaInspecting {
    let recorder: PipelineStageRecorder
    var info = MediaInfo(duration: 12, hasAudio: true, hasVideo: true)

    func inspect(_ url: URL) async throws -> MediaInfo {
        await recorder.record(.validate)
        return info
    }
}

private final class FakeAudioPreparer: AudioPreparing, @unchecked Sendable {
    let recorder: PipelineStageRecorder

    init(recorder: PipelineStageRecorder) {
        self.recorder = recorder
    }

    func prepare(
        source: URL,
        destination: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL {
        await recorder.record(.prepareAudio)
        try Data("audio".utf8).write(to: destination)
        await progress(1)
        return destination
    }

    func cancel() {}
}

private struct FakeTranscriber: Transcribing {
    let recorder: PipelineStageRecorder

    func transcribe(
        audioURL: URL,
        duration: Double,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> TranscriptionOutput {
        await recorder.record(.transcribe)
        await progress(1)
        return TranscriptionOutput(
            segments: [
                TranscriptSegment(
                    id: 0,
                    startTime: 1,
                    endTime: 4,
                    text: "Layered local analysis.",
                    confidence: 0.9
                )
            ],
            localeIdentifier: "en-US"
        )
    }

    func cancel() {}
}

private struct SuspendingTranscriber: Transcribing {
    let recorder: PipelineStageRecorder

    func transcribe(
        audioURL: URL,
        duration: Double,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> TranscriptionOutput {
        await recorder.record(.transcribe)
        try await Task.sleep(for: .seconds(10))
        return TranscriptionOutput(segments: [], localeIdentifier: nil)
    }

    func cancel() {}
}

private struct FakeSlideDetector: SlideDetecting {
    let recorder: PipelineStageRecorder

    func detect(
        videoURL: URL,
        duration: Double,
        framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [SlideFrame] {
        await recorder.record(.detectSlides)
        try FileManager.default.createDirectory(at: framesDirectory, withIntermediateDirectories: true)
        try Data([0xFF, 0xD8, 0xFF, 0xD9])
            .write(to: framesDirectory.appendingPathComponent("slide-001.jpg"))
        await progress(1)
        return [
            SlideFrame(
                id: 0,
                startTime: 0,
                endTime: duration,
                representativeTime: 1,
                imageFilename: "slide-001.jpg",
                perceptualHash: 1,
                changeScore: 0,
                ocrText: "",
                ocrConfidence: nil
            )
        ]
    }
}

private struct FakeOCRService: FrameOCRing {
    let recorder: PipelineStageRecorder

    func recognize(
        slides: [SlideFrame],
        in framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [SlideFrame] {
        await recorder.record(.ocr)
        await progress(1)
        return slides.map { slide in
            var value = slide
            value.ocrText = "Architecture"
            value.ocrConfidence = 0.98
            return value
        }
    }
}

private struct FakeDigestGenerator: DigestGenerating {
    let recorder: PipelineStageRecorder

    func generate(from sections: [AlignedSection], title: String) async throws -> VideoDigest {
        await recorder.record(.digest)
        return VideoDigest(
            title: title,
            overview: "Local layered analysis.",
            keyPoints: ["Local"],
            sections: sections.map {
                DigestSection(
                    id: $0.id,
                    startTime: $0.slide.startTime,
                    endTime: $0.slide.endTime,
                    title: $0.slide.ocrText,
                    summary: $0.transcriptSegments.map(\.text).joined(separator: " "),
                    keyPoints: ["Local"]
                )
            },
            generationMode: .deterministic
        )
    }
}

private struct FakeAlignmentService: TranscriptAligning {
    let recorder: PipelineStageRecorder

    func align(
        transcript: [TranscriptSegment],
        slides: [SlideFrame],
        duration: Double
    ) async throws -> [AlignedSection] {
        await recorder.record(.align)
        return try TranscriptAligner.align(
            transcript: transcript,
            slides: slides,
            duration: duration
        )
    }
}

private struct FakePipelineExporter: AnalysisExporting {
    let recorder: PipelineStageRecorder

    func export(
        result: AnalysisResult,
        stagedSlides: [URL],
        beside sourceURL: URL
    ) async throws -> URL {
        await recorder.record(.export)
        let output = sourceURL.deletingLastPathComponent()
            .appendingPathComponent("export-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        return output
    }
}
