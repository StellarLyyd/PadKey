import Foundation

struct VoiceCloneReferenceSample: Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let source: String
    let prompt: String
    let transcript: String
    let duration: TimeInterval
    let audioURL: URL
}

struct VoiceClonePreviewResult: Equatable {
    let audioURL: URL
    let workingDirectory: URL
    let backendName: String
    let referenceCount: Int
}

enum VoiceClonePreviewError: LocalizedError, Equatable {
    case noReferenceAudio
    case backendNotConfigured(referenceCount: Int)
    case commandFailed(String)
    case outputMissing

    var errorDescription: String? {
        switch self {
        case .noReferenceAudio:
            return "Record at least one local audio sample before previewing the learned voice."
        case .backendNotConfigured(let referenceCount):
            return "Voice references are ready (\(referenceCount)), but no local clone backend is configured. Set PADKEY_VOICE_CLONE_COMMAND to a local synthesis command."
        case .commandFailed(let message):
            return "The local voice clone command failed: \(message)"
        case .outputMissing:
            return "The local voice clone command finished but did not produce an audio file."
        }
    }
}

enum VoiceClonePreviewService {
    static let defaultPreviewParagraph = """
    This is PadKey reading a new paragraph in my learned voice. I did not record these exact words before. I am using my saved voice samples to check whether the preview sounds natural, clear, and recognizably like me.
    """

    static func backendStatus(environment: [String: String] = ProcessInfo.processInfo.environment) -> String {
        if let command = explicitCommandTemplate(environment: environment) {
            return "Configured: \(command)"
        }
        if bundledHelperURL() != nil {
            if runtimePythonURL(environment: environment).map({ FileManager.default.isExecutableFile(atPath: $0.path) }) == true {
                return "Ready: local F5-TTS-MLX helper will preview an unread paragraph from saved reference audio."
            }
            return "Helper included; runtime not installed. Run ./script/setup_voice_clone.sh once to enable local learned-voice preview."
        }
        return "Not configured. Set PADKEY_VOICE_CLONE_COMMAND or install the bundled local F5-TTS-MLX helper."
    }

    static func commandTemplate(environment: [String: String] = ProcessInfo.processInfo.environment) -> String? {
        if let command = explicitCommandTemplate(environment: environment) {
            return command
        }
        guard environment["PADKEY_DISABLE_VOICE_CLONE_AUTO_DISCOVERY"] != "1" else {
            return nil
        }
        guard let helper = bundledHelperURL() else {
            return nil
        }
        return shellQuote(helper.path)
    }

    private static func explicitCommandTemplate(environment: [String: String]) -> String? {
        let value = environment["PADKEY_VOICE_CLONE_COMMAND"]?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return value.isEmpty ? nil : value
    }

    private static func runtimePythonURL(environment: [String: String]) -> URL? {
        let home = environment["PADKEY_VOICE_CLONE_HOME"]?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let runtimeRoot: URL
        if let home, !home.isEmpty {
            runtimeRoot = URL(fileURLWithPath: NSString(string: home).expandingTildeInPath)
        } else if let userHome = environment["HOME"], !userHome.isEmpty {
            runtimeRoot = URL(fileURLWithPath: userHome)
                .appendingPathComponent("Library/Application Support/PadKey/VoiceClone", isDirectory: true)
        } else {
            runtimeRoot = FileManager.default.homeDirectoryForCurrentUser
                .appendingPathComponent("Library/Application Support/PadKey/VoiceClone", isDirectory: true)
        }
        return runtimeRoot.appendingPathComponent(".venv/bin/python")
    }

    private static func bundledHelperURL() -> URL? {
        let fileManager = FileManager.default
        let candidates = helperCandidates()
        return candidates.first { fileManager.isExecutableFile(atPath: $0.path) }
    }

    private static func helperCandidates() -> [URL] {
        var candidates: [URL] = []
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("VoiceClone/bin/padkey-voice-clone"))
        }
        let packageRoot = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .deletingLastPathComponent()
        candidates.append(packageRoot.appendingPathComponent("Support/VoiceClone/bin/padkey-voice-clone"))
        candidates.append(URL(fileURLWithPath: FileManager.default.currentDirectoryPath)
            .appendingPathComponent("Support/VoiceClone/bin/padkey-voice-clone"))
        return candidates
    }

    static func playableReferences(_ references: [VoiceCloneReferenceSample]) -> [VoiceCloneReferenceSample] {
        references.filter { FileManager.default.fileExists(atPath: $0.audioURL.path) }
    }

    static func synthesizePreview(
        text: String,
        references: [VoiceCloneReferenceSample],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        outputDirectory: URL? = nil
    ) throws -> VoiceClonePreviewResult {
        let playable = playableReferences(references)
        guard let primaryReference = playable.first else {
            throw VoiceClonePreviewError.noReferenceAudio
        }
        guard let command = commandTemplate(environment: environment) else {
            throw VoiceClonePreviewError.backendNotConfigured(referenceCount: playable.count)
        }

        let workingDirectory = outputDirectory ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("padkey-voice-preview-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: workingDirectory, withIntermediateDirectories: true)

        let textURL = workingDirectory.appendingPathComponent("preview-text.txt")
        let referencesURL = workingDirectory.appendingPathComponent("references.json")
        let outputURL = workingDirectory.appendingPathComponent("learned-voice-preview.wav")
        try text.write(to: textURL, atomically: true, encoding: .utf8)
        try writeReferences(playable, to: referencesURL)

        let shellCommand = buildCommand(
            template: command,
            textFile: textURL,
            reference: primaryReference.audioURL,
            referencesJSON: referencesURL,
            output: outputURL
        )
        let output = try runShell(shellCommand)
        guard FileManager.default.fileExists(atPath: outputURL.path) else {
            if output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                throw VoiceClonePreviewError.outputMissing
            }
            throw VoiceClonePreviewError.commandFailed(output)
        }

        return VoiceClonePreviewResult(
            audioURL: outputURL,
            workingDirectory: workingDirectory,
            backendName: "PADKEY_VOICE_CLONE_COMMAND",
            referenceCount: playable.count
        )
    }

    static func buildCommand(
        template: String,
        textFile: URL,
        reference: URL,
        referencesJSON: URL,
        output: URL
    ) -> String {
        let replacements = [
            "{textFile}": shellQuote(textFile.path),
            "{reference}": shellQuote(reference.path),
            "{referencesJson}": shellQuote(referencesJSON.path),
            "{output}": shellQuote(output.path)
        ]
        var command = template
        for (token, value) in replacements {
            command = command.replacingOccurrences(of: token, with: value)
        }
        if command == template {
            command += " --text-file \(shellQuote(textFile.path)) --reference \(shellQuote(reference.path)) --references-json \(shellQuote(referencesJSON.path)) --output \(shellQuote(output.path))"
        }
        return command
    }

    static func shellQuote(_ value: String) -> String {
        "'\(value.replacingOccurrences(of: "'", with: "'\\''"))'"
    }

    private static func writeReferences(_ references: [VoiceCloneReferenceSample], to url: URL) throws {
        struct Payload: Codable {
            let id: UUID
            let createdAt: Date
            let source: String
            let prompt: String
            let transcript: String
            let duration: TimeInterval
            let audioPath: String
        }

        let payload = references.map {
            Payload(
                id: $0.id,
                createdAt: $0.createdAt,
                source: $0.source,
                prompt: $0.prompt,
                transcript: $0.transcript,
                duration: $0.duration,
                audioPath: $0.audioURL.path
            )
        }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        try encoder.encode(payload).write(to: url, options: [.atomic])
    }

    private static func runShell(_ command: String) throws -> String {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/zsh")
        process.arguments = ["-lc", command]
        let output = Pipe()
        process.standardOutput = output
        process.standardError = output
        try process.run()
        process.waitUntilExit()
        let data = output.fileHandleForReading.readDataToEndOfFile()
        let text = String(data: data, encoding: .utf8) ?? ""
        guard process.terminationStatus == 0 else {
            throw VoiceClonePreviewError.commandFailed(text.trimmingCharacters(in: .whitespacesAndNewlines))
        }
        return text
    }
}
