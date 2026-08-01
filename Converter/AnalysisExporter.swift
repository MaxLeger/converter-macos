import Foundation

enum SRTEncoder {
    static func encode(_ segments: [TranscriptSegment]) -> String {
        segments.enumerated().map { offset, segment in
            """
            \(offset + 1)
            \(timestamp(segment.startTime)) --> \(timestamp(segment.endTime))
            \(segment.text)
            """
        }
        .joined(separator: "\n\n") + (segments.isEmpty ? "" : "\n")
    }

    static func timestamp(_ seconds: Double) -> String {
        let totalMilliseconds = Int((max(0, seconds) * 1_000).rounded())
        let milliseconds = totalMilliseconds % 1_000
        let totalSeconds = totalMilliseconds / 1_000
        let secs = totalSeconds % 60
        let totalMinutes = totalSeconds / 60
        let minutes = totalMinutes % 60
        let hours = totalMinutes / 60
        return String(
            format: "%02d:%02d:%02d,%03d",
            hours,
            minutes,
            secs,
            milliseconds
        )
    }
}

struct AnalysisManifest: Codable, Sendable {
    let schemaVersion: Int
    let sourcePath: String
    let duration: Double
    let createdAt: Date
    let generationMode: DigestGenerationMode
    let warnings: [AnalysisWarning]
    let files: [String]
}

enum AnalysisExporter {
    static func export(
        result: AnalysisResult,
        stagedSlides: [URL],
        beside sourceURL: URL,
        now: Date = Date()
    ) throws -> URL {
        try Task.checkCancellation()
        let manager = FileManager.default
        let parent = sourceURL.deletingLastPathComponent()
        let staging = parent.appendingPathComponent(
            ".converter-analysis-\(UUID().uuidString)",
            isDirectory: true
        )
        var published = false

        do {
            try manager.createDirectory(
                at: staging.appendingPathComponent("slides", isDirectory: true),
                withIntermediateDirectories: true
            )
            defer {
                if !published {
                    try? manager.removeItem(at: staging)
                }
            }

            let stagedByFilename = Dictionary(
                stagedSlides.map { ($0.lastPathComponent, $0) },
                uniquingKeysWith: { first, _ in first }
            )
            let expectedSlideFilenames = result.slides.compactMap(\.imageFilename)
            for filename in expectedSlideFilenames {
                try Task.checkCancellation()
                guard filename == URL(fileURLWithPath: filename).lastPathComponent,
                      let slide = stagedByFilename[filename],
                      manager.isReadableFile(atPath: slide.path) else {
                    throw AnalysisError.exportFailed(
                        "A representative slide image is missing: \(filename)"
                    )
                }
                let destination = staging
                    .appendingPathComponent("slides", isDirectory: true)
                    .appendingPathComponent(filename)
                if manager.fileExists(atPath: destination.path) {
                    try manager.removeItem(at: destination)
                }
                try manager.copyItem(at: slide, to: destination)
            }

            let files = [
                "manifest.json", "analysis.json", "transcript.json", "transcript.txt",
                "transcript.srt", "slides.json", "aligned.json", "notes.md"
            ] + expectedSlideFilenames.map { "slides/\($0)" }
            let manifest = AnalysisManifest(
                schemaVersion: result.schemaVersion,
                sourcePath: result.sourcePath,
                duration: result.duration,
                createdAt: result.createdAt,
                generationMode: result.digest.generationMode,
                warnings: result.warnings,
                files: files
            )

            try Task.checkCancellation()
            try writeJSON(manifest, named: "manifest.json", in: staging)
            try writeJSON(result, named: "analysis.json", in: staging)
            try writeJSON(result.transcript, named: "transcript.json", in: staging)
            try writeJSON(result.slides, named: "slides.json", in: staging)
            try writeJSON(result.alignedSections, named: "aligned.json", in: staging)
            try Task.checkCancellation()
            try transcriptText(result.transcript).write(
                to: staging.appendingPathComponent("transcript.txt"),
                atomically: true,
                encoding: .utf8
            )
            try SRTEncoder.encode(result.transcript).write(
                to: staging.appendingPathComponent("transcript.srt"),
                atomically: true,
                encoding: .utf8
            )
            try markdown(result).write(
                to: staging.appendingPathComponent("notes.md"),
                atomically: true,
                encoding: .utf8
            )

            for filename in [
                "manifest.json", "analysis.json", "transcript.json",
                "slides.json", "aligned.json"
            ] {
                let data = try Data(contentsOf: staging.appendingPathComponent(filename))
                _ = try JSONSerialization.jsonObject(with: data)
            }

            try Task.checkCancellation()
            let destination = uniqueDestination(
                parent: parent,
                sourceURL: sourceURL,
                now: now,
                manager: manager
            )
            try manager.moveItem(at: staging, to: destination)
            published = true
            return destination
        } catch is CancellationError {
            throw CancellationError()
        } catch let error as AnalysisError {
            throw error
        } catch {
            throw AnalysisError.exportFailed(
                "Unable to export the analysis: \(error.localizedDescription)"
            )
        }
    }

    private static func writeJSON<Value: Encodable>(
        _ value: Value,
        named filename: String,
        in directory: URL
    ) throws {
        let data = try JSONEncoder.converter.encode(value)
        try data.write(
            to: directory.appendingPathComponent(filename),
            options: .atomic
        )
    }

    private static func transcriptText(_ segments: [TranscriptSegment]) -> String {
        segments.map {
            "[\(displayTimestamp($0.startTime))] \($0.text)"
        }
        .joined(separator: "\n")
    }

    private static func markdown(_ result: AnalysisResult) -> String {
        var lines = [
            "# \(result.digest.title)",
            "",
            result.digest.overview,
            "",
            "## Key points",
            ""
        ]
        lines.append(contentsOf: result.digest.keyPoints.map { "- \($0)" })

        for section in result.digest.sections {
            lines.append(contentsOf: [
                "",
                "## \(section.title)",
                "",
                "*\(displayTimestamp(section.startTime))–\(displayTimestamp(section.endTime))*",
                ""
            ])
            if let image = result.slides.first(where: { $0.id == section.id })?.imageFilename {
                lines.append("![\(section.title)](slides/\(image))")
                lines.append("")
            }
            lines.append(section.summary)
            if !section.keyPoints.isEmpty {
                lines.append("")
                lines.append(contentsOf: section.keyPoints.map { "- \($0)" })
            }
        }
        return lines.joined(separator: "\n") + "\n"
    }

    private static func displayTimestamp(_ seconds: Double) -> String {
        let total = Int(max(0, seconds).rounded(.down))
        return String(format: "%02d:%02d:%02d", total / 3_600, (total / 60) % 60, total % 60)
    }

    private static func uniqueDestination(
        parent: URL,
        sourceURL: URL,
        now: Date,
        manager: FileManager
    ) -> URL {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = TimeZone(secondsFromGMT: 0)
        formatter.dateFormat = "yyyy-MM-dd HHmmss"
        let base = sourceURL.deletingPathExtension().lastPathComponent
            + " Analysis " + formatter.string(from: now)
        var candidate = parent.appendingPathComponent(base, isDirectory: true)
        var suffix = 2
        while manager.fileExists(atPath: candidate.path) {
            candidate = parent.appendingPathComponent("\(base) \(suffix)", isDirectory: true)
            suffix += 1
        }
        return candidate
    }
}

extension JSONEncoder {
    static var converter: JSONEncoder {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return encoder
    }
}

extension JSONDecoder {
    static var converter: JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
