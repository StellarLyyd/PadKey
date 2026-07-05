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

    func testLocalModelRejectsThinkingOnlyOllamaResponse() {
        let data = """
        {"message":{"role":"assistant","content":"","thinking":"I should answer now."},"done":true,"done_reason":"length"}
        """.data(using: .utf8)!

        XCTAssertThrowsError(try LocalModelClient.extractAssistantContent(from: data))
    }

    func testLocalModelExtractsAssistantContentAndStripsThinkBlocks() throws {
        let data = """
        {"message":{"role":"assistant","content":"<think>hidden reasoning</think>Yes, I am working."},"done":true,"done_reason":"stop"}
        """.data(using: .utf8)!

        XCTAssertEqual(
            try LocalModelClient.extractAssistantContent(from: data),
            "Yes, I am working."
        )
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

    func testVoiceClonePreviewBuildsQuotedBackendCommand() {
        let command = VoiceClonePreviewService.buildCommand(
            template: "clone --text {textFile} --ref {reference} --refs {referencesJson} --out {output}",
            textFile: URL(fileURLWithPath: "/tmp/PadKey Text.txt"),
            reference: URL(fileURLWithPath: "/tmp/ref's voice.wav"),
            referencesJSON: URL(fileURLWithPath: "/tmp/references.json"),
            output: URL(fileURLWithPath: "/tmp/out.wav")
        )

        XCTAssertTrue(command.contains("--text '/tmp/PadKey Text.txt'"))
        XCTAssertTrue(command.contains("--ref '/tmp/ref'\\''s voice.wav'"))
        XCTAssertTrue(command.contains("--refs '/tmp/references.json'"))
        XCTAssertTrue(command.contains("--out '/tmp/out.wav'"))
    }

    func testVoiceClonePreviewReportsMissingBackendAfterReferencesAreReady() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("padkey-voice-preview-missing-backend-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let audioURL = tempRoot.appendingPathComponent("sample.wav")
        try Data([0x52, 0x49, 0x46, 0x46]).write(to: audioURL)
        let reference = VoiceCloneReferenceSample(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_234),
            source: "Voice Setup",
            prompt: "PadKey should understand me when I speak softly and naturally.",
            transcript: "PadKey should understand me when I speak softly and naturally.",
            duration: 3.2,
            audioURL: audioURL
        )

        XCTAssertThrowsError(try VoiceClonePreviewService.synthesizePreview(
            text: VoiceClonePreviewService.defaultPreviewParagraph,
            references: [reference],
            environment: ["PADKEY_DISABLE_VOICE_CLONE_AUTO_DISCOVERY": "1"],
            outputDirectory: tempRoot.appendingPathComponent("preview", isDirectory: true)
        )) { error in
            XCTAssertEqual(error as? VoiceClonePreviewError, .backendNotConfigured(referenceCount: 1))
        }
    }

    func testVoiceClonePreviewDiscoversBundledHelper() {
        let command = VoiceClonePreviewService.commandTemplate(environment: [:])

        XCTAssertNotNil(command)
        XCTAssertTrue(command?.contains("padkey-voice-clone") == true)
    }

    func testVoiceClonePreviewRunsLocalBackendCommandAndCreatesPreviewAudio() throws {
        let tempRoot = FileManager.default.temporaryDirectory
            .appendingPathComponent("padkey-voice-preview-command-\(UUID().uuidString)", isDirectory: true)
        defer { try? FileManager.default.removeItem(at: tempRoot) }
        try FileManager.default.createDirectory(at: tempRoot, withIntermediateDirectories: true)

        let audioURL = tempRoot.appendingPathComponent("sample.wav")
        try Data([0x52, 0x49, 0x46, 0x46]).write(to: audioURL)
        let reference = VoiceCloneReferenceSample(
            id: UUID(),
            createdAt: Date(timeIntervalSince1970: 1_234),
            source: "Dictation",
            prompt: "Dictation in Notes",
            transcript: "This is a reference sample.",
            duration: 2.1,
            audioURL: audioURL
        )
        let previewDirectory = tempRoot.appendingPathComponent("preview", isDirectory: true)

        let result = try VoiceClonePreviewService.synthesizePreview(
            text: "A paragraph the user never recorded.",
            references: [reference],
            environment: ["PADKEY_VOICE_CLONE_COMMAND": "cp {reference} {output}"],
            outputDirectory: previewDirectory
        )

        XCTAssertEqual(result.referenceCount, 1)
        XCTAssertEqual(result.workingDirectory, previewDirectory)
        XCTAssertTrue(FileManager.default.fileExists(atPath: result.audioURL.path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: previewDirectory.appendingPathComponent("preview-text.txt").path))
        XCTAssertTrue(FileManager.default.fileExists(atPath: previewDirectory.appendingPathComponent("references.json").path))
    }
}
