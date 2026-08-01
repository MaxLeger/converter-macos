import Foundation

enum AnalysisExporter {
    static func export(
        result: AnalysisResult,
        stagedSlides: [URL],
        beside sourceURL: URL,
        now: Date = Date(),
        beforePublicationCommit: () -> Void = { }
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
            let chronologicalTranscript = result.transcript.sorted {
                if $0.startTime != $1.startTime { return $0.startTime < $1.startTime }
                if $0.endTime != $1.endTime { return $0.endTime < $1.endTime }
                return $0.id < $1.id
            }
            let transcriptIDs = chronologicalTranscript.map(\.id)
            let alignedTranscriptIDs = result.alignedSections
                .flatMap(\.transcriptSegments)
                .map(\.id)
            guard Set(transcriptIDs).count == transcriptIDs.count,
                  Set(alignedTranscriptIDs).count == alignedTranscriptIDs.count,
                  Set(transcriptIDs) == Set(alignedTranscriptIDs) else {
                throw AnalysisError.exportFailed(
                    "The aligned timeline does not contain every transcript segment exactly once."
                )
            }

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
            let expectedSlideFilenames = result.alignedSections.map(\.slide.imageFilename).compactMap { $0 }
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

            try Task.checkCancellation()
            try writeJSON(chronologicalTranscript, named: "transcript.json", in: staging)
            try writeJSON(result.alignedSections, named: "aligned.json", in: staging)

            for filename in ["transcript.json", "aligned.json"] {
                let data = try Data(contentsOf: staging.appendingPathComponent(filename))
                _ = try JSONSerialization.jsonObject(with: data)
            }

            let destination = uniqueDestination(
                parent: parent,
                sourceURL: sourceURL,
                now: now,
                manager: manager
            )
            beforePublicationCommit()
            try commitPublication(
                staging: staging,
                destination: destination,
                manager: manager
            )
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

    private static func commitPublication(
        staging: URL,
        destination: URL,
        manager: FileManager
    ) throws {
        // Cancellation wins until this check. The atomic move immediately after it is the
        // publication commit point; once it succeeds, callers must preserve the success.
        try Task.checkCancellation()
        try manager.moveItem(at: staging, to: destination)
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
