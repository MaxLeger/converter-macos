import Foundation
@testable import ConverterCore

enum TestFixtures {
    static var alignedSection: AlignedSection {
        let slide = SlideFrame(
            id: 0,
            startTime: 0,
            endTime: 12,
            representativeTime: 1,
            imageFilename: "slide-001.jpg",
            perceptualHash: 42,
            changeScore: 0,
            ocrText: "Architecture\nA layered local pipeline",
            ocrConfidence: 0.97
        )
        let transcript = TranscriptSegment(
            id: 0,
            startTime: 1,
            endTime: 8,
            text: "The system separates downloading from analysis. It processes the video locally.",
            confidence: 0.91
        )
        return AlignedSection(id: 0, slide: slide, transcriptSegments: [transcript])
    }

    static func analysisResult(createdAt: Date = Date(timeIntervalSince1970: 0)) -> AnalysisResult {
        let section = alignedSection
        let digestSection = DigestSection(
            id: 0,
            startTime: 0,
            endTime: 12,
            title: "Architecture",
            summary: "The system separates downloading from local analysis.",
            keyPoints: ["Processing stays local."]
        )
        let digest = VideoDigest(
            title: "Demo",
            overview: "A layered local analysis pipeline.",
            keyPoints: ["Processing stays local."],
            sections: [digestSection],
            generationMode: .deterministic
        )
        return AnalysisResult(
            schemaVersion: 1,
            sourceFilename: "Demo.mp4",
            sourcePath: "/tmp/Demo.mp4",
            duration: 12,
            createdAt: createdAt,
            detectedLanguage: "en-US",
            transcript: section.transcriptSegments,
            slides: [section.slide],
            alignedSections: [section],
            digest: digest,
            warnings: []
        )
    }
}
