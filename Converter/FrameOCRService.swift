import Foundation
import Vision

protocol FrameOCRing: Sendable {
    func recognize(
        slides: [SlideFrame],
        in framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [SlideFrame]
}

struct VisionFrameOCRService: FrameOCRing {
    func recognize(
        slides: [SlideFrame],
        in framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void = { _ in }
    ) async throws -> [SlideFrame] {
        guard !slides.isEmpty else { return [] }
        var recognized: [SlideFrame] = []
        recognized.reserveCapacity(slides.count)

        for (index, var slide) in slides.enumerated() {
            try Task.checkCancellation()
            guard let filename = slide.imageFilename else {
                recognized.append(slide)
                await progress(Double(index + 1) / Double(slides.count))
                continue
            }

            let imageURL = framesDirectory.appendingPathComponent(filename)
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            request.usesLanguageCorrection = true
            request.automaticallyDetectsLanguage = true
            let handler = VNImageRequestHandler(url: imageURL)
            try handler.perform([request])

            let observations = (request.results ?? []).sorted { lhs, rhs in
                let verticalDifference = abs(lhs.boundingBox.midY - rhs.boundingBox.midY)
                if verticalDifference > 0.02 {
                    return lhs.boundingBox.midY > rhs.boundingBox.midY
                }
                return lhs.boundingBox.minX < rhs.boundingBox.minX
            }
            let candidates = observations.compactMap { $0.topCandidates(1).first }
            slide.ocrText = candidates.map(\.string).joined(separator: "\n")
            if !candidates.isEmpty {
                slide.ocrConfidence = candidates
                    .map { Double($0.confidence) }
                    .reduce(0, +) / Double(candidates.count)
            }
            recognized.append(slide)
            await progress(Double(index + 1) / Double(slides.count))
        }
        return recognized
    }
}
