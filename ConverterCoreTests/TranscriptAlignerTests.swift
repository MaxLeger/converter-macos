import XCTest
@testable import ConverterCore

final class TranscriptAlignerTests: XCTestCase {
    func testBoundarySegmentBelongsToFollowingSlide() throws {
        let slides = [slide(id: 0, start: 0, end: 10), slide(id: 1, start: 10, end: 20)]
        let transcript = [segment(id: 0, start: 10, end: 12, text: "Second slide")]

        let aligned = try TranscriptAligner.align(
            transcript: transcript,
            slides: slides,
            duration: 20
        )

        XCTAssertEqual(aligned.map { $0.transcriptSegments.count }, [0, 1])
    }

    func testGreatestOverlapWins() throws {
        let slides = [slide(id: 0, start: 0, end: 10), slide(id: 1, start: 10, end: 20)]
        let transcript = [segment(id: 0, start: 7, end: 12, text: "Mostly first")]

        let aligned = try TranscriptAligner.align(
            transcript: transcript,
            slides: slides,
            duration: 20
        )

        XCTAssertEqual(aligned[0].transcriptSegments.map(\.id), [0])
        XCTAssertTrue(aligned[1].transcriptSegments.isEmpty)
    }

    func testEverySegmentIsAssignedExactlyOnce() throws {
        let transcript = [
            segment(id: 0, start: 1, end: 3, text: "One"),
            segment(id: 1, start: 8, end: 12, text: "Across"),
            segment(id: 2, start: 19, end: 20, text: "End")
        ]

        let aligned = try TranscriptAligner.align(
            transcript: transcript,
            slides: [slide(id: 0, start: 0, end: 10), slide(id: 1, start: 10, end: 20)],
            duration: 20
        )

        XCTAssertEqual(aligned.flatMap(\.transcriptSegments).map(\.id).sorted(), [0, 1, 2])
    }

    func testExactMediaEndBelongsToLastSlide() throws {
        let aligned = try TranscriptAligner.align(
            transcript: [segment(id: 0, start: 20, end: 20, text: "Done")],
            slides: [slide(id: 0, start: 0, end: 10), slide(id: 1, start: 10, end: 20)],
            duration: 20
        )

        XCTAssertEqual(aligned[1].transcriptSegments.map(\.id), [0])
    }

    func testAudioOnlySyntheticSlideCoversDuration() throws {
        let synthetic = try TranscriptAligner.syntheticSlide(duration: 31.5)

        XCTAssertEqual(synthetic.startTime, 0)
        XCTAssertEqual(synthetic.endTime, 31.5)
        XCTAssertNil(synthetic.imageFilename)
    }

    func testInvalidDurationThrows() {
        XCTAssertThrowsError(
            try TranscriptAligner.align(transcript: [], slides: [], duration: .infinity)
        ) { error in
            XCTAssertEqual(error as? AnalysisError, .invalidTimeline)
        }
    }

    private func segment(
        id: Int,
        start: Double,
        end: Double,
        text: String
    ) -> TranscriptSegment {
        TranscriptSegment(
            id: id,
            startTime: start,
            endTime: end,
            text: text,
            confidence: nil
        )
    }

    private func slide(id: Int, start: Double, end: Double) -> SlideFrame {
        SlideFrame(
            id: id,
            startTime: start,
            endTime: end,
            representativeTime: start,
            imageFilename: "slide-\(id + 1).jpg",
            perceptualHash: 0,
            changeScore: 0,
            ocrText: "",
            ocrConfidence: nil
        )
    }
}
