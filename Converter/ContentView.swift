import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var downloadModel = DownloadModel()
    @StateObject private var analysisModel = AnalysisModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .underPageBackgroundColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    header
                    downloadSection
                    analysisSection
                    legalNote
                }
                .padding(30)
                .frame(maxWidth: 900)
                .frame(maxWidth: .infinity)
            }
        }
        .alert("Download", isPresented: $downloadModel.isShowingAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(downloadModel.alertMessage)
        }
        .alert("Local Analysis", isPresented: $analysisModel.isShowingAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(analysisModel.alertMessage)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Converter")
                .font(.system(size: 32, weight: .bold, design: .rounded))
            Text("Download first. Analyze the saved file when you are ready.")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private var downloadSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 18) {
                stepHeading(
                    number: "1",
                    title: "Download",
                    subtitle: "Your existing MP3 and MP4 conversion flow"
                )
                urlSection
                optionsSection
                downloadStatus
                downloadControls
                completedDownloads
            }
            .padding(6)
        }
    }

    private var urlSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Video or playlist URL")
                .font(.headline)
            HStack(spacing: 10) {
                TextField("Paste a YouTube URL", text: $downloadModel.urlText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15))
                    .onSubmit { downloadModel.startDownload() }

                Button("Paste") {
                    if let value = NSPasteboard.general.string(forType: .string) {
                        downloadModel.urlText = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var optionsSection: some View {
        VStack(spacing: 14) {
            HStack {
                Label("Save to", systemImage: "folder")
                    .frame(width: 95, alignment: .leading)
                Text(downloadModel.outputFolder.path)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .foregroundStyle(.secondary)
                Spacer()
                Button("Choose…") { downloadModel.chooseOutputFolder() }
            }

            Divider()

            HStack {
                Label("Format", systemImage: "square.and.arrow.down")
                    .frame(width: 95, alignment: .leading)
                Picker("Format", selection: $downloadModel.selectedFormat) {
                    ForEach(OutputFormat.allCases) { format in
                        Text(format.title).tag(format)
                    }
                }
                .labelsHidden()
                .pickerStyle(.segmented)
            }

            Divider()

            HStack {
                Label("Quality", systemImage: downloadModel.selectedFormat == .mp3 ? "waveform" : "film")
                    .frame(width: 95, alignment: .leading)

                if downloadModel.selectedFormat == .mp3 {
                    Picker("Audio quality", selection: $downloadModel.selectedAudioQuality) {
                        ForEach(AudioQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                } else {
                    Picker("Video quality", selection: $downloadModel.selectedVideoQuality) {
                        ForEach(VideoQuality.allCases) { quality in
                            Text(quality.title).tag(quality)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }
            }

            Divider()

            HStack(spacing: 24) {
                Toggle("Download playlists", isOn: $downloadModel.allowPlaylist)
                Toggle("Embed metadata", isOn: $downloadModel.embedMetadata)
                Toggle("Embed thumbnail", isOn: $downloadModel.embedThumbnail)
                Spacer()
            }
        }
        .padding(12)
        .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))
    }

    private var downloadStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(downloadModel.statusText)
                    .font(.headline)
                Spacer()
                if downloadModel.isRunning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            ProgressView(value: downloadModel.progress)
                .progressViewStyle(.linear)

            DisclosureGroup("Download activity") {
                ScrollView {
                    Text(downloadModel.logText.isEmpty ? "Ready." : downloadModel.logText)
                        .font(.system(.caption, design: .monospaced))
                        .frame(maxWidth: .infinity, alignment: .topLeading)
                        .textSelection(.enabled)
                        .padding(10)
                }
                .frame(height: 105)
                .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                .padding(.top, 6)
            }
        }
    }

    private var downloadControls: some View {
        HStack {
            Button {
                NSWorkspace.shared.open(downloadModel.outputFolder)
            } label: {
                Label("Open Folder", systemImage: "folder.fill")
            }
            .buttonStyle(.bordered)

            Spacer()

            if downloadModel.isRunning {
                Button(downloadModel.isCancelling ? "Cancelling…" : "Cancel Download", role: .destructive) {
                    downloadModel.cancel()
                }
                    .buttonStyle(.bordered)
                    .disabled(downloadModel.isCancelling)
            }

            Button {
                downloadModel.startDownload()
            } label: {
                Label(
                    downloadModel.isRunning ? "Downloading…" : "Download \(downloadModel.selectedFormat.title)",
                    systemImage: "arrow.down.circle.fill"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(downloadModel.isRunning)
        }
    }

    @ViewBuilder
    private var completedDownloads: some View {
        if !downloadModel.completedArtifacts.isEmpty {
            Divider()
            VStack(alignment: .leading, spacing: 8) {
                Text("Ready for Step 2")
                    .font(.headline)

                ForEach(Array(downloadModel.completedArtifacts.prefix(3))) { artifact in
                    HStack(spacing: 10) {
                        Image(systemName: artifact.hasVideo ? "film" : "waveform")
                            .foregroundStyle(.secondary)
                        Text(artifact.url.lastPathComponent)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Button(isSelected(artifact) ? "Selected" : "Use for Analysis") {
                            analysisModel.select(artifact)
                        }
                        .disabled(analysisModel.isRunning || isSelected(artifact))
                    }
                }
            }
        }
    }

    private var analysisSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 18) {
                stepHeading(
                    number: "2",
                    title: "Analyze",
                    subtitle: "A separate local process using the downloaded file"
                )

                HStack(spacing: 12) {
                    Image(systemName: analysisModel.selectedHasVideo ? "film.stack" : "doc.badge.plus")
                        .font(.title2)
                        .foregroundStyle(analysisModel.selectedURL == nil ? Color.secondary : Color.accentColor)
                    VStack(alignment: .leading, spacing: 3) {
                        Text(analysisModel.selectedMediaDescription)
                            .font(.headline)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Text(selectionHelpText)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button("Choose Local Media…") { analysisModel.chooseLocalMedia() }
                        .disabled(analysisModel.isRunning)
                }
                .padding(12)
                .background(.background.opacity(0.45), in: RoundedRectangle(cornerRadius: 10))

                analysisStatus
                analysisResult
                analysisControls

                if !analysisModel.isAnalysisSupported {
                    Label("Local transcription and analysis require macOS 26 or newer.", systemImage: "exclamationmark.triangle")
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
            }
            .padding(6)
        }
    }

    private var selectionHelpText: String {
        if analysisModel.selectedURL == nil {
            return "Select a completed download above, or choose any local audio/video file."
        }
        if analysisModel.selectedHasVideo {
            return "Transcript, slide changes, OCR, alignment, and combined notes"
        }
        return "Audio files produce a timestamped transcript and transcript-based notes"
    }

    private var analysisStatus: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(analysisModel.statusText)
                    .font(.headline)
                Spacer()
                if analysisModel.isRunning {
                    Text(stageName(analysisModel.stage))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    ProgressView()
                        .controlSize(.small)
                }
            }

            ProgressView(value: analysisModel.progress)
                .progressViewStyle(.linear)

            if !analysisModel.logText.isEmpty {
                DisclosureGroup("Analysis activity") {
                    ScrollView {
                        Text(analysisModel.logText)
                            .font(.system(.caption, design: .monospaced))
                            .frame(maxWidth: .infinity, alignment: .topLeading)
                            .textSelection(.enabled)
                            .padding(10)
                    }
                    .frame(height: 105)
                    .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 8))
                    .overlay(RoundedRectangle(cornerRadius: 8).stroke(.quaternary))
                    .padding(.top, 6)
                }
            }
        }
    }

    @ViewBuilder
    private var analysisResult: some View {
        if let result = analysisModel.result {
            HStack(spacing: 22) {
                Label("\(result.transcript.count) transcript segments", systemImage: "captions.bubble")
                Label("\(result.slides.count) visual sections", systemImage: "rectangle.on.rectangle")
                Label("\(result.digest.sections.count) note sections", systemImage: "doc.text")
                Spacer()
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if !result.warnings.isEmpty {
                VStack(alignment: .leading, spacing: 3) {
                    ForEach(result.warnings) { warning in
                        Label(warning.message, systemImage: "info.circle")
                    }
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private var analysisControls: some View {
        HStack {
            if analysisModel.canRevealExport {
                Button {
                    analysisModel.revealExport()
                } label: {
                    Label("Show Export", systemImage: "folder.badge.gearshape")
                }
                .buttonStyle(.bordered)
            }

            Spacer()

            if analysisModel.isRunning {
                Button("Cancel Analysis", role: .destructive) { analysisModel.cancel() }
                    .buttonStyle(.bordered)
            }

            Button {
                analysisModel.start()
            } label: {
                Label(
                    analysisModel.isRunning ? "Analyzing…" : "Analyze Selected Media",
                    systemImage: "sparkles.rectangle.stack"
                )
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(
                analysisModel.selectedURL == nil
                    || analysisModel.isRunning
                    || !analysisModel.isAnalysisSupported
            )
        }
    }

    private func stepHeading(number: String, title: String, subtitle: String) -> some View {
        HStack(spacing: 12) {
            Text(number)
                .font(.headline)
                .foregroundStyle(.white)
                .frame(width: 30, height: 30)
                .background(Color.accentColor, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.title2.bold())
                Text(subtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func isSelected(_ artifact: DownloadedArtifact) -> Bool {
        analysisModel.selectedURL?.standardizedFileURL == artifact.url.standardizedFileURL
    }

    private func stageName(_ stage: AnalysisStage) -> String {
        switch stage {
        case .idle: return "Ready"
        case .validate: return "Checking media"
        case .prepareAudio: return "Preparing audio"
        case .transcribe: return "Transcribing"
        case .detectSlides: return "Finding slide changes"
        case .ocr: return "Reading slides"
        case .align: return "Aligning timeline"
        case .digest: return "Writing notes"
        case .export: return "Exporting"
        case .complete: return "Complete"
        }
    }

    private var legalNote: some View {
        Text("Use only with media you own, public-domain media, or content you have permission to download. Downloads may be restricted by platform terms and copyright law.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
