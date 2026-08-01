import Foundation

protocol TranscriptAligning: Sendable {
    func align(
        transcript: [TranscriptSegment],
        slides: [SlideFrame],
        duration: Double
    ) async throws -> [AlignedSection]
}

struct DefaultTranscriptAlignmentService: TranscriptAligning {
    func align(
        transcript: [TranscriptSegment],
        slides: [SlideFrame],
        duration: Double
    ) async throws -> [AlignedSection] {
        try TranscriptAligner.align(
            transcript: transcript,
            slides: slides,
            duration: duration
        )
    }
}

protocol AnalysisExporting: Sendable {
    func export(
        result: AnalysisResult,
        stagedSlides: [URL],
        beside sourceURL: URL
    ) async throws -> URL
}

struct AtomicAnalysisExporter: AnalysisExporting {
    func export(
        result: AnalysisResult,
        stagedSlides: [URL],
        beside sourceURL: URL
    ) async throws -> URL {
        try AnalysisExporter.export(
            result: result,
            stagedSlides: stagedSlides,
            beside: sourceURL
        )
    }
}

protocol AnalysisRunning: Sendable {
    func run(
        source: URL,
        progress: @escaping @Sendable (AnalysisProgress) async -> Void
    ) async throws -> AnalysisCompletion

    func cancel() async
}

actor AnalysisPipeline: AnalysisRunning {
    private let inspector: any MediaInspecting
    private let audioPreparer: any AudioPreparing
    private let transcriber: (any Transcribing)?
    private let slideDetector: any SlideDetecting
    private let ocrService: any FrameOCRing
    private let alignmentService: any TranscriptAligning
    private let digestGenerator: any DigestGenerating
    private let exporter: any AnalysisExporting

    init(
        inspector: any MediaInspecting,
        audioPreparer: any AudioPreparing,
        transcriber: (any Transcribing)?,
        slideDetector: any SlideDetecting,
        ocrService: any FrameOCRing,
        alignmentService: any TranscriptAligning = DefaultTranscriptAlignmentService(),
        digestGenerator: any DigestGenerating,
        exporter: any AnalysisExporting
    ) {
        self.inspector = inspector
        self.audioPreparer = audioPreparer
        self.transcriber = transcriber
        self.slideDetector = slideDetector
        self.ocrService = ocrService
        self.alignmentService = alignmentService
        self.digestGenerator = digestGenerator
        self.exporter = exporter
    }

    @available(macOS 26.0, *)
    static func live(ffmpegPath: String) -> AnalysisPipeline {
        AnalysisPipeline(
            inspector: AVMediaInspector(),
            audioPreparer: FFmpegAudioPreparer(ffmpegPath: ffmpegPath),
            transcriber: AppleSpeechTranscriber(),
            slideDetector: AVSlideDetector(),
            ocrService: VisionFrameOCRService(),
            digestGenerator: LocalDigestGenerator(),
            exporter: AtomicAnalysisExporter()
        )
    }

    func run(
        source: URL,
        progress: @escaping @Sendable (AnalysisProgress) async -> Void = { _ in }
    ) async throws -> AnalysisCompletion {
        let relay = AnalysisProgressRelay(callback: progress)
        try Task.checkCancellation()
        await relay.report(.validate, fraction: 0.01, message: "Validating local media…")
        let info = try await inspector.inspect(source)
        await relay.report(.validate, fraction: 0.05, message: "Media is ready")

        let workDirectory = FileManager.default.temporaryDirectory
            .appendingPathComponent("ConverterAnalysis-\(UUID().uuidString)", isDirectory: true)
        let framesDirectory = workDirectory.appendingPathComponent("frames", isDirectory: true)
        try FileManager.default.createDirectory(
            at: framesDirectory,
            withIntermediateDirectories: true
        )
        defer { try? FileManager.default.removeItem(at: workDirectory) }

        var warnings: [AnalysisWarning] = []
        var transcription = TranscriptionOutput(segments: [], localeIdentifier: nil)
        if info.hasAudio {
            try Task.checkCancellation()
            await relay.report(.prepareAudio, fraction: 0.05, message: "Preparing audio…")
            let audioURL = workDirectory.appendingPathComponent("speech.wav")
            _ = try await audioPreparer.prepare(
                source: source,
                destination: audioURL
            ) { local in
                await relay.report(
                    .prepareAudio,
                    fraction: 0.05 + 0.05 * local,
                    message: "Preparing audio…"
                )
            }

            guard let transcriber else {
                throw AnalysisError.unsupportedOperatingSystem
            }
            await relay.report(.transcribe, fraction: 0.10, message: "Transcribing locally…")
            transcription = try await transcriber.transcribe(
                audioURL: audioURL,
                duration: info.duration
            ) { local in
                await relay.report(
                    .transcribe,
                    fraction: 0.10 + 0.35 * local,
                    message: "Transcribing locally…"
                )
            }
        } else {
            warnings.append(
                AnalysisWarning(
                    code: "no-audio",
                    message: "The selected media has no audio track."
                )
            )
            await relay.report(.transcribe, fraction: 0.45, message: "No audio track")
        }

        try Task.checkCancellation()
        var slides: [SlideFrame]
        if info.hasVideo {
            await relay.report(.detectSlides, fraction: 0.45, message: "Detecting visual changes…")
            slides = try await slideDetector.detect(
                videoURL: source,
                duration: info.duration,
                framesDirectory: framesDirectory
            ) { local in
                await relay.report(
                    .detectSlides,
                    fraction: 0.45 + 0.25 * local,
                    message: "Detecting visual changes…"
                )
            }
            await relay.report(.ocr, fraction: 0.70, message: "Reading representative slides…")
            slides = try await ocrService.recognize(
                slides: slides,
                in: framesDirectory
            ) { local in
                await relay.report(
                    .ocr,
                    fraction: 0.70 + 0.10 * local,
                    message: "Reading representative slides…"
                )
            }
        } else {
            warnings.append(
                AnalysisWarning(
                    code: "no-video",
                    message: "The selected media has no video track; visual analysis was skipped."
                )
            )
            slides = [try TranscriptAligner.syntheticSlide(duration: info.duration)]
            await relay.report(.ocr, fraction: 0.80, message: "Audio-only timeline ready")
        }

        try Task.checkCancellation()
        await relay.report(.align, fraction: 0.81, message: "Aligning speech and visuals…")
        let aligned = try await alignmentService.align(
            transcript: transcription.segments,
            slides: slides,
            duration: info.duration
        )

        await relay.report(.digest, fraction: 0.84, message: "Writing the digest…")
        let title = source.deletingPathExtension().lastPathComponent
        let digest = try await digestGenerator.generate(from: aligned, title: title)
        if digest.generationMode == .deterministic {
            warnings.append(
                AnalysisWarning(
                    code: "deterministic-digest",
                    message: "The on-device language model was unavailable; extractive notes were used."
                )
            )
        }
        await relay.report(.digest, fraction: 0.95, message: "Digest ready")

        let result = AnalysisResult(
            schemaVersion: 1,
            sourceFilename: source.lastPathComponent,
            sourcePath: source.path,
            duration: info.duration,
            createdAt: Date(),
            detectedLanguage: transcription.localeIdentifier,
            transcript: transcription.segments,
            slides: slides,
            alignedSections: aligned,
            digest: digest,
            warnings: warnings
        )
        let stagedSlides = slides.compactMap { slide -> URL? in
            guard let filename = slide.imageFilename else { return nil }
            return framesDirectory.appendingPathComponent(filename)
        }

        try Task.checkCancellation()
        await relay.report(.export, fraction: 0.96, message: "Exporting files…")
        let exportURL = try await exporter.export(
            result: result,
            stagedSlides: stagedSlides,
            beside: source
        )
        await relay.report(.complete, fraction: 1, message: "Analysis complete")
        return AnalysisCompletion(exportURL: exportURL, result: result)
    }

    func cancel() async {
        audioPreparer.cancel()
        transcriber?.cancel()
    }
}

private actor AnalysisProgressRelay {
    private var lastFraction = 0.0
    private let callback: @Sendable (AnalysisProgress) async -> Void

    init(callback: @escaping @Sendable (AnalysisProgress) async -> Void) {
        self.callback = callback
    }

    func report(_ stage: AnalysisStage, fraction: Double, message: String) async {
        let monotonic = max(lastFraction, min(max(fraction, 0), 1))
        lastFraction = monotonic
        await callback(
            AnalysisProgress(stage: stage, fraction: monotonic, message: message)
        )
    }
}
