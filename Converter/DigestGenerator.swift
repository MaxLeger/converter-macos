import Foundation
import NaturalLanguage
#if canImport(FoundationModels)
import FoundationModels
#endif

protocol DigestGenerating: Sendable {
    func generate(
        from sections: [AlignedSection],
        title: String
    ) async throws -> VideoDigest
}

struct DeterministicDigestGenerator: DigestGenerating {
    func generate(
        from sections: [AlignedSection],
        title: String
    ) async throws -> VideoDigest {
        let digestSections = sections.enumerated().map { offset, section in
            makeSection(offset: offset, section: section)
        }
        let summaries = digestSections
            .map(\.summary)
            .filter { !$0.isEmpty }
        let overview = summaries.isEmpty
            ? "No spoken or visual text was available for this media."
            : summaries.prefix(4).joined(separator: " ")
        let keyPoints = unique(
            digestSections.flatMap(\.keyPoints),
            limit: 10
        )

        return VideoDigest(
            title: title,
            overview: overview,
            keyPoints: keyPoints.isEmpty ? [overview] : keyPoints,
            sections: digestSections,
            generationMode: .deterministic
        )
    }

    private func makeSection(
        offset: Int,
        section: AlignedSection
    ) -> DigestSection {
        let ocrLines = section.slide.ocrText
            .components(separatedBy: .newlines)
            .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty }
        let title = ocrLines.first ?? "Section \(offset + 1)"
        let transcript = section.transcriptSegments
            .map(\.text)
            .joined(separator: " ")
        let supportingVisualText = ocrLines.dropFirst().joined(separator: ". ")
        let combined = [transcript, supportingVisualText]
            .filter { !$0.isEmpty }
            .joined(separator: " ")
        let sentences = sentenceTokens(in: combined)
        let ranked = rank(sentences: sentences)
        let summary: String
        if sentences.isEmpty {
            summary = ocrLines.isEmpty
                ? "No speech or readable slide text was detected in this section."
                : ocrLines.joined(separator: ". ")
        } else {
            summary = sentences.prefix(2).joined(separator: " ")
        }

        return DigestSection(
            id: section.id,
            startTime: section.slide.startTime,
            endTime: section.slide.endTime,
            title: title,
            summary: summary,
            keyPoints: Array(ranked.prefix(3))
        )
    }

    private func sentenceTokens(in text: String) -> [String] {
        guard !text.isEmpty else { return [] }
        let tokenizer = NLTokenizer(unit: .sentence)
        tokenizer.string = text
        var values: [String] = []
        tokenizer.enumerateTokens(in: text.startIndex..<text.endIndex) { range, _ in
            let value = text[range].trimmingCharacters(in: .whitespacesAndNewlines)
            if !value.isEmpty {
                values.append(value)
            }
            return true
        }
        return values
    }

    private func rank(sentences: [String]) -> [String] {
        let stopWords: Set<String> = [
            "a", "an", "and", "are", "as", "at", "be", "by", "for", "from",
            "in", "is", "it", "of", "on", "or", "that", "the", "this", "to",
            "was", "we", "with"
        ]
        let tokenized = sentences.map { sentence in
            sentence.lowercased()
                .split { !$0.isLetter && !$0.isNumber }
                .map(String.init)
                .filter { $0.count > 2 && !stopWords.contains($0) }
        }
        let frequencies = tokenized.flatMap { $0 }.reduce(into: [String: Int]()) {
            $0[$1, default: 0] += 1
        }
        return sentences.indices
            .sorted { lhs, rhs in
                let left = tokenized[lhs].reduce(0) { $0 + frequencies[$1, default: 0] }
                let right = tokenized[rhs].reduce(0) { $0 + frequencies[$1, default: 0] }
                return left == right ? lhs < rhs : left > right
            }
            .map { sentences[$0] }
    }

    private func unique(_ values: [String], limit: Int) -> [String] {
        var seen = Set<String>()
        var result: [String] = []
        for value in values {
            let key = value.lowercased()
                .trimmingCharacters(in: .whitespacesAndNewlines)
            guard !key.isEmpty, seen.insert(key).inserted else { continue }
            result.append(value)
            if result.count == limit { break }
        }
        return result
    }
}

struct LocalDigestGenerator: DigestGenerating {
    func generate(
        from sections: [AlignedSection],
        title: String
    ) async throws -> VideoDigest {
        #if canImport(FoundationModels)
        if #available(macOS 26.0, *),
           SystemLanguageModel.default.availability == .available,
           let enhanced = try? await FoundationModelDigestGenerator()
                .generate(from: sections, title: title) {
            return enhanced
        }
        #endif
        return try await DeterministicDigestGenerator()
            .generate(from: sections, title: title)
    }
}

#if canImport(FoundationModels)
@available(macOS 26.0, *)
private struct FoundationModelDigestGenerator: DigestGenerating {
    func generate(
        from sections: [AlignedSection],
        title: String
    ) async throws -> VideoDigest {
        let fallback = try await DeterministicDigestGenerator()
            .generate(from: sections, title: title)
        var enhancedSections: [DigestSection] = []

        for (index, section) in sections.enumerated() {
            try Task.checkCancellation()
            let transcript = section.transcriptSegments.map(\.text).joined(separator: " ")
            let prompt = """
            Write two concise factual sentences summarizing this video section. Use only the supplied material.
            Slide text: \(String(section.slide.ocrText.prefix(4_000)))
            Transcript: \(String(transcript.prefix(8_000)))
            """
            let session = LanguageModelSession(
                instructions: "You create faithful study notes from slide text and spoken transcripts."
            )
            let response = try await session.respond(to: prompt)
            let base = fallback.sections[index]
            enhancedSections.append(
                DigestSection(
                    id: base.id,
                    startTime: base.startTime,
                    endTime: base.endTime,
                    title: base.title,
                    summary: response.content.trimmingCharacters(in: .whitespacesAndNewlines),
                    keyPoints: base.keyPoints
                )
            )
        }

        let notes = enhancedSections
            .map { "\($0.title): \($0.summary)" }
            .joined(separator: "\n")
        let finalSession = LanguageModelSession(
            instructions: "You synthesize faithful, concise video notes without adding facts."
        )
        let finalResponse = try await finalSession.respond(
            to: "Write one concise overview of these section notes:\n\(String(notes.prefix(18_000)))"
        )
        return VideoDigest(
            title: title,
            overview: finalResponse.content.trimmingCharacters(in: .whitespacesAndNewlines),
            keyPoints: fallback.keyPoints,
            sections: enhancedSections,
            generationMode: .foundationModels
        )
    }
}
#endif
