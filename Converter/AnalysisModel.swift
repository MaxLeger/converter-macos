import AppKit
import Foundation
import UniformTypeIdentifiers

enum AnalysisState: Equatable, Sendable {
    case idle
    case ready
    case running
    case completed
    case cancelled
    case failed
}

@MainActor
final class AnalysisModel: ObservableObject {
    typealias PipelineFactory = @Sendable () throws -> any AnalysisRunning

    @Published private(set) var selectedURL: URL?
    @Published private(set) var state: AnalysisState = .idle
    @Published private(set) var stage: AnalysisStage = .idle
    @Published private(set) var statusText = "Choose a completed download or local media file."
    @Published private(set) var progress = 0.0
    @Published private(set) var logText = ""
    @Published private(set) var exportURL: URL?
    @Published private(set) var result: AnalysisResult?
    @Published var isShowingAlert = false
    @Published var alertMessage = ""

    private let pipelineFactory: PipelineFactory
    private var activePipeline: (any AnalysisRunning)?
    private var analysisTask: Task<Void, Never>?
    private var cancellationRequested = false

    init(pipelineFactory: @escaping PipelineFactory = AnalysisModel.liveFactory) {
        self.pipelineFactory = pipelineFactory
    }

    var isRunning: Bool { state == .running }
    var canRevealExport: Bool { state == .completed && exportURL != nil }
    var selectedHasVideo: Bool {
        guard let selectedURL else { return false }
        return DownloadedArtifact(url: selectedURL).hasVideo
    }

    var selectedMediaDescription: String {
        guard let selectedURL else { return "No media selected" }
        if selectedHasVideo {
            return selectedURL.lastPathComponent
        }
        return "\(selectedURL.lastPathComponent) — transcript only"
    }

    var isAnalysisSupported: Bool {
        if #available(macOS 26.0, *) { return true }
        return false
    }

    func select(_ artifact: DownloadedArtifact) {
        select(artifact.url)
    }

    func select(_ url: URL) {
        guard !isRunning else { return }
        selectedURL = url.standardizedFileURL
        state = .ready
        stage = .idle
        statusText = "Ready to analyze"
        progress = 0
        exportURL = nil
        result = nil
        logText = "Selected \(url.lastPathComponent)"
    }

    func chooseLocalMedia() {
        guard !isRunning else { return }
        let panel = NSOpenPanel()
        panel.title = "Choose media to analyze"
        panel.prompt = "Choose Media"
        panel.canChooseDirectories = false
        panel.canChooseFiles = true
        panel.allowsMultipleSelection = false
        panel.allowedContentTypes = [.movie, .audio, .mpeg4Movie, .mp3]
        if panel.runModal() == .OK, let url = panel.url {
            select(url)
        }
    }

    func start() {
        guard !isRunning, let selectedURL else { return }
        guard isAnalysisSupported else {
            showAlert("Local analysis requires macOS 26 or newer.")
            return
        }

        do {
            let pipeline = try pipelineFactory()
            activePipeline = pipeline
            cancellationRequested = false
            state = .running
            stage = .validate
            statusText = "Starting analysis…"
            progress = 0
            exportURL = nil
            result = nil
            logText = "Analyzing \(selectedURL.lastPathComponent)"

            analysisTask = Task { [weak self] in
                guard let self else { return }
                do {
                    let completion = try await pipeline.run(source: selectedURL) { [weak self] update in
                        await self?.apply(update)
                    }
                    try Task.checkCancellation()
                    self.finish(completion)
                } catch is CancellationError {
                    if !self.cancellationRequested {
                        self.finishCancelled()
                    }
                } catch {
                    self.fail(error)
                }
            }
        } catch {
            fail(error)
        }
    }

    func cancel() {
        guard isRunning else { return }
        cancellationRequested = true
        statusText = "Cancelling…"
        analysisTask?.cancel()
        let pipeline = activePipeline
        Task { [weak self] in
            await pipeline?.cancel()
            self?.finishCancelled()
        }
    }

    func revealExport() {
        guard let exportURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([exportURL])
    }

    private func apply(_ update: AnalysisProgress) {
        guard state == .running else { return }
        if update.stage != stage {
            appendLog(update.message)
        }
        stage = update.stage
        progress = max(progress, update.fraction)
        statusText = update.message
    }

    private func finish(_ completion: AnalysisCompletion) {
        activePipeline = nil
        analysisTask = nil
        state = .completed
        stage = .complete
        progress = 1
        statusText = "Analysis complete"
        exportURL = completion.exportURL
        result = completion.result
        appendLog("Exported \(completion.exportURL.lastPathComponent)")
        NSSound(named: "Glass")?.play()
    }

    private func finishCancelled() {
        activePipeline = nil
        analysisTask = nil
        state = .cancelled
        stage = .idle
        progress = 0
        statusText = "Analysis cancelled"
        appendLog("Cancelled by user.")
    }

    private func fail(_ error: Error) {
        activePipeline = nil
        analysisTask = nil
        state = .failed
        stage = .idle
        statusText = "Analysis failed"
        appendLog(error.localizedDescription)
        showAlert(error.localizedDescription)
    }

    private func appendLog(_ line: String) {
        if logText.count > 40_000 {
            logText.removeFirst(logText.count - 30_000)
        }
        logText += logText.isEmpty ? line : "\n\(line)"
    }

    private func showAlert(_ message: String) {
        alertMessage = message
        isShowingAlert = true
    }

    private static let liveFactory: PipelineFactory = {
        guard #available(macOS 26.0, *) else {
            throw AnalysisError.unsupportedOperatingSystem
        }
        guard let ffmpegPath = ToolLocator.findExecutable(named: "ffmpeg") else {
            throw AnalysisError.missingTool("FFmpeg")
        }
        return AnalysisPipeline.live(ffmpegPath: ffmpegPath)
    }
}
