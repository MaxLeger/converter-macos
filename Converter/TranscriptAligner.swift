import Foundation

enum TranscriptAligner {
    static func align(
        transcript: [TranscriptSegment],
        slides: [SlideFrame],
        duration: Double
    ) throws -> [AlignedSection] {
        guard duration.isFinite, duration > 0 else {
            throw AnalysisError.invalidTimeline
        }

        let orderedSlides = try normalizedSlides(slides, duration: duration)
        var buckets = Array(repeating: [TranscriptSegment](), count: orderedSlides.count)

        for segment in try normalizedTranscript(transcript, duration: duration) {
            let winner = winningSlideIndex(
                for: segment,
                slides: orderedSlides,
                duration: duration
            )
            buckets[winner].append(segment)
        }

        return orderedSlides.indices.map { index in
            AlignedSection(
                id: orderedSlides[index].id,
                slide: orderedSlides[index],
                transcriptSegments: buckets[index]
            )
        }
    }

    static func syntheticSlide(duration: Double) throws -> SlideFrame {
        guard duration.isFinite, duration > 0 else {
            throw AnalysisError.invalidTimeline
        }

        return SlideFrame(
            id: 0,
            startTime: 0,
            endTime: duration,
            representativeTime: 0,
            imageFilename: nil,
            perceptualHash: 0,
            changeScore: 0,
            ocrText: "",
            ocrConfidence: nil
        )
    }

    private static func normalizedSlides(
        _ slides: [SlideFrame],
        duration: Double
    ) throws -> [SlideFrame] {
        if slides.isEmpty {
            return [try syntheticSlide(duration: duration)]
        }

        let ordered = slides.sorted { $0.startTime < $1.startTime }
        guard ordered.allSatisfy({ slide in
            slide.startTime.isFinite
                && slide.endTime.isFinite
                && slide.representativeTime.isFinite
                && slide.startTime >= 0
                && slide.endTime >= slide.startTime
                && slide.endTime <= duration
        }) else {
            throw AnalysisError.invalidTimeline
        }
        return ordered
    }

    private static func normalizedTranscript(
        _ transcript: [TranscriptSegment],
        duration: Double
    ) throws -> [TranscriptSegment] {
        try transcript.compactMap { segment in
            guard segment.startTime.isFinite, segment.endTime.isFinite else {
                throw AnalysisError.invalidTimeline
            }

            let text = segment.text.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !text.isEmpty else { return nil }

            let start = min(max(segment.startTime, 0), duration)
            let end = min(max(segment.endTime, start), duration)
            return TranscriptSegment(
                id: segment.id,
                startTime: start,
                endTime: end,
                text: text,
                confidence: segment.confidence
            )
        }
        .sorted {
            if $0.startTime == $1.startTime { return $0.id < $1.id }
            return $0.startTime < $1.startTime
        }
    }

    private static func winningSlideIndex(
        for segment: TranscriptSegment,
        slides: [SlideFrame],
        duration: Double
    ) -> Int {
        var bestIndex = 0
        var bestOverlap = -1.0

        for (index, slide) in slides.enumerated() {
            let overlap = max(
                0,
                min(segment.endTime, slide.endTime)
                    - max(segment.startTime, slide.startTime)
            )
            if overlap > bestOverlap {
                bestIndex = index
                bestOverlap = overlap
            }
        }

        if bestOverlap > 0 {
            return bestIndex
        }

        let timestamp = min(max(segment.startTime, 0), duration)
        if timestamp == duration {
            return slides.count - 1
        }
        return slides.firstIndex {
            $0.startTime <= timestamp && timestamp < $0.endTime
        } ?? bestIndex
    }
}
