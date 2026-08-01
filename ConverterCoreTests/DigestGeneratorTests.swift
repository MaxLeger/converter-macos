import XCTest
@testable import ConverterCore

final class DigestGeneratorTests: XCTestCase {
    func testFallbackUsesSlideHeadingAndSpeech() async throws {
        let digest = try await DeterministicDigestGenerator().generate(
            from: [TestFixtures.alignedSection],
            title: "Demo"
        )

        XCTAssertEqual(digest.generationMode, .deterministic)
        XCTAssertTrue(digest.sections[0].title.contains("Architecture"))
        XCTAssertTrue(digest.sections[0].summary.contains("separates downloading"))
        XCTAssertFalse(digest.overview.isEmpty)
        XCTAssertFalse(digest.keyPoints.isEmpty)
    }

    func testFallbackHandlesEmptyVisualAndTranscriptText() async throws {
        var slide = TestFixtures.alignedSection.slide
        slide.ocrText = ""
        let section = AlignedSection(id: 0, slide: slide, transcriptSegments: [])

        let digest = try await DeterministicDigestGenerator().generate(
            from: [section],
            title: "Silent"
        )

        XCTAssertEqual(digest.sections[0].title, "Section 1")
        XCTAssertFalse(digest.sections[0].summary.isEmpty)
        XCTAssertFalse(digest.overview.isEmpty)
    }
}
