import Foundation

enum AnalysisError: Error, Equatable, LocalizedError, Sendable {
    case invalidTimeline
    case invalidMedia(String)
    case missingTool(String)
    case unsupportedOperatingSystem
    case speechPermissionDenied
    case unsupportedSpeechLocale
    case processFailed(String)
    case exportFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidTimeline:
            return "The media contains an invalid timestamp or duration."
        case .invalidMedia(let message):
            return message
        case .missingTool(let name):
            return "\(name) was not found. Run setup.command, then reopen Converter."
        case .unsupportedOperatingSystem:
            return "Local analysis requires macOS 26 or newer."
        case .speechPermissionDenied:
            return "Speech recognition permission is required for local transcription."
        case .unsupportedSpeechLocale:
            return "The current language is not supported by the local speech model."
        case .processFailed(let message), .exportFailed(let message):
            return message
        }
    }
}

enum AnalysisStage: String, Codable, CaseIterable, Sendable {
    case idle
    case validate
    case prepareAudio
    case transcribe
    case detectSlides
    case ocr
    case align
    case digest
    case export
    case complete
}

struct AnalysisProgress: Equatable, Sendable {
    let stage: AnalysisStage
    let fraction: Double
    let message: String

    init(stage: AnalysisStage, fraction: Double, message: String) {
        self.stage = stage
        self.fraction = min(max(fraction.isFinite ? fraction : 0, 0), 1)
        self.message = message
    }
}

struct TranscriptSegment: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let text: String
    let confidence: Double?
}

struct SlideFrame: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let representativeTime: Double
    let imageFilename: String?
    let perceptualHash: UInt64
    let changeScore: Double
    var ocrText: String
    var ocrConfidence: Double?
}

struct AlignedSection: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let slide: SlideFrame
    let transcriptSegments: [TranscriptSegment]
}

enum DigestGenerationMode: String, Codable, Sendable {
    case foundationModels
    case deterministic
}

struct DigestSection: Codable, Hashable, Identifiable, Sendable {
    let id: Int
    let startTime: Double
    let endTime: Double
    let title: String
    let summary: String
    let keyPoints: [String]
}

struct VideoDigest: Codable, Hashable, Sendable {
    let title: String
    let overview: String
    let keyPoints: [String]
    let sections: [DigestSection]
    let generationMode: DigestGenerationMode
}

struct AnalysisWarning: Codable, Hashable, Identifiable, Sendable {
    let code: String
    let message: String

    var id: String { code }
}

struct AnalysisResult: Codable, Sendable {
    let schemaVersion: Int
    let sourceFilename: String
    let sourcePath: String
    let duration: Double
    let createdAt: Date
    let detectedLanguage: String?
    let transcript: [TranscriptSegment]
    let slides: [SlideFrame]
    let alignedSections: [AlignedSection]
    let digest: VideoDigest
    let warnings: [AnalysisWarning]
}

struct AnalysisCompletion: Sendable {
    let exportURL: URL
    let result: AnalysisResult
}

struct MediaInfo: Equatable, Sendable {
    let duration: Double
    let hasAudio: Bool
    let hasVideo: Bool
}

struct TranscriptionOutput: Equatable, Sendable {
    let segments: [TranscriptSegment]
    let localeIdentifier: String?
}
