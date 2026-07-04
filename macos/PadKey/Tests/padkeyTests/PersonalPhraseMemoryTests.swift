import XCTest
@testable import PadKeyDaemonCore

final class PersonalPhraseMemoryTests: XCTestCase {
    func testNormalizerRemovesFillersAndKeepsCorrectedPhrase() {
        let normalizer = PersonalPhraseNormalizer()

        let result = normalizer.normalize("um, could you please open Safari, no actually jot a note")

        XCTAssertEqual(result.normalizedText, "jot note")
        XCTAssertTrue(result.correctionApplied)
        XCTAssertEqual(result.removedTokens, ["a"])
    }

    func testWeakVoiceShortcutExpandsToCreateNote() {
        let normalizer = PersonalPhraseNormalizer()

        let suggestion = normalizer.expandWeakVoiceShortcut("uh, note")

        XCTAssertEqual(suggestion?.canonicalCommand, "create note")
        XCTAssertEqual(suggestion?.normalizedText, "note")
        XCTAssertEqual(suggestion?.reason, .weakVoiceShortcut)
    }

    func testNaturalNotePhrasesSuggestCanonicalCreateNoteCommand() {
        let normalizer = PersonalPhraseNormalizer()
        let phrases = [
            "make a note",
            "start a note",
            "open a note",
            "jot a note",
            "write this down",
            "note to self"
        ]

        let suggestions = phrases.map { normalizer.suggestCanonicalCommand(for: $0) }

        XCTAssertEqual(suggestions.map { $0?.canonicalCommand }, Array(repeating: "create note", count: phrases.count))
        XCTAssertEqual(suggestions.map { $0?.reason }, Array(repeating: .canonicalAlias, count: phrases.count))
    }

    func testMemoryRecordsPhraseObservationsAndTracksFrequencies() {
        let fixedDate = Date(timeIntervalSince1970: 1_783_000_000)
        var memory = PersonalPhraseMemory()

        let first = memory.recordPhraseObservation("um make a note", observedAt: fixedDate, source: "asr-final")
        _ = memory.recordPhraseObservation("start a note", observedAt: fixedDate)
        _ = memory.recordPhraseObservation("start a note", observedAt: fixedDate)

        XCTAssertEqual(first?.normalizedText, "make note")
        XCTAssertEqual(first?.canonicalCommand, "create note")
        XCTAssertEqual(first?.source, "asr-final")
        XCTAssertEqual(memory.phraseFrequency(for: "please start a note"), 2)
        XCTAssertEqual(memory.canonicalFrequency(for: "Create a Note"), 3)
        XCTAssertEqual(memory.observations.count, 3)
    }

    func testMemoryLearnsPersonalAliasForFutureSuggestions() {
        let fixedDate = Date(timeIntervalSince1970: 1_783_000_000)
        var memory = PersonalPhraseMemory()

        _ = memory.recordPhraseObservation(
            "spin up scratchpad",
            canonicalCommand: "create note",
            observedAt: fixedDate
        )

        let suggestion = memory.suggestCanonicalCommand(for: "um spin up scratchpad")

        XCTAssertEqual(suggestion?.canonicalCommand, "create note")
        XCTAssertEqual(suggestion?.normalizedText, "spin up scratchpad")
        XCTAssertEqual(suggestion?.reason, .learned)
        XCTAssertEqual(suggestion?.supportingObservationCount, 1)
    }

    func testBlankObservationIsIgnoredAndFrequentPhrasesAreDeterministic() {
        let fixedDate = Date(timeIntervalSince1970: 1_783_000_000)
        var memory = PersonalPhraseMemory()

        XCTAssertNil(memory.recordPhraseObservation(" um, please ", observedAt: fixedDate))

        _ = memory.recordPhraseObservation("open a note", observedAt: fixedDate)
        _ = memory.recordPhraseObservation("make a note", observedAt: fixedDate)
        _ = memory.recordPhraseObservation("make a note", observedAt: fixedDate)
        _ = memory.recordPhraseObservation("start a note", observedAt: fixedDate)
        _ = memory.recordPhraseObservation("start a note", observedAt: fixedDate)

        XCTAssertEqual(memory.mostFrequentPhrases(limit: 3), [
            PersonalPhraseFrequency(phrase: "make note", count: 2),
            PersonalPhraseFrequency(phrase: "start note", count: 2),
            PersonalPhraseFrequency(phrase: "open note", count: 1)
        ])
    }
}
