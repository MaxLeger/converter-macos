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

    static func outOfOrderTranscriptAnalysisResult() -> AnalysisResult {
        let base = analysisResult()
        let transcript = [
            TranscriptSegment(id: 2, startTime: 9, endTime: 10, text: "Third", confidence: 0.9),
            TranscriptSegment(id: 0, startTime: 1, endTime: 2, text: "First", confidence: 0.9),
            TranscriptSegment(id: 1, startTime: 5, endTime: 6, text: "Second", confidence: 0.9)
        ]
        let aligned = AlignedSection(
            id: base.alignedSections[0].id,
            slide: base.alignedSections[0].slide,
            transcriptSegments: transcript
        )
        return AnalysisResult(
            schemaVersion: base.schemaVersion,
            sourceFilename: base.sourceFilename,
            sourcePath: base.sourcePath,
            duration: base.duration,
            createdAt: base.createdAt,
            detectedLanguage: base.detectedLanguage,
            transcript: transcript,
            slides: base.slides,
            alignedSections: [aligned],
            digest: base.digest,
            warnings: base.warnings
        )
    }

    static func incompleteAlignmentAnalysisResult() -> AnalysisResult {
        let result = outOfOrderTranscriptAnalysisResult()
        let aligned = AlignedSection(
            id: result.alignedSections[0].id,
            slide: result.alignedSections[0].slide,
            transcriptSegments: Array(result.alignedSections[0].transcriptSegments.dropLast())
        )
        return AnalysisResult(
            schemaVersion: result.schemaVersion,
            sourceFilename: result.sourceFilename,
            sourcePath: result.sourcePath,
            duration: result.duration,
            createdAt: result.createdAt,
            detectedLanguage: result.detectedLanguage,
            transcript: result.transcript,
            slides: result.slides,
            alignedSections: [aligned],
            digest: result.digest,
            warnings: result.warnings
        )
    }
}
