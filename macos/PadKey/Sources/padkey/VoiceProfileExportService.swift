import Foundation

struct VoiceProfileExportManifest: Codable, Equatable {
    let schemaVersion: Int
    let exportedAt: Date
    let source: String
    let referenceBackend: String
    let constantPhrases: [String]
    let samples: [VoiceProfileExportSample]
    let dictionary: [VoiceProfileDictionaryItem]
    let learnedPhrases: [VoiceProfileLearnedPhraseItem]
}

struct VoiceProfileExportSample: Codable, Equatable {
    let id: UUID
    let createdAt: Date
    let prompt: String
    let transcript: String
    let wordCount: Int
    let duration: TimeInterval
    let audioFileName: String?
}

struct VoiceProfileDictionaryItem: Codable, Equatable {
    let phrase: String
    let replacement: String?
}

struct VoiceProfileLearnedPhraseItem: Codable, Equatable {
    let phrase: String
    let count: Int
}

enum VoiceProfileExportService {
    static func exportDirectory(
        samples: [VoiceSyncSample],
        dictionary: [DictionaryEntry],
        learnedPhrases: [LearnedPhrase],
        constantPhrases: [String],
        outputDirectory: URL,
        exportedAt: Date = Date()
    ) throws -> VoiceProfileExportManifest {
        let fileManager = FileManager.default
        if fileManager.fileExists(atPath: outputDirectory.path) {
            try fileManager.removeItem(at: outputDirectory)
        }
        try fileManager.createDirectory(at: outputDirectory, withIntermediateDirectories: true)

        let audioDirectory = outputDirectory.appendingPathComponent("audio", isDirectory: true)
        try fileManager.createDirectory(at: audioDirectory, withIntermediateDirectories: true)

        let exportSamples = try samples.map { sample in
            try exportSample(sample, audioDirectory: audioDirectory)
        }

        let manifest = VoiceProfileExportManifest(
            schemaVersion: 1,
            exportedAt: exportedAt,
            source: "PadKey macOS",
            referenceBackend: "OpenVoice-compatible local reference samples",
            constantPhrases: constantPhrases,
            samples: exportSamples,
            dictionary: dictionary.map { VoiceProfileDictionaryItem(phrase: $0.phrase, replacement: $0.replacement) },
            learnedPhrases: learnedPhrases.map { VoiceProfileLearnedPhraseItem(phrase: $0.phrase, count: $0.count) }
        )

        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        let data = try encoder.encode(manifest)
        try data.write(to: outputDirectory.appendingPathComponent("voice-profile.json"), options: [.atomic])
        return manifest
    }

    private static func exportSample(_ sample: VoiceSyncSample, audioDirectory: URL) throws -> VoiceProfileExportSample {
        let fileManager = FileManager.default
        var audioFileName: String?

        if let source = sample.audioURL, fileManager.fileExists(atPath: source.path) {
            let ext = source.pathExtension.isEmpty ? "wav" : source.pathExtension
            let fileName = "\(sample.id.uuidString).\(ext)"
            let destination = audioDirectory.appendingPathComponent(fileName)
            try fileManager.copyItem(at: source, to: destination)
            audioFileName = "audio/\(fileName)"
        }

        return VoiceProfileExportSample(
            id: sample.id,
            createdAt: sample.createdAt,
            prompt: sample.prompt,
            transcript: sample.transcript,
            wordCount: sample.wordCount,
            duration: sample.duration,
            audioFileName: audioFileName
        )
    }
}
