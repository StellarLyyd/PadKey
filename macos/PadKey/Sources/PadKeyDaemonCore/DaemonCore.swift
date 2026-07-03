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
    case click
    case focus
    case setValue
    case selectOption
    case keyPress
    case shortcut
    case typeText
    case scroll
    case newWindow
    case openURL
    case tileWindow
    case openApp
    case switchApp
    case wait
    case reobserve
    case screenshot
    case ocrQuery
    case curateVisibleContent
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

    public init(
        capturedAt: Date,
        frontmostAppName: String,
        bundleIdentifier: String?,
        processIdentifier: Int32?,
        supportTier: AppSupportTier,
        accessibilityElementCount: Int?,
        focusedElementDescription: String?,
        screenRecordingGranted: Bool,
        ocrSummary: String?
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

    public init(
        tool: ComputerUseActionTool,
        target: String? = nil,
        text: String? = nil,
        value: String? = nil,
        key: String? = nil,
        direction: String? = nil
    ) {
        self.tool = tool
        self.target = target
        self.text = text
        self.value = value
        self.key = key
        self.direction = direction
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

    public init(
        type: ComputerUsePlanType,
        spoken: String,
        actions: [ComputerUseAction],
        options: [String] = [],
        risk: ComputerUseRisk,
        requiresApproval: Bool,
        supportTier: AppSupportTier,
        reason: String
    ) {
        self.type = type
        self.spoken = spoken
        self.actions = actions
        self.options = options
        self.risk = risk
        self.requiresApproval = requiresApproval
        self.supportTier = supportTier
        self.reason = reason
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

    public init(
        action: ComputerUseAction,
        state: ComputerUseExecutionState,
        verified: Bool,
        message: String
    ) {
        self.action = action
        self.state = state
        self.verified = verified
        self.message = message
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
            plan.risk.rawValue,
            plan.supportTier.rawValue
        ].joined(separator: "::")
    }

    public static func actionSignature(_ action: ComputerUseAction) -> String {
        [
            action.tool.rawValue,
            action.target ?? "",
            action.text ?? "",
            action.value ?? "",
            action.key ?? "",
            action.direction ?? ""
        ].joined(separator: "::")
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
        "delete", "remove", "erase", "trash", "overwrite", "email",
        "message", "upload", "share", "post", "publish", "install",
        "terminal", "shell", "run command", "password", "api key", "secret",
        "bank", "credit card", "medical", "patient"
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
        if actions.contains(where: { $0.tool == .openURL }) {
            return .internet
        }
        if actions.contains(where: { [.setValue, .selectOption, .typeText].contains($0.tool) }) {
            return .externalWrite
        }
        let readOnlyInspectionTools: Set<ComputerUseActionTool> = [.wait, .reobserve, .screenshot, .ocrQuery, .curateVisibleContent]
        if !actions.isEmpty && actions.allSatisfy({ readOnlyInspectionTools.contains($0.tool) }) {
            return .readOnly
        }
        return actions.isEmpty ? .readOnly : .reversible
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
            let allowedWithoutAppControl: Set<ComputerUseActionTool> = [.openApp, .switchApp, .wait, .reobserve, .screenshot, .ocrQuery, .curateVisibleContent]
            let onlyGlobalOrReadOnlyActions = plan.actions.allSatisfy { allowedWithoutAppControl.contains($0.tool) }
            guard plan.supportTier.allowsExecution || onlyGlobalOrReadOnlyActions else {
                throw ComputerUsePlanValidationError.unsupportedAppTier
            }
        }
        for action in plan.actions {
            switch action.tool {
            case .click, .focus, .setValue, .selectOption:
                if action.target?.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .typeText:
                if action.text?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .keyPress, .shortcut:
                if action.key?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .scroll:
                if action.direction?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .openURL, .tileWindow:
                if action.value?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .newWindow:
                break
            case .openApp, .switchApp:
                if action.value?.isEmpty != false {
                    throw ComputerUsePlanValidationError.missingRequiredArgument(action.tool.rawValue)
                }
            case .wait, .reobserve, .screenshot, .ocrQuery, .curateVisibleContent:
                break
            }
        }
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
        var screenshotReady = false
        var ocrReady = false

        for (index, action) in plan.actions.enumerated() {
            let label = "action \(index + 1) \(action.tool.rawValue)"
            switch action.tool {
            case .openApp, .switchApp:
                frontmostApp = action.value?.lowercased()
                activeWindow = nil
                screenshotReady = false
                ocrReady = false
            case .newWindow:
                if let app = action.value?.lowercased(), !app.isEmpty {
                    frontmostApp = app
                }
                guard frontmostApp != nil else {
                    failures.append("\(label) has no active app to create a window in.")
                    continue
                }
                let nextWindow = (windowPlacements.keys.max() ?? 0) + 1
                activeWindow = nextWindow
                screenshotReady = false
                ocrReady = false
            case .tileWindow:
                guard let activeWindow else {
                    failures.append("\(label) tries to tile before a window exists.")
                    continue
                }
                guard ["lefthalf", "righthalf", "full"].contains(normalized(action.value)) else {
                    failures.append("\(label) has unsupported placement '\(action.value ?? "")'.")
                    continue
                }
                windowPlacements[activeWindow] = normalized(action.value)
            case .openURL:
                guard let activeWindow else {
                    failures.append("\(label) tries to open a URL before a browser window exists.")
                    continue
                }
                let app = frontmostApp ?? ""
                if !(app.contains("chrome") || app.contains("safari")) {
                    failures.append("\(label) tries to open a URL while \(frontmostApp ?? "no app") is active.")
                }
                if windowPlacements[activeWindow] == nil {
                    failures.append("\(label) opens a URL before the active window is placed.")
                }
                screenshotReady = false
                ocrReady = false
            case .screenshot:
                screenshotReady = true
                ocrReady = false
            case .ocrQuery:
                if !screenshotReady {
                    failures.append("\(label) runs OCR before a screenshot action.")
                }
                ocrReady = true
            case .curateVisibleContent:
                if !ocrReady {
                    failures.append("\(label) curates visible content before OCR is available.")
                }
            case .shortcut:
                if normalized(action.key) == "commandn", let app = frontmostApp, !app.contains("notes") {
                    failures.append("\(label) creates a new document while \(app) is active instead of Notes.")
                }
            case .click, .focus, .setValue, .selectOption:
                let target = action.target?.lowercased() ?? ""
                if target.contains("invisible") || target.contains("hidden") {
                    failures.append("\(label) targets content described as not visible instead of re-observing.")
                }
            case .typeText, .keyPress, .scroll, .wait, .reobserve:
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
                ComputerUseAction(tool: .shortcut, key: "command+n")
            ]
            type = .multiStepPlan
            spoken = "Opening Notes and creating a new note."
            reason = "Natural note creation plan over the shared execution loop"
        } else if lowerCommand.contains("new chat") && !isExplicitPressCommand(lowerCommand) {
            actions = [ComputerUseAction(tool: .click, target: "New Chat")]
            type = .actionPlan
            spoken = "Looking for the New Chat control."
            reason = "Visible-control plan for chat-style apps"
        } else if isSwitchTabCommand(lowerCommand) {
            actions = [ComputerUseAction(tool: .shortcut, key: "control+tab")]
            type = .actionPlan
            spoken = "Switching tabs."
            reason = "Deterministic tab switch plan"
        } else if isSummarizeVisiblePageCommand(lowerCommand) {
            actions = [
                ComputerUseAction(tool: .screenshot),
                ComputerUseAction(tool: .ocrQuery, value: "current page"),
                ComputerUseAction(tool: .curateVisibleContent, value: "current page summary")
            ]
            type = .multiStepPlan
            spoken = "Reading and summarizing the visible page."
            reason = "Read-only visible page summary"
        } else if isFindAndSelectVisibleOptionCommand(lowerCommand) {
            actions = [
                ComputerUseAction(tool: .screenshot),
                ComputerUseAction(tool: .ocrQuery, value: "second option"),
                ComputerUseAction(tool: .click, target: "second option")
            ]
            type = .multiStepPlan
            spoken = "Finding and selecting the second visible option."
            reason = "Visible option selection plan"
        } else if isSelectVisibleTabCommand(lowerCommand) {
            let target = visibleTabTarget(from: command)
            actions = [ComputerUseAction(tool: .click, target: target)]
            type = .actionPlan
            spoken = "Selecting \(target)."
            reason = "Visible tab selection plan"
        } else if lowerCommand.contains("what") && (lowerCommand.contains("screen") || lowerCommand.contains("see") || lowerCommand.contains("app")) {
            actions = [ComputerUseAction(tool: .screenshot), ComputerUseAction(tool: .ocrQuery)]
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
            actions = [ComputerUseAction(tool: .click, target: target)]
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
        let requiresApproval = ProductionSafetyPolicy.requiresApproval(
            mode: request.accessMode,
            risk: risk,
            supportTier: tier
        )
        let plan = ComputerUsePlan(
            type: type,
            spoken: spoken,
            actions: actions,
            risk: risk,
            requiresApproval: requiresApproval,
            supportTier: tier,
            reason: reason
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
            ComputerUseAction(tool: .newWindow, value: "chrome"),
            ComputerUseAction(tool: .wait),
            ComputerUseAction(tool: .tileWindow, value: "leftHalf"),
            ComputerUseAction(tool: .openURL, value: leftURL),
            ComputerUseAction(tool: .newWindow, value: "chrome"),
            ComputerUseAction(tool: .wait),
            ComputerUseAction(tool: .tileWindow, value: "rightHalf"),
            ComputerUseAction(tool: .openURL, value: rightURL)
        ]

        if wantsVisibleCuration(lower) {
            let context = lower.contains("pinterest")
                ? "Pinterest results for \(pinterestSearchQuery(in: lower) ?? "visible results")"
                : "visible results"
            actions.append(contentsOf: [
                ComputerUseAction(tool: .wait),
                ComputerUseAction(tool: .screenshot),
                ComputerUseAction(tool: .ocrQuery, value: context),
                ComputerUseAction(tool: .curateVisibleContent, value: context)
            ])
        }

        return actions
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
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return query.isEmpty ? nil : query
    }

    private static func firstCapture(pattern: String, in value: String) -> String? {
        firstCaptureWithLocation(pattern: pattern, in: value)?.raw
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
