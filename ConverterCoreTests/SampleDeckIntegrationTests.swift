import AppKit
import AVFoundation
import XCTest
@testable import ConverterCore

final class SampleDeckIntegrationTests: XCTestCase {
    func testTrackedSampleProducesFourStableVisualIntervals() async throws {
        let sample = sampleVideoURL
        XCTAssertTrue(FileManager.default.fileExists(atPath: sample.path))
        guard let ffmpeg = ToolLocator.findExecutable(named: "ffmpeg") else {
            throw XCTSkip("FFmpeg is required for the sample integration test.")
        }

        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterSampleTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }

        let result = try await CancellableProcessRunner().run(
            executable: ffmpeg,
            arguments: [
                "-hide_banner", "-loglevel", "error", "-y",
                "-i", sample.path,
                "-vf", "fps=1",
                root.appendingPathComponent("frame-%03d.png").path
            ]
        )
        XCTAssertEqual(result.terminationStatus, 0)

        let frames = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        )
        .filter { $0.pathExtension == "png" }
        .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertEqual(frames.count, 36)

        let samples = try frames.enumerated().map { index, url -> FrameSample in
            guard let image = NSImage(contentsOf: url),
                  let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
                throw AnalysisError.invalidMedia("Unable to decode a sample frame.")
            }
            return FrameSample(
                time: Double(index),
                signature: try FrameSignatureBuilder.make(from: cgImage)
            )
        }
        let intervals = try StableSlideDetector().detect(samples: samples, duration: 36.046)

        XCTAssertEqual(intervals.count, 4)
        XCTAssertEqual(intervals.map { Int($0.startTime.rounded()) }, [0, 9, 18, 27])
    }

    func testTrackedSampleRunsProductionInspectorAndSlideAdapter() async throws {
        let info = try await AVMediaInspector().inspect(sampleVideoURL)
        XCTAssertTrue(info.hasAudio)
        XCTAssertTrue(info.hasVideo)
        XCTAssertEqual(info.duration, 36, accuracy: 0.25)

        let frames = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterSampleAdapter-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: frames) }

        do {
            let slides = try await AVSlideDetector().detect(
                videoURL: sampleVideoURL,
                duration: info.duration,
                framesDirectory: frames
            ) { _ in }
            XCTAssertEqual(slides.count, 4)
        } catch {
            if isRestrictedMediaRuntime(error) {
                throw XCTSkip("Codex's restricted runtime blocks AVFoundation frame decoding.")
            }
            throw error
        }
    }

    private var sampleVideoURL: URL {
        URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("samples/slide-deck-demo.mp4")
    }

    private func isRestrictedMediaRuntime(_ error: Error) -> Bool {
        let nsError = error as NSError
        if nsError.domain == AVFoundationErrorDomain && nsError.code == -11821 {
            return true
        }
        if nsError.domain == NSOSStatusErrorDomain && [-6662, -12911].contains(nsError.code) {
            return true
        }
        if let underlying = nsError.userInfo[NSUnderlyingErrorKey] as? NSError {
            return [-6662, -12911].contains(underlying.code)
        }
        return false
    }
}
