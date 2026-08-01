import XCTest
@testable import ConverterCore

final class SlideChangeDetectorTests: XCTestCase {
    func testMetricsUseHashHistogramAndPixelDifferences() throws {
        let lhs = signature(hash: 0, histogramBin: 0, pixel: 0)
        let rhs = signature(hash: 0b11_1111_1111, histogramBin: 31, pixel: 255)

        let metrics = try VisualChangeMetrics(lhs: lhs, rhs: rhs)

        XCTAssertEqual(metrics.hammingDistance, 10)
        XCTAssertEqual(metrics.normalizedHashDistance, 10.0 / 64.0, accuracy: 0.0001)
        XCTAssertEqual(metrics.histogramDistance, 1, accuracy: 0.0001)
        XCTAssertEqual(metrics.pixelDifference, 1, accuracy: 0.0001)
        XCTAssertTrue(metrics.isMateriallyDifferent(configuration: .standard))
    }

    func testStableChangeRequiresTwoMatchingCandidates() throws {
        let samples = [
            sample(0, .a),
            sample(5, .transition),
            sample(6, .b),
            sample(7, .b)
        ]

        let result = try StableSlideDetector().detect(samples: samples, duration: 12)

        XCTAssertEqual(result.map(\.startTime), [0, 6])
        XCTAssertEqual(result.map(\.representativeTime), [0, 7])
        XCTAssertEqual(result.map(\.endTime), [6, 12])
    }

    func testOneFrameAnimationIsIgnored() throws {
        let result = try StableSlideDetector().detect(
            samples: [sample(0, .a), sample(5, .transition), sample(6, .a)],
            duration: 10
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].startTime, 0)
        XCTAssertEqual(result[0].endTime, 10)
    }

    func testMinimumDurationDefersEarlyChange() throws {
        let result = try StableSlideDetector().detect(
            samples: [
                sample(0, .a),
                sample(1, .b),
                sample(2, .b),
                sample(3, .b),
                sample(4, .b)
            ],
            duration: 8
        )

        XCTAssertEqual(result.map(\.startTime), [0, 3])
        XCTAssertEqual(result.map(\.representativeTime), [0, 4])
    }

    func testOneStaticSlideProducesOneInterval() throws {
        let result = try StableSlideDetector().detect(
            samples: [sample(0, .a), sample(1, .a), sample(2, .a)],
            duration: 9
        )

        XCTAssertEqual(result.count, 1)
        XCTAssertEqual(result[0].endTime, 9)
    }

    func testInvalidSampleTimeThrows() {
        XCTAssertThrowsError(
            try StableSlideDetector().detect(
                samples: [sample(0, .a), sample(.infinity, .b)],
                duration: 10
            )
        ) { error in
            XCTAssertEqual(error as? AnalysisError, .invalidTimeline)
        }
    }

    private func sample(_ time: Double, _ kind: SignatureKind) -> FrameSample {
        switch kind {
        case .a:
            return FrameSample(time: time, signature: signature(hash: 0, histogramBin: 0, pixel: 0))
        case .b:
            return FrameSample(time: time, signature: signature(hash: .max, histogramBin: 31, pixel: 255))
        case .transition:
            return FrameSample(
                time: time,
                signature: signature(hash: 0xAAAA_AAAA_AAAA_AAAA, histogramBin: 15, pixel: 128)
            )
        }
    }

    private func signature(
        hash: UInt64,
        histogramBin: Int,
        pixel: UInt8
    ) -> FrameSignature {
        var histogram = Array(repeating: 0.0, count: 32)
        histogram[histogramBin] = 1
        return FrameSignature(
            perceptualHash: hash,
            luminanceHistogram: histogram,
            lumaPixels: Array(repeating: pixel, count: 64)
        )
    }

    private enum SignatureKind {
        case a
        case b
        case transition
    }
}
