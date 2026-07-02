import Foundation

enum VoiceSessionIntent: String, Codable, Equatable {
    case unknown
    case dictation
    case conversation
    case command
    case meetingNote
    case caption
}

enum VoiceSessionState: String, Codable, Equatable {
    case idle
    case listening
    case transcribing
    case routing
    case streamingInsert
    case awaitingResponse
    case captioning
    case capturing
    case summarizing
    case planning
    case awaitingApproval
    case approvalDenied
    case executing
    case verifying
    case complete
    case degraded
    case failed

    var title: String {
        switch self {
        case .idle: return "Idle"
        case .listening: return "Listening"
        case .transcribing: return "Transcribing"
        case .routing: return "Routing"
        case .streamingInsert: return "Dictating"
        case .awaitingResponse: return "Responding"
        case .captioning: return "Captioning"
        case .capturing: return "Capturing"
        case .summarizing: return "Summarizing"
        case .planning: return "Planning"
        case .awaitingApproval: return "Approval needed"
        case .approvalDenied: return "Approval denied"
        case .executing: return "Executing"
        case .verifying: return "Verifying"
        case .complete: return "Complete"
        case .degraded: return "Degraded"
        case .failed: return "Failed"
        }
    }
}

enum VoiceFailureReason: String, Codable, Equatable {
    case hardwareDisconnected
    case lowHardwareConfidence
    case permissionDeniedAccessibility
    case permissionDeniedMicrophone
    case permissionDeniedScreenRecording
    case asrTimeout
    case commandMisunderstood
    case contextUnavailable
    case planInvalid
    case executionVerificationFailed
    case localModelUnavailable
    case unknown

    var title: String {
        switch self {
        case .hardwareDisconnected: return "Hardware disconnected"
        case .lowHardwareConfidence: return "Low hardware confidence"
        case .permissionDeniedAccessibility: return "Accessibility permission denied"
        case .permissionDeniedMicrophone: return "Microphone permission denied"
        case .permissionDeniedScreenRecording: return "Screen Recording permission denied"
        case .asrTimeout: return "ASR timeout"
        case .commandMisunderstood: return "Command misunderstood"
        case .contextUnavailable: return "Context unavailable"
        case .planInvalid: return "Plan invalid"
        case .executionVerificationFailed: return "Execution verification failed"
        case .localModelUnavailable: return "Local model unavailable"
        case .unknown: return "Unknown failure"
        }
    }
}

enum VoicePlanRisk: String, Codable, Equatable, Comparable {
    case readOnly
    case reversible
    case externalWrite
    case internet
    case communication
    case destructive

    var title: String {
        switch self {
        case .readOnly: return "Read only"
        case .reversible: return "Reversible"
        case .externalWrite: return "External write"
        case .internet: return "Internet"
        case .communication: return "Communication"
        case .destructive: return "Destructive"
        }
    }

    private var rank: Int {
        switch self {
        case .readOnly: return 0
        case .reversible: return 1
        case .externalWrite: return 2
        case .internet: return 3
        case .communication: return 4
        case .destructive: return 5
        }
    }

    static func < (lhs: VoicePlanRisk, rhs: VoicePlanRisk) -> Bool {
        lhs.rank < rhs.rank
    }
}

struct VoiceConfidence: Codable, Equatable {
    var hardware: Double?
    var asr: Double?
    var intent: Double?
    var planRisk: VoicePlanRisk?

    static let empty = VoiceConfidence(hardware: nil, asr: nil, intent: nil, planRisk: nil)

    var summary: String {
        let parts = [
            hardware.map { "HW \(Self.percent($0))" },
            asr.map { "ASR \(Self.percent($0))" },
            intent.map { "Intent \(Self.percent($0))" },
            planRisk.map { "Risk \($0.title)" }
        ].compactMap { $0 }
        return parts.isEmpty ? "No confidence signals yet" : parts.joined(separator: " | ")
    }

    private static func percent(_ value: Double) -> String {
        "\(Int((max(0, min(1, value)) * 100).rounded()))%"
    }
}

enum VoiceSessionEventType: String, Codable, Equatable {
    case audioFrameReceived
    case partialTranscript
    case finalTranscript
    case normalized
    case intentClassified
    case contextSnapshot
    case planProposed
    case approvalRequired
    case approvalGranted
    case approvalDenied
    case stepExecuted
    case sessionFailed
    case completed
}

struct VoiceSessionEvent: Codable, Equatable {
    let type: VoiceSessionEventType
    let createdAt: Date
    var text: String?
    var intent: VoiceSessionIntent?
    var confidence: VoiceConfidence?
    var appName: String?
    var reason: String?
    var failureReason: VoiceFailureReason?
    var risk: VoicePlanRisk?
    var actionCount: Int?
    var verified: Bool?
    var confirmationId: String?
    var metadata: [String: String]

    init(
        type: VoiceSessionEventType,
        createdAt: Date = Date(),
        text: String? = nil,
        intent: VoiceSessionIntent? = nil,
        confidence: VoiceConfidence? = nil,
        appName: String? = nil,
        reason: String? = nil,
        failureReason: VoiceFailureReason? = nil,
        risk: VoicePlanRisk? = nil,
        actionCount: Int? = nil,
        verified: Bool? = nil,
        confirmationId: String? = nil,
        metadata: [String: String] = [:]
    ) {
        self.type = type
        self.createdAt = createdAt
        self.text = text
        self.intent = intent
        self.confidence = confidence
        self.appName = appName
        self.reason = reason
        self.failureReason = failureReason
        self.risk = risk
        self.actionCount = actionCount
        self.verified = verified
        self.confirmationId = confirmationId
        self.metadata = metadata
    }

    var displaySummary: String {
        switch type {
        case .audioFrameReceived:
            return "Audio \(confidence?.hardware.map { "\(Int(($0 * 100).rounded()))%" } ?? "received")"
        case .partialTranscript:
            return "Partial: \(Self.clip(text))"
        case .finalTranscript:
            return "Final: \(Self.clip(text))"
        case .normalized:
            return "Cleaned: \(Self.clip(text))"
        case .intentClassified:
            return "Intent: \(intent?.rawValue ?? "unknown")"
        case .contextSnapshot:
            return "Context: \(appName ?? "unknown app")"
        case .planProposed:
            return "Plan: \(risk?.title ?? "risk unknown")"
        case .approvalRequired:
            return "Approval: \(reason ?? "required")"
        case .approvalGranted:
            return "Approval granted"
        case .approvalDenied:
            return "Approval denied"
        case .stepExecuted:
            return "Step: \(verified == false ? "not verified" : "verified")"
        case .sessionFailed:
            return "Failed: \(failureReason?.title ?? reason ?? "Unknown")"
        case .completed:
            return "Completed"
        }
    }

    private static func clip(_ text: String?) -> String {
        let trimmed = text?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard !trimmed.isEmpty else { return "empty" }
        return trimmed.count > 72 ? String(trimmed.prefix(72)) + "..." : trimmed
    }
}

struct VoiceSessionSnapshot: Codable, Equatable {
    var id: UUID
    var state: VoiceSessionState
    var currentIntent: VoiceSessionIntent
    var lastTranscript: String
    var normalizedTranscript: String
    var frontmostApp: String?
    var lastReason: String?
    var failureReason: VoiceFailureReason?
    var confirmationId: String?
    var confidence: VoiceConfidence
    var recentEvents: [VoiceSessionEvent]

    static let idle = VoiceSessionSnapshot(
        id: UUID(),
        state: .idle,
        currentIntent: .unknown,
        lastTranscript: "",
        normalizedTranscript: "",
        frontmostApp: nil,
        lastReason: nil,
        failureReason: nil,
        confirmationId: nil,
        confidence: .empty,
        recentEvents: []
    )

    var detail: String {
        if let failureReason {
            return failureReason.title
        }
        if let lastReason, !lastReason.isEmpty {
            return lastReason
        }
        switch state {
        case .idle:
            return "Waiting for speech or a typed agent command."
        case .listening:
            return "Audio frames are entering the voice pipeline."
        case .transcribing:
            return "ASR is producing partial speech text."
        case .routing:
            return "Cleaned text is being classified as dictation, conversation, caption, meeting, or command."
        case .streamingInsert:
            return "Speech is being treated as dictation for the focused text target."
        case .awaitingResponse:
            return "PadKey is preparing a local conversational response."
        case .captioning:
            return "Speech is being formatted for audience captions."
        case .capturing:
            return "Meeting-note capture is active."
        case .summarizing:
            return "Meeting notes are being summarized locally."
        case .planning:
            return "PadKey is building a bounded action plan from the current app state."
        case .awaitingApproval:
            return "The approval layer is waiting before execution."
        case .approvalDenied:
            return "The pending action was not approved."
        case .executing:
            return "PadKey is sending Accessibility or keyboard actions."
        case .verifying:
            return "PadKey is checking the app state after execution."
        case .complete:
            return "The last voice session finished."
        case .degraded:
            return "Hardware or recognition confidence is too low for blind execution."
        case .failed:
            return "The session stopped before a trustworthy result."
        }
    }
}

final class VoiceSessionTracker {
    private(set) var snapshot: VoiceSessionSnapshot

    init(snapshot: VoiceSessionSnapshot = .idle) {
        self.snapshot = snapshot
    }

    func reset(id: UUID = UUID()) {
        snapshot = VoiceSessionSnapshot(
            id: id,
            state: .idle,
            currentIntent: .unknown,
            lastTranscript: "",
            normalizedTranscript: "",
            frontmostApp: nil,
            lastReason: nil,
            failureReason: nil,
            confirmationId: nil,
            confidence: .empty,
            recentEvents: []
        )
    }

    func record(_ event: VoiceSessionEvent) {
        VoiceSessionReducer.apply(event, to: &snapshot)
    }
}

enum VoiceSessionReducer {
    static let lowHardwareConfidenceThreshold = 0.28
    static let lowIntentConfidenceThreshold = 0.52

    static func apply(_ event: VoiceSessionEvent, to snapshot: inout VoiceSessionSnapshot) {
        snapshot.recentEvents.append(event)
        if snapshot.recentEvents.count > 40 {
            snapshot.recentEvents.removeFirst(snapshot.recentEvents.count - 40)
        }
        snapshot.lastReason = event.reason ?? snapshot.lastReason
        snapshot.frontmostApp = event.appName ?? snapshot.frontmostApp
        if let confidence = event.confidence {
            snapshot.confidence.hardware = confidence.hardware ?? snapshot.confidence.hardware
            snapshot.confidence.asr = confidence.asr ?? snapshot.confidence.asr
            snapshot.confidence.intent = confidence.intent ?? snapshot.confidence.intent
            snapshot.confidence.planRisk = confidence.planRisk ?? snapshot.confidence.planRisk
        }
        if let risk = event.risk {
            snapshot.confidence.planRisk = risk
        }

        switch event.type {
        case .audioFrameReceived:
            if let hardware = event.confidence?.hardware, hardware < lowHardwareConfidenceThreshold {
                snapshot.state = .degraded
                snapshot.failureReason = hardware <= 0 ? .hardwareDisconnected : .lowHardwareConfidence
            } else if [.idle, .complete, .failed, .approvalDenied].contains(snapshot.state) {
                snapshot.state = .listening
                snapshot.failureReason = nil
            }

        case .partialTranscript:
            snapshot.lastTranscript = event.text ?? snapshot.lastTranscript
            snapshot.state = .transcribing
            snapshot.failureReason = nil

        case .finalTranscript:
            snapshot.lastTranscript = event.text ?? snapshot.lastTranscript
            snapshot.state = .routing
            snapshot.failureReason = nil

        case .normalized:
            snapshot.normalizedTranscript = event.text ?? snapshot.normalizedTranscript
            snapshot.state = .routing

        case .intentClassified:
            snapshot.currentIntent = event.intent ?? .unknown
            snapshot.failureReason = nil
            if let intentConfidence = event.confidence?.intent,
               intentConfidence < lowIntentConfidenceThreshold,
               event.intent == .command {
                snapshot.state = .awaitingApproval
                snapshot.lastReason = event.reason ?? "Low command confidence"
                break
            }
            switch event.intent ?? .unknown {
            case .dictation:
                snapshot.state = .streamingInsert
            case .conversation:
                snapshot.state = .awaitingResponse
            case .caption:
                snapshot.state = .captioning
            case .meetingNote:
                snapshot.state = .capturing
            case .command:
                snapshot.state = .planning
            case .unknown:
                snapshot.state = .failed
                snapshot.failureReason = .commandMisunderstood
            }

        case .contextSnapshot:
            if snapshot.currentIntent == .command {
                snapshot.state = .planning
            }

        case .planProposed:
            snapshot.state = .planning
            snapshot.failureReason = nil

        case .approvalRequired:
            snapshot.state = .awaitingApproval
            snapshot.confirmationId = event.confirmationId
            snapshot.failureReason = nil

        case .approvalGranted:
            snapshot.state = .executing
            snapshot.confirmationId = nil
            snapshot.failureReason = nil

        case .approvalDenied:
            snapshot.state = .approvalDenied
            snapshot.confirmationId = nil

        case .stepExecuted:
            if event.verified == false {
                snapshot.state = .failed
                snapshot.failureReason = .executionVerificationFailed
            } else {
                snapshot.state = .verifying
                snapshot.failureReason = nil
            }

        case .sessionFailed:
            snapshot.state = .failed
            snapshot.failureReason = event.failureReason ?? .unknown

        case .completed:
            snapshot.state = .complete
            snapshot.confirmationId = nil
        }
    }
}

enum VoiceSessionRuntime {
    static func hardwareConfidence(
        from status: PadKeyHardwareStreamStatus,
        inputSource: PadKeyInputSource,
        now: Date = Date()
    ) -> Double? {
        guard inputSource.isPadKeyHardware else { return nil }
        guard status.bleConnected || status.usbConnected || status.wifiConnected else { return 0 }

        var confidence = 0.45
        if status.sampleRate >= 8_000 {
            confidence += 0.12
        }
        if let lastPacketAt = status.lastPacketAt {
            let age = now.timeIntervalSince(lastPacketAt)
            if age <= 1.5 {
                confidence += 0.18
            } else if age > 5 {
                confidence -= 0.22
            }
        } else {
            confidence -= 0.12
        }

        switch status.latestRMS {
        case 900...:
            confidence += 0.18
        case 180..<900:
            confidence += 0.1
        case 30..<180:
            confidence += 0.02
        default:
            confidence -= 0.18
        }

        if status.latestPeak > 2_000 {
            confidence += 0.06
        }
        if let battery = status.batteryPercent, battery <= 8 {
            confidence = min(confidence, 0.52)
        }
        if status.lastError?.isEmpty == false {
            confidence -= 0.18
        }
        return max(0, min(1, confidence))
    }

    static func risk(scope: MacActionApprovalScope, command: String, target: String?) -> VoicePlanRisk {
        let combined = "\(command) \(target ?? "")".lowercased()
        let destructiveTerms = ["delete", "remove", "erase", "trash", "overwrite", "purchase", "buy", "pay", "send", "submit", "post", "publish"]
        if destructiveTerms.contains(where: { combined.contains($0) }) {
            return .destructive
        }
        switch scope {
        case .readOnly:
            return .readOnly
        case .externalApp:
            return .reversible
        case .externalWrite:
            return .externalWrite
        case .internet:
            return .internet
        case .communication:
            return .communication
        }
    }
}
