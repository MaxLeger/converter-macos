import Foundation

struct DownloadedArtifact: Identifiable, Hashable, Sendable {
    let url: URL

    var id: URL { url.standardizedFileURL }

    var hasVideo: Bool {
        Self.videoExtensions.contains(url.pathExtension.lowercased())
    }

    private static let videoExtensions: Set<String> = [
        "mp4", "m4v", "mov", "mkv", "webm", "avi"
    ]
}

struct DownloadOptions: Sendable {
    let url: String
    let outputFolder: URL
    let format: OutputFormat
    let audioQuality: AudioQuality
    let videoQuality: VideoQuality
    let allowPlaylist: Bool
    let embedMetadata: Bool
    let embedThumbnail: Bool
}

enum DownloadCommandBuilder {
    static func arguments(options: DownloadOptions) -> [String] {
        let outputTemplate = options.outputFolder
            .appendingPathComponent("%(title)s [%(id)s].%(ext)s")
            .path

        var arguments = [
            "--newline",
            "--progress",
            "--no-warnings",
            "--output", outputTemplate,
            "--print", "after_move:\(DownloadOutputParser.marker)%(filepath)s"
        ]

        switch options.format {
        case .mp3:
            arguments.append(contentsOf: [
                "--extract-audio",
                "--audio-format", "mp3",
                "--audio-quality", options.audioQuality.ytDLPValue
            ])
        case .mp4:
            arguments.append(contentsOf: [
                "--format", options.videoQuality.ytDLPFormat,
                "--merge-output-format", "mp4",
                "--remux-video", "mp4"
            ])
        }

        if !options.allowPlaylist {
            arguments.append("--no-playlist")
        }
        if options.embedMetadata {
            arguments.append("--embed-metadata")
        }
        if options.embedThumbnail {
            arguments.append(contentsOf: [
                "--embed-thumbnail", "--convert-thumbnails", "jpg"
            ])
        }

        arguments.append(options.url)
        return arguments
    }
}

enum DownloadOutputParser {
    static let marker = "__CONVERTER_FILE__"

    static func finalPath(from line: String) -> String? {
        guard line.hasPrefix(marker) else { return nil }
        let path = String(line.dropFirst(marker.count))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return path.isEmpty ? nil : path
    }
}
