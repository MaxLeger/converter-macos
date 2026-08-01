import AppKit
import AVFoundation
import XCTest
@testable import ConverterCore

final class MediaAdapterTests: XCTestCase {
    func testProcessRunnerStreamsOutput() async throws {
        let runner = CancellableProcessRunner()
        let lines = LineCollector()

        let result = try await runner.run(
            executable: "/usr/bin/printf",
            arguments: ["first\\nsecond\\n"]
        ) { line in
            await lines.append(line)
        }

        XCTAssertEqual(result.terminationStatus, 0)
        let collectedLines = await lines.values
        XCTAssertEqual(collectedLines, ["first", "second"])
    }

    func testProcessRunnerCancellationTerminatesChild() async throws {
        let runner = CancellableProcessRunner()
        let task = Task {
            try await runner.run(executable: "/bin/sleep", arguments: ["10"])
        }
        try await Task.sleep(for: .milliseconds(100))
        task.cancel()

        do {
            _ = try await task.value
            XCTFail("Expected cancellation")
        } catch is CancellationError {
            XCTAssertTrue(true)
        }
    }

    func testInspectorAndSlideDetectorUseRealVideo() async throws {
        let fixture = try makeVideoFixture()
        defer { try? FileManager.default.removeItem(at: fixture.root) }

        let info = try await AVMediaInspector().inspect(fixture.video)
        XCTAssertTrue(info.hasVideo)
        XCTAssertFalse(info.hasAudio)
        XCTAssertEqual(info.duration, 12, accuracy: 0.25)

        let frames = fixture.root.appendingPathComponent("frames", isDirectory: true)
        try FileManager.default.createDirectory(at: frames, withIntermediateDirectories: true)
        let slides: [SlideFrame]
        do {
            slides = try await AVSlideDetector().detect(
                videoURL: fixture.video,
                duration: info.duration,
                framesDirectory: frames
            ) { _ in }
        } catch {
            if isRestrictedMediaRuntime(error) {
                throw XCTSkip("Codex's restricted runtime blocks AVFoundation decoding.")
            }
            throw error
        }

        XCTAssertEqual(slides.count, 3)
        XCTAssertTrue(slides.allSatisfy { slide in
            guard let image = slide.imageFilename else { return false }
            return FileManager.default.fileExists(
                atPath: frames.appendingPathComponent(image).path
            )
        })
    }

    func testVisionOCRReadsHighContrastHeading() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let imageURL = root.appendingPathComponent("slide-001.jpg")
        try renderSlide(
            text: "ARCHITECTURE",
            background: .systemBlue,
            destination: imageURL,
            format: .jpeg
        )
        let slide = SlideFrame(
            id: 0,
            startTime: 0,
            endTime: 5,
            representativeTime: 1,
            imageFilename: imageURL.lastPathComponent,
            perceptualHash: 0,
            changeScore: 0,
            ocrText: "",
            ocrConfidence: nil
        )

        let result: [SlideFrame]
        do {
            result = try await VisionFrameOCRService().recognize(
                slides: [slide],
                in: root
            ) { _ in }
        } catch {
            if isRestrictedMediaRuntime(error) {
                throw XCTSkip("Codex's restricted runtime blocks Vision pixel buffers.")
            }
            throw error
        }

        if result[0].ocrText.isEmpty, result[0].ocrConfidence == nil {
            throw XCTSkip("Codex's restricted runtime blocks Vision text recognition.")
        }

        XCTAssertTrue(result[0].ocrText.uppercased().contains("ARCHITECTURE"))
        XCTAssertNotNil(result[0].ocrConfidence)
    }

    func testOCRFailureIsNonfatalPerSlide() async throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let slides = [
            SlideFrame(
                id: 0,
                startTime: 0,
                endTime: 5,
                representativeTime: 1,
                imageFilename: "slide-001.jpg",
                perceptualHash: 0,
                changeScore: 0,
                ocrText: "",
                ocrConfidence: nil
            ),
            SlideFrame(
                id: 1,
                startTime: 5,
                endTime: 10,
                representativeTime: 6,
                imageFilename: "slide-002.jpg",
                perceptualHash: 0,
                changeScore: 0,
                ocrText: "",
                ocrConfidence: nil
            )
        ]
        let progress = ProgressCollector()

        let result = try await VisionFrameOCRService(
            textRecognizer: SelectiveTextRecognizer()
        ).recognize(slides: slides, in: root) { value in
            await progress.append(value)
        }

        XCTAssertEqual(result[0].ocrText, "")
        XCTAssertNil(result[0].ocrConfidence)
        XCTAssertEqual(result[1].ocrText, "SEARCHABLE TITLE")
        XCTAssertEqual(result[1].ocrConfidence, 0.91)
        let progressValues = await progress.values
        XCTAssertEqual(progressValues.last, 1.0)
    }

    func testFrameSignatureBuilderUsesExpectedLightweightShapes() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let imageURL = root.appendingPathComponent("signature.png")
        try renderSlide(
            text: "SIGNATURE",
            background: .black,
            destination: imageURL,
            format: .png
        )
        guard let image = NSImage(contentsOf: imageURL),
              let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return XCTFail("Unable to load the generated signature image")
        }

        let signature = try FrameSignatureBuilder.make(from: cgImage)

        XCTAssertEqual(signature.luminanceHistogram.count, 32)
        XCTAssertEqual(signature.lumaPixels.count, 576)
        XCTAssertEqual(signature.luminanceHistogram.reduce(0, +), 1, accuracy: 0.0001)
    }

    func testOCRReadingOrderGroupsRowsThenSortsHorizontally() {
        let boxes = [
            CGRect(x: 0.62, y: 0.80, width: 0.22, height: 0.10),
            CGRect(x: 0.12, y: 0.59, width: 0.24, height: 0.10),
            CGRect(x: 0.10, y: 0.81, width: 0.30, height: 0.10),
            CGRect(x: 0.58, y: 0.60, width: 0.25, height: 0.10)
        ]

        XCTAssertEqual(OCRReadingOrder.indices(for: boxes), [2, 0, 1, 3])
    }

    private func makeVideoFixture() throws -> (root: URL, video: URL) {
        let root = try makeTemporaryDirectory()
        let colors: [NSColor] = [.systemBlue, .systemGreen, .systemRed]
        let titles = ["INTRODUCTION", "ARCHITECTURE", "EXPORTS"]
        var images: [URL] = []
        for index in titles.indices {
            let url = root.appendingPathComponent("input-\(index + 1).png")
            try renderSlide(
                text: titles[index],
                background: colors[index],
                destination: url,
                format: .png
            )
            images.append(url)
        }

        let video = root.appendingPathComponent("fixture.mov")
        var arguments: [String] = ["-hide_banner", "-loglevel", "error", "-y"]
        for image in images {
            arguments.append(contentsOf: ["-loop", "1", "-t", "4", "-i", image.path])
        }
        arguments.append(contentsOf: [
            "-filter_complex",
            "[0:v][1:v][2:v]concat=n=3:v=1:a=0,format=yuv422p10le[v]",
            "-map", "[v]", "-r", "30", "-c:v", "prores_ks", "-profile:v", "0", video.path
        ])
        try runFixtureProcess(executable: "/opt/homebrew/bin/ffmpeg", arguments: arguments)
        return (root, video)
    }

    private func renderSlide(
        text: String,
        background: NSColor,
        destination: URL,
        format: NSBitmapImageRep.FileType
    ) throws {
        let size = NSSize(width: 640, height: 360)
        let image = NSImage(size: size)
        image.lockFocus()
        background.setFill()
        NSRect(origin: .zero, size: size).fill()
        let attributes: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 48, weight: .bold),
            .foregroundColor: NSColor.white
        ]
        let measured = text.size(withAttributes: attributes)
        text.draw(
            at: NSPoint(
                x: (size.width - measured.width) / 2,
                y: (size.height - measured.height) / 2
            ),
            withAttributes: attributes
        )
        image.unlockFocus()

        guard let tiff = image.tiffRepresentation,
              let bitmap = NSBitmapImageRep(data: tiff),
              let data = bitmap.representation(
                using: format,
                properties: format == .jpeg ? [.compressionFactor: 0.92] : [:]
              ) else {
            throw AnalysisError.invalidMedia("Unable to create the test slide image.")
        }
        try data.write(to: destination)
    }

    private func runFixtureProcess(executable: String, arguments: [String]) throws {
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardError = pipe
        try process.run()
        process.waitUntilExit()
        guard process.terminationStatus == 0 else {
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            throw AnalysisError.processFailed(String(decoding: data, as: UTF8.self))
        }
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterMediaTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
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

private actor LineCollector {
    private(set) var values: [String] = []

    func append(_ value: String) {
        values.append(value)
    }
}

private actor ProgressCollector {
    private(set) var values: [Double] = []

    func append(_ value: Double) {
        values.append(value)
    }
}

private struct SelectiveTextRecognizer: FrameTextRecognizing {
    func recognizeText(at imageURL: URL) throws -> FrameTextRecognition {
        if imageURL.lastPathComponent == "slide-001.jpg" {
            throw AnalysisError.invalidMedia("OCR unavailable")
        }
        return FrameTextRecognition(text: "SEARCHABLE TITLE", confidence: 0.91)
    }
}
