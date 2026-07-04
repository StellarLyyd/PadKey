import Foundation

public enum PersonalPhraseSuggestionReason: String, Codable, Equatable {
    case learned
    case canonicalAlias
    case weakVoiceShortcut
}

public struct PersonalPhraseNormalization: Codable, Equatable {
    public var originalText: String
    public var normalizedText: String
    public var correctionApplied: Bool
    public var removedTokens: [String]

    public init(
        originalText: String,
        normalizedText: String,
        correctionApplied: Bool,
        removedTokens: [String]
    ) {
        self.originalText = originalText
        self.normalizedText = normalizedText
        self.correctionApplied = correctionApplied
        self.removedTokens = removedTokens
    }
}

public struct PersonalPhraseSuggestion: Codable, Equatable {
    public var originalText: String
    public var normalizedText: String
    public var canonicalCommand: String
    public var reason: PersonalPhraseSuggestionReason
    public var confidence: Double
    public var supportingObservationCount: Int

    public init(
        originalText: String,
        normalizedText: String,
        canonicalCommand: String,
        reason: PersonalPhraseSuggestionReason,
        confidence: Double,
        supportingObservationCount: Int
    ) {
        self.originalText = originalText
        self.normalizedText = normalizedText
        self.canonicalCommand = canonicalCommand
        self.reason = reason
        self.confidence = confidence
        self.supportingObservationCount = supportingObservationCount
    }
}

public struct PersonalPhraseObservation: Codable, Equatable {
    public var originalText: String
    public var normalizedText: String
    public var canonicalCommand: String?
    public var observedAt: Date
    public var source: String?

    public init(
        originalText: String,
        normalizedText: String,
        canonicalCommand: String?,
        observedAt: Date,
        source: String? = nil
    ) {
        self.originalText = originalText
        self.normalizedText = normalizedText
        self.canonicalCommand = canonicalCommand
        self.observedAt = observedAt
        self.source = source
    }
}

public struct PersonalPhraseFrequency: Codable, Equatable {
    public var phrase: String
    public var count: Int

    public init(phrase: String, count: Int) {
        self.phrase = phrase
        self.count = count
    }
}

public struct PersonalPhraseNormalizer: Codable, Equatable {
    public init() {}

    public func normalize(_ text: String) -> PersonalPhraseNormalization {
        let original = text
        var tokens = Self.tokens(from: text)
        var correctionApplied = false

        if let corrected = Self.tokensAfterLastCorrection(in: tokens) {
            tokens = corrected
            correctionApplied = true
        }

        let stripped = Self.stripLeadingRequestPhrases(from: tokens)
        var removedTokens: [String] = []
        let normalizedTokens = stripped.compactMap { token -> String? in
            if Self.fillerTokens.contains(token) || Self.articleTokens.contains(token) {
                removedTokens.append(token)
                return nil
            }
            return token
        }

        return PersonalPhraseNormalization(
            originalText: original,
            normalizedText: normalizedTokens.joined(separator: " "),
            correctionApplied: correctionApplied,
            removedTokens: removedTokens
        )
    }

    public func expandWeakVoiceShortcut(_ text: String) -> PersonalPhraseSuggestion? {
        let normalization = normalize(text)
        let tokens = Self.tokens(fromNormalizedText: normalization.normalizedText)

        guard Self.weakNoteShortcuts.contains(tokens) else {
            return nil
        }

        return PersonalPhraseSuggestion(
            originalText: normalization.originalText,
            normalizedText: normalization.normalizedText,
            canonicalCommand: Self.createNoteCommand,
            reason: .weakVoiceShortcut,
            confidence: 0.66,
            supportingObservationCount: 0
        )
    }

    public func suggestCanonicalCommand(for text: String) -> PersonalPhraseSuggestion? {
        if let shortcut = expandWeakVoiceShortcut(text) {
            return shortcut
        }

        let normalization = normalize(text)
        let tokens = Self.tokens(fromNormalizedText: normalization.normalizedText)

        guard Self.isCreateNoteAlias(tokens) else {
            return nil
        }

        return PersonalPhraseSuggestion(
            originalText: normalization.originalText,
            normalizedText: normalization.normalizedText,
            canonicalCommand: Self.createNoteCommand,
            reason: .canonicalAlias,
            confidence: 0.84,
            supportingObservationCount: 0
        )
    }

    private static let createNoteCommand = "create note"

    private static let fillerTokens: Set<String> = [
        "actually",
        "basically",
        "er",
        "erm",
        "hey",
        "hmm",
        "just",
        "kindly",
        "like",
        "maybe",
        "ok",
        "okay",
        "padkey",
        "please",
        "so",
        "uh",
        "um",
        "well"
    ]

    private static let articleTokens: Set<String> = [
        "a",
        "an",
        "the"
    ]

    private static let leadingRequestPhrases: [[String]] = [
        ["hey", "padkey"],
        ["okay", "padkey"],
        ["ok", "padkey"],
        ["padkey"],
        ["could", "you"],
        ["can", "you"],
        ["would", "you"],
        ["will", "you"],
        ["i", "want", "to"],
        ["i", "need", "to"],
        ["i", "would", "like", "to"],
        ["i", "d", "like", "to"],
        ["let", "s"],
        ["let", "us"],
        ["please"]
    ]

    private static let correctionMarkers: [[String]] = [
        ["scratch", "that"],
        ["cancel", "that"],
        ["forget", "that"],
        ["never", "mind"],
        ["no", "wait"],
        ["wait", "no"],
        ["no", "actually"],
        ["i", "mean"],
        ["correction"],
        ["actually"],
        ["rather"],
        ["instead"]
    ]

    private static let noteCommandVerbs: Set<String> = [
        "capture",
        "create",
        "draft",
        "jot",
        "make",
        "new",
        "open",
        "start",
        "take",
        "write"
    ]

    private static let weakNoteShortcuts: Set<[String]> = [
        ["jot"],
        ["note"],
        ["notes"],
        ["quick", "note"],
        ["scratchpad"]
    ]

    private static func isCreateNoteAlias(_ tokens: [String]) -> Bool {
        guard !tokens.isEmpty else {
            return false
        }

        if tokens.count == 2, noteCommandVerbs.contains(tokens[0]), Self.isNoteToken(tokens[1]) {
            return true
        }

        if tokens.count == 3, noteCommandVerbs.contains(tokens[0]), tokens[1] == "new", Self.isNoteToken(tokens[2]) {
            return true
        }

        if tokens == ["jot", "this", "down"] || tokens == ["write", "this", "down"] {
            return true
        }

        if tokens == ["note", "to", "self"] || tokens == ["new", "note", "to", "self"] {
            return true
        }

        return false
    }

    private static func isNoteToken(_ token: String) -> Bool {
        token == "note" || token == "notes"
    }

    private static func stripLeadingRequestPhrases(from tokens: [String]) -> [String] {
        var result = tokens
        var stripped = true

        while stripped {
            stripped = false

            for phrase in leadingRequestPhrases where result.starts(with: phrase) {
                result.removeFirst(phrase.count)
                stripped = true
                break
            }
        }

        return result
    }

    private static func tokensAfterLastCorrection(in tokens: [String]) -> [String]? {
        var bestStart: Int?

        for index in tokens.indices {
            for marker in correctionMarkers {
                guard tokens[index...].starts(with: marker) else {
                    continue
                }

                let candidateStart = index + marker.count
                if candidateStart < tokens.count && candidateStart > (bestStart ?? 0) {
                    bestStart = candidateStart
                }
            }
        }

        guard let start = bestStart else {
            return nil
        }

        return Array(tokens[start...])
    }

    private static func tokens(from text: String) -> [String] {
        let folded = text.folding(
            options: [.caseInsensitive, .diacriticInsensitive],
            locale: Locale(identifier: "en_US_POSIX")
        ).lowercased()

        let normalizedScalars = folded.unicodeScalars.map { scalar -> Character in
            if CharacterSet.alphanumerics.contains(scalar) {
                return Character(scalar)
            }
            return " "
        }

        return String(normalizedScalars)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
    }

    private static func tokens(fromNormalizedText text: String) -> [String] {
        text.split(whereSeparator: \.isWhitespace).map(String.init)
    }
}

public struct PersonalPhraseMemory: Codable, Equatable {
    public private(set) var observations: [PersonalPhraseObservation]
    public private(set) var phraseFrequencies: [String: Int]
    public private(set) var canonicalFrequencies: [String: Int]
    public var minimumLearnedFrequency: Int
    public var maximumObservationCount: Int

    private var learnedCanonicalFrequencies: [String: [String: Int]]

    public init(
        observations: [PersonalPhraseObservation] = [],
        phraseFrequencies: [String: Int] = [:],
        canonicalFrequencies: [String: Int] = [:],
        minimumLearnedFrequency: Int = 1,
        maximumObservationCount: Int = 200
    ) {
        self.observations = []
        self.phraseFrequencies = phraseFrequencies
        self.canonicalFrequencies = canonicalFrequencies
        self.minimumLearnedFrequency = max(1, minimumLearnedFrequency)
        self.maximumObservationCount = max(1, maximumObservationCount)
        self.learnedCanonicalFrequencies = [:]

        for observation in observations {
            recordExistingObservation(observation)
        }
    }

    public mutating func recordPhraseObservation(
        _ text: String,
        canonicalCommand explicitCanonicalCommand: String? = nil,
        observedAt: Date = Date(),
        source: String? = nil
    ) -> PersonalPhraseObservation? {
        let normalizer = PersonalPhraseNormalizer()
        let normalization = normalizer.normalize(text)

        guard !normalization.normalizedText.isEmpty else {
            return nil
        }

        let canonicalCommand = normalizedCanonicalCommand(from: explicitCanonicalCommand)
            ?? normalizer.suggestCanonicalCommand(for: text)?.canonicalCommand

        let observation = PersonalPhraseObservation(
            originalText: text,
            normalizedText: normalization.normalizedText,
            canonicalCommand: canonicalCommand,
            observedAt: observedAt,
            source: source
        )

        recordExistingObservation(observation)
        return observation
    }

    public func phraseFrequency(for text: String) -> Int {
        let normalizedText = PersonalPhraseNormalizer().normalize(text).normalizedText
        return phraseFrequencies[normalizedText, default: 0]
    }

    public func canonicalFrequency(for commandText: String) -> Int {
        guard let command = normalizedCanonicalCommand(from: commandText) else {
            return 0
        }

        return canonicalFrequencies[command, default: 0]
    }

    public func mostFrequentPhrases(limit: Int? = nil) -> [PersonalPhraseFrequency] {
        let frequencies = phraseFrequencies
            .map { PersonalPhraseFrequency(phrase: $0.key, count: $0.value) }
            .sorted { lhs, rhs in
                if lhs.count != rhs.count {
                    return lhs.count > rhs.count
                }
                return lhs.phrase < rhs.phrase
            }

        guard let limit else {
            return frequencies
        }

        return Array(frequencies.prefix(max(0, limit)))
    }

    public func suggestCanonicalCommand(for text: String) -> PersonalPhraseSuggestion? {
        let normalizer = PersonalPhraseNormalizer()
        let normalization = normalizer.normalize(text)

        if let learned = learnedSuggestion(for: normalization) {
            return learned
        }

        return normalizer.suggestCanonicalCommand(for: text)
    }

    private mutating func recordExistingObservation(_ observation: PersonalPhraseObservation) {
        observations.append(observation)

        if observations.count > maximumObservationCount {
            observations.removeFirst(observations.count - maximumObservationCount)
        }

        phraseFrequencies[observation.normalizedText, default: 0] += 1

        guard let canonicalCommand = observation.canonicalCommand else {
            return
        }

        canonicalFrequencies[canonicalCommand, default: 0] += 1
        learnedCanonicalFrequencies[observation.normalizedText, default: [:]][canonicalCommand, default: 0] += 1
    }

    private func learnedSuggestion(for normalization: PersonalPhraseNormalization) -> PersonalPhraseSuggestion? {
        guard let frequencies = learnedCanonicalFrequencies[normalization.normalizedText] else {
            return nil
        }

        guard let best = frequencies.sorted(by: { lhs, rhs in
            if lhs.value != rhs.value {
                return lhs.value > rhs.value
            }
            return lhs.key < rhs.key
        }).first else {
            return nil
        }

        guard best.value >= minimumLearnedFrequency else {
            return nil
        }

        let total = frequencies.values.reduce(0, +)
        let share = total > 0 ? Double(best.value) / Double(total) : 0

        return PersonalPhraseSuggestion(
            originalText: normalization.originalText,
            normalizedText: normalization.normalizedText,
            canonicalCommand: best.key,
            reason: .learned,
            confidence: min(0.99, 0.55 + (share * 0.4)),
            supportingObservationCount: best.value
        )
    }

    private func normalizedCanonicalCommand(from text: String?) -> String? {
        guard let text else {
            return nil
        }

        let normalized = PersonalPhraseNormalizer().normalize(text).normalizedText
        return normalized.isEmpty ? nil : normalized
    }
}
