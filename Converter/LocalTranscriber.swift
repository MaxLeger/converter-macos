import AVFoundation
import Foundation
import Speech

protocol Transcribing: Sendable {
    func transcribe(
        audioURL: URL,
        duration: Double,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> TranscriptionOutput

    func cancel()
}

@available(macOS 26.0, *)
final class AppleSpeechTranscriber: Transcribing, @unchecked Sendable {
    private let state = SpeechAnalyzerState()
    private let requestedLocale: Locale

    init(locale: Locale = .current) {
        requestedLocale = locale
    }

    func transcribe(
        audioURL: URL,
        duration: Double,
        progress: @escaping @Sendable (Double) async -> Void = { _ in }
    ) async throws -> TranscriptionOutput {
        try await withTaskCancellationHandler {
            let authorization = await speechAuthorization()
            guard authorization == .authorized else {
                throw AnalysisError.speechPermissionDenied
            }
            guard let locale = await SpeechTranscriber.supportedLocale(
                equivalentTo: requestedLocale
            ) else {
                throw AnalysisError.unsupportedSpeechLocale
            }

            let transcriber = SpeechTranscriber(
                locale: locale,
                preset: .timeIndexedTranscriptionWithAlternatives
            )
            if let installation = try await AssetInventory
                .assetInstallationRequest(supporting: [transcriber]) {
                await progress(0.03)
                try await installation.downloadAndInstall()
            }
            await progress(0.08)

            let audioFile = try AVAudioFile(forReading: audioURL)
            let analyzer = SpeechAnalyzer(modules: [transcriber])
            state.set(analyzer)
            let collector = Task { () throws -> [TranscriptSegment] in
                var raw: [TranscriptSegment] = []
                for try await result in transcriber.results {
                    try Task.checkCancellation()
                    guard result.isFinal else { continue }
                    let start = result.range.start.seconds
                    let end = result.range.end.seconds
                    let text = String(result.text.characters)
                        .trimmingCharacters(in: .whitespacesAndNewlines)
                    guard !text.isEmpty,
                          start.isFinite,
                          end.isFinite else { continue }
                    raw.append(
                        TranscriptSegment(
                            id: raw.count,
                            startTime: max(0, start),
                            endTime: min(max(start, end), duration),
                            text: text,
                            confidence: nil
                        )
                    )
                    if duration > 0 {
                        await progress(min(0.96, 0.08 + 0.88 * end / duration))
                    }
                }
                return raw
            }

            do {
                let lastTime = try await analyzer.analyzeSequence(from: audioFile)
                if let lastTime {
                    try await analyzer.finalizeAndFinish(through: lastTime)
                } else {
                    await analyzer.cancelAndFinishNow()
                }
                let segments = try await collector.value
                state.clear(analyzer)
                await progress(1)
                return TranscriptionOutput(
                    segments: normalize(segments, duration: duration),
                    localeIdentifier: locale.identifier
                )
            } catch {
                collector.cancel()
                await analyzer.cancelAndFinishNow()
                state.clear(analyzer)
                if Task.isCancelled || error is CancellationError {
                    throw CancellationError()
                }
                throw AnalysisError.processFailed(
                    "Local transcription failed: \(error.localizedDescription)"
                )
            }
        } onCancel: {
            self.cancel()
        }
    }

    func cancel() {
        guard let analyzer = state.current() else { return }
        Task {
            await analyzer.cancelAndFinishNow()
        }
    }

    private func speechAuthorization() async -> SFSpeechRecognizerAuthorizationStatus {
        let current = SFSpeechRecognizer.authorizationStatus()
        guard current == .notDetermined else { return current }
        return await withCheckedContinuation { continuation in
            SFSpeechRecognizer.requestAuthorization { status in
                continuation.resume(returning: status)
            }
        }
    }

    private func normalize(
        _ segments: [TranscriptSegment],
        duration: Double
    ) -> [TranscriptSegment] {
        let sorted = segments
            .filter { !$0.text.isEmpty && $0.startTime.isFinite && $0.endTime.isFinite }
            .sorted { $0.startTime < $1.startTime }
        var seen = Set<String>()
        var merged: [TranscriptSegment] = []

        for value in sorted {
            let key = "\(Int((value.startTime * 100).rounded()))|\(value.text.lowercased())"
            guard seen.insert(key).inserted else { continue }

            let clamped = TranscriptSegment(
                id: value.id,
                startTime: min(max(0, value.startTime), duration),
                endTime: min(max(value.startTime, value.endTime), duration),
                text: value.text,
                confidence: value.confidence
            )
            if let previous = merged.last,
               clamped.startTime - previous.endTime <= 0.8,
               clamped.endTime - previous.startTime <= 18,
               !previous.text.hasSuffix("."),
               !previous.text.hasSuffix("?"),
               !previous.text.hasSuffix("!") {
                merged[merged.count - 1] = TranscriptSegment(
                    id: previous.id,
                    startTime: previous.startTime,
                    endTime: clamped.endTime,
                    text: previous.text + " " + clamped.text,
                    confidence: mean(previous.confidence, clamped.confidence)
                )
            } else {
                merged.append(clamped)
            }
        }

        return merged.enumerated().map { index, segment in
            TranscriptSegment(
                id: index,
                startTime: segment.startTime,
                endTime: segment.endTime,
                text: segment.text,
                confidence: segment.confidence
            )
        }
    }

    private func mean(_ lhs: Double?, _ rhs: Double?) -> Double? {
        switch (lhs, rhs) {
        case let (left?, right?): return (left + right) / 2
        case let (left?, nil): return left
        case let (nil, right?): return right
        case (nil, nil): return nil
        }
    }
}

@available(macOS 26.0, *)
private final class SpeechAnalyzerState: @unchecked Sendable {
    private let lock = NSLock()
    private var analyzer: SpeechAnalyzer?

    func set(_ analyzer: SpeechAnalyzer) {
        lock.lock()
        self.analyzer = analyzer
        lock.unlock()
    }

    func clear(_ analyzer: SpeechAnalyzer) {
        lock.lock()
        if self.analyzer === analyzer {
            self.analyzer = nil
        }
        lock.unlock()
    }

    func current() -> SpeechAnalyzer? {
        lock.lock()
        let current = analyzer
        lock.unlock()
        return current
    }
}
