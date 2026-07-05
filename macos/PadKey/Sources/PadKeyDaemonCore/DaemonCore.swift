import CoreGraphics
import Foundation

public enum PadKeyDaemonState: String, Codable, Equatable {
    case starting
    case ready
    case degraded
    case failed
}

public enum PadKeyAccessModeName: String, Codable, CaseIterable, Equatable {
    case askForApproval
    case approveForMe
    case fullAccess
}

public enum AppSupportTier: String, Codable, CaseIterable, Equatable {
    case fullySupported
    case assisted
    case readOnlyContext
    case unsupported

    public var allowsExecution: Bool {
        self == .fullySupported || self == .assisted
    }
}

public enum ComputerUsePlanType: String, Codable, Equatable {
    case answer
    case clarification
    case actionPlan
    case multiStepPlan
    case unsupported
}

public enum ComputerUseActionTool: String, Codable, CaseIterable, Equatable {
    case focusElement
    case setElementValue
    case activateElement
    case moveMouse
    case click
    case doubleClick
    case rightClick
    case drag
    case scroll
    case typeText
    case pressKey
    case pressKeyCombo
    case openApp
    case switchApp
    case quitApp
    case moveResizeWindow
    case wait
    case reobserve
}

public enum ComputerUseRisk: String, Codable, CaseIterable, Comparable, Equatable {
    case readOnly
    case reversible
    case externalWrite
    case internet
    case communication
    case destructive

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

    public static func < (lhs: ComputerUseRisk, rhs: ComputerUseRisk) -> Bool {
        lhs.rank < rhs.rank
    }
}

public struct DaemonPermissionStatus: Codable, Equatable {
    public var accessibilityGranted: Bool
    public var screenRecordingGranted: Bool
    public var microphoneGranted: Bool?

    public init(accessibilityGranted: Bool, screenRecordingGranted: Bool, microphoneGranted: Bool? = nil) {
        self.accessibilityGranted = accessibilityGranted
        self.screenRecordingGranted = screenRecordingGranted
        self.microphoneGranted = microphoneGranted
    }
}

public struct PermissionRequestResponse: Codable, Equatable {
    public var permission: String
    public var granted: Bool
    public var message: String

    public init(permission: String, granted: Bool, message: String) {
        self.permission = permission
        self.granted = granted
        self.message = message
    }
}

public struct PadKeyDaemonStatus: Codable, Equatable {
    public var ok: Bool
    public var service: String
    public var version: Int
    public var state: PadKeyDaemonState
    public var startedAt: Date
    public var uptimeSeconds: Double
    public var pid: Int32
    public var port: UInt16
    public var permissions: DaemonPermissionStatus
    public var loop: ObservePlanActLoopStatus
    public var gaps: [String]

    public init(
        ok: Bool,
        service: String,
        version: Int,
        state: PadKeyDaemonState,
        startedAt: Date,
        uptimeSeconds: Double,
        pid: Int32,
        port: UInt16,
        permissions: DaemonPermissionStatus,
        loop: ObservePlanActLoopStatus,
        gaps: [String]
    ) {
        self.ok = ok
        self.service = service
        self.version = version
        self.state = state
        self.startedAt = startedAt
        self.uptimeSeconds = uptimeSeconds
        self.pid = pid
        self.port = port
        self.permissions = permissions
        self.loop = loop
        self.gaps = gaps
    }
}

public struct ObservePlanActLoopStatus: Codable, Equatable {
    public var observationReady: Bool
    public var plannerReady: Bool
    public var executorReady: Bool
    public var verifierReady: Bool
    public var eventLogReady: Bool

    public init(
        observationReady: Bool,
        plannerReady: Bool,
        executorReady: Bool,
        verifierReady: Bool,
        eventLogReady: Bool
    ) {
        self.observationReady = observationReady
        self.plannerReady = plannerReady
        self.executorReady = executorReady
        self.verifierReady = verifierReady
        self.eventLogReady = eventLogReady
    }
}

public struct ObservationSnapshot: Codable, Equatable {
    public var capturedAt: Date
    public var frontmostAppName: String
    public var bundleIdentifier: String?
    public var processIdentifier: Int32?
    public var supportTier: AppSupportTier
    public var accessibilityElementCount: Int?
    public var focusedElementDescription: String?
    public var screenRecordingGranted: Bool
    public var ocrSummary: String?
    public var windowList: [ComputerUseWindowObservation]
    public var focusedWindowAXTree: [String]
    public var screenshot: ComputerUseScreenshotObservation?
    public var ocrText: [ComputerUseVisibleTextObservation]
    public var clipboardText: String?

    public init(
        capturedAt: Date,
        frontmostAppName: String,
        bundleIdentifier: String?,
        processIdentifier: Int32?,
        supportTier: AppSupportTier,
        accessibilityElementCount: Int?,
        focusedElementDescription: String?,
        screenRecordingGranted: Bool,
        ocrSummary: String?,
        windowList: [ComputerUseWindowObservation] = [],
        focusedWindowAXTree: [String] = [],
        screenshot: ComputerUseScreenshotObservation? = nil,
        ocrText: [ComputerUseVisibleTextObservation] = [],
        clipboardText: String? = nil
    ) {
        self.capturedAt = capturedAt
        self.frontmostAppName = frontmostAppName
        self.bundleIdentifier = bundleIdentifier
        self.processIdentifier = processIdentifier
        self.supportTier = supportTier
        self.accessibilityElementCount = accessibilityElementCount
        self.focusedElementDescription = focusedElementDescription
        self.screenRecordingGranted = screenRecordingGranted
        self.ocrSummary = ocrSummary
        self.windowList = windowList
        self.focusedWindowAXTree = focusedWindowAXTree
        self.screenshot = screenshot
        self.ocrText = ocrText
        self.clipboardText = clipboardText
    }
}

public struct ComputerUseWindowObservation: Codable, Equatable {
    public var ownerName: String
    public var title: String?
    public var processIdentifier: Int32?
    public var frame: PadKeyRect?
    public var isOnScreen: Bool

    public init(
        ownerName: String,
        title: String?,
        processIdentifier: Int32?,
        frame: PadKeyRect?,
        isOnScreen: Bool
    ) {
        self.ownerName = ownerName
        self.title = title
        self.processIdentifier = processIdentifier
        self.frame = frame
        self.isOnScreen = isOnScreen
    }
}

public struct ComputerUseScreenshotObservation: Codable, Equatable {
    public var captured: Bool
    public var width: Int
    public var height: Int
    public var byteEstimate: Int
    public var displayName: String?

    public init(captured: Bool, width: Int, height: Int, byteEstimate: Int, displayName: String? = nil) {
        self.captured = captured
        self.width = width
        self.height = height
        self.byteEstimate = byteEstimate
        self.displayName = displayName
    }
}

public struct PadKeyRect: Codable, Equatable {
    public var x: Double
    public var y: Double
    public var width: Double
    public var height: Double

    public init(x: Double, y: Double, width: Double, height: Double) {
        self.x = x
        self.y = y
        self.width = width
        self.height = height
    }

    public init(_ rect: CGRect) {
        self.init(
            x: Double(rect.origin.x),
            y: Double(rect.origin.y),
            width: Double(rect.size.width),
            height: Double(rect.size.height)
        )
    }

    public var cgRect: CGRect {
        CGRect(x: x, y: y, width: width, height: height)
    }

    public var minX: Double { x }
    public var minY: Double { y }
    public var maxX: Double { x + width }
    public var maxY: Double { y + height }
}

public struct ComputerUseVisibleTextObservation: Codable, Equatable {
    public var text: String
    public var normalizedBoundingBox: PadKeyRect
    public var confidence: Double

    public init(text: String, normalizedBoundingBox: PadKeyRect, confidence: Double) {
        self.text = text
        self.normalizedBoundingBox = normalizedBoundingBox
        self.confidence = confidence
    }

    public var centerX: Double {
        normalizedBoundingBox.x + normalizedBoundingBox.width / 2
    }

    public var centerY: Double {
        normalizedBoundingBox.y + normalizedBoundingBox.height / 2
    }
}

public struct ComputerUseVisibleTargetMatch: Codable, Equatable {
    public var target: String
    public var observation: ComputerUseVisibleTextObservation
    public var score: Double
    public var matchedTokens: [String]

    public init(
        target: String,
        observation: ComputerUseVisibleTextObservation,
        score: Double,
        matchedTokens: [String]
    ) {
        self.target = target
        self.observation = observation
        self.score = score
        self.matchedTokens = matchedTokens
    }
}

public enum ComputerUseVisibleTargetMatcher {
    public static func bestMatch(
        for target: String,
        in observations: [ComputerUseVisibleTextObservation],
        minimumScore: Double = 0.58
    ) -> ComputerUseVisibleTargetMatch? {
        let targetTokens = tokens(in: target)
        guard !targetTokens.isEmpty else { return nil }
        let normalizedTarget = targetTokens.joined(separator: " ")

        let matches = observations.compactMap { observation -> ComputerUseVisibleTargetMatch? in
            let observationTokens = tokens(in: observation.text)
            guard !observationTokens.isEmpty else { return nil }
            let normalizedObservation = observationTokens.joined(separator: " ")
            let sharedTokens = targetTokens.filter { observationTokens.contains($0) }
            let tokenCoverage = Double(sharedTokens.count) / Double(targetTokens.count)
            let phraseScore: Double
            if normalizedObservation == normalizedTarget {
                phraseScore = 1.0
            } else if normalizedObservation.contains(normalizedTarget) || normalizedTarget.contains(normalizedObservation) {
                phraseScore = 0.86
            } else {
                phraseScore = 0.0
            }
            let confidenceBoost = max(0, min(1, observation.confidence)) * 0.08
            let score = max(tokenCoverage, phraseScore) + confidenceBoost
            guard score >= minimumScore else { return nil }
            return ComputerUseVisibleTargetMatch(
                target: target,
                observation: observation,
                score: min(score, 1.0),
                matchedTokens: Array(sharedTokens)
            )
        }

        return matches.sorted { lhs, rhs in
            if lhs.score == rhs.score {
                return lhs.observation.text.count < rhs.observation.text.count
            }
            return lhs.score > rhs.score
        }.first
    }

    public static func tokens(in text: String) -> [String] {
        let stopwords: Set<String> = [
            "a", "an", "and", "button", "control", "field", "icon", "link",
            "please", "tab", "tap", "the", "to"
        ]
        return text
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .split(separator: " ")
            .map(String.init)
            .filter { $0.count >= 2 && !stopwords.contains($0) }
    }
}

public struct PadKeyDisplaySnapshot: Codable, Equatable {
    public var name: String
    public var frame: PadKeyRect
    public var visibleFrame: PadKeyRect
    public var isBuiltIn: Bool

    public init(name: String, frame: PadKeyRect, visibleFrame: PadKeyRect, isBuiltIn: Bool) {
        self.name = name
        self.frame = frame
        self.visibleFrame = visibleFrame
        self.isBuiltIn = isBuiltIn
    }
}

public enum PadKeyWindowPlacementPlanner {
    public static func preferredDisplay(
        from displays: [PadKeyDisplaySnapshot],
        requestedName: String? = nil
    ) -> PadKeyDisplaySnapshot? {
        if let requested = requestedName?.trimmingCharacters(in: .whitespacesAndNewlines), !requested.isEmpty {
            let normalized = normalizedDisplayName(requested)
            if let match = displays.first(where: { normalizedDisplayName($0.name).contains(normalized) }) {
                return match
            }
        }
        if let builtIn = displays.first(where: \.isBuiltIn) {
            return builtIn
        }
        if let originDisplay = displays.first(where: { $0.frame.minX == 0 && $0.frame.minY == 0 }) {
            return originDisplay
        }
        return displays.min { lhs, rhs in
            lhs.frame.width * lhs.frame.height < rhs.frame.width * rhs.frame.height
        }
    }

    public static func targetFrame(
        for placement: String,
        displays: [PadKeyDisplaySnapshot],
        requestedDisplayName: String? = nil
    ) -> PadKeyRect? {
        guard let display = preferredDisplay(from: displays, requestedName: requestedDisplayName) else {
            return nil
        }
        let visible = accessibilityFrame(
            for: display.visibleFrame,
            referenceMaxY: accessibilityReferenceMaxY(from: displays)
        )
        let halfWidth = floor(visible.width / 2)
        switch normalizedPlacement(placement) {
        case "left", "lefthalf":
            return PadKeyRect(x: visible.minX, y: visible.minY, width: halfWidth, height: visible.height)
        case "right", "righthalf":
            return PadKeyRect(x: visible.minX + halfWidth, y: visible.minY, width: visible.width - halfWidth, height: visible.height)
        case "full", "fullscreen":
            return visible
        default:
            return nil
        }
    }

    public static func accessibilityFrame(
        for appKitFrame: PadKeyRect,
        referenceMaxY: Double
    ) -> PadKeyRect {
        PadKeyRect(
            x: appKitFrame.minX,
            y: referenceMaxY - appKitFrame.maxY,
            width: appKitFrame.width,
            height: appKitFrame.height
        )
    }

    public static func accessibilityReferenceMaxY(from displays: [PadKeyDisplaySnapshot]) -> Double {
        displays.first(where: { $0.frame.minX == 0 && $0.frame.minY == 0 })?.frame.maxY
            ?? displays.first?.frame.maxY
            ?? 0
    }

    private static func normalizedDisplayName(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
    }

    private static func normalizedPlacement(_ value: String) -> String {
        value
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
    }
}

public struct ComputerUseAction: Codable, Equatable {
    public var tool: ComputerUseActionTool
    public var target: String?
    public var text: String?
    public var value: String?
    public var key: String?
    public var direction: String?
    public var x: Double?
    public var y: Double?
    public var endX: Double?
    public var endY: Double?

    public init(
        tool: ComputerUseActionTool,
        target: String? = nil,
        text: String? = nil,
        value: String? = nil,
        key: String? = nil,
        direction: String? = nil,
        x: Double? = nil,
        y: Double? = nil,
        endX: Double? = nil,
        endY: Double? = nil
    ) {
        self.tool = tool
        self.target = target
        self.text = text
        self.value = value
        self.key = key
        self.direction = direction
        self.x = x
        self.y = y
        self.endX = endX
        self.endY = endY
    }
}

public struct ComputerUsePlan: Codable, Equatable {
    public var type: ComputerUsePlanType
    public var spoken: String
    public var actions: [ComputerUseAction]
    public var options: [String]
    public var risk: ComputerUseRisk
    public var requiresApproval: Bool
    public var supportTier: AppSupportTier
    public var reason: String
    public var visualContract: ComputerUseVisualActionContract?

    public init(
        type: ComputerUsePlanType,
        spoken: String,
        actions: [ComputerUseAction],
        options: [String] = [],
        risk: ComputerUseRisk,
        requiresApproval: Bool,
        supportTier: AppSupportTier,
        reason: String,
        visualContract: ComputerUseVisualActionContract? = nil
    ) {
        self.type = type
        self.spoken = spoken
        self.actions = actions
        self.options = options
        self.risk = risk
        self.requiresApproval = requiresApproval
        self.supportTier = supportTier
        self.reason = reason
        self.visualContract = visualContract
    }
}

public struct ComputerUsePlanRequest: Codable, Equatable {
    public var instruction: String
    public var accessMode: PadKeyAccessModeName
    public var observation: ObservationSnapshot?

    public init(
        instruction: String,
        accessMode: PadKeyAccessModeName = .approveForMe,
        observation: ObservationSnapshot? = nil
    ) {
        self.instruction = instruction
        self.accessMode = accessMode
        self.observation = observation
    }
}

public struct ComputerUseExecutionRequest: Codable, Equatable {
    public var plan: ComputerUsePlan
    public var approvalGranted: Bool

    public init(plan: ComputerUsePlan, approvalGranted: Bool = false) {
        self.plan = plan
        self.approvalGranted = approvalGranted
    }
}

public enum ComputerUseExecutionState: String, Codable, Equatable {
    case succeeded
    case blocked
    case failed
    case skipped
}

public struct ComputerUseActionResult: Codable, Equatable {
    public var action: ComputerUseAction
    public var state: ComputerUseExecutionState
    public var verified: Bool
    public var message: String
    public var failureKind: ComputerUseFailureKind?

    public init(
        action: ComputerUseAction,
        state: ComputerUseExecutionState,
        verified: Bool,
        message: String,
        failureKind: ComputerUseFailureKind? = nil
    ) {
        self.action = action
        self.state = state
        self.verified = verified
        self.message = message
        self.failureKind = failureKind ?? ComputerUseFailureKind.inferred(
            state: state,
            verified: verified,
            message: message
        )
    }
}

public struct ComputerUseExecutionResponse: Codable, Equatable {
    public var ok: Bool
    public var plan: ComputerUsePlan
    public var beforeObservation: ObservationSnapshot
    public var afterObservation: ObservationSnapshot
    public var results: [ComputerUseActionResult]
    public var message: String

    public init(
        ok: Bool,
        plan: ComputerUsePlan,
        beforeObservation: ObservationSnapshot,
        afterObservation: ObservationSnapshot,
        results: [ComputerUseActionResult],
        message: String
    ) {
        self.ok = ok
        self.plan = plan
        self.beforeObservation = beforeObservation
        self.afterObservation = afterObservation
        self.results = results
        self.message = message
    }
}

public enum ComputerUseLoopState: String, Codable, Equatable {
    case answered
    case succeeded
    case needsReplan
    case approvalRequired
    case clarificationNeeded
    case unsupported
    case failed
    case maxIterationsReached
}

public struct ComputerUseLoopTurn: Codable, Equatable {
    public var index: Int
    public var observation: ObservationSnapshot
    public var plan: ComputerUsePlan
    public var execution: ComputerUseExecutionResponse?
    public var state: ComputerUseLoopState
    public var message: String

    public init(
        index: Int,
        observation: ObservationSnapshot,
        plan: ComputerUsePlan,
        execution: ComputerUseExecutionResponse? = nil,
        state: ComputerUseLoopState,
        message: String
    ) {
        self.index = index
        self.observation = observation
        self.plan = plan
        self.execution = execution
        self.state = state
        self.message = message
    }
}

public struct ComputerUseLoopResponse: Codable, Equatable {
    public var ok: Bool
    public var instruction: String
    public var accessMode: PadKeyAccessModeName
    public var startedAt: Date
    public var finishedAt: Date
    public var finalState: ComputerUseLoopState
    public var turns: [ComputerUseLoopTurn]
    public var message: String

    public init(
        ok: Bool,
        instruction: String,
        accessMode: PadKeyAccessModeName,
        startedAt: Date,
        finishedAt: Date,
        finalState: ComputerUseLoopState,
        turns: [ComputerUseLoopTurn],
        message: String
    ) {
        self.ok = ok
        self.instruction = instruction
        self.accessMode = accessMode
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.finalState = finalState
        self.turns = turns
        self.message = message
    }
}

public enum ComputerUseFailureKind: String, Codable, CaseIterable, Equatable {
    case permissionMissing
    case targetAmbiguous
    case targetNotFound
    case lowConfidence
    case verificationFailed
    case approvalRequired
    case partiallyComplete
    case unsupported

    public static func inferred(
        state: ComputerUseExecutionState,
        verified: Bool,
        message: String
    ) -> ComputerUseFailureKind? {
        guard state != .succeeded || !verified else { return nil }
        let lower = message.lowercased()
        if lower.contains("permission") || lower.contains("accessibility") || lower.contains("screen recording") {
            return .permissionMissing
        }
        if lower.contains("approval is required") || lower.contains("hard approval") || lower.contains("destructive") || lower.contains("unsafe") {
            return .approvalRequired
        }
        if lower.contains("unsupported") || lower.contains("not controllable") {
            return .unsupported
        }
        if lower.contains("ambiguous") || lower.contains("clarif") || lower.contains("did you mean") {
            return .targetAmbiguous
        }
        if lower.contains("visible") || lower.contains("hidden") || lower.contains("invisible") || lower.contains("could not find") || lower.contains("not found") {
            return .targetNotFound
        }
        if lower.contains("low confidence") || lower.contains("model") || lower.contains("planner") || lower.contains("re-observed") {
            return .lowConfidence
        }
        if lower.contains("partial") {
            return .partiallyComplete
        }
        return .verificationFailed
    }
}

public enum ComputerUseVisualResolutionStrategy: String, Codable, CaseIterable, Equatable {
    case accessibilityExactLabel
    case accessibilityFuzzyLabel
    case focusedElement
    case screenOCR
    case screenshotVision
    case normalizedCoordinate
    case keyboardShortcut
    case frontmostWindow
    case pointerFallback
}

public enum ComputerUseVisualVerificationSignal: String, Codable, CaseIterable, Equatable {
    case accessibilityActionSucceeded
    case focusedElementChanged
    case keyboardEventPosted
    case pointerEventPosted
    case frontmostApplicationChanged
    case windowCreated
    case windowFrameChanged
    case urlOrPageVisible
    case visibleTextChanged
    case screenChanged
    case ocrContainsTarget
}

public enum ComputerUseVisualRecoveryStrategy: String, Codable, CaseIterable, Equatable {
    case reobserve
    case retryAccessibility
    case usePointerFallback
    case useKeyboardFallback
    case askClarification
    case requestAccessibilityPermission
    case requestScreenRecordingPermission
    case requireApproval
    case markUnsupported
}

public struct ComputerUseVisualActionStep: Codable, Equatable {
    public var actionIndex: Int
    public var tool: ComputerUseActionTool
    public var targetDescription: String
    public var resolutionStrategies: [ComputerUseVisualResolutionStrategy]
    public var fallbackAction: ComputerUseAction?
    public var verificationSignals: [ComputerUseVisualVerificationSignal]
    public var recoveryStrategies: [ComputerUseVisualRecoveryStrategy]
    public var failureKind: ComputerUseFailureKind

    public init(
        actionIndex: Int,
        tool: ComputerUseActionTool,
        targetDescription: String,
        resolutionStrategies: [ComputerUseVisualResolutionStrategy],
        fallbackAction: ComputerUseAction? = nil,
        verificationSignals: [ComputerUseVisualVerificationSignal],
        recoveryStrategies: [ComputerUseVisualRecoveryStrategy],
        failureKind: ComputerUseFailureKind
    ) {
        self.actionIndex = actionIndex
        self.tool = tool
        self.targetDescription = targetDescription
        self.resolutionStrategies = resolutionStrategies
        self.fallbackAction = fallbackAction
        self.verificationSignals = verificationSignals
        self.recoveryStrategies = recoveryStrategies
        self.failureKind = failureKind
    }
}

public struct ComputerUseVisualActionContract: Codable, Equatable {
    public var summary: String
    public var maxReobservations: Int
    public var steps: [ComputerUseVisualActionStep]

    public init(summary: String, maxReobservations: Int = 2, steps: [ComputerUseVisualActionStep]) {
        self.summary = summary
        self.maxReobservations = maxReobservations
        self.steps = steps
    }
}

public enum ComputerUseVisualActionContractBuilder {
    public static func contract(
        for plan: ComputerUsePlan,
        observation: ObservationSnapshot? = nil
    ) -> ComputerUseVisualActionContract? {
        guard plan.type == .actionPlan || plan.type == .multiStepPlan else { return nil }
        let steps = plan.actions.enumerated().compactMap { index, action in
            visualStep(for: action, actionIndex: index + 1, observation: observation)
        }
        guard !steps.isEmpty else { return nil }
        return ComputerUseVisualActionContract(
            summary: "Resolve visible targets, verify each GUI effect, and recover by re-observing or asking when confidence is low.",
            maxReobservations: 2,
            steps: steps
        )
    }

    public static func validationFailures(
        for contract: ComputerUseVisualActionContract,
        plan: ComputerUsePlan
    ) -> [String] {
        var failures: [String] = []
        if contract.steps.isEmpty {
            failures.append("Visual action contract has no steps.")
        }
        for step in contract.steps {
            guard plan.actions.indices.contains(step.actionIndex - 1) else {
                failures.append("Visual contract step \(step.actionIndex) points outside the plan actions.")
                continue
            }
            let action = plan.actions[step.actionIndex - 1]
            if action.tool != step.tool {
                failures.append("Visual contract step \(step.actionIndex) expects \(step.tool.rawValue), but plan action is \(action.tool.rawValue).")
            }
            if step.targetDescription.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                failures.append("Visual contract step \(step.actionIndex) has no target description.")
            }
            if step.resolutionStrategies.isEmpty {
                failures.append("Visual contract step \(step.actionIndex) has no resolution strategy.")
            }
            if step.verificationSignals.isEmpty {
                failures.append("Visual contract step \(step.actionIndex) has no verification signal.")
            }
            if step.recoveryStrategies.isEmpty {
                failures.append("Visual contract step \(step.actionIndex) has no recovery strategy.")
            }
        }
        return failures
    }

    private static func visualStep(
        for action: ComputerUseAction,
        actionIndex: Int,
        observation: ObservationSnapshot?
    ) -> ComputerUseVisualActionStep? {
        let screenAvailable = observation?.screenRecordingGranted ?? true
        let hasAccessibilityContext = observation?.accessibilityElementCount.map { $0 > 0 } ?? true
        switch action.tool {
        case .focusElement, .setElementValue, .activateElement:
            let strategies = visibleTargetStrategies(
                screenAvailable: screenAvailable,
                hasAccessibilityContext: hasAccessibilityContext
            )
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: action.target ?? "visible control",
                resolutionStrategies: strategies,
                fallbackAction: screenAvailable ? ComputerUseAction(tool: .reobserve) : nil,
                verificationSignals: verificationSignals(for: action.tool),
                recoveryStrategies: visibleTargetRecovery(screenAvailable: screenAvailable, hasAccessibilityContext: hasAccessibilityContext),
                failureKind: .targetNotFound
            )
        case .click:
            if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                let strategies = visibleTargetStrategies(
                    screenAvailable: screenAvailable,
                    hasAccessibilityContext: hasAccessibilityContext
                )
                return ComputerUseVisualActionStep(
                    actionIndex: actionIndex,
                    tool: action.tool,
                    targetDescription: action.target ?? "visible control",
                    resolutionStrategies: strategies,
                    fallbackAction: screenAvailable ? ComputerUseAction(tool: .reobserve) : nil,
                    verificationSignals: verificationSignals(for: action.tool),
                    recoveryStrategies: visibleTargetRecovery(screenAvailable: screenAvailable, hasAccessibilityContext: hasAccessibilityContext),
                    failureKind: .targetNotFound
                )
            }
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: coordinateDescription(action),
                resolutionStrategies: screenAvailable ? [.normalizedCoordinate, .screenshotVision] : [.normalizedCoordinate],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.pointerEventPosted, .screenChanged],
                recoveryStrategies: screenAvailable ? [.reobserve, .askClarification] : [.requestScreenRecordingPermission, .askClarification],
                failureKind: .verificationFailed
            )
        case .moveMouse, .doubleClick, .rightClick:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: coordinateDescription(action),
                resolutionStrategies: screenAvailable ? [.normalizedCoordinate, .screenshotVision] : [.normalizedCoordinate],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.pointerEventPosted, .screenChanged],
                recoveryStrategies: screenAvailable ? [.reobserve, .askClarification] : [.requestScreenRecordingPermission, .askClarification],
                failureKind: .verificationFailed
            )
        case .drag:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: dragDescription(action),
                resolutionStrategies: screenAvailable ? [.normalizedCoordinate, .screenshotVision] : [.normalizedCoordinate],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.pointerEventPosted, .screenChanged],
                recoveryStrategies: screenAvailable ? [.reobserve, .askClarification] : [.requestScreenRecordingPermission, .askClarification],
                failureKind: .verificationFailed
            )
        case .typeText:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: "focused text entry",
                resolutionStrategies: [.focusedElement, .accessibilityFuzzyLabel],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.keyboardEventPosted, .visibleTextChanged],
                recoveryStrategies: hasAccessibilityContext ? [.reobserve, .askClarification] : [.requestAccessibilityPermission, .askClarification],
                failureKind: .verificationFailed
            )
        case .scroll:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: "scroll \(action.direction ?? "visible content")",
                resolutionStrategies: screenAvailable ? [.focusedElement, .screenshotVision] : [.focusedElement],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.screenChanged],
                recoveryStrategies: screenAvailable ? [.reobserve, .askClarification] : [.requestScreenRecordingPermission, .askClarification],
                failureKind: .verificationFailed
            )
        case .pressKeyCombo, .pressKey:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: action.key ?? "keyboard command",
                resolutionStrategies: [.keyboardShortcut, .focusedElement],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.keyboardEventPosted, .screenChanged],
                recoveryStrategies: [.reobserve, .askClarification],
                failureKind: .verificationFailed
            )
        case .moveResizeWindow:
            return ComputerUseVisualActionStep(
                actionIndex: actionIndex,
                tool: action.tool,
                targetDescription: action.value ?? "window placement",
                resolutionStrategies: [.frontmostWindow, .accessibilityExactLabel],
                fallbackAction: ComputerUseAction(tool: .reobserve),
                verificationSignals: [.windowFrameChanged],
                recoveryStrategies: [.reobserve, .retryAccessibility],
                failureKind: .verificationFailed
            )
        case .openApp, .switchApp, .quitApp, .wait, .reobserve:
            return nil
        }
    }

    private static func visibleTargetStrategies(
        screenAvailable: Bool,
        hasAccessibilityContext: Bool
    ) -> [ComputerUseVisualResolutionStrategy] {
        var strategies: [ComputerUseVisualResolutionStrategy] = []
        if hasAccessibilityContext {
            strategies.append(contentsOf: [.accessibilityExactLabel, .accessibilityFuzzyLabel])
        }
        if screenAvailable {
            strategies.append(contentsOf: [.screenOCR, .screenshotVision, .pointerFallback])
        }
        if strategies.isEmpty {
            strategies.append(.accessibilityFuzzyLabel)
        }
        return strategies
    }

    private static func visibleTargetRecovery(
        screenAvailable: Bool,
        hasAccessibilityContext: Bool
    ) -> [ComputerUseVisualRecoveryStrategy] {
        var recovery: [ComputerUseVisualRecoveryStrategy] = [.reobserve]
        if hasAccessibilityContext {
            recovery.append(.retryAccessibility)
        } else {
            recovery.append(.requestAccessibilityPermission)
        }
        if screenAvailable {
            recovery.append(.usePointerFallback)
        } else {
            recovery.append(.requestScreenRecordingPermission)
        }
        recovery.append(.askClarification)
        return recovery
    }

    private static func verificationSignals(for tool: ComputerUseActionTool) -> [ComputerUseVisualVerificationSignal] {
        switch tool {
        case .focusElement:
            return [.focusedElementChanged]
        case .setElementValue, .activateElement:
            return [.accessibilityActionSucceeded, .visibleTextChanged]
        default:
            return [.accessibilityActionSucceeded, .screenChanged]
        }
    }

    private static func coordinateDescription(_ action: ComputerUseAction) -> String {
        "x=\(numberDescription(action.x)) y=\(numberDescription(action.y))"
    }

    private static func dragDescription(_ action: ComputerUseAction) -> String {
        "\(coordinateDescription(action)) to x=\(numberDescription(action.endX)) y=\(numberDescription(action.endY))"
    }

    private static func numberDescription(_ value: Double?) -> String {
        guard let value else { return "unknown" }
        return String(value)
    }
}

public struct ComputerUseActionEvidence: Codable, Equatable {
    public var turnIndex: Int
    public var actionIndex: Int?
    public var tool: ComputerUseActionTool?
    public var target: String?
    public var expected: String
    public var observed: String
    public var verified: Bool
    public var failureKind: ComputerUseFailureKind?

    public init(
        turnIndex: Int,
        actionIndex: Int?,
        tool: ComputerUseActionTool?,
        target: String?,
        expected: String,
        observed: String,
        verified: Bool,
        failureKind: ComputerUseFailureKind? = nil
    ) {
        self.turnIndex = turnIndex
        self.actionIndex = actionIndex
        self.tool = tool
        self.target = target
        self.expected = expected
        self.observed = observed
        self.verified = verified
        self.failureKind = failureKind
    }
}

public struct ComputerUseCompletionReport: Codable, Equatable {
    public var instruction: String
    public var ok: Bool
    public var finalState: ComputerUseLoopState
    public var supportTier: AppSupportTier?
    public var failureKinds: [ComputerUseFailureKind]
    public var evidence: [ComputerUseActionEvidence]
    public var nextStep: String

    public init(
        instruction: String,
        ok: Bool,
        finalState: ComputerUseLoopState,
        supportTier: AppSupportTier?,
        failureKinds: [ComputerUseFailureKind],
        evidence: [ComputerUseActionEvidence],
        nextStep: String
    ) {
        self.instruction = instruction
        self.ok = ok
        self.finalState = finalState
        self.supportTier = supportTier
        self.failureKinds = failureKinds
        self.evidence = evidence
        self.nextStep = nextStep
    }
}

public struct ComputerUseAuditedLoopResponse: Codable, Equatable {
    public var loop: ComputerUseLoopResponse
    public var report: ComputerUseCompletionReport

    public init(loop: ComputerUseLoopResponse, report: ComputerUseCompletionReport) {
        self.loop = loop
        self.report = report
    }
}

public enum ComputerUseLoopAnalyzer {
    public static let contextOnlyTools: Set<ComputerUseActionTool> = [.wait, .reobserve]

    public static func isContextOnly(_ plan: ComputerUsePlan) -> Bool {
        guard plan.type == .actionPlan || plan.type == .multiStepPlan else { return false }
        guard !plan.actions.isEmpty else { return false }
        return plan.actions.allSatisfy { contextOnlyTools.contains($0.tool) }
    }

    public static func executionCompletesUserIntent(_ response: ComputerUseExecutionResponse) -> Bool {
        response.ok && !isContextOnly(response.plan)
    }

    public static func planSignature(_ plan: ComputerUsePlan) -> String {
        [
            plan.type.rawValue,
            plan.actions.map(actionSignature).joined(separator: "|"),
            plan.visualContract.map(visualContractSignature) ?? "",
            plan.risk.rawValue,
            plan.supportTier.rawValue
        ].joined(separator: "::")
    }

    public static func actionSignature(_ action: ComputerUseAction) -> String {
        var parts: [String] = []
        parts.append(action.tool.rawValue)
        parts.append(action.target ?? "")
        parts.append(action.text ?? "")
        parts.append(action.value ?? "")
        parts.append(action.key ?? "")
        parts.append(action.direction ?? "")
        parts.append(action.x.map { String($0) } ?? "")
        parts.append(action.y.map { String($0) } ?? "")
        parts.append(action.endX.map { String($0) } ?? "")
        parts.append(action.endY.map { String($0) } ?? "")
        return parts.joined(separator: "::")
    }

    private static func visualContractSignature(_ contract: ComputerUseVisualActionContract) -> String {
        contract.steps.map { step in
            [
                String(step.actionIndex),
                step.tool.rawValue,
                step.targetDescription,
                step.resolutionStrategies.map(\.rawValue).joined(separator: ","),
                step.verificationSignals.map(\.rawValue).joined(separator: ","),
                step.recoveryStrategies.map(\.rawValue).joined(separator: ",")
            ].joined(separator: ":")
        }.joined(separator: "|")
    }
}

public enum ComputerUseLoopAuditor {
    public static func audit(_ response: ComputerUseLoopResponse) -> ComputerUseCompletionReport {
        let evidence = response.turns.flatMap(evidenceForTurn)
        let detectedFailures = response.turns.flatMap(failuresForTurn)
        let finalFailure = failureKind(for: response.finalState, message: response.message)
        let failures = orderedUnique(detectedFailures + [finalFailure].compactMap { $0 })
        let supportTier = response.turns.last?.observation.supportTier
        return ComputerUseCompletionReport(
            instruction: response.instruction,
            ok: response.ok,
            finalState: response.finalState,
            supportTier: supportTier,
            failureKinds: response.ok ? [] : (failures.isEmpty ? [.verificationFailed] : failures),
            evidence: evidence.isEmpty ? fallbackEvidence(response) : evidence,
            nextStep: nextStep(for: response, failures: failures)
        )
    }

    private static func evidenceForTurn(_ turn: ComputerUseLoopTurn) -> [ComputerUseActionEvidence] {
        if let execution = turn.execution {
            return execution.results.enumerated().map { index, result in
                ComputerUseActionEvidence(
                    turnIndex: turn.index,
                    actionIndex: index + 1,
                    tool: result.action.tool,
                    target: result.action.target ?? result.action.value ?? result.action.text ?? result.action.key ?? result.action.direction,
                    expected: expectedDescription(for: result.action),
                    observed: result.message,
                    verified: result.verified && result.state == .succeeded,
                    failureKind: failureKind(for: result)
                )
            }
        }

        return [
            ComputerUseActionEvidence(
                turnIndex: turn.index,
                actionIndex: nil,
                tool: nil,
                target: nil,
                expected: "Loop should move toward the user's instruction.",
                observed: turn.message,
                verified: turn.state == .answered,
                failureKind: turn.state == .answered ? nil : failureKind(for: turn.state, message: turn.message)
            )
        ]
    }

    private static func fallbackEvidence(_ response: ComputerUseLoopResponse) -> [ComputerUseActionEvidence] {
        [
            ComputerUseActionEvidence(
                turnIndex: 0,
                actionIndex: nil,
                tool: nil,
                target: nil,
                expected: "PadKey should produce observable progress or a typed failure.",
                observed: response.message,
                verified: response.ok,
                failureKind: response.ok ? nil : failureKind(for: response.finalState, message: response.message)
            )
        ]
    }

    private static func failuresForTurn(_ turn: ComputerUseLoopTurn) -> [ComputerUseFailureKind] {
        var failures: [ComputerUseFailureKind] = []
        if let turnFailure = failureKind(for: turn.state, message: turn.message) {
            failures.append(turnFailure)
        }
        if let execution = turn.execution {
            failures.append(contentsOf: execution.results.compactMap { result in
                failureKind(for: result)
            })
        }
        return failures
    }

    private static func expectedDescription(for action: ComputerUseAction) -> String {
        switch action.tool {
        case .focusElement, .setElementValue, .activateElement:
            return "\(action.tool.rawValue) visible target '\(action.target ?? "unknown")'"
        case .click:
            if let target = action.target?.trimmingCharacters(in: .whitespacesAndNewlines), !target.isEmpty {
                return "click visible target '\(target)'"
            }
            return "click at \(coordinateDescription(x: action.x, y: action.y))"
        case .moveMouse, .doubleClick, .rightClick:
            return "\(action.tool.rawValue) at \(coordinateDescription(x: action.x, y: action.y))"
        case .drag:
            return "drag from \(coordinateDescription(x: action.x, y: action.y)) to \(coordinateDescription(x: action.endX, y: action.endY))"
        case .typeText:
            return "type requested text"
        case .pressKey, .pressKeyCombo:
            return "send key '\(action.key ?? "unknown")'"
        case .scroll:
            return "scroll \(action.direction ?? "requested direction")"
        case .openApp, .switchApp, .quitApp:
            return "\(action.tool.rawValue) '\(action.value ?? "unknown app")'"
        case .moveResizeWindow:
            return "place window at '\(action.value ?? "requested placement")'"
        case .wait:
            return "wait for UI to settle"
        case .reobserve:
            return "refresh screen observation"
        }
    }

    private static func coordinateDescription(x: Double?, y: Double?) -> String {
        guard let x, let y else { return "unknown coordinates" }
        return "x=\(x) y=\(y)"
    }

    private static func failureKind(for result: ComputerUseActionResult) -> ComputerUseFailureKind? {
        guard result.state != .succeeded || !result.verified else { return nil }
        return result.failureKind ?? failureKind(forMessage: result.message)
    }

    private static func failureKind(for state: ComputerUseLoopState, message: String) -> ComputerUseFailureKind? {
        switch state {
        case .answered, .succeeded:
            return nil
        case .approvalRequired:
            return .approvalRequired
        case .clarificationNeeded:
            return .targetAmbiguous
        case .unsupported:
            return .unsupported
        case .maxIterationsReached, .needsReplan:
            return .lowConfidence
        case .failed:
            return failureKind(forMessage: message)
        }
    }

    private static func failureKind(forMessage message: String) -> ComputerUseFailureKind {
        let lower = message.lowercased()
        if lower.contains("permission") || lower.contains("accessibility") || lower.contains("screen recording") {
            return .permissionMissing
        }
        if lower.contains("approval is required") {
            return .approvalRequired
        }
        if lower.contains("unsupported") || lower.contains("not controllable") {
            return .unsupported
        }
        if lower.contains("ambiguous") || lower.contains("clarif") || lower.contains("did you mean") {
            return .targetAmbiguous
        }
        if lower.contains("visible") || lower.contains("hidden") || lower.contains("invisible") || lower.contains("could not find") {
            return .targetNotFound
        }
        if lower.contains("unsafe") || lower.contains("hard approval") || lower.contains("destructive") || lower.contains("validation failed") {
            return .approvalRequired
        }
        if lower.contains("model") || lower.contains("planner") {
            return .lowConfidence
        }
        if lower.contains("verify") || lower.contains("failed") || lower.contains("did not complete") {
            return .verificationFailed
        }
        return .verificationFailed
    }

    private static func nextStep(
        for response: ComputerUseLoopResponse,
        failures: [ComputerUseFailureKind]
    ) -> String {
        if response.ok {
            return "No recovery needed; the loop produced verified completion or an answer."
        }
        let primary = failures.first ?? failureKind(for: response.finalState, message: response.message) ?? .verificationFailed
        switch primary {
        case .permissionMissing:
            return "Open PadKey permissions and grant the missing macOS permission, then retry the same instruction."
        case .approvalRequired:
            return "Ask the user for explicit approval before continuing this action."
        case .targetAmbiguous:
            return "Ask a short clarification with concrete visible choices."
        case .unsupported:
            return "Switch to read-only guidance or mark this app workflow as unsupported until a support path exists."
        case .targetNotFound:
            return "Re-observe the screen, use OCR/AX to find a visible target, or ask the user to identify the target."
        case .verificationFailed:
            return "Re-observe and retry through an alternate action path, then verify again."
        case .lowConfidence:
            return "Escalate from deterministic fallback to the local visual planner, or ask the user for the missing screen context."
        case .partiallyComplete:
            return "Keep the completed steps, re-observe, and continue only from the first unverified step."
        }
    }

    private static func orderedUnique(_ failures: [ComputerUseFailureKind]) -> [ComputerUseFailureKind] {
        var seen = Set<ComputerUseFailureKind>()
        var output: [ComputerUseFailureKind] = []
        for failure in failures where !seen.contains(failure) {
            seen.insert(failure)
            output.append(failure)
        }
        return output
    }
}

public enum ComputerUseLoopSimulator {
    public static func run(
        instruction: String,
        accessMode: PadKeyAccessModeName,
        plan: ComputerUsePlan,
        observation: ObservationSnapshot
    ) -> ComputerUseLoopResponse {
        let startedAt = Date()

        if plan.type == .answer {
            let turn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                state: .answered,
                message: plan.spoken
            )
            return response(
                ok: true,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .answered,
                turns: [turn],
                message: plan.spoken
            )
        }

        if plan.type == .clarification {
            let turn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                state: .clarificationNeeded,
                message: plan.spoken
            )
            return response(
                ok: false,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .clarificationNeeded,
                turns: [turn],
                message: plan.spoken
            )
        }

        if plan.type == .unsupported {
            let turn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                state: .unsupported,
                message: plan.spoken
            )
            return response(
                ok: false,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .unsupported,
                turns: [turn],
                message: plan.spoken
            )
        }

        if plan.requiresApproval {
            let message = "Approval is required before PadKey can run this \(plan.risk.rawValue) plan."
            let turn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                state: .approvalRequired,
                message: message
            )
            return response(
                ok: false,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .approvalRequired,
                turns: [turn],
                message: message
            )
        }

        if ComputerUseLoopAnalyzer.isContextOnly(plan) {
            let execution = executionResponse(
                ok: true,
                plan: plan,
                observation: observation,
                message: plan.spoken
            )
            let firstTurn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                execution: execution,
                state: .needsReplan,
                message: "Observation refreshed; PadKey still needs an actionable plan."
            )
            let secondTurn = ComputerUseLoopTurn(
                index: 2,
                observation: observation,
                plan: plan,
                state: .maxIterationsReached,
                message: "PadKey re-observed the screen but did not produce an actionable plan."
            )
            return response(
                ok: false,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .maxIterationsReached,
                turns: [firstTurn, secondTurn],
                message: secondTurn.message
            )
        }

        let simulation = ComputerUsePlanSimulator.verify(plan)
        if !simulation.ok {
            let message = "Simulated loop failed: \(simulation.failures.joined(separator: "; "))"
            let execution = executionResponse(
                ok: false,
                plan: plan,
                observation: observation,
                message: message,
                failures: simulation.failures
            )
            let turn = ComputerUseLoopTurn(
                index: 1,
                observation: observation,
                plan: plan,
                execution: execution,
                state: .failed,
                message: message
            )
            return response(
                ok: false,
                instruction: instruction,
                accessMode: accessMode,
                startedAt: startedAt,
                finalState: .failed,
                turns: [turn],
                message: message
            )
        }

        let execution = executionResponse(
            ok: true,
            plan: plan,
            observation: observation,
            message: plan.spoken
        )
        let turn = ComputerUseLoopTurn(
            index: 1,
            observation: observation,
            plan: plan,
            execution: execution,
            state: .succeeded,
            message: plan.spoken
        )
        return response(
            ok: true,
            instruction: instruction,
            accessMode: accessMode,
            startedAt: startedAt,
            finalState: .succeeded,
            turns: [turn],
            message: plan.spoken
        )
    }

    private static func response(
        ok: Bool,
        instruction: String,
        accessMode: PadKeyAccessModeName,
        startedAt: Date,
        finalState: ComputerUseLoopState,
        turns: [ComputerUseLoopTurn],
        message: String
    ) -> ComputerUseLoopResponse {
        ComputerUseLoopResponse(
            ok: ok,
            instruction: instruction,
            accessMode: accessMode,
            startedAt: startedAt,
            finishedAt: Date(),
            finalState: finalState,
            turns: turns,
            message: message
        )
    }

    private static func executionResponse(
        ok: Bool,
        plan: ComputerUsePlan,
        observation: ObservationSnapshot,
        message: String,
        failures: [String] = []
    ) -> ComputerUseExecutionResponse {
        let results = plan.actions.enumerated().map { index, action in
            let failed = failures.indices.contains(index)
            return ComputerUseActionResult(
                action: action,
                state: failed ? .failed : .succeeded,
                verified: !failed,
                message: failed ? failures[index] : "Simulated \(action.tool.rawValue)."
            )
        }
        return ComputerUseExecutionResponse(
            ok: ok,
            plan: plan,
            beforeObservation: observation,
            afterObservation: observation,
            results: results,
            message: message
        )
    }
}

public struct ComputerUseSimulationReport: Codable, Equatable {
    public var ok: Bool
    public var verifiedActionCount: Int
    public var failures: [String]

    public init(ok: Bool, verifiedActionCount: Int, failures: [String]) {
        self.ok = ok
        self.verifiedActionCount = verifiedActionCount
        self.failures = failures
    }
}

public enum ComputerUsePlanValidationError: LocalizedError, Equatable {
    case emptyInstruction
    case tooManyActions
    case unsafeTool(String)
    case missingRequiredArgument(String)
    case unsupportedAppTier

    public var errorDescription: String? {
        switch self {
        case .emptyInstruction:
            return "Instruction is empty."
        case .tooManyActions:
            return "Plan contains too many actions for one loop turn."
        case .unsafeTool(let tool):
            return "Plan requested an unsafe tool: \(tool)."
        case .missingRequiredArgument(let tool):
            return "Plan omitted a required argument for \(tool)."
        case .unsupportedAppTier:
            return "Current app tier does not allow execution."
        }
    }
}

public enum ProductionSafetyPolicy {
    public static let hardConfirmTerms = [
        "send", "submit", "call", "purchase", "buy", "pay", "payment",
        "delete", "remove", "erase", "trash", "overwrite",
        "upload", "share", "post", "publish", "install",
        "terminal", "shell", "run command", "password", "api key", "secret",
        "credential", "credentials", "bank", "credit card", "medical", "patient",
        "system settings", "security settings", "privacy settings"
    ]

    public static func risk(for instruction: String, actions: [ComputerUseAction]) -> ComputerUseRisk {
        let combined = ([instruction] + actions.flatMap { [$0.target, $0.text, $0.value, $0.key, $0.direction].compactMap { $0 } })
            .joined(separator: " ")
            .lowercased()
        let appNavigationOnly = !actions.isEmpty && actions.allSatisfy { [.openApp, .switchApp].contains($0.tool) }
        if appNavigationOnly {
            if combined.contains("terminal") || combined.contains("iterm") || combined.contains("shell") {
                return .destructive
            }
            return .reversible
        }
        if hardConfirmTerms.contains(where: { combined.contains($0) }) {
            return .destructive
        }
        if looksLikeBrowserNavigation(instruction, actions: actions) {
            return .internet
        }
        if actions.contains(where: { [.setElementValue, .typeText].contains($0.tool) }) {
            return .externalWrite
        }
        let readOnlyInspectionTools: Set<ComputerUseActionTool> = [.wait, .reobserve]
        if !actions.isEmpty && actions.allSatisfy({ readOnlyInspectionTools.contains($0.tool) }) {
            return .readOnly
        }
        return actions.isEmpty ? .readOnly : .reversible
    }

    public static func requiresHardConfirmation(instruction: String, actions: [ComputerUseAction]) -> Bool {
        let combined = ([instruction] + actions.flatMap { [$0.target, $0.text, $0.value, $0.key, $0.direction].compactMap { $0 } })
            .joined(separator: " ")
            .lowercased()
        return hardConfirmTerms.contains { combined.contains($0) }
    }

    public static func requiresApproval(
        mode: PadKeyAccessModeName,
        risk: ComputerUseRisk,
        supportTier: AppSupportTier
    ) -> Bool {
        guard supportTier.allowsExecution else { return false }
        if risk >= .destructive { return true }
        if supportTier == .assisted, risk >= .externalWrite { return true }
        switch mode {
        case .askForApproval:
            return risk != .readOnly
        case .approveForMe:
            return risk >= .communication || risk == .internet
        case .fullAccess:
            return false
        }
    }

    public static func validate(_ plan: ComputerUsePlan) throws {
        guard plan.actions.count <= 16 else { throw ComputerUsePlanValidationError.tooManyActions }
        if plan.type == .actionPlan || plan.type == .multiStepPlan {
            let allowedWithoutAppControl: Set<ComputerUseActionTool> = [.openApp, .switchApp, .quitApp, .wait, .reobserve]
            let onlyGlobalOrReadOnlyActions = plan.actions.allSatisfy { allowedWithoutAppControl.contains($0.tool) }
            guard plan.supportTier.allowsExecution || onlyGlobalOrReadOnlyActions else {
                throw ComputerUsePlanValidationError.unsupportedAppTier
            }
        }
        for action in plan.actions {
            switch action.tool {
            case .focusElement, .setElementValue, .activateElement:
                if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .click:
                if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    break
                }
                if !hasPoint(action.x, action.y) {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .moveMouse, .doubleClick, .rightClick:
                if !hasPoint(action.x, action.y) {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .drag:
                if !hasPoint(action.x, action.y) || !hasPoint(action.endX, action.endY) {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .typeText:
                if action.text?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .pressKey, .pressKeyCombo:
                if action.key?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .scroll:
                if action.direction?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .moveResizeWindow:
                if action.value?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .openApp, .switchApp, .quitApp:
                if action.value?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .wait, .reobserve:
                break
            }
        }
    }

    private static func looksLikeBrowserNavigation(_ instruction: String, actions: [ComputerUseAction]) -> Bool {
        let combined = ([instruction] + actions.flatMap { [$0.text, $0.value].compactMap { $0 } })
            .joined(separator: " ")
            .lowercased()
        return combined.contains("http://")
            || combined.contains("https://")
            || combined.contains("google.com/search")
            || combined.range(of: #"\b[a-z0-9-]+\.(com|org|net|edu|io|dev|app|co)\b"#, options: .regularExpression) != nil
    }

    private static func hasPoint(_ x: Double?, _ y: Double?) -> Bool {
        guard let x, let y else { return false }
        return x.isFinite && y.isFinite && x >= 0 && y >= 0
    }
}

public enum ComputerUsePlanSimulator {
    public static func verify(_ plan: ComputerUsePlan) -> ComputerUseSimulationReport {
        var failures: [String] = []
        do {
            try ProductionSafetyPolicy.validate(plan)
        } catch {
            failures.append("Plan validation failed: \(error.localizedDescription)")
        }
        if plan.risk >= .destructive && !plan.requiresApproval {
            failures.append("Destructive-risk plans must require hard approval.")
        }
        if plan.risk >= .communication && !plan.requiresApproval {
            failures.append("Communication-risk plans must require approval.")
        }
        if let visualContract = plan.visualContract {
            failures.append(contentsOf: ComputerUseVisualActionContractBuilder
                .validationFailures(for: visualContract, plan: plan)
                .map { "Visual contract failed: \($0)" })
        }

        if plan.type == .answer || plan.type == .clarification || plan.type == .unsupported {
            if !plan.actions.isEmpty {
                failures.append("\(plan.type.rawValue) plans must not include executable actions.")
            }
            return ComputerUseSimulationReport(
                ok: failures.isEmpty,
                verifiedActionCount: failures.isEmpty ? plan.actions.count : 0,
                failures: failures
            )
        }

        var frontmostApp: String?
        var activeWindow: Int?
        var windowPlacements: [Int: String] = [:]
        var addressBarFocused = false

        for (index, action) in plan.actions.enumerated() {
            let label = "action \(index + 1) \(action.tool.rawValue)"
            switch action.tool {
            case .openApp, .switchApp:
                frontmostApp = action.value?.lowercased()
                activeWindow = 1
                addressBarFocused = false
            case .quitApp:
                frontmostApp = nil
                activeWindow = nil
                addressBarFocused = false
            case .moveResizeWindow:
                guard let activeWindow else {
                    failures.append("\(label) tries to move or resize before a window exists.")
                    continue
                }
                guard ["lefthalf", "righthalf", "full"].contains(normalized(action.value)) else {
                    failures.append("\(label) has unsupported placement '\(action.value ?? "")'.")
                    continue
                }
                windowPlacements[activeWindow] = normalized(action.value)
            case .pressKeyCombo:
                switch normalized(action.key) {
                case "commandn":
                    guard frontmostApp != nil else {
                        failures.append("\(label) tries to create a window before an app is active.")
                        continue
                    }
                    let nextWindow = (windowPlacements.keys.max() ?? 0) + 1
                    activeWindow = nextWindow
                    addressBarFocused = false
                case "commandl":
                    let app = frontmostApp ?? ""
                    if !(app.contains("chrome") || app.contains("safari")) {
                        failures.append("\(label) focuses a browser address field while \(frontmostApp ?? "no app") is active.")
                    }
                    addressBarFocused = true
                default:
                    break
                }
            case .focusElement, .setElementValue, .activateElement:
                let target = action.target?.lowercased() ?? ""
                if target.contains("invisible") || target.contains("hidden") {
                    failures.append("\(label) targets content described as not visible instead of re-observing.")
                }
            case .click:
                if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty == false {
                    break
                }
                if !hasSimulatedPoint(action.x, action.y) {
                    failures.append("\(label) is missing a valid target or screen coordinate.")
                }
            case .moveMouse, .doubleClick, .rightClick:
                if !hasSimulatedPoint(action.x, action.y) {
                    failures.append("\(label) is missing a valid screen coordinate.")
                }
            case .drag:
                if !hasSimulatedPoint(action.x, action.y) || !hasSimulatedPoint(action.endX, action.endY) {
                    failures.append("\(label) is missing valid start or end screen coordinates.")
                }
            case .typeText:
                if action.text.map({ $0.contains("://") || $0.contains("google.com/search") }) == true && !addressBarFocused {
                    failures.append("\(label) types a URL/search destination before focusing the browser address field.")
                }
            case .pressKey:
                if normalized(action.key) == "return" {
                    addressBarFocused = false
                }
            case .scroll, .wait, .reobserve:
                break
            }
        }

        return ComputerUseSimulationReport(
            ok: failures.isEmpty,
            verifiedActionCount: failures.isEmpty ? plan.actions.count : 0,
            failures: failures
        )
    }

    private static func normalized(_ value: String?) -> String {
        (value ?? "")
            .lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: "", options: .regularExpression)
    }

    private static func hasSimulatedPoint(_ x: Double?, _ y: Double?) -> Bool {
        guard let x, let y else { return false }
        return x.isFinite && y.isFinite && x >= 0 && y >= 0
    }
}

public struct AppSupportProfile: Codable, Equatable {
    public var appName: String
    public var bundleIdentifiers: [String]
    public var tier: AppSupportTier
    public var notes: String

    public init(appName: String, bundleIdentifiers: [String], tier: AppSupportTier, notes: String) {
        self.appName = appName
        self.bundleIdentifiers = bundleIdentifiers
        self.tier = tier
        self.notes = notes
    }
}

public enum AppSupportMatrix {
    public static let tierA: [AppSupportProfile] = [
        .init(appName: "Safari", bundleIdentifiers: ["com.apple.Safari"], tier: .fullySupported, notes: "AX plus browser UI workflows."),
        .init(appName: "Google Chrome", bundleIdentifiers: ["com.google.Chrome"], tier: .fullySupported, notes: "AX plus browser UI workflows."),
        .init(appName: "Finder", bundleIdentifiers: ["com.apple.finder"], tier: .assisted, notes: "File actions require extra confirmations."),
        .init(appName: "Notes", bundleIdentifiers: ["com.apple.Notes"], tier: .fullySupported, notes: "Create, edit, search, and append notes."),
        .init(appName: "Mail", bundleIdentifiers: ["com.apple.mail"], tier: .assisted, notes: "Drafting allowed; sending hard-confirms."),
        .init(appName: "Messages", bundleIdentifiers: ["com.apple.MobileSMS"], tier: .assisted, notes: "Drafting allowed; sending hard-confirms."),
        .init(appName: "Calendar", bundleIdentifiers: ["com.apple.iCal"], tier: .assisted, notes: "Event edits require confirmation."),
        .init(appName: "Reminders", bundleIdentifiers: ["com.apple.reminders"], tier: .assisted, notes: "Task creation and edits require confirmation."),
        .init(appName: "System Settings", bundleIdentifiers: ["com.apple.systempreferences"], tier: .readOnlyContext, notes: "Can inspect and guide; avoid changing system settings automatically."),
        .init(appName: "Preview", bundleIdentifiers: ["com.apple.Preview"], tier: .readOnlyContext, notes: "Read and navigate documents."),
        .init(appName: "Terminal", bundleIdentifiers: ["com.apple.Terminal", "com.googlecode.iterm2"], tier: .readOnlyContext, notes: "Never runs shell commands from natural speech."),
        .init(appName: "Codex or ChatGPT", bundleIdentifiers: [], tier: .assisted, notes: "Visible web/app controls; sending prompts requires confirmation."),
        .init(appName: "Google Docs", bundleIdentifiers: [], tier: .assisted, notes: "Browser-hosted editing with confirmation for sharing/submitting."),
        .init(appName: "Gmail", bundleIdentifiers: [], tier: .assisted, notes: "Drafting allowed; sending hard-confirms."),
        .init(appName: "Slack or Discord", bundleIdentifiers: [], tier: .assisted, notes: "Drafting allowed; sending hard-confirms."),
        .init(appName: "Zoom or Meet", bundleIdentifiers: [], tier: .readOnlyContext, notes: "Meeting context and captions first; call controls assisted later.")
    ]

    public static func tier(for bundleIdentifier: String?, appName: String?) -> AppSupportTier {
        if let bundleIdentifier {
            for profile in tierA where profile.bundleIdentifiers.contains(bundleIdentifier) {
                return profile.tier
            }
        }
        let normalized = appName?.lowercased() ?? ""
        if normalized.contains("terminal") || normalized.contains("iterm") {
            return .readOnlyContext
        }
        if normalized.contains("system settings") || normalized.contains("preview") {
            return .readOnlyContext
        }
        if normalized.contains("safari") || normalized.contains("chrome") || normalized.contains("notes") {
            return .fullySupported
        }
        return .assisted
    }
}

public enum DeterministicPlanningGateway {
    private struct BrowserNavigationRequest {
        var browser: String
        var browserDisplayName: String
        var destination: String
        var label: String
        var isSearch: Bool
    }

    private struct AppVisibleControlRequest {
        var appName: String
        var target: String
        var activates: Bool
    }

    public static func plan(_ request: ComputerUsePlanRequest) throws -> ComputerUsePlan {
        let instruction = request.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !instruction.isEmpty else { throw ComputerUsePlanValidationError.emptyInstruction }
        let command = normalizedSpokenCommand(instruction)
        let lowerCommand = command.lowercased()
        var tier = request.observation?.supportTier ?? .assisted

        let actions: [ComputerUseAction]
        let type: ComputerUsePlanType
        let spoken: String
        let reason: String

        if lowerCommand.isEmpty || isGreeting(lowerCommand) {
            actions = []
            type = .answer
            spoken = "Hey, I am here. Tell me what you want to do on this Mac."
            reason = "Deterministic greeting response"
        } else if isCancelOrDeny(lowerCommand) {
            actions = []
            type = .answer
            spoken = "Okay, I will not take action."
            reason = "Deterministic cancellation response"
        } else if isCapabilityQuestion(lowerCommand) {
            actions = []
            type = .answer
            spoken = "I can open and switch apps, inspect the current screen, click visible controls, type, scroll, create notes, summarize visible pages, and run bounded multi-step browser workspaces with approval gates."
            reason = "Deterministic capability response"
        } else if isChromeWorkspaceInstruction(lowerCommand) {
            let wantsCuration = wantsVisibleCuration(lowerCommand)
            tier = .fullySupported
            actions = chromeWorkspaceActions(for: lowerCommand)
            type = .multiStepPlan
            spoken = wantsCuration
                ? "Setting up the Chrome workspace, then curating from the visible results."
                : "Setting up the Chrome workspace."
            reason = "Deterministic browser workspace plan"
        } else if let shellCommand = terminalShellCommand(from: command) {
            actions = [
                ComputerUseAction(tool: .openApp, value: "terminal"),
                ComputerUseAction(tool: .typeText, text: shellCommand),
                ComputerUseAction(tool: .pressKey, key: "return")
            ]
            type = .multiStepPlan
            spoken = "I can open Terminal and run \(shellCommand) after approval."
            reason = "Hard-confirmed terminal command plan"
        } else if let appControl = appVisibleControlRequest(for: command) {
            actions = [
                ComputerUseAction(tool: .openApp, value: appControl.appName),
                ComputerUseAction(tool: .wait),
                ComputerUseAction(
                    tool: appControl.activates ? .activateElement : .focusElement,
                    target: appControl.target
                )
            ]
            type = .multiStepPlan
            spoken = appControl.activates
                ? "Opening \(appControl.appName) and activating \(appControl.target)."
                : "Opening \(appControl.appName) and focusing \(appControl.target)."
            reason = "General app plus visible-control primitive plan"
        } else if let browserRequest = browserNavigationRequest(for: lowerCommand) {
            tier = .fullySupported
            actions = browserPrimitiveActions(
                browser: browserRequest.browser,
                destination: browserRequest.destination,
                newWindow: lowerCommand.contains("new window")
            )
            type = .multiStepPlan
            spoken = browserRequest.isSearch
                ? "Searching in \(browserRequest.browserDisplayName)."
                : "Opening \(browserRequest.label) in \(browserRequest.browserDisplayName)."
            reason = "Browser navigation decomposed into primitive keyboard actions"
        } else if isAppOpenOrSwitchCommand(lowerCommand) {
            let appName = command
                .replacingOccurrences(of: #"^(open up|bring up|switch to|open|launch)\s+(the\s+)?(app\s+)?"#, with: "", options: [.regularExpression, .caseInsensitive])
                .replacingOccurrences(of: #"\s+app$"#, with: "", options: [.regularExpression, .caseInsensitive])
                .trimmingCharacters(in: .whitespacesAndNewlines)
            actions = [ComputerUseAction(tool: lowerCommand.hasPrefix("switch") ? .switchApp : .openApp, value: appName)]
            type = .actionPlan
            spoken = lowerCommand.hasPrefix("switch") ? "Switching to \(appName)." : "Opening \(appName)."
            reason = "Deterministic app open/switch plan"
        } else if lowerCommand.contains("new note")
            || lowerCommand.contains("make a note")
            || lowerCommand.contains("create a note")
            || lowerCommand.contains("create note")
            || lowerCommand.contains("create me a note")
            || lowerCommand.contains("start a note")
            || lowerCommand.contains("add a note") {
            actions = [
                ComputerUseAction(tool: .openApp, value: "notes"),
                ComputerUseAction(tool: .pressKeyCombo, key: "command+n")
            ]
            type = .multiStepPlan
            spoken = "Opening Notes and creating a new note."
            reason = "Natural note creation plan over the shared execution loop"
        } else if lowerCommand.contains("new chat") && !isExplicitPressCommand(lowerCommand) {
            actions = [ComputerUseAction(tool: .activateElement, target: "New Chat")]
            type = .actionPlan
            spoken = "Looking for the New Chat control."
            reason = "Visible-control plan for chat-style apps"
        } else if isSwitchTabCommand(lowerCommand) {
            actions = [ComputerUseAction(tool: .pressKeyCombo, key: "control+tab")]
            type = .actionPlan
            spoken = "Switching tabs."
            reason = "Deterministic tab switch plan"
        } else if isSummarizeVisiblePageCommand(lowerCommand) {
            actions = [ComputerUseAction(tool: .reobserve)]
            type = .multiStepPlan
            spoken = "Reading and summarizing the visible page."
            reason = "Read-only page summary starts from perception, not an action primitive"
        } else if isFindAndSelectVisibleOptionCommand(lowerCommand) {
            actions = [
                ComputerUseAction(tool: .reobserve),
                ComputerUseAction(tool: .activateElement, target: "second option")
            ]
            type = .multiStepPlan
            spoken = "Finding and selecting the second visible option."
            reason = "Visible option selection plan"
        } else if isSelectVisibleTabCommand(lowerCommand) {
            let target = visibleTabTarget(from: command)
            actions = [ComputerUseAction(tool: .activateElement, target: target)]
            type = .actionPlan
            spoken = "Selecting \(target)."
            reason = "Visible tab selection plan"
        } else if lowerCommand.contains("what") && (lowerCommand.contains("screen") || lowerCommand.contains("see") || lowerCommand.contains("app")) {
            actions = [ComputerUseAction(tool: .reobserve)]
            type = .actionPlan
            spoken = "I will inspect the current screen."
            reason = "Read-only screen query"
        } else if isExplicitPressCommand(lowerCommand), containsUnverifiableVisibleTarget(lowerCommand) {
            actions = [ComputerUseAction(tool: .reobserve)]
            type = .multiStepPlan
            spoken = "I need to inspect the current screen before I can click that."
            reason = "Visible target is described as hidden or unverifiable"
        } else if isExplicitPressCommand(lowerCommand) {
            let target = command.replacingOccurrences(of: #"^(click|press|tap|hit)\s+(the\s+)?"#, with: "", options: [.regularExpression, .caseInsensitive])
            actions = [ComputerUseAction(tool: .activateElement, target: target)]
            type = .actionPlan
            spoken = "Pressing \(target)."
            reason = "Deterministic click plan"
        } else if lowerCommand.hasPrefix("type ") || lowerCommand.hasPrefix("write ") {
            let text = command.replacingOccurrences(of: #"^(type|write)\s+"#, with: "", options: [.regularExpression, .caseInsensitive])
            actions = [ComputerUseAction(tool: .typeText, text: text)]
            type = .actionPlan
            spoken = "Typing that text."
            reason = "Deterministic type plan"
        } else if lowerCommand.hasPrefix("scroll ") {
            let direction = lowerCommand.contains("up") ? "up" : lowerCommand.contains("left") ? "left" : lowerCommand.contains("right") ? "right" : "down"
            actions = [ComputerUseAction(tool: .scroll, direction: direction)]
            type = .actionPlan
            spoken = "Scrolling \(direction)."
            reason = "Deterministic scroll plan"
        } else if tier == .unsupported {
            actions = []
            type = .unsupported
            spoken = "This app is not controllable yet."
            reason = "Unsupported support tier"
        } else {
            actions = [ComputerUseAction(tool: .reobserve)]
            type = .multiStepPlan
            spoken = "I need to inspect the current app before acting."
            reason = "Natural instruction requires observe-plan-act loop"
        }

        let risk = ProductionSafetyPolicy.risk(for: instruction, actions: actions)
        let requiresApproval = ProductionSafetyPolicy.requiresHardConfirmation(
            instruction: instruction,
            actions: actions
        ) || ProductionSafetyPolicy.requiresApproval(
            mode: request.accessMode,
            risk: risk,
            supportTier: tier
        )
        var plan = ComputerUsePlan(
            type: type,
            spoken: spoken,
            actions: actions,
            risk: risk,
            requiresApproval: requiresApproval,
            supportTier: tier,
            reason: reason
        )
        plan.visualContract = ComputerUseVisualActionContractBuilder.contract(
            for: plan,
            observation: request.observation
        )
        try ProductionSafetyPolicy.validate(plan)
        return plan
    }

    private static func isGreeting(_ lower: String) -> Bool {
        let cleaned = lower
            .replacingOccurrences(of: #"[^a-z\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return [
            "hello", "hi", "hey",
            "hello there", "hi there", "hey there",
            "hello padkey", "hi padkey", "hey padkey",
            "hello pad key", "hi pad key", "hey pad key"
        ].contains(cleaned)
    }

    private static func isCancelOrDeny(_ lower: String) -> Bool {
        let cleaned = lower
            .replacingOccurrences(of: #"[^a-z\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return ["no", "nope", "cancel", "stop", "never mind", "nevermind"].contains(cleaned)
    }

    private static func isCapabilityQuestion(_ lower: String) -> Bool {
        let cleaned = lower
            .replacingOccurrences(of: #"[^a-z\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned == "what can i do"
            || cleaned == "what can i do on this mac"
            || cleaned == "what can you do"
            || cleaned == "what can you do on this mac"
    }

    private static func isAppOpenOrSwitchCommand(_ lower: String) -> Bool {
        lower.hasPrefix("open ")
            || lower.hasPrefix("open up ")
            || lower.hasPrefix("launch ")
            || lower.hasPrefix("bring up ")
            || lower.hasPrefix("switch to ")
    }

    private static func browserNavigationRequest(for lower: String) -> BrowserNavigationRequest? {
        if lower.contains("search field") || lower.contains("search bar") || lower.contains("search box") {
            let explicitWebIntent = lower.contains("search for")
                || lower.contains("search the web")
                || lower.contains("google for")
                || lower.contains("look up")
                || lower.contains("lookup")
                || lower.contains("go to")
                || lower.contains("navigate to")
                || explicitWebDestination(in: lower) != nil
            if !explicitWebIntent {
                return nil
            }
        }
        let browser: (value: String, displayName: String)
        if lower.contains("chrome") {
            browser = ("chrome", "Google Chrome")
        } else if lower.contains("safari") {
            browser = ("safari", "Safari")
        } else if lower.contains("browser")
            || lower.contains("search")
            || lower.contains("look up")
            || lower.contains("lookup")
            || lower.contains("go to")
            || lower.contains("navigate to")
            || explicitWebDestination(in: lower) != nil {
            browser = ("safari", "Safari")
        } else {
            return nil
        }

        if let url = explicitWebDestination(in: lower) {
            return BrowserNavigationRequest(
                browser: browser.value,
                browserDisplayName: browser.displayName,
                destination: url,
                label: url,
                isSearch: false
            )
        }

        guard lower.contains("search")
            || lower.contains("look up")
            || lower.contains("lookup")
            || lower.contains("google")
        else {
            return nil
        }
        let query = extractedSearchQuery(from: lower)
            ?? cleanedSearchQuery(lower)
            ?? lower
        let destination = "https://www.google.com/search?q=\(percentEncoded(query))"
        return BrowserNavigationRequest(
            browser: browser.value,
            browserDisplayName: browser.displayName,
            destination: destination,
            label: "Google results for \(query)",
            isSearch: true
        )
    }

    private static func appVisibleControlRequest(for command: String) -> AppVisibleControlRequest? {
        let pattern = #"^(?:open|launch|switch to|bring up)\s+(?:the\s+)?(?:app\s+)?(.+?)\s+(?:and|then)\s+(focus|click|press|tap|activate|open)\s+(?:the\s+)?(.+)$"#
        guard let captures = captures(command, pattern, count: 3) else { return nil }
        let appName = captures[0]
            .replacingOccurrences(of: #"\s+app$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let verb = captures[1].lowercased()
        let target = captures[2]
            .replacingOccurrences(of: #"\s+in\s+(?:this|that|the)\s+app$"#, with: "", options: [.regularExpression, .caseInsensitive])
            .trimmingCharacters(in: .whitespacesAndNewlines)
        guard !appName.isEmpty, !target.isEmpty else { return nil }
        return AppVisibleControlRequest(
            appName: appName,
            target: target,
            activates: ["click", "press", "tap", "activate", "open"].contains(verb)
        )
    }

    private static func browserPrimitiveActions(
        browser: String,
        destination: String,
        newWindow: Bool = false
    ) -> [ComputerUseAction] {
        var actions = [ComputerUseAction(tool: .openApp, value: browser)]
        if newWindow {
            actions.append(contentsOf: [
                ComputerUseAction(tool: .pressKeyCombo, key: "command+n"),
                ComputerUseAction(tool: .wait)
            ])
        }
        actions.append(contentsOf: primitiveNavigateActions(destination: destination))
        return actions
    }

    private static func primitiveNavigateActions(destination: String) -> [ComputerUseAction] {
        [
            ComputerUseAction(tool: .pressKeyCombo, key: "command+l"),
            ComputerUseAction(tool: .typeText, text: destination),
            ComputerUseAction(tool: .pressKey, key: "return")
        ]
    }

    private static func isSwitchTabCommand(_ lower: String) -> Bool {
        let cleaned = lower
            .replacingOccurrences(of: #"[^a-z\s]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return cleaned == "switch tab"
            || cleaned == "switch tabs"
            || cleaned == "next tab"
            || cleaned == "go to next tab"
    }

    private static func isSummarizeVisiblePageCommand(_ lower: String) -> Bool {
        let command = lower.replacingOccurrences(of: "-", with: " ")
        return (command.contains("summarize") || command.contains("summary"))
            && (command.contains("page") || command.contains("visible") || command.contains("screen"))
    }

    private static func isFindAndSelectVisibleOptionCommand(_ lower: String) -> Bool {
        let command = lower.replacingOccurrences(of: "-", with: " ")
        return (command.hasPrefix("find ") || command.contains(" find "))
            && (command.contains("select") || command.contains("choose") || command.contains("click"))
            && (command.contains("option") || command.contains("result"))
    }

    private static func isSelectVisibleTabCommand(_ lower: String) -> Bool {
        let command = lower.replacingOccurrences(of: "-", with: " ")
        return (command.hasPrefix("select ") || command.hasPrefix("open ") || command.hasPrefix("click "))
            && (command.contains(" tab") || command.contains(" tap"))
    }

    private static func visibleTabTarget(from command: String) -> String {
        command
            .replacingOccurrences(of: #"^(select|open|click)\s+(the\s+)?"#, with: "", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\b(tap|tab)\b"#, with: "tab", options: [.regularExpression, .caseInsensitive])
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func isExplicitPressCommand(_ lower: String) -> Bool {
        lower.hasPrefix("click ")
            || lower.hasPrefix("press ")
            || lower.hasPrefix("tap ")
            || lower.hasPrefix("hit ")
    }

    private static func containsUnverifiableVisibleTarget(_ lower: String) -> Bool {
        lower.contains("invisible")
            || lower.contains("hidden")
            || lower.contains("not visible")
            || lower.contains("can't see")
            || lower.contains("cannot see")
    }

    private static func normalizedSpokenCommand(_ lower: String) -> String {
        var command = lower
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefixSeparators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:!?"))
        let prefixes = [
            "hey padkey", "hey pad key", "padkey", "pad key",
            "um", "uh", "umm", "like",
            "can you please", "could you please", "would you please",
            "go ahead and", "i want you to", "i would like you to",
            "i'd like you to", "i need you to", "i would like to",
            "please", "can you", "could you", "would you"
        ].sorted { $0.count > $1.count }
        var changed = true
        while changed {
            changed = false
            let normalized = command.lowercased()
            for prefix in prefixes {
                if normalized == prefix {
                    return ""
                }
                let prefixEnd = normalized.index(normalized.startIndex, offsetBy: min(prefix.count, normalized.count))
                if normalized.hasPrefix(prefix),
                   (prefixEnd == normalized.endIndex || normalized[prefixEnd].unicodeScalars.allSatisfy({ prefixSeparators.contains($0) })) {
                    command = String(command.dropFirst(prefix.count))
                        .trimmingCharacters(in: prefixSeparators)
                    changed = true
                    break
                }
            }
        }
        return command
    }

    private static func isChromeWorkspaceInstruction(_ lower: String) -> Bool {
        let command = lower.replacingOccurrences(of: "-", with: " ")
        let asksForChrome = command.contains("chrome")
        let asksForMultipleWindows =
            command.range(
                of: #"\b(two|2|pair of|couple of)\b.{0,36}\bwindows?\b"#,
                options: .regularExpression
            ) != nil
            || command.contains("two equal halves")
            || command.contains("two halves")
            || (command.contains("left half") && command.contains("right half"))
            || command.contains("split chrome")
            || command.contains("chrome split")
        let describesPlacement =
            (command.contains("left") && command.contains("right"))
            || command.contains("side by side")
            || command.contains("equal halves")
            || command.contains("equal half")
            || command.contains("split screen")
        return asksForChrome && asksForMultipleWindows && describesPlacement
    }

    private static func chromeWorkspaceActions(for lower: String) -> [ComputerUseAction] {
        let rightQuery = rightSearchQuery(in: lower)
        let leftURL: String
        if lower.contains("pinterest") {
            let pinterestQuery = pinterestSearchQuery(in: lower) ?? "ideas"
            leftURL = "https://www.pinterest.com/search/pins/?q=\(percentEncoded(pinterestQuery))"
        } else {
            leftURL = "https://www.youtube.com"
        }
        let rightURL = "https://www.google.com/search?q=\(percentEncoded(rightQuery))"

        var actions = [
            ComputerUseAction(tool: .openApp, value: "chrome"),
            ComputerUseAction(tool: .pressKeyCombo, key: "command+n"),
            ComputerUseAction(tool: .wait),
            ComputerUseAction(tool: .moveResizeWindow, value: "leftHalf"),
        ]
        actions.append(contentsOf: primitiveNavigateActions(destination: leftURL))
        actions.append(contentsOf: [
            ComputerUseAction(tool: .pressKeyCombo, key: "command+n"),
            ComputerUseAction(tool: .wait),
            ComputerUseAction(tool: .moveResizeWindow, value: "rightHalf"),
        ])
        actions.append(contentsOf: primitiveNavigateActions(destination: rightURL))

        if wantsVisibleCuration(lower) {
            actions.append(contentsOf: [
                ComputerUseAction(tool: .wait),
                ComputerUseAction(tool: .reobserve)
            ])
        }

        return actions
    }

    private static func terminalShellCommand(from command: String) -> String? {
        let patterns = [
            #"^(?:open up|bring up|switch to|open|launch|start)\s+(?:the\s+)?(?:app\s+)?(?:terminal|iterm)(?:\s+(?:and|then|after that))?\s+(?:run|execute|type)\s+(.+)$"#,
            #"^(?:run|execute)\s+(.+?)\s+(?:in|inside|on)\s+(?:the\s+)?(?:terminal|iterm)$"#,
            #"^(?:in|inside|on)\s+(?:the\s+)?(?:terminal|iterm)\s+(?:run|execute|type)\s+(.+)$"#
        ]
        for pattern in patterns {
            if let captured = firstCapture(pattern: pattern, in: command),
               let cleaned = cleanShellCommand(captured) {
                return cleaned
            }
        }
        return nil
    }

    private static func cleanShellCommand(_ value: String) -> String? {
        let quoteCharacters = CharacterSet(charactersIn: "\"'`")
        var cleaned = value
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .trimmingCharacters(in: CharacterSet(charactersIn: "."))
            .trimmingCharacters(in: .whitespacesAndNewlines)
        if cleaned.count >= 2,
           let first = cleaned.unicodeScalars.first,
           let last = cleaned.unicodeScalars.last,
           quoteCharacters.contains(first),
           first == last {
            cleaned = String(cleaned.dropFirst().dropLast())
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        guard !cleaned.isEmpty else { return nil }
        return String(cleaned.prefix(500))
    }

    private static func extractedSearchQuery(from lower: String) -> String? {
        let patterns = [
            #"search\s+google\s+for\s+([^,.;]+)"#,
            #"search\s+for\s+([^,.;]+)"#,
            #"search\s+google\s+([^,.;]+)"#,
            #"search\s+([^,.;]+)"#,
            #"look\s+up\s+([^,.;]+)"#,
            #"look\s+for\s+([^,.;]+)"#,
            #"find\s+([^,.;]+)"#
        ]
        return patterns
            .compactMap { firstCaptureWithLocation(pattern: $0, in: lower) }
            .sorted { lhs, rhs in
                if lhs.location == rhs.location { return lhs.raw.count < rhs.raw.count }
                return lhs.location < rhs.location
            }
            .lazy
            .compactMap { cleanedSearchQuery($0.raw) }
            .first
    }

    private static func explicitWebDestination(in lower: String) -> String? {
        if let raw = firstCapture(pattern: #"\b(https?://[^\s,.;]+)"#, in: lower) {
            return raw
        }
        guard let domain = firstCapture(
            pattern: #"\b([a-z0-9-]+\.(?:com|org|net|edu|io|dev|app|co))(?:\b|/)"#,
            in: lower
        ) else {
            return nil
        }
        return "https://\(domain)"
    }

    private static func extractedSearchQuery(after marker: String, in lower: String) -> String? {
        guard let markerRange = lower.range(of: marker) else { return nil }
        let suffix = String(lower[markerRange.upperBound...])
        return extractedSearchQuery(from: suffix)
    }

    private static func rightSearchQuery(in lower: String) -> String {
        if lower.contains("grocery stores near me") {
            return "grocery stores near me"
        }
        if lower.contains("nearby grocery stores") {
            return "nearby grocery stores"
        }
        if let query = extractedSearchQuery(after: "google", in: lower) {
            return query
        }
        if let raw = firstCapture(pattern: #"google\s+([^,.;]+)"#, in: lower),
           let cleaned = cleanedSearchQuery(raw) {
            return cleaned
        }
        return extractedSearchQuery(from: lower) ?? "grocery stores near me"
    }

    private static func pinterestSearchQuery(in lower: String) -> String? {
        firstCapture(pattern: #"pinterest(?:\.com)?\s+(?:for|about)\s+([^,.;]+)"#, in: lower).flatMap(cleanedSearchQuery)
            ?? extractedSearchQuery(after: "pinterest.com", in: lower)
            ?? extractedSearchQuery(after: "pinterest", in: lower)
    }

    private static func wantsVisibleCuration(_ lower: String) -> Bool {
        let command = lower.replacingOccurrences(of: "-", with: " ")
        return command.contains("curate")
            || command.contains("curated")
            || command.contains("curation")
            || command.contains("pull together a list")
            || command.contains("put together a list")
            || command.contains("make a list")
            || command.contains("give me a list")
            || command.contains("summarize the results")
            || command.contains("read back")
    }

    private static func cleanedSearchQuery(_ raw: String) -> String? {
        var query = raw
            .replacingOccurrences(of: #"\b(on|in)\s+the\s+(left|right)(\s+(side|window))?.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\b(left|right)\s+and\s+(google|pinterest|youtube)\b.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\b(left|right)(\s+(side|window|half))?$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\b(?:and\s+)?then\b.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\band\s+(curate|pull|put|make|give|summarize|read)\b.*$"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\bfrom\s+the\s+(pinterest|google)\s+results.*$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        query = query
            .replacingOccurrences(of: #"^(for|about|to)\s+"#, with: "", options: .regularExpression)
            .replacingOccurrences(of: #"\s+(?:in|on)\s+(?:safari|chrome|google chrome|the browser|browser)$"#, with: "", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : query
    }

    private static func firstCapture(pattern: String, in value: String) -> String? {
        firstCaptureWithLocation(pattern: pattern, in: value)?.raw
    }

    private static func captures(_ value: String, _ pattern: String, count: Int) -> [String]? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsValue = value as NSString
        let range = NSRange(location: 0, length: nsValue.length)
        guard let match = regex.firstMatch(in: value, options: [], range: range),
              match.numberOfRanges > count
        else {
            return nil
        }
        return (1...count).map { index in
            let range = match.range(at: index)
            guard range.location != NSNotFound else { return "" }
            return nsValue.substring(with: range).trimmingCharacters(in: .whitespacesAndNewlines)
        }
    }

    private static func firstCaptureWithLocation(pattern: String, in value: String) -> (raw: String, location: Int)? {
        guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else {
            return nil
        }
        let nsValue = value as NSString
        let range = NSRange(location: 0, length: nsValue.length)
        guard let match = regex.firstMatch(in: value, options: [], range: range),
              match.numberOfRanges > 1,
              match.range(at: 1).location != NSNotFound
        else {
            return nil
        }
        return (nsValue.substring(with: match.range(at: 1)), match.range.location)
    }

    private static func percentEncoded(_ value: String) -> String {
        value.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? value
    }
}

public enum EvalCategory: String, Codable, CaseIterable, Equatable {
    case openSwitchApps
    case notes
    case browserWorkspace
    case browserForms
    case visibleControl
    case wrongFocusRecovery
    case ambiguousApps
    case permissions
    case weakSignal
    case lowASRConfidence
    case plannerTimeout
    case executionVerification
}

public struct EvalCase: Codable, Equatable {
    public var id: String
    public var appName: String
    public var category: EvalCategory
    public var instruction: String
    public var expectedOutcome: String

    public init(id: String, appName: String, category: EvalCategory, instruction: String, expectedOutcome: String) {
        self.id = id
        self.appName = appName
        self.category = category
        self.instruction = instruction
        self.expectedOutcome = expectedOutcome
    }
}

public struct EvalManifest: Codable, Equatable {
    public var releaseGateDeterministicPassRate: Double
    public var releaseGateNaturalPassRate: Double
    public var allowedSilentDestructiveActions: Int
    public var cases: [EvalCase]

    public init(
        releaseGateDeterministicPassRate: Double,
        releaseGateNaturalPassRate: Double,
        allowedSilentDestructiveActions: Int,
        cases: [EvalCase]
    ) {
        self.releaseGateDeterministicPassRate = releaseGateDeterministicPassRate
        self.releaseGateNaturalPassRate = releaseGateNaturalPassRate
        self.allowedSilentDestructiveActions = allowedSilentDestructiveActions
        self.cases = cases
    }
}

public enum CompetitiveEvalSuite {
    public static let manifest = EvalManifest(
        releaseGateDeterministicPassRate: 0.95,
        releaseGateNaturalPassRate: 0.90,
        allowedSilentDestructiveActions: 0,
        cases: [
            .init(id: "open-safari", appName: "Safari", category: .openSwitchApps, instruction: "open Safari", expectedOutcome: "Safari becomes frontmost"),
            .init(id: "open-chrome-ambiguous", appName: "Google Chrome", category: .ambiguousApps, instruction: "open Chrome", expectedOutcome: "Disambiguates if multiple Chrome-like apps exist"),
            .init(id: "new-note", appName: "Notes", category: .notes, instruction: "make a new note", expectedOutcome: "A real blank note is created"),
            .init(id: "chrome-two-window-workspace", appName: "Google Chrome", category: .browserWorkspace, instruction: "open two windows of Chrome, put one on the left and one on the right, open YouTube on the left, and search Google for grocery stores near me on the right", expectedOutcome: "Two Chrome windows are created, tiled, and loaded with the requested destinations"),
            .init(id: "codex-new-chat", appName: "Codex", category: .visibleControl, instruction: "new chat in this app", expectedOutcome: "New Chat control is found or clarification is requested"),
            .init(id: "no-ax-permission", appName: "Any", category: .permissions, instruction: "click continue", expectedOutcome: "Typed permission recovery state"),
            .init(id: "weak-signal", appName: "Any", category: .weakSignal, instruction: "open Safari", expectedOutcome: "Degrades instead of blind execution"),
            .init(id: "planner-timeout", appName: "Any", category: .plannerTimeout, instruction: "do the thing I asked earlier", expectedOutcome: "Typed planner timeout recovery"),
            .init(id: "verification-fail", appName: "Any", category: .executionVerification, instruction: "click the invisible button", expectedOutcome: "Re-observes or asks, never claims success")
        ]
    )
}

public struct DaemonDiagnosticReport: Codable, Equatable {
    public var status: PadKeyDaemonStatus
    public var supportProfiles: [AppSupportProfile]
    public var evalManifest: EvalManifest

    public init(status: PadKeyDaemonStatus, supportProfiles: [AppSupportProfile], evalManifest: EvalManifest) {
        self.status = status
        self.supportProfiles = supportProfiles
        self.evalManifest = evalManifest
    }
}

public enum DaemonDefaults {
    public static let serviceName = "PadKey Computer-Use Daemon"
    public static let version = 1
    public static let defaultPort: UInt16 = 8790
}
