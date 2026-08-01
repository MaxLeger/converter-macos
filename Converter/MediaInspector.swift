import AVFoundation
import Foundation

protocol MediaInspecting: Sendable {
    func inspect(_ url: URL) async throws -> MediaInfo
}

protocol AudioPreparing: Sendable {
    func prepare(
        source: URL,
        destination: URL,
        progress: @escaping @Sendable (Double) async -> Void
    ) async throws -> URL

    func cancel()
}

struct AVMediaInspector: MediaInspecting {
    func inspect(_ url: URL) async throws -> MediaInfo {
        guard FileManager.default.isReadableFile(atPath: url.path) else {
            throw AnalysisError.invalidMedia(
                "The selected media file is missing or unreadable."
            )
        }

        let asset = AVURLAsset(url: url)
        let durationValue = try await asset.load(.duration)
        let duration = durationValue.seconds
        let audioTracks = try await asset.loadTracks(withMediaType: .audio)
        let videoTracks = try await asset.loadTracks(withMediaType: .video)
        guard duration.isFinite, duration > 0,
              !audioTracks.isEmpty || !videoTracks.isEmpty else {
            throw AnalysisError.invalidMedia(
                "The selected file does not contain readable audio or video."
            )
        }
        return MediaInfo(
            duration: duration,
            hasAudio: !audioTracks.isEmpty,
            hasVideo: !videoTracks.isEmpty
        )
    }
}

final class FFmpegAudioPreparer: AudioPreparing, @unchecked Sendable {
    private let ffmpegPath: String
    private let runner: CancellableProcessRunner

    init(
        ffmpegPath: String,
        runner: CancellableProcessRunner = CancellableProcessRunner()
    ) {
        self.ffmpegPath = ffmpegPath
        self.runner = runner
    }

    func prepare(
        source: URL,
        destination: URL,
        progress: @escaping @Sendable (Double) async -> Void = { _ in }
    ) async throws -> URL {
        await progress(0)
        let result = try await runner.run(
            executable: ffmpegPath,
            arguments: [
                "-hide_banner", "-loglevel", "error", "-y",
                "-i", source.path,
                "-vn", "-ac", "1", "-ar", "16000",
                "-c:a", "pcm_s16le", destination.path
            ]
        )
        guard result.terminationStatus == 0,
              FileManager.default.fileExists(atPath: destination.path) else {
            throw AnalysisError.processFailed(
                "FFmpeg could not prepare audio for transcription."
            )
        }
        await progress(1)
        return destination
    }

    func cancel() {
        runner.cancel()
    }
}
