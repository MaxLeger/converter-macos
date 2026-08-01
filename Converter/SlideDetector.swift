import AVFoundation
import AppKit
import CoreGraphics
import Foundation

protocol SlideDetecting: Sendable {
    func detect(
        videoURL: URL,
        duration: Double,
        framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> [SlideFrame]
}

struct AVSlideDetector: SlideDetecting {
    let configuration: SlideDetectionConfiguration

    init(configuration: SlideDetectionConfiguration = .standard) {
        self.configuration = configuration
    }

    func detect(
        videoURL: URL,
        duration: Double,
        framesDirectory: URL,
        progress: @escaping @Sendable (Double) async -> Void = { _ in }
    ) async throws -> [SlideFrame] {
        guard duration.isFinite, duration > 0 else {
            throw AnalysisError.invalidTimeline
        }
        try FileManager.default.createDirectory(
            at: framesDirectory,
            withIntermediateDirectories: true
        )

        let asset = AVURLAsset(url: videoURL)
        let samplingGenerator = makeGenerator(asset: asset, maximumSize: CGSize(width: 320, height: 180))
        let representativeGenerator = makeGenerator(asset: asset, maximumSize: .zero)
        let count = max(1, Int(ceil(duration)))
        var samples: [FrameSample] = []
        samples.reserveCapacity(count)

        for index in 0..<count {
            try Task.checkCancellation()
            let seconds = min(Double(index), max(0, duration - 0.001))
            let frame = try samplingGenerator.copyCGImage(
                at: CMTime(seconds: seconds, preferredTimescale: 600),
                actualTime: nil
            )
            samples.append(
                FrameSample(
                    time: seconds,
                    signature: try FrameSignatureBuilder.make(from: frame)
                )
            )
            await progress(0.75 * Double(index + 1) / Double(count))
        }

        let intervals = try StableSlideDetector(configuration: configuration)
            .detect(samples: samples, duration: duration)
        var slides: [SlideFrame] = []
        slides.reserveCapacity(intervals.count)

        for (index, interval) in intervals.enumerated() {
            try Task.checkCancellation()
            let frame = try representativeGenerator.copyCGImage(
                at: CMTime(seconds: interval.representativeTime, preferredTimescale: 600),
                actualTime: nil
            )
            let filename = String(format: "slide-%03d.jpg", index + 1)
            try writeJPEG(
                frame,
                to: framesDirectory.appendingPathComponent(filename)
            )
            slides.append(
                SlideFrame(
                    id: index,
                    startTime: interval.startTime,
                    endTime: interval.endTime,
                    representativeTime: interval.representativeTime,
                    imageFilename: filename,
                    perceptualHash: interval.signature.perceptualHash,
                    changeScore: interval.changeScore,
                    ocrText: "",
                    ocrConfidence: nil
                )
            )
            await progress(
                0.75 + 0.25 * Double(index + 1) / Double(intervals.count)
            )
        }
        return slides
    }

    private func makeGenerator(asset: AVAsset, maximumSize: CGSize) -> AVAssetImageGenerator {
        let generator = AVAssetImageGenerator(asset: asset)
        generator.appliesPreferredTrackTransform = true
        if maximumSize != .zero {
            generator.maximumSize = maximumSize
        }
        generator.requestedTimeToleranceBefore = CMTime(seconds: 0.1, preferredTimescale: 600)
        generator.requestedTimeToleranceAfter = CMTime(seconds: 0.1, preferredTimescale: 600)
        return generator
    }

    private func writeJPEG(_ image: CGImage, to destination: URL) throws {
        let representation = NSBitmapImageRep(cgImage: image)
        guard let data = representation.representation(
            using: .jpeg,
            properties: [.compressionFactor: 0.88]
        ) else {
            throw AnalysisError.invalidMedia(
                "Unable to encode a representative slide image."
            )
        }
        try data.write(to: destination, options: .atomic)
    }
}

enum FrameSignatureBuilder {
    static func make(from image: CGImage) throws -> FrameSignature {
        let width = 160
        let height = 90
        var pixels = Array(repeating: UInt8(0), count: width * height)
        guard let context = CGContext(
            data: &pixels,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: width,
            space: CGColorSpaceCreateDeviceGray(),
            bitmapInfo: CGImageAlphaInfo.none.rawValue
        ) else {
            throw AnalysisError.invalidMedia("Unable to normalize a video frame.")
        }
        context.interpolationQuality = .low
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))

        var histogram = Array(repeating: 0.0, count: 32)
        for pixel in pixels {
            histogram[min(Int(pixel) / 8, 31)] += 1
        }
        let count = Double(pixels.count)
        histogram = histogram.map { $0 / count }

        let comparisonWidth = 32
        let comparisonHeight = 18
        var downscaled: [UInt8] = []
        downscaled.reserveCapacity(comparisonWidth * comparisonHeight)
        for gridY in 0..<comparisonHeight {
            let startY = gridY * height / comparisonHeight
            let endY = max(startY + 1, (gridY + 1) * height / comparisonHeight)
            for gridX in 0..<comparisonWidth {
                let startX = gridX * width / comparisonWidth
                let endX = max(startX + 1, (gridX + 1) * width / comparisonWidth)
                var total = 0
                var sampleCount = 0
                for sourceY in startY..<min(endY, height) {
                    for sourceX in startX..<min(endX, width) {
                        total += Int(pixels[sourceY * width + sourceX])
                        sampleCount += 1
                    }
                }
                downscaled.append(UInt8(total / max(1, sampleCount)))
            }
        }

        var hash: UInt64 = 0
        for y in 0..<8 {
            for x in 0..<8 {
                let leftX = min(width - 1, (x * width + width / 2) / 9)
                let rightX = min(width - 1, ((x + 1) * width + width / 2) / 9)
                let sourceY = min(height - 1, (y * height + height / 2) / 8)
                if pixels[sourceY * width + leftX] > pixels[sourceY * width + rightX] {
                    hash |= UInt64(1) << UInt64(y * 8 + x)
                }
            }
        }

        return FrameSignature(
            perceptualHash: hash,
            luminanceHistogram: histogram,
            lumaPixels: downscaled
        )
    }
}
