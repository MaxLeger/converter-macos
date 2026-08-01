import AppKit
import SwiftUI

struct ContentView: View {
    @StateObject private var model = DownloadModel()

    var body: some View {
        ZStack {
            LinearGradient(
                colors: [Color(nsColor: .windowBackgroundColor), Color(nsColor: .underPageBackgroundColor)],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
            .ignoresSafeArea()

            VStack(alignment: .leading, spacing: 22) {
                header
                urlSection
                optionsSection
                statusSection
                controls
                legalNote
            }
            .padding(30)
        }
        .alert("Link Downloader", isPresented: $model.isShowingAlert) {
            Button("OK", role: .cancel) { }
        } message: {
            Text(model.alertMessage)
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Link Downloader")
                .font(.system(size: 30, weight: .bold, design: .rounded))
            Text("Native macOS MP3 and MP4 downloader")
                .font(.headline)
                .foregroundStyle(.secondary)
        }
    }

    private var urlSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("Video or playlist URL")
                .font(.headline)
            HStack(spacing: 10) {
                TextField("Paste a YouTube URL", text: $model.urlText)
                    .textFieldStyle(.roundedBorder)
                    .font(.system(size: 15))
                    .onSubmit { model.startDownload() }

                Button("Paste") {
                    if let value = NSPasteboard.general.string(forType: .string) {
                        model.urlText = value.trimmingCharacters(in: .whitespacesAndNewlines)
                    }
                }
                .buttonStyle(.bordered)
            }
        }
    }

    private var optionsSection: some View {
        GroupBox {
            VStack(spacing: 16) {
                HStack {
                    Label("Save to", systemImage: "folder")
                        .frame(width: 95, alignment: .leading)
                    Text(model.outputFolder.path)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Choose…") { model.chooseOutputFolder() }
                }

                Divider()

                HStack {
                    Label("Format", systemImage: "square.and.arrow.down")
                        .frame(width: 95, alignment: .leading)
                    Picker("Format", selection: $model.selectedFormat) {
                        ForEach(OutputFormat.allCases) { format in
                            Text(format.title).tag(format)
                        }
                    }
                    .labelsHidden()
                    .pickerStyle(.segmented)
                }

                Divider()

                HStack {
                    Label("Quality", systemImage: model.selectedFormat == .mp3 ? "waveform" : "film")
                        .frame(width: 95, alignment: .leading)

                    if model.selectedFormat == .mp3 {
                        Picker("Audio quality", selection: $model.selectedAudioQuality) {
                            ForEach(AudioQuality.allCases) { quality in
                                Text(quality.title).tag(quality)
                            }
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    } else {
                        Picker("Video quality", selection: $model.selectedVideoQuality) {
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
                    Toggle("Download playlists", isOn: $model.allowPlaylist)
                    Toggle("Embed metadata", isOn: $model.embedMetadata)
                    Toggle("Embed thumbnail", isOn: $model.embedThumbnail)
                    Spacer()
                }
            }
            .padding(4)
        }
    }

    private var statusSection: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(model.statusText)
                    .font(.headline)
                Spacer()
                if model.isRunning {
                    ProgressView()
                        .controlSize(.small)
                }
            }

            ProgressView(value: model.progress)
                .progressViewStyle(.linear)

            ScrollView {
                Text(model.logText.isEmpty ? "Ready." : model.logText)
                    .font(.system(.caption, design: .monospaced))
                    .frame(maxWidth: .infinity, alignment: .topLeading)
                    .textSelection(.enabled)
                    .padding(10)
            }
            .frame(minHeight: 150)
            .background(.background.opacity(0.65), in: RoundedRectangle(cornerRadius: 10))
            .overlay(RoundedRectangle(cornerRadius: 10).stroke(.quaternary))
        }
    }

    private var controls: some View {
        HStack {
            Button {
                NSWorkspace.shared.open(model.outputFolder)
            } label: {
                Label("Open Folder", systemImage: "folder.fill")
            }
            .buttonStyle(.bordered)

            Spacer()

            if model.isRunning {
                Button("Cancel", role: .destructive) { model.cancel() }
                    .buttonStyle(.bordered)
            }

            Button {
                model.startDownload()
            } label: {
                Label(model.isRunning ? "Working…" : "Download \(model.selectedFormat.title)", systemImage: "arrow.down.circle.fill")
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(model.isRunning)
        }
    }

    private var legalNote: some View {
        Text("Use only with media you own, public-domain media, or content you have permission to download. Downloads may be restricted by platform terms and copyright law.")
            .font(.caption)
            .foregroundStyle(.secondary)
    }
}
