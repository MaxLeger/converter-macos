import XCTest
@testable import ConverterCore

final class DownloadCommandTests: XCTestCase {
    func testMP3ArgumentsPreserveExistingOptionsAndPrintFinalPath() {
        let options = DownloadOptions(
            url: "https://www.youtube.com/watch?v=abc",
            outputFolder: URL(fileURLWithPath: "/tmp/Media Folder"),
            format: .mp3,
            audioQuality: .kbps256,
            videoQuality: .best,
            allowPlaylist: false,
            embedMetadata: true,
            embedThumbnail: true
        )

        let arguments = DownloadCommandBuilder.arguments(options: options)

        XCTAssertTrue(arguments.contains("--extract-audio"))
        XCTAssertEqual(value(after: "--audio-format", in: arguments), "mp3")
        XCTAssertEqual(value(after: "--audio-quality", in: arguments), "256K")
        XCTAssertTrue(arguments.contains("--no-playlist"))
        XCTAssertTrue(arguments.contains("--embed-metadata"))
        XCTAssertTrue(arguments.contains("--embed-thumbnail"))
        XCTAssertEqual(
            value(after: "--print", in: arguments),
            "after_move:__CONVERTER_FILE__%(filepath)s"
        )
        XCTAssertEqual(arguments.last, options.url)
    }

    func testMP4ArgumentsPreserveQualityAndPlaylistSetting() {
        let options = DownloadOptions(
            url: "https://www.youtube.com/watch?v=xyz",
            outputFolder: URL(fileURLWithPath: "/tmp"),
            format: .mp4,
            audioQuality: .kbps320,
            videoQuality: .p720,
            allowPlaylist: true,
            embedMetadata: false,
            embedThumbnail: false
        )

        let arguments = DownloadCommandBuilder.arguments(options: options)

        XCTAssertEqual(value(after: "--format", in: arguments), VideoQuality.p720.ytDLPFormat)
        XCTAssertEqual(value(after: "--merge-output-format", in: arguments), "mp4")
        XCTAssertEqual(value(after: "--remux-video", in: arguments), "mp4")
        XCTAssertFalse(arguments.contains("--no-playlist"))
        XCTAssertFalse(arguments.contains("--embed-metadata"))
        XCTAssertFalse(arguments.contains("--embed-thumbnail"))
    }

    func testFinalPathMarkerPreservesSpaces() {
        XCTAssertEqual(
            DownloadOutputParser.finalPath(
                from: "__CONVERTER_FILE__/tmp/My Talk [abc].mp4"
            ),
            "/tmp/My Talk [abc].mp4"
        )
    }

    func testNonMarkerOutputIsIgnored() {
        XCTAssertNil(DownloadOutputParser.finalPath(from: "[download] 42.0%"))
        XCTAssertNil(DownloadOutputParser.finalPath(from: "__CONVERTER_FILE__"))
    }

    func testDownloadedArtifactClassifiesVideoAndAudio() {
        XCTAssertTrue(DownloadedArtifact(url: URL(fileURLWithPath: "/tmp/demo.mp4")).hasVideo)
        XCTAssertFalse(DownloadedArtifact(url: URL(fileURLWithPath: "/tmp/demo.mp3")).hasVideo)
    }

    private func value(after flag: String, in arguments: [String]) -> String? {
        guard let index = arguments.firstIndex(of: flag),
              arguments.indices.contains(index + 1) else {
            return nil
        }
        return arguments[index + 1]
    }
}
