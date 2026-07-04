import XCTest
@testable import padkey

final class PipelineDiagnosticsTests: XCTestCase {
    func testTranscriptQualityRetriesEmptyOrRepeatedText() {
        XCTAssertTrue(TranscriptQuality.shouldRetryWithRobustASR("", duration: 3))
        XCTAssertTrue(TranscriptQuality.shouldRetryWithRobustASR("hello hello hello hello hello hello", duration: 5))
        XCTAssertFalse(TranscriptQuality.shouldRetryWithRobustASR("This is a clear dictated sentence with enough signal.", duration: 5))
    }

    func testPipelineSettingsDefaultsToAutoRobustWithRetry() {
        let settings = PipelineSettings(
            recognitionEngine: nil,
            sessionTimeoutSeconds: 999,
            autoPolishAfterDictation: false,
            commandModeEnabled: true,
            copyFallbackEnabled: true,
            keepRawHistory: true,
            robustRetryEnabled: nil,
            robustRetryMinDurationSeconds: nil,
            agentFallbackEnabled: nil,
            accessMode: nil
        ).normalized()

        XCTAssertEqual(settings.effectiveRecognitionEngine, .autoRobust)
        XCTAssertTrue(settings.effectiveRobustRetryEnabled)
        XCTAssertTrue(settings.effectiveAgentFallbackEnabled)
        XCTAssertEqual(settings.effectiveAccessMode, .approveForMe)
        XCTAssertEqual(settings.sessionTimeoutSeconds, PipelineSettings.defaults.sessionTimeoutSeconds)
    }

    func testPolishPromptIncludesTargetContextAndVoiceProfile() {
        let prompt = PolishPromptBuilder.prompt(
            input: "um send this tomorrow",
            instruction: "Polish without changing meaning.",
            voiceContext: "Preferred spellings: PadKey.",
            context: PolishContext(targetAppName: "Slack", targetBundleID: "com.tinyspeck.slackmacgap")
        )

        XCTAssertTrue(prompt.contains("Slack"))
        XCTAssertTrue(prompt.contains("chat"))
        XCTAssertTrue(prompt.contains("Preferred spellings: PadKey."))
        XCTAssertTrue(prompt.contains("um send this tomorrow"))
    }

    func testMegaASRCleansDiagnosticLines() {
        let output = """
        crispasr system info
        loading model
        qwen3_asr: loaded mega-asr-1.7b-q4_k.gguf
        ggml_metal_init: allocating
        crispasr: audio: 91307 samples
        language EnglishThis is the transcript.
        whisper_model_load: loading model
        crisp_audio: loaded dialect=qwen_omni
        ggml_metal_free: deallocating
        warning: ignored
        It continues here.
        """

        XCTAssertEqual(MegaASRTranscriber.cleanedTranscript(output), "This is the transcript. It continues here.")
    }

    func testTextCleanupCourseCorrectionBasics() {
        XCTAssertEqual(TextCleanup.clean("um hello comma new line bullet point ship it"), "Hello,\n- ship it")
    }

    func testTextCleanupHandlesSpokenPunctuationAndGrammar() {
        XCTAssertEqual(
            TextCleanup.clean("like i need open quote PadKey close quote comma new line what do i test question mark"),
            "I need \"PadKey\",\nWhat do I test?"
        )
        XCTAssertEqual(
            TextCleanup.clean("uh send this to chukwudi at sign example dot com"),
            "Send this to chukwudi@example.com"
        )
    }

    func testLearnedPhraseMemoryCountsRepeatedUserPhrases() {
        let start = Date(timeIntervalSince1970: 1_000)
        let first = PadKeyStore.updatedLearnedPhrases(
            existing: [],
            text: "Open Safari",
            now: start
        )
        let second = PadKeyStore.updatedLearnedPhrases(
            existing: first,
            text: "open safari",
            now: start.addingTimeInterval(60)
        )

        XCTAssertEqual(second.first?.phrase, "open safari")
        XCTAssertEqual(second.first?.count, 2)
        XCTAssertEqual(second.first?.firstSeenAt, start)
        XCTAssertEqual(second.first?.lastSeenAt, start.addingTimeInterval(60))
    }

    func testLearnedPhraseMemoryKeepsUsefulCommandPhrasesButIgnoresTinyGreetings() {
        let candidates = PadKeyStore.learnedPhraseCandidates(
            from: "Open two windows of Chrome and put YouTube on the left"
        )
        let ignored = PadKeyStore.learnedPhraseCandidates(from: "hello")

        XCTAssertTrue(candidates.contains { $0.localizedCaseInsensitiveContains("Open two windows of Chrome") })
        XCTAssertTrue(ignored.isEmpty)
    }

    func testLiveCaptionFormatterBatchesReadableChunks() {
        let text = "This is a quiet caption that should be readable by an audience. It should move into another batch when the sentence finishes."
        let batches = LiveCaptionFormatter.batches(from: text, wordsPerBatch: 10, maxBatches: 4)

        XCTAssertGreaterThanOrEqual(batches.count, 2)
        XCTAssertEqual(batches.first, "This is a quiet caption that should be readable by an audience.")
        XCTAssertEqual(LiveCaptionFormatter.audienceText(from: text), "It should move into another batch when the sentence finishes.")
    }

    func testMeetingSummaryExtractsUsefulFallbackNotes() {
        let transcript = """
        We agreed to use the local capture path for the meeting notes feature.
        Chukwudi will review the new Meeting Notes tab tomorrow.
        The next step is to push the build after tests pass.
        Should we add speaker diarization after system audio capture works?
        """

        let summary = MeetingSummaryService.deterministicSummary(from: transcript)

        XCTAssertTrue(summary.title.contains("We agreed"))
        XCTAssertTrue(summary.overview.contains("local capture path"))
        XCTAssertTrue(summary.decisions.contains { $0.localizedCaseInsensitiveContains("agreed") })
        XCTAssertTrue(summary.actionItems.contains { $0.localizedCaseInsensitiveContains("review") })
        XCTAssertTrue(summary.actionItems.contains { $0.localizedCaseInsensitiveContains("push") })
        XCTAssertTrue(summary.openQuestions.contains { $0.localizedCaseInsensitiveContains("speaker diarization") })
    }

    func testMeetingSummaryNormalizesDuplicateItems() {
        let transcript = "We decided to ship PadKey meeting notes. We decided to ship PadKey meeting notes. Can we add Zoom audio next?"
        let summary = MeetingSummaryService.deterministicSummary(from: transcript)

        XCTAssertEqual(summary.decisions.count, 1)
        XCTAssertEqual(summary.openQuestions.count, 1)
    }

    func testVoiceProfileExportIncludesManifestAndAudio() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("padkey-voice-export-test-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let audioURL = tempRoot.appendingPathComponent("sample.wav")
        try Data([0x52, 0x49, 0x46, 0x46]).write(to: audioURL)
        let sample = VoiceSyncSample(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_234),
            prompt: "PadKey should understand me when I speak softly and naturally.",
            transcript: "PadKey should understand me when I speak softly and naturally.",
            wordCount: 9,
            duration: 3.2,
            audioPath: audioURL.path
        )
        let output = tempRoot.appendingPathComponent("profile", isDirectory: true)

        let manifest = try VoiceProfileExportService.exportDirectory(
            samples: [sample],
            dictionary: [DictionaryEntry(id: UUID(), phrase: "PadKey", replacement: nil, createdAt: Date())],
            learnedPhrases: [LearnedPhrase(id: UUID(), phrase: "open safari", count: 2, firstSeenAt: Date(), lastSeenAt: Date())],
            constantPhrases: [sample.prompt],
            outputDirectory: output,
            exportedAt: Date(timeIntervalSince1970: 2_000)
        )

        XCTAssertEqual(manifest.samples.count, 1)
        XCTAssertEqual(manifest.samples.first?.audioFileName, "audio/\(sample.id.uuidString).wav")
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.appendingPathComponent("voice-profile.json").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: output.appendingPathComponent("audio/\(sample.id.uuidString).wav").path))
        XCTAssertEqual(manifest.dictionary.first?.phrase, "PadKey")
        XCTAssertEqual(manifest.learnedPhrases.first?.count, 2)
    }
}
