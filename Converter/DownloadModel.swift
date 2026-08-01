import AppKit
import Foundation

@MainActor
final class DownloadModel: ObservableObject {
    @Published var urlText = ""
    @Published var outputFolder: URL
    @Published var selectedFormat: OutputFormat = .mp3
    @Published var selectedAudioQuality: AudioQuality = .kbps320
    @Published var selectedVideoQuality: VideoQuality = .best
    @Published var allowPlaylist = true
    @Published var embedMetadata = true
    @Published var embedThumbnail = true
    @Published var statusText = "Ready"
    @Published var logText = ""
    @Published var progress = 0.0
    @Published var isRunning = false
    @Published private(set) var isCancelling = false
    @Published var isShowingAlert = false
    @Published var alertMessage = ""
    @Published private(set) var completedArtifacts: [DownloadedArtifact] = []

    private var activeProcess: Process?
    private var activeRunID: UUID?
    private var pendingDownloadedPaths: [String] = []

    init() {
        outputFolder = FileManager.default.urls(for: .downloadsDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser
    }

    func chooseOutputFolder() {
        let panel = NSOpenPanel()
        panel.title = "Choose an output folder"
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = outputFolder

        if panel.runModal() == .OK, let selected = panel.url {
            outputFolder = selected
        }
    }

    func startDownload() {
        guard !isRunning else { return }
        let cleanedURL = urlText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: cleanedURL), let scheme = url.scheme?.lowercased(), ["http", "https"].contains(scheme) else {
            showAlert("Paste a valid http or https URL.")
            return
        }

        guard let ytDLP = ToolLocator.findExecutable(named: "yt-dlp") else {
            showAlert("yt-dlp was not found. Run setup.command once, then reopen the app.")
            return
        }

        guard ToolLocator.findExecutable(named: "ffmpeg") != nil else {
            showAlert("FFmpeg was not found. Run setup.command once, then reopen the app.")
            return
        }

        logText = ""
        progress = 0
        statusText = "Starting…"
        isRunning = true
        isCancelling = false
        pendingDownloadedPaths = []
        let runID = UUID()
        activeRunID = runID

        let arguments = DownloadCommandBuilder.arguments(
            options: DownloadOptions(
                url: cleanedURL,
                outputFolder: outputFolder,
                format: selectedFormat,
                audioQuality: selectedAudioQuality,
                videoQuality: selectedVideoQuality,
                allowPlaylist: allowPlaylist,
                embedMetadata: embedMetadata,
                embedThumbnail: embedThumbnail
            )
        )

        Task {
            await runProcess(executable: ytDLP, arguments: arguments, runID: runID)
        }
    }

    func cancel() {
        guard isRunning, !isCancelling else { return }
        isCancelling = true
        activeProcess?.terminate()
        appendLog("\nCancelled by user.")
        statusText = "Cancelling…"
        progress = 0
        pendingDownloadedPaths = []
    }

    private func runProcess(executable: String, arguments: [String], runID: UUID) async {
        guard activeRunID == runID else { return }
        guard !isCancelling else {
            finishCancelledRun(runID: runID)
            return
        }
        let process = Process()
        let pipe = Pipe()
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        process.standardOutput = pipe
        process.standardError = pipe

        var environment = ProcessInfo.processInfo.environment
        let commonPaths = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
        environment["PATH"] = commonPaths.joined(separator: ":") + ":" + (environment["PATH"] ?? "")
        process.environment = environment
        activeProcess = process

        let reader = Task.detached(priority: .userInitiated) { [weak self] in
            for try await line in pipe.fileHandleForReading.bytes.lines {
                await self?.handleOutput(line, runID: runID)
            }
        }

        do {
            try process.run()
            await Task.detached(priority: .userInitiated) {
                process.waitUntilExit()
            }.value
            _ = await reader.result

            guard activeRunID == runID else { return }
            if isCancelling {
                finishCancelledRun(runID: runID)
                return
            }
            if process.terminationStatus == 0 {
                publishCompletedArtifacts()
                progress = 1
                statusText = "Complete"
                appendLog("\nFinished successfully.")
                NSSound(named: "Glass")?.play()
            } else if isRunning {
                statusText = "Failed"
                appendLog("\nProcess exited with code \(process.terminationStatus).")
                showAlert("The download did not complete. Review the activity log for details.")
            }
        } catch {
            guard activeRunID == runID else { return }
            if isCancelling {
                finishCancelledRun(runID: runID)
                return
            }
            statusText = "Failed"
            appendLog("\nUnable to launch yt-dlp: \(error.localizedDescription)")
            showAlert("Unable to launch yt-dlp: \(error.localizedDescription)")
        }

        if activeRunID == runID {
            activeProcess = nil
            activeRunID = nil
            isRunning = false
            isCancelling = false
        }
    }

    private func handleOutput(_ line: String, runID: UUID) {
        guard activeRunID == runID, !isCancelling else { return }
        if let path = DownloadOutputParser.finalPath(from: line) {
            pendingDownloadedPaths.append(path)
            appendLog("Saved: \(URL(fileURLWithPath: path).lastPathComponent)")
            return
        }

        appendLog(line)
        if let parsed = ProgressParser.percentage(from: line) {
            progress = parsed / 100.0
            statusText = "Downloading \(Int(parsed))%"
        } else if line.contains("[ExtractAudio]") {
            statusText = "Converting to MP3…"
        } else if line.contains("[Merger]") || line.contains("[VideoRemuxer]") {
            statusText = "Creating MP4…"
        } else if line.contains("[Metadata]") || line.contains("[EmbedThumbnail]") {
            statusText = "Embedding metadata…"
        }
    }

    private func appendLog(_ line: String) {
        if logText.count > 50_000 {
            logText.removeFirst(logText.count - 40_000)
        }
        logText += logText.isEmpty ? line : "\n\(line)"
    }

    private func publishCompletedArtifacts() {
        let manager = FileManager.default
        let discovered = pendingDownloadedPaths
            .map { URL(fileURLWithPath: $0).standardizedFileURL }
            .filter { manager.fileExists(atPath: $0.path) }
            .map(DownloadedArtifact.init(url:))

        for artifact in discovered.reversed()
            where !completedArtifacts.contains(where: { $0.id == artifact.id }) {
            completedArtifacts.insert(artifact, at: 0)
        }

        if discovered.isEmpty {
            appendLog("The download completed, but yt-dlp did not report a reusable local path.")
        }
        pendingDownloadedPaths = []
    }

    private func finishCancelledRun(runID: UUID) {
        guard activeRunID == runID else { return }
        activeProcess = nil
        activeRunID = nil
        isRunning = false
        isCancelling = false
        statusText = "Cancelled"
        progress = 0
        pendingDownloadedPaths = []
    }

    private func showAlert(_ message: String) {
        alertMessage = message
        isShowingAlert = true
    }
}

enum OutputFormat: String, CaseIterable, Identifiable, Sendable {
    case mp3
    case mp4

    var id: String { rawValue }
    var title: String { rawValue.uppercased() }
}

enum AudioQuality: String, CaseIterable, Identifiable, Sendable {
    case kbps128
    case kbps192
    case kbps256
    case kbps320

    var id: String { rawValue }

    var title: String {
        switch self {
        case .kbps128: return "128 kbps"
        case .kbps192: return "192 kbps"
        case .kbps256: return "256 kbps"
        case .kbps320: return "320 kbps"
        }
    }

    var ytDLPValue: String {
        switch self {
        case .kbps128: return "128K"
        case .kbps192: return "192K"
        case .kbps256: return "256K"
        case .kbps320: return "320K"
        }
    }
}

enum VideoQuality: String, CaseIterable, Identifiable, Sendable {
    case best
    case p1080
    case p720
    case p480

    var id: String { rawValue }

    var title: String {
        switch self {
        case .best: return "Best"
        case .p1080: return "1080p"
        case .p720: return "720p"
        case .p480: return "480p"
        }
    }

    var ytDLPFormat: String {
        let heightFilter: String
        switch self {
        case .best:
            heightFilter = ""
        case .p1080:
            heightFilter = "[height<=1080]"
        case .p720:
            heightFilter = "[height<=720]"
        case .p480:
            heightFilter = "[height<=480]"
        }

        return "bv*[vcodec^=avc1]\(heightFilter)+ba[acodec^=mp4a]/b[ext=mp4]\(heightFilter)/bv*\(heightFilter)+ba/b\(heightFilter)"
    }
}

enum ToolLocator {
    static func findExecutable(named name: String) -> String? {
        let candidates = [
            "/opt/homebrew/bin/\(name)",
            "/usr/local/bin/\(name)",
            "/usr/bin/\(name)"
        ]

        for candidate in candidates where FileManager.default.isExecutableFile(atPath: candidate) {
            return candidate
        }
        return nil
    }
}

enum ProgressParser {
    static func percentage(from line: String) -> Double? {
        let pattern = #"\[download\]\s+([0-9]+(?:\.[0-9]+)?)%"#
        guard let regex = try? NSRegularExpression(pattern: pattern),
              let match = regex.firstMatch(in: line, range: NSRange(line.startIndex..., in: line)),
              let range = Range(match.range(at: 1), in: line) else {
            return nil
        }
        return Double(line[range])
    }
}
