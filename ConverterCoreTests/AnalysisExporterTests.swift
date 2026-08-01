import XCTest
@testable import ConverterCore

final class AnalysisExporterTests: XCTestCase {
    func testSRTUsesCommaMilliseconds() {
        XCTAssertEqual(SRTEncoder.timestamp(3661.25), "01:01:01,250")
    }

    func testExportWritesPortableCompleteArtifactSet() throws {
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

        let expectedFiles = [
            "manifest.json", "analysis.json", "transcript.json", "transcript.txt",
            "transcript.srt", "slides.json", "aligned.json", "notes.md",
            "slides/slide-001.jpg"
        ]
        for file in expectedFiles {
            XCTAssertTrue(
                FileManager.default.fileExists(atPath: output.appendingPathComponent(file).path),
                "Missing \(file)"
            )
        }

        let data = try Data(contentsOf: output.appendingPathComponent("analysis.json"))
        XCTAssertNoThrow(try JSONDecoder.converter.decode(AnalysisResult.self, from: data))
        let manifestData = try Data(contentsOf: output.appendingPathComponent("manifest.json"))
        let manifest = try JSONDecoder.converter.decode(AnalysisManifest.self, from: manifestData)
        XCTAssertTrue(manifest.files.contains("slides/slide-001.jpg"))
        let notes = try String(contentsOf: output.appendingPathComponent("notes.md"), encoding: .utf8)
        XCTAssertTrue(notes.contains("slides/slide-001.jpg"))
        XCTAssertTrue(notes.contains("Architecture"))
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
