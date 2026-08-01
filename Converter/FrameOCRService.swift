import Foundation
import Vision

protocol FrameOCRing: Sendable {
    func recognize(
        slides: [SlideFrame],
        in framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [SlideFrame]
}

struct FrameTextRecognition: Sendable {
    let text: String
    let confidence: Double?
}

protocol FrameTextRecognizing: Sendable {
    func recognizeText(at imageURL: URL) throws -> FrameTextRecognition
}

enum OCRReadingOrder {
    static func indices(for boxes: [CGRect]) -> [Int] {
        var rows: [Row] = []
        let verticalOrder = boxes.indices.sorted { lhs, rhs in
            if boxes[lhs].maxY == boxes[rhs].maxY { return lhs < rhs }
            return boxes[lhs].maxY > boxes[rhs].maxY
        }

        for index in verticalOrder {
            let box = boxes[index]
            if let rowIndex = rows.firstIndex(where: { overlapsVertically(box, $0.bounds) }) {
                rows[rowIndex].indices.append(index)
                rows[rowIndex].bounds = rows[rowIndex].bounds.union(box)
            } else {
                rows.append(Row(indices: [index], bounds: box))
            }
        }

        return rows
            .sorted { lhs, rhs in
                if lhs.bounds.midY == rhs.bounds.midY {
                    return (lhs.indices.min() ?? 0) < (rhs.indices.min() ?? 0)
                }
                return lhs.bounds.midY > rhs.bounds.midY
            }
            .flatMap { row in
                row.indices.sorted { lhs, rhs in
                    if boxes[lhs].minX == boxes[rhs].minX { return lhs < rhs }
                    return boxes[lhs].minX < boxes[rhs].minX
                }
            }
    }

    private static func overlapsVertically(_ lhs: CGRect, _ rhs: CGRect) -> Bool {
        let overlap = max(0, min(lhs.maxY, rhs.maxY) - max(lhs.minY, rhs.minY))
        return overlap >= min(lhs.height, rhs.height) * 0.35
    }

    private struct Row {
        var indices: [Int]
        var bounds: CGRect
    }
}

struct VisionTextRecognizer: FrameTextRecognizing {
    func recognizeText(at imageURL: URL) throws -> FrameTextRecognition {
        let request = VNRecognizeTextRequest()
        request.recognitionLevel = .accurate
        request.usesLanguageCorrection = true
        request.automaticallyDetectsLanguage = true
        let handler = VNImageRequestHandler(url: imageURL)
        try handler.perform([request])

        let rawObservations = request.results ?? []
        let observations = OCRReadingOrder
            .indices(for: rawObservations.map(\.boundingBox))
            .map { rawObservations[$0] }
        let candidates = observations.compactMap { $0.topCandidates(1).first }
        let confidence = candidates.isEmpty
            ? nil
            : candidates.map { Double($0.confidence) }.reduce(0, +) / Double(candidates.count)
        return FrameTextRecognition(
            text: candidates.map(\.string).joined(separator: "\n"),
            confidence: confidence
        )
    }
}

struct VisionFrameOCRService: FrameOCRing {
    private let textRecognizer: any FrameTextRecognizing

    init(textRecognizer: any FrameTextRecognizing = VisionTextRecognizer()) {
        self.textRecognizer = textRecognizer
    }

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
            do {
                let value = try textRecognizer.recognizeText(at: imageURL)
                slide.ocrText = value.text
                slide.ocrConfidence = value.confidence
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                slide.ocrText = ""
                slide.ocrConfidence = nil
            }
            recognized.append(slide)
            await progress(Double(index + 1) / Double(slides.count))
        }
        return recognized
    }
}
