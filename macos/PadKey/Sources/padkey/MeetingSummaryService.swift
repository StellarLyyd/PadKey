import Foundation

struct MeetingSummary: Codable, Equatable {
    var title: String
    var overview: String
    var decisions: [String]
    var actionItems: [String]
    var openQuestions: [String]
}

struct MeetingSummaryResult {
    var summary: MeetingSummary
    var provider: String
    var fallbackReason: String?
}

enum MeetingSummaryError: LocalizedError {
    case emptyTranscript

    var errorDescription: String? {
        switch self {
        case .emptyTranscript:
            return "There is no meeting transcript to summarize yet."
        }
    }
}

final class MeetingSummaryService {
    private struct ModelPayload: Decodable {
        var title: String?
        var overview: String?
        var decisions: [String]?
        var actionItems: [String]?
        var openQuestions: [String]?
    }

    private let localModel: LocalModelClient

    init(localModel: LocalModelClient = LocalModelClient()) {
        self.localModel = localModel
    }

    func summarize(
        transcript: String,
        voiceContext: String,
        completion: @escaping (Result<MeetingSummaryResult, Error>) -> Void
    ) {
        let cleaned = Self.normalizedTranscript(transcript)
        guard !cleaned.isEmpty else {
            completion(.failure(MeetingSummaryError.emptyTranscript))
            return
        }

        let fallback = Self.deterministicSummary(from: cleaned)
        localModel.chat(
            system: Self.systemPrompt,
            user: Self.userPrompt(transcript: cleaned, voiceContext: voiceContext),
            requireJSON: true,
            temperature: 0.1
        ) { result in
            switch result {
            case .success(let response):
                if let summary = Self.parseSummary(response, fallback: fallback) {
                    completion(.success(MeetingSummaryResult(
                        summary: summary,
                        provider: "Local Ollama",
                        fallbackReason: nil
                    )))
                } else {
                    completion(.success(MeetingSummaryResult(
                        summary: fallback,
                        provider: "Local heuristic",
                        fallbackReason: "Local model returned an unreadable summary."
                    )))
                }
            case .failure(let error):
                completion(.success(MeetingSummaryResult(
                    summary: fallback,
                    provider: "Local heuristic",
                    fallbackReason: error.localizedDescription
                )))
            }
        }
    }

    static func deterministicSummary(from transcript: String) -> MeetingSummary {
        let cleaned = normalizedTranscript(transcript)
        let sentences = splitSentences(cleaned)
        let meaningful = sentences.filter { wordCount($0) >= 3 }
        let overviewSentences = Array(meaningful.prefix(2))
        let overview = overviewSentences.isEmpty
            ? cleaned
            : overviewSentences.joined(separator: " ")

        let decisions = uniqueItems(from: meaningful.filter { containsAny($0, needles: decisionNeedles) })
        let actionItems = uniqueItems(from: meaningful.filter { containsAny($0, needles: actionNeedles) })
        let openQuestions = uniqueItems(from: meaningful.filter { sentence in
            sentence.contains("?") || containsAny(sentence, needles: questionNeedles)
        })

        return MeetingSummary(
            title: title(from: meaningful.first ?? cleaned),
            overview: clipped(overview, maxCharacters: 520),
            decisions: Array(decisions.prefix(6)),
            actionItems: Array(actionItems.prefix(8)),
            openQuestions: Array(openQuestions.prefix(6))
        )
    }

    private static let systemPrompt = """
    You are PadKey's private local meeting note engine. Summarize dictated meeting transcripts into compact, useful notes.
    Return strict JSON only with keys: title, overview, decisions, actionItems, openQuestions.
    Preserve names, product terms, and concrete next steps. Do not invent facts.
    """

    private static func userPrompt(transcript: String, voiceContext: String) -> String {
        let clippedTranscript = clipped(transcript, maxCharacters: 12_000)
        let context = voiceContext.trimmingCharacters(in: .whitespacesAndNewlines)
        return """
        Voice/profile context:
        \(context.isEmpty ? "None." : context)

        Transcript:
        \(clippedTranscript)
        """
    }

    private static func parseSummary(_ response: String, fallback: MeetingSummary) -> MeetingSummary? {
        let trimmed = response.trimmingCharacters(in: .whitespacesAndNewlines)
        let jsonString = extractJSONObject(from: trimmed) ?? trimmed
        guard let data = jsonString.data(using: .utf8),
              let payload = try? JSONDecoder().decode(ModelPayload.self, from: data)
        else {
            return nil
        }

        let title = normalizedLine(payload.title ?? fallback.title)
        let overview = normalizedLine(payload.overview ?? fallback.overview)
        return MeetingSummary(
            title: title.isEmpty ? fallback.title : title,
            overview: overview.isEmpty ? fallback.overview : overview,
            decisions: normalizedItems(payload.decisions ?? fallback.decisions),
            actionItems: normalizedItems(payload.actionItems ?? fallback.actionItems),
            openQuestions: normalizedItems(payload.openQuestions ?? fallback.openQuestions)
        )
    }

    private static func extractJSONObject(from text: String) -> String? {
        guard let start = text.firstIndex(of: "{"), let end = text.lastIndex(of: "}"), start <= end else { return nil }
        return String(text[start...end])
    }

    private static func splitSentences(_ text: String) -> [String] {
        let pattern = #"[^.!?\n]+[.!?]?"#
        guard let regex = try? NSRegularExpression(pattern: pattern) else { return [text] }
        let range = NSRange(text.startIndex..<text.endIndex, in: text)
        return regex.matches(in: text, range: range)
            .compactMap { Range($0.range, in: text).map { String(text[$0]) } }
            .map(normalizedLine)
            .filter { !$0.isEmpty }
    }

    private static func title(from sentence: String) -> String {
        let words = sentence
            .split { $0.isWhitespace || $0.isNewline }
            .map(String.init)
            .prefix(8)
            .joined(separator: " ")
        let trimmed = words.trimmingCharacters(in: CharacterSet(charactersIn: ".?!,;: "))
        guard !trimmed.isEmpty else { return "Meeting notes" }
        return trimmed.count > 72 ? "\(trimmed.prefix(72))" : trimmed
    }

    private static func normalizedTranscript(_ transcript: String) -> String {
        normalizedLine(transcript.replacingOccurrences(of: "\n+", with: "\n", options: .regularExpression))
    }

    private static func normalizedLine(_ text: String) -> String {
        text
            .replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedItems(_ items: [String]) -> [String] {
        uniqueItems(from: items.map(normalizedLine).filter { !$0.isEmpty })
    }

    private static func uniqueItems(from items: [String]) -> [String] {
        var seen: Set<String> = []
        var output: [String] = []
        for item in items {
            let normalized = normalizedLine(item)
            let key = normalized.lowercased()
            guard !normalized.isEmpty, !seen.contains(key) else { continue }
            seen.insert(key)
            output.append(clipped(normalized, maxCharacters: 220))
        }
        return output
    }

    private static func containsAny(_ sentence: String, needles: [String]) -> Bool {
        let lower = sentence.lowercased()
        return needles.contains { lower.contains($0) }
    }

    private static func clipped(_ text: String, maxCharacters: Int) -> String {
        guard text.count > maxCharacters else { return text }
        return "\(text.prefix(maxCharacters))."
    }

    private static func wordCount(_ text: String) -> Int {
        text.split { $0.isWhitespace || $0.isNewline }.count
    }

    private static let decisionNeedles = [
        "decided", "decision", "agreed", "approved", "settled", "chose", "confirmed", "we are going with"
    ]

    private static let actionNeedles = [
        "action", "todo", "to do", "follow up", "next step", "need to", "needs to", "will", "i'll", "we'll",
        "send", "ship", "implement", "fix", "review", "schedule", "create", "update", "push"
    ]

    private static let questionNeedles = [
        "question", "unclear", "blocked", "do we", "should we", "can we", "could we", "what about", "how do"
    ]
}
