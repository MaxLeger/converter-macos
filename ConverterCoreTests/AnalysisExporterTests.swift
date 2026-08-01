import XCTest
@testable import ConverterCore

final class AnalysisExporterTests: XCTestCase {
    func testExportWritesOnlyLectureComprehensionEvidence() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data("source".utf8).write(to: source)
        let stagedSlide = root.appendingPathComponent("slide-001.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: stagedSlide)

        let output = try AnalysisExporter.export(
            result: TestFixtures.analysisResult(),
            stagedSlides: [stagedSlide],
            beside: source,
            now: Date(timeIntervalSince1970: 0)
        )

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

        for filename in [
            "manifest.json", "analysis.json", "transcript.txt", "transcript.srt",
            "slides.json", "notes.md"
        ] {
            XCTAssertFalse(FileManager.default.fileExists(
                atPath: output.appendingPathComponent(filename).path
            ))
        }
    }

    func testExportOrdersTranscriptChronologically() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data("source".utf8).write(to: source)
        let stagedSlide = root.appendingPathComponent("slide-001.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: stagedSlide)

        let output = try AnalysisExporter.export(
            result: TestFixtures.outOfOrderTranscriptAnalysisResult(),
            stagedSlides: [stagedSlide],
            beside: source
        )

        let transcript = try JSONDecoder.converter.decode(
            [TranscriptSegment].self,
            from: Data(contentsOf: output.appendingPathComponent("transcript.json"))
        )
        XCTAssertEqual(transcript.map(\.id), [0, 1, 2])
    }

    func testExportRejectsAlignmentMissingTranscriptSegment() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data("source".utf8).write(to: source)
        let stagedSlide = root.appendingPathComponent("slide-001.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: stagedSlide)

        XCTAssertThrowsError(
            try AnalysisExporter.export(
                result: TestFixtures.incompleteAlignmentAnalysisResult(),
                stagedSlides: [stagedSlide],
                beside: source
            )
        ) { error in
            XCTAssertEqual(
                error as? AnalysisError,
                .exportFailed("The aligned timeline does not contain every transcript segment exactly once.")
            )
        }
    }

    func testExportNameIsCollisionSafe() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data().write(to: source)
        let stagedSlide = root.appendingPathComponent("slide-001.jpg")
        try Data([0xFF, 0xD8, 0xFF, 0xD9]).write(to: stagedSlide)

        let first = try AnalysisExporter.export(
            result: TestFixtures.analysisResult(),
            stagedSlides: [stagedSlide],
            beside: source,
            now: Date(timeIntervalSince1970: 0)
        )
        let second = try AnalysisExporter.export(
            result: TestFixtures.analysisResult(),
            stagedSlides: [stagedSlide],
            beside: source,
            now: Date(timeIntervalSince1970: 0)
        )

        XCTAssertNotEqual(first, second)
        XCTAssertTrue(FileManager.default.fileExists(atPath: first.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
    }

    func testExportFailsAtomicallyWhenReferencedSlideIsMissing() throws {
        let root = try makeTemporaryDirectory()
        defer { try? FileManager.default.removeItem(at: root) }
        let source = root.appendingPathComponent("Demo.mp4")
        try Data().write(to: source)

        XCTAssertThrowsError(
            try AnalysisExporter.export(
                result: TestFixtures.analysisResult(),
                stagedSlides: [],
                beside: source,
                now: Date(timeIntervalSince1970: 0)
            )
        ) { error in
            XCTAssertEqual(
                error as? AnalysisError,
                .exportFailed("A representative slide image is missing: slide-001.jpg")
            )
        }
        let published = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: nil
        ).filter { $0.hasDirectoryPath }
        XCTAssertTrue(published.isEmpty)
    }

    private func makeTemporaryDirectory() throws -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterExporterTests-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }
}
