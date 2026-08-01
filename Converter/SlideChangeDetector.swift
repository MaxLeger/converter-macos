import Foundation

struct FrameSignature: Equatable, Sendable {
    let perceptualHash: UInt64
    let luminanceHistogram: [Double]
    let lumaPixels: [UInt8]
}

struct FrameSample: Equatable, Sendable {
    let time: Double
    let signature: FrameSignature
}

struct SlideDetectionConfiguration: Equatable, Sendable {
    let minimumHammingDistance: Int
    let minimumHistogramDistance: Double
    let minimumPixelDifference: Double
    let minimumWeightedScore: Double
    let minimumSlideDuration: Double
    let requiredStableSamples: Int

    static let standard = SlideDetectionConfiguration(
        minimumHammingDistance: 2,
        minimumHistogramDistance: 0.012,
        minimumPixelDifference: 0.008,
        minimumWeightedScore: 0.08,
        minimumSlideDuration: 2.5,
        requiredStableSamples: 2
    )
}

struct VisualChangeMetrics: Equatable, Sendable {
    let hammingDistance: Int
    let normalizedHashDistance: Double
    let histogramDistance: Double
    let pixelDifference: Double

    var weightedScore: Double {
        0.45 * normalizedHashDistance
            + 0.30 * histogramDistance
            + 0.25 * pixelDifference
    }

    init(lhs: FrameSignature, rhs: FrameSignature) throws {
        guard lhs.luminanceHistogram.count == rhs.luminanceHistogram.count,
              !lhs.luminanceHistogram.isEmpty,
              lhs.lumaPixels.count == rhs.lumaPixels.count,
              !lhs.lumaPixels.isEmpty,
              lhs.luminanceHistogram.allSatisfy(\.isFinite),
              rhs.luminanceHistogram.allSatisfy(\.isFinite) else {
            throw AnalysisError.invalidTimeline
        }

        hammingDistance = (lhs.perceptualHash ^ rhs.perceptualHash).nonzeroBitCount
        normalizedHashDistance = Double(hammingDistance) / 64.0
        histogramDistance = zip(lhs.luminanceHistogram, rhs.luminanceHistogram)
            .reduce(0) { $0 + abs($1.0 - $1.1) } / 2.0
        pixelDifference = zip(lhs.lumaPixels, rhs.lumaPixels)
            .reduce(0.0) { partial, pair in
                partial + abs(Double(pair.0) - Double(pair.1)) / 255.0
            } / Double(lhs.lumaPixels.count)
    }

    func isMateriallyDifferent(
        configuration: SlideDetectionConfiguration
    ) -> Bool {
        let hashAndHistogram = hammingDistance >= configuration.minimumHammingDistance
            && histogramDistance >= configuration.minimumHistogramDistance
        let hashAndPixels = hammingDistance >= configuration.minimumHammingDistance
            && pixelDifference >= configuration.minimumPixelDifference
        return hashAndHistogram
            || hashAndPixels
            || weightedScore >= configuration.minimumWeightedScore
    }
}

struct DetectedSlideInterval: Equatable, Sendable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let representativeTime: Double
    let signature: FrameSignature
    let changeScore: Double
}

struct StableSlideDetector: Sendable {
    let configuration: SlideDetectionConfiguration

    init(configuration: SlideDetectionConfiguration = .standard) {
        self.configuration = configuration
    }

    func detect(
        samples: [FrameSample],
        duration: Double
    ) throws -> [DetectedSlideInterval] {
        guard duration.isFinite, duration > 0,
              !samples.isEmpty,
              samples.allSatisfy({ $0.time.isFinite && $0.time >= 0 && $0.time <= duration }) else {
            throw AnalysisError.invalidTimeline
        }

        let ordered = samples.sorted { $0.time < $1.time }
        guard zip(ordered, ordered.dropFirst()).allSatisfy({ $0.time <= $1.time }) else {
            throw AnalysisError.invalidTimeline
        }

        var completed: [DetectedSlideInterval] = []
        var current = AcceptedSlide(
            startTime: ordered[0].time,
            representativeTime: ordered[0].time,
            signature: ordered[0].signature,
            changeScore: 0
        )
        var pending: PendingSlide?

        for sample in ordered.dropFirst() {
            let changeFromCurrent = try VisualChangeMetrics(
                lhs: current.signature,
                rhs: sample.signature
            )

            guard changeFromCurrent.isMateriallyDifferent(configuration: configuration) else {
                pending = nil
                continue
            }

            guard sample.time - current.startTime >= configuration.minimumSlideDuration else {
                pending = nil
                continue
            }

            if let existing = pending {
                let candidateDifference = try VisualChangeMetrics(
                    lhs: existing.signature,
                    rhs: sample.signature
                )
                if candidateDifference.isMateriallyDifferent(configuration: configuration) {
                    pending = PendingSlide(
                        firstTime: sample.time,
                        signature: sample.signature,
                        stableCount: 1
                    )
                } else {
                    pending = PendingSlide(
                        firstTime: existing.firstTime,
                        signature: sample.signature,
                        stableCount: existing.stableCount + 1
                    )
                }
            } else {
                pending = PendingSlide(
                    firstTime: sample.time,
                    signature: sample.signature,
                    stableCount: 1
                )
            }

            guard let stable = pending,
                  stable.stableCount >= configuration.requiredStableSamples else {
                continue
            }

            completed.append(
                DetectedSlideInterval(
                    id: completed.count,
                    startTime: current.startTime,
                    endTime: stable.firstTime,
                    representativeTime: current.representativeTime,
                    signature: current.signature,
                    changeScore: current.changeScore
                )
            )
            current = AcceptedSlide(
                startTime: stable.firstTime,
                representativeTime: sample.time,
                signature: sample.signature,
                changeScore: changeFromCurrent.weightedScore
            )
            pending = nil
        }

        completed.append(
            DetectedSlideInterval(
                id: completed.count,
                startTime: current.startTime,
                endTime: duration,
                representativeTime: current.representativeTime,
                signature: current.signature,
                changeScore: current.changeScore
            )
        )
        return completed
    }

    private struct AcceptedSlide {
        let startTime: Double
        let representativeTime: Double
        let signature: FrameSignature
        let changeScore: Double
    }

    private struct PendingSlide {
        let firstTime: Double
        let signature: FrameSignature
        let stableCount: Int
    }
}
