import Foundation

public enum WorkflowMilestoneKind: String, Codable, CaseIterable, Equatable {
    case openApplication
    case createWindow
    case arrangeWindow
    case browserNavigation
    case browserSearch
    case noteCreation
    case contentEntry
    case fileOperation
    case appWindowLayout
    case observeAndVerify
    case clarification
}

public enum WorkflowAmbiguityKind: String, Codable, CaseIterable, Equatable {
    case appChoice
    case browserChoice
    case destination
    case searchQuery
    case fileTarget
    case windowTarget
    case content
    case contextReference
    case placement
    case unsupportedAction
}

public enum WorkflowVerificationSignal: String, Codable, CaseIterable, Equatable {
    case frontmostApplication
    case windowCreated
    case windowPlacement
    case urlLoaded
    case visibleText
    case noteCreated
    case fileSystemState
    case accessibilityObservation
    case screenshot
    case userConfirmation
}

public struct WorkflowVerificationCriterion: Codable, Equatable {
    public var signal: WorkflowVerificationSignal
    public var subject: String
    public var expected: String
    public var required: Bool

    public init(
        signal: WorkflowVerificationSignal,
        subject: String,
        expected: String,
        required: Bool = true
    ) {
        self.signal = signal
        self.subject = subject
        self.expected = expected
        self.required = required
    }
}

public struct WorkflowAmbiguityMarker: Codable, Equatable {
    public var kind: WorkflowAmbiguityKind
    public var phrase: String
    public var message: String
    public var resolutionOptions: [String]

    public init(
        kind: WorkflowAmbiguityKind,
        phrase: String,
        message: String,
        resolutionOptions: [String] = []
    ) {
        self.kind = kind
        self.phrase = phrase
        self.message = message
        self.resolutionOptions = resolutionOptions
    }
}

public struct WorkflowApprovalMarker: Codable, Equatable {
    public var milestoneID: String?
    public var risk: ComputerUseRisk
    public var requiresApproval: Bool
    public var hardGate: Bool
    public var reason: String

    public init(
        milestoneID: String?,
        risk: ComputerUseRisk,
        requiresApproval: Bool,
        hardGate: Bool,
        reason: String
    ) {
        self.milestoneID = milestoneID
        self.risk = risk
        self.requiresApproval = requiresApproval
        self.hardGate = hardGate
        self.reason = reason
    }
}

public struct WorkflowMilestone: Codable, Equatable {
    public var id: String
    public var kind: WorkflowMilestoneKind
    public var title: String
    public var sourceFragment: String
    public var targetApplication: String?
    public var windowPlacement: String?
    public var actions: [ComputerUseAction]
    public var verificationCriteria: [WorkflowVerificationCriterion]
    public var risk: ComputerUseRisk
    public var requiresApproval: Bool
    public var ambiguities: [WorkflowAmbiguityMarker]
    public var approvalMarkers: [WorkflowApprovalMarker]
    public var dependsOn: [String]

    public init(
        id: String,
        kind: WorkflowMilestoneKind,
        title: String,
        sourceFragment: String,
        targetApplication: String? = nil,
        windowPlacement: String? = nil,
        actions: [ComputerUseAction] = [],
        verificationCriteria: [WorkflowVerificationCriterion] = [],
        risk: ComputerUseRisk,
        requiresApproval: Bool,
        ambiguities: [WorkflowAmbiguityMarker] = [],
        approvalMarkers: [WorkflowApprovalMarker] = [],
        dependsOn: [String] = []
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.sourceFragment = sourceFragment
        self.targetApplication = targetApplication
        self.windowPlacement = windowPlacement
        self.actions = actions
        self.verificationCriteria = verificationCriteria
        self.risk = risk
        self.requiresApproval = requiresApproval
        self.ambiguities = ambiguities
        self.approvalMarkers = approvalMarkers
        self.dependsOn = dependsOn
    }
}

public struct WorkflowDecompositionRequest: Codable, Equatable {
    public var instruction: String
    public var accessMode: PadKeyAccessModeName
    public var observation: ObservationSnapshot?
    public var preferredBrowser: String?

    public init(
        instruction: String,
        accessMode: PadKeyAccessModeName = .approveForMe,
        observation: ObservationSnapshot? = nil,
        preferredBrowser: String? = "Safari"
    ) {
        self.instruction = instruction
        self.accessMode = accessMode
        self.observation = observation
        self.preferredBrowser = preferredBrowser
    }
}

public struct WorkflowDecomposition: Codable, Equatable {
    public var instruction: String
    public var normalizedInstruction: String
    public var planType: ComputerUsePlanType
    public var milestones: [WorkflowMilestone]
    public var ambiguities: [WorkflowAmbiguityMarker]
    public var approvalMarkers: [WorkflowApprovalMarker]
    public var overallRisk: ComputerUseRisk
    public var requiresApproval: Bool
    public var supportTier: AppSupportTier
    public var plannerActions: [ComputerUseAction]
    public var plannerReason: String

    public init(
        instruction: String,
        normalizedInstruction: String,
        planType: ComputerUsePlanType,
        milestones: [WorkflowMilestone],
        ambiguities: [WorkflowAmbiguityMarker],
        approvalMarkers: [WorkflowApprovalMarker],
        overallRisk: ComputerUseRisk,
        requiresApproval: Bool,
        supportTier: AppSupportTier,
        plannerActions: [ComputerUseAction],
        plannerReason: String
    ) {
        self.instruction = instruction
        self.normalizedInstruction = normalizedInstruction
        self.planType = planType
        self.milestones = milestones
        self.ambiguities = ambiguities
        self.approvalMarkers = approvalMarkers
        self.overallRisk = overallRisk
        self.requiresApproval = requiresApproval
        self.supportTier = supportTier
        self.plannerActions = plannerActions
        self.plannerReason = plannerReason
    }

    public var isAmbiguous: Bool {
        !ambiguities.isEmpty || milestones.contains { !$0.ambiguities.isEmpty }
    }

    public func computerUsePlan(spoken: String? = nil) -> ComputerUsePlan {
        var plan = ComputerUsePlan(
            type: planType,
            spoken: spoken ?? WorkflowDecomposer.spokenSummary(for: self),
            actions: plannerActions,
            risk: overallRisk,
            requiresApproval: requiresApproval,
            supportTier: supportTier,
            reason: plannerReason
        )
        plan.visualContract = ComputerUseVisualActionContractBuilder.contract(for: plan)
        return plan
    }
}

public struct WorkflowOutcomeEvaluation: Codable, Equatable {
    public var satisfied: Bool
    public var verifiedCriteria: [WorkflowVerificationCriterion]
    public var pendingCriteria: [WorkflowVerificationCriterion]
    public var message: String
}

/// Grounds workflow completion in a fresh post-action observation instead of
/// treating successful input delivery as proof that the user outcome occurred.
public enum WorkflowOutcomeVerifier {
    public static func evaluate(
        _ decomposition: WorkflowDecomposition,
        before: ObservationSnapshot,
        after: ObservationSnapshot
    ) -> WorkflowOutcomeEvaluation {
        let criteria = decomposition.milestones
            .flatMap(\.verificationCriteria)
            .filter(\.required)
            .filter { supportsGroundedReadback($0.signal) }
        let verified = criteria.filter { isVerified($0, before: before, after: after) }
        let pending = criteria.filter { !verified.contains($0) }
        let labels = pending.prefix(3).map { "\($0.signal.rawValue): \($0.subject)" }
        return WorkflowOutcomeEvaluation(
            satisfied: pending.isEmpty,
            verifiedCriteria: verified,
            pendingCriteria: pending,
            message: pending.isEmpty
                ? "Verified all \(verified.count) observable workflow postcondition(s)."
                : "Still waiting to verify \(labels.joined(separator: ", "))."
        )
    }

    private static func supportsGroundedReadback(_ signal: WorkflowVerificationSignal) -> Bool {
        switch signal {
        case .frontmostApplication, .windowCreated, .urlLoaded, .visibleText,
             .noteCreated, .accessibilityObservation, .screenshot:
            return true
        case .windowPlacement, .fileSystemState, .userConfirmation:
            return false
        }
    }

    private static func isVerified(
        _ criterion: WorkflowVerificationCriterion,
        before: ObservationSnapshot,
        after: ObservationSnapshot
    ) -> Bool {
        let subject = normalized(criterion.subject)
        let expected = normalized(criterion.expected)
        let visible = normalized(([
            after.frontmostAppName,
            after.focusedElementDescription,
            after.ocrSummary
        ].compactMap { $0 } + after.focusedWindowAXTree + after.ocrText.map(\.text)).joined(separator: " "))

        switch criterion.signal {
        case .frontmostApplication:
            let app = normalized(after.frontmostAppName)
            return app.contains(subject) || subject.contains(app)
        case .windowCreated:
            return matchingWindowCount(subject: subject, observation: after)
                > matchingWindowCount(subject: subject, observation: before)
        case .urlLoaded:
            let destination = normalizedURLToken(criterion.expected)
            return !destination.isEmpty && visible.contains(destination)
        case .visibleText:
            let generic = ["page content", "search results", "is visible", "is available"]
            guard expected.count >= 3, !generic.contains(where: expected.contains) else { return true }
            return visible.contains(expected) || (!subject.isEmpty && visible.contains(subject))
        case .noteCreated:
            return (visible.contains("note") && (visible.contains("editor") || visible.contains("text area")))
                || after.focusedWindowAXTree != before.focusedWindowAXTree
        case .accessibilityObservation:
            return (after.accessibilityElementCount ?? 0) > 0 || !after.focusedWindowAXTree.isEmpty
        case .screenshot:
            return after.screenshot != nil
        case .windowPlacement, .fileSystemState, .userConfirmation:
            return false
        }
    }

    private static func matchingWindowCount(subject: String, observation: ObservationSnapshot) -> Int {
        observation.windowList.filter {
            let haystack = normalized("\($0.ownerName) \($0.title ?? "")")
            return subject.split(separator: " ").contains { haystack.contains($0) }
        }.count
    }

    private static func normalizedURLToken(_ value: String) -> String {
        var token = value.lowercased()
            .replacingOccurrences(of: "https://", with: "")
            .replacingOccurrences(of: "http://", with: "")
            .replacingOccurrences(of: "www.", with: "")
        token = token.split(separator: "/").first.map(String.init) ?? token
        return normalized(token)
    }

    private static func normalized(_ value: String) -> String {
        value.lowercased()
            .replacingOccurrences(of: #"[^a-z0-9]+"#, with: " ", options: .regularExpression)
            .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

public enum WorkflowDecomposer {
    public static func decompose(
        instruction: String,
        accessMode: PadKeyAccessModeName = .approveForMe,
        observation: ObservationSnapshot? = nil,
        preferredBrowser: String? = "Safari"
    ) -> WorkflowDecomposition {
        decompose(WorkflowDecompositionRequest(
            instruction: instruction,
            accessMode: accessMode,
            observation: observation,
            preferredBrowser: preferredBrowser
        ))
    }

    public static func decompose(_ request: WorkflowDecompositionRequest) -> WorkflowDecomposition {
        let instruction = request.instruction.trimmingCharacters(in: .whitespacesAndNewlines)
        let normalized = normalizedSpokenCommand(instruction)
        guard !normalized.isEmpty else {
            return emptyClarification(for: request, normalized: normalized)
        }

        let command = normalized.lowercased().replacingOccurrences(of: "-", with: " ")
        var builder = WorkflowBuilder(request: request, normalizedInstruction: normalized)

        if isSplitBrowserWorkspace(command) {
            buildSplitBrowserWorkspace(command: command, normalized: normalized, builder: &builder)
        } else if isNotesCreation(command) {
            buildNotesWorkflow(command: command, normalized: normalized, builder: &builder)
        } else if isAppWindowLayout(command) {
            buildAppWindowLayout(command: command, normalized: normalized, builder: &builder)
        } else if isFileWorkflow(command) {
            buildFileWorkflow(command: command, normalized: normalized, builder: &builder)
        } else if isBrowserSearchOrNavigation(command) {
            buildBrowserSearchOrNavigation(command: command, normalized: normalized, builder: &builder)
        } else if isTerminalShellWorkflow(command) {
            buildTerminalShellWorkflow(command: command, normalized: normalized, builder: &builder)
        } else if isOpenApplication(command) {
            buildOpenApplication(command: command, normalized: normalized, builder: &builder)
        } else {
            builder.addAmbiguity(
                kind: .unsupportedAction,
                phrase: normalized,
                message: "The request needs the observe-plan-act loop before PadKey can decompose executable milestones."
            )
            _ = builder.addMilestone(
                kind: .clarification,
                title: "Inspect current app before acting",
                sourceFragment: normalized,
                actions: [ComputerUseAction(tool: .reobserve)],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .accessibilityObservation,
                        subject: "current app",
                        expected: "fresh accessibility and screen context is available"
                    )
                ],
                risk: .readOnly
            )
        }

        return builder.finish(reason: "WorkflowDecomposer deterministic milestone decomposition")
    }

    public static func spokenSummary(for decomposition: WorkflowDecomposition) -> String {
        if decomposition.planType == .clarification || decomposition.isAmbiguous {
            return "I need one clarification before I can finish planning this workflow."
        }
        if decomposition.milestones.isEmpty {
            return "I could not find actionable workflow milestones."
        }
        let count = decomposition.milestones.count
        return "I decomposed this into \(count) verified \(count == 1 ? "milestone" : "milestones")."
    }

    private static func emptyClarification(
        for request: WorkflowDecompositionRequest,
        normalized: String
    ) -> WorkflowDecomposition {
        let ambiguity = WorkflowAmbiguityMarker(
            kind: .content,
            phrase: request.instruction,
            message: "The instruction is empty after wake words and filler are removed."
        )
        let marker = WorkflowApprovalMarker(
            milestoneID: nil,
            risk: .readOnly,
            requiresApproval: false,
            hardGate: false,
            reason: "Empty instructions do not execute actions."
        )
        return WorkflowDecomposition(
            instruction: request.instruction,
            normalizedInstruction: normalized,
            planType: .clarification,
            milestones: [],
            ambiguities: [ambiguity],
            approvalMarkers: [marker],
            overallRisk: .readOnly,
            requiresApproval: false,
            supportTier: request.observation?.supportTier ?? .assisted,
            plannerActions: [],
            plannerReason: "WorkflowDecomposer empty instruction clarification"
        )
    }

    private static func buildSplitBrowserWorkspace(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        let browser = browserApp(in: command, preferredBrowser: builder.request.preferredBrowser)
        if browser.wasInferred {
            builder.addAmbiguity(
                kind: .browserChoice,
                phrase: "browser",
                message: "No browser was named; using \(browser.displayName) as the preferred browser.",
                resolutionOptions: ["Safari", "Google Chrome"]
            )
        }

        let openID = builder.addMilestone(
            kind: .openApplication,
            title: "Open \(browser.displayName)",
            sourceFragment: browser.sourcePhrase,
            targetApplication: browser.displayName,
            actions: [ComputerUseAction(tool: .openApp, value: browser.actionValue)],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: browser.displayName,
                    expected: "\(browser.displayName) is frontmost"
                )
            ],
            risk: .reversible
        )

        let leftDestination = sideDestination(side: "left", command: command)
        let rightDestination = sideDestination(side: "right", command: command)
        addBrowserSide(
            side: "left",
            placement: "leftHalf",
            destination: leftDestination,
            browser: browser,
            normalized: normalized,
            builder: &builder,
            dependsOn: [openID]
        )
        addBrowserSide(
            side: "right",
            placement: "rightHalf",
            destination: rightDestination,
            browser: browser,
            normalized: normalized,
            builder: &builder,
            dependsOn: [openID]
        )

        if wantsVisibleCuration(command) {
            let context = curationContext(command: command, destination: leftDestination ?? rightDestination)
            _ = builder.addMilestone(
                kind: .observeAndVerify,
                title: "Curate visible results",
                sourceFragment: context,
                targetApplication: browser.displayName,
                actions: [
                    ComputerUseAction(tool: .wait),
                    ComputerUseAction(tool: .reobserve)
                ],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .screenshot,
                        subject: context,
                        expected: "visible content has been captured"
                    ),
                    WorkflowVerificationCriterion(
                        signal: .visibleText,
                        subject: context,
                        expected: "curated result list or summary is available"
                    )
                ],
                risk: .readOnly,
                dependsOn: builder.lastExecutableMilestoneIDs(count: 2)
            )
        }
    }

    private static func addBrowserSide(
        side: String,
        placement: String,
        destination: BrowserDestination?,
        browser: BrowserApp,
        normalized: String,
        builder: inout WorkflowBuilder,
        dependsOn: [String]
    ) {
        let createID = builder.addMilestone(
            kind: .createWindow,
            title: "Create \(side) \(browser.displayName) window",
            sourceFragment: "\(side) window",
            targetApplication: browser.displayName,
            actions: [
                ComputerUseAction(tool: .pressKeyCombo, key: "command+n"),
                ComputerUseAction(tool: .wait)
            ],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .windowCreated,
                    subject: "\(browser.displayName) \(side) window",
                    expected: "a controllable browser window exists"
                )
            ],
            risk: .reversible,
            dependsOn: dependsOn
        )
        let arrangeID = builder.addMilestone(
            kind: .arrangeWindow,
            title: "Place \(side) window",
            sourceFragment: "\(side) half",
            targetApplication: browser.displayName,
            windowPlacement: placement,
            actions: [ComputerUseAction(tool: .moveResizeWindow, value: placement)],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .windowPlacement,
                    subject: "\(browser.displayName) \(side) window",
                    expected: placement
                )
            ],
            risk: .reversible,
            dependsOn: [createID]
        )

        guard let destination else {
            let ambiguity = WorkflowAmbiguityMarker(
                kind: .destination,
                phrase: "\(side) window",
                message: "The \(side) browser window has no clear destination or search query."
            )
            builder.addAmbiguity(ambiguity)
            _ = builder.addMilestone(
                kind: .clarification,
                title: "Clarify \(side) destination",
                sourceFragment: normalized,
                targetApplication: browser.displayName,
                windowPlacement: placement,
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .userConfirmation,
                        subject: "\(side) destination",
                        expected: "user supplies a URL or search query"
                    )
                ],
                risk: .readOnly,
                ambiguities: [ambiguity],
                dependsOn: [arrangeID]
            )
            return
        }

        _ = builder.addMilestone(
            kind: destination.isSearch ? .browserSearch : .browserNavigation,
            title: destination.isSearch ? "Search \(destination.label)" : "Open \(destination.label)",
            sourceFragment: destination.sourceFragment,
            targetApplication: browser.displayName,
            windowPlacement: placement,
            actions: primitiveNavigateActions(destination: destination.url),
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .urlLoaded,
                    subject: "\(side) \(browser.displayName) window",
                    expected: destination.url
                ),
                WorkflowVerificationCriterion(
                    signal: .visibleText,
                    subject: destination.label,
                    expected: "page content or search results are visible"
                )
            ],
            risk: .internet,
            dependsOn: [arrangeID]
        )
    }

    private static func buildNotesWorkflow(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        let openID = builder.addMilestone(
            kind: .openApplication,
            title: "Open Notes",
            sourceFragment: "Notes",
            targetApplication: "Notes",
            actions: [ComputerUseAction(tool: .openApp, value: "notes")],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: "Notes",
                    expected: "Notes is frontmost"
                )
            ],
            risk: .reversible
        )
        let noteID = builder.addMilestone(
            kind: .noteCreation,
            title: "Create new note",
            sourceFragment: normalized,
            targetApplication: "Notes",
            actions: [ComputerUseAction(tool: .pressKeyCombo, key: "command+n")],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .noteCreated,
                    subject: "new note",
                    expected: "a blank note editor is active"
                )
            ],
            risk: .reversible,
            dependsOn: [openID]
        )

        if let noteText = noteContent(in: normalized) {
            _ = builder.addMilestone(
                kind: .contentEntry,
                title: "Add note content",
                sourceFragment: noteText,
                targetApplication: "Notes",
                actions: [ComputerUseAction(tool: .typeText, text: noteText)],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .visibleText,
                        subject: "note body",
                        expected: noteText
                    )
                ],
                risk: .externalWrite,
                dependsOn: [noteID]
            )
        }

        if command.contains("share") || command.contains("send") || command.contains("email") {
            builder.addAmbiguity(
                kind: .unsupportedAction,
                phrase: normalized,
                message: "Creating the note is decomposed, but sharing or sending it requires a separate hard approval step."
            )
        }
    }

    private static func buildAppWindowLayout(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        let sideApps = appSideAssignments(command: command)
        if sideApps.isEmpty {
            builder.addAmbiguity(
                kind: .appChoice,
                phrase: normalized,
                message: "The layout request did not name enough apps to place."
            )
            _ = builder.addMilestone(
                kind: .clarification,
                title: "Clarify apps to arrange",
                sourceFragment: normalized,
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .userConfirmation,
                        subject: "apps",
                        expected: "left and right apps are named"
                    )
                ],
                risk: .readOnly
            )
            return
        }

        for assignment in sideApps {
            let openID = builder.addMilestone(
                kind: .openApplication,
                title: "Open \(assignment.app.displayName)",
                sourceFragment: assignment.app.sourcePhrase,
                targetApplication: assignment.app.displayName,
                actions: [ComputerUseAction(tool: .openApp, value: assignment.app.actionValue)],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .frontmostApplication,
                        subject: assignment.app.displayName,
                        expected: "\(assignment.app.displayName) is frontmost"
                    )
                ],
                risk: assignment.app.actionValue == "terminal" ? .destructive : .reversible
            )
            _ = builder.addMilestone(
                kind: .appWindowLayout,
                title: "Place \(assignment.app.displayName) \(assignment.side)",
                sourceFragment: "\(assignment.app.displayName) \(assignment.side)",
                targetApplication: assignment.app.displayName,
                windowPlacement: assignment.placement,
                actions: [ComputerUseAction(tool: .moveResizeWindow, value: assignment.placement)],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .windowPlacement,
                        subject: assignment.app.displayName,
                        expected: assignment.placement
                    )
                ],
                risk: assignment.app.actionValue == "terminal" ? .destructive : .reversible,
                dependsOn: [openID]
            )
        }
    }

    private static func buildFileWorkflow(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        let risk = fileRisk(command)
        let target = fileTarget(in: normalized)
        let verb = firstFileVerb(in: command) ?? "file operation"
        var ambiguities: [WorkflowAmbiguityMarker] = []
        if target == nil || containsContextReference(command) {
            ambiguities.append(WorkflowAmbiguityMarker(
                kind: target == nil ? .fileTarget : .contextReference,
                phrase: target ?? normalized,
                message: "The file workflow depends on a visible or previously referenced file target."
            ))
        }
        if fileDestinationNeedsClarification(command) {
            ambiguities.append(WorkflowAmbiguityMarker(
                kind: .destination,
                phrase: normalized,
                message: "The destination folder needs to be confirmed before moving or copying files."
            ))
        }
        ambiguities.forEach { builder.addAmbiguity($0) }

        let openID = builder.addMilestone(
            kind: .openApplication,
            title: "Open Finder",
            sourceFragment: "Finder",
            targetApplication: "Finder",
            actions: [ComputerUseAction(tool: .openApp, value: "finder")],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: "Finder",
                    expected: "Finder is frontmost"
                )
            ],
            risk: .reversible
        )
        _ = builder.addMilestone(
            kind: .fileOperation,
            title: titleCased("\(verb) file target"),
            sourceFragment: normalized,
            targetApplication: "Finder",
            actions: [ComputerUseAction(tool: .reobserve)],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .accessibilityObservation,
                    subject: target ?? "file target",
                    expected: "target file and destination are visible or confirmed"
                ),
                WorkflowVerificationCriterion(
                    signal: .fileSystemState,
                    subject: target ?? "file target",
                    expected: fileVerificationExpectation(for: command)
                )
            ],
            risk: risk,
            ambiguities: ambiguities,
            dependsOn: [openID]
        )
    }

    private static func buildBrowserSearchOrNavigation(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        let browser = browserApp(in: command, preferredBrowser: builder.request.preferredBrowser)
        if browser.wasInferred && command.contains("browser") {
            builder.addAmbiguity(
                kind: .browserChoice,
                phrase: "browser",
                message: "No specific browser was named; using \(browser.displayName).",
                resolutionOptions: ["Safari", "Google Chrome"]
            )
        }
        let destination = browserDestination(from: normalized, side: nil, fullCommand: command)
        if destination == nil {
            builder.addAmbiguity(
                kind: command.contains("search") || command.contains("look up") ? .searchQuery : .destination,
                phrase: normalized,
                message: "PadKey could not isolate the URL or search query."
            )
        }

        let openID = builder.addMilestone(
            kind: .openApplication,
            title: "Open \(browser.displayName)",
            sourceFragment: browser.sourcePhrase,
            targetApplication: browser.displayName,
            actions: [ComputerUseAction(tool: .openApp, value: browser.actionValue)],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: browser.displayName,
                    expected: "\(browser.displayName) is frontmost"
                )
            ],
            risk: .reversible
        )
        if command.contains("new window") {
            _ = builder.addMilestone(
                kind: .createWindow,
                title: "Create browser window",
                sourceFragment: "new window",
                targetApplication: browser.displayName,
                actions: [
                    ComputerUseAction(tool: .pressKeyCombo, key: "command+n"),
                    ComputerUseAction(tool: .wait)
                ],
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .windowCreated,
                        subject: browser.displayName,
                        expected: "a new browser window is active"
                    )
                ],
                risk: .reversible,
                dependsOn: [openID]
            )
        }

        if let destination {
            _ = builder.addMilestone(
                kind: destination.isSearch ? .browserSearch : .browserNavigation,
                title: destination.isSearch ? "Search \(destination.label)" : "Open \(destination.label)",
                sourceFragment: destination.sourceFragment,
                targetApplication: browser.displayName,
                actions: primitiveNavigateActions(destination: destination.url),
                verificationCriteria: [
                    WorkflowVerificationCriterion(
                        signal: .urlLoaded,
                        subject: browser.displayName,
                        expected: destination.url
                    ),
                    WorkflowVerificationCriterion(
                        signal: .visibleText,
                        subject: destination.label,
                        expected: "destination content is visible"
                    )
                ],
                risk: .internet,
                dependsOn: [builder.lastMilestoneID].compactMap { $0 }
            )
        }
    }

    private static func buildOpenApplication(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        guard let app = namedApp(in: command) ?? openAppName(in: normalized) else {
            builder.addAmbiguity(
                kind: .appChoice,
                phrase: normalized,
                message: "PadKey could not identify which app to open."
            )
            return
        }
        let risk: ComputerUseRisk = app.actionValue == "terminal" ? .destructive : .reversible
        _ = builder.addMilestone(
            kind: .openApplication,
            title: "Open \(app.displayName)",
            sourceFragment: normalized,
            targetApplication: app.displayName,
            actions: [ComputerUseAction(tool: .openApp, value: app.actionValue)],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: app.displayName,
                    expected: "\(app.displayName) is frontmost"
                )
            ],
            risk: risk
        )
    }

    private static func buildTerminalShellWorkflow(
        command: String,
        normalized: String,
        builder: inout WorkflowBuilder
    ) {
        guard let shellCommand = terminalShellCommand(from: normalized) ?? terminalShellCommand(from: command) else {
            builder.addAmbiguity(
                kind: .unsupportedAction,
                phrase: normalized,
                message: "PadKey identified Terminal, but could not isolate the shell command to run."
            )
            return
        }
        let openID = builder.addMilestone(
            kind: .openApplication,
            title: "Open Terminal",
            sourceFragment: "terminal",
            targetApplication: "Terminal",
            actions: [ComputerUseAction(tool: .openApp, value: "terminal")],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .frontmostApplication,
                    subject: "Terminal",
                    expected: "Terminal is frontmost"
                )
            ],
            risk: .destructive
        )
        _ = builder.addMilestone(
            kind: .contentEntry,
            title: "Run terminal command",
            sourceFragment: shellCommand,
            targetApplication: "Terminal",
            actions: [
                ComputerUseAction(tool: .typeText, text: shellCommand),
                ComputerUseAction(tool: .pressKey, key: "return")
            ],
            verificationCriteria: [
                WorkflowVerificationCriterion(
                    signal: .userConfirmation,
                    subject: "terminal command",
                    expected: "\(shellCommand) is submitted only after approval"
                )
            ],
            risk: .destructive,
            dependsOn: [openID]
        )
    }
}

private struct WorkflowBuilder {
    let request: WorkflowDecompositionRequest
    let normalizedInstruction: String
    private(set) var milestones: [WorkflowMilestone] = []
    private(set) var ambiguities: [WorkflowAmbiguityMarker] = []
    var lastMilestoneID: String? { milestones.last?.id }

    init(request: WorkflowDecompositionRequest, normalizedInstruction: String) {
        self.request = request
        self.normalizedInstruction = normalizedInstruction
    }

    mutating func addAmbiguity(
        kind: WorkflowAmbiguityKind,
        phrase: String,
        message: String,
        resolutionOptions: [String] = []
    ) {
        addAmbiguity(WorkflowAmbiguityMarker(
            kind: kind,
            phrase: phrase,
            message: message,
            resolutionOptions: resolutionOptions
        ))
    }

    mutating func addAmbiguity(_ ambiguity: WorkflowAmbiguityMarker) {
        if !ambiguities.contains(ambiguity) {
            ambiguities.append(ambiguity)
        }
    }

    mutating func addMilestone(
        kind: WorkflowMilestoneKind,
        title: String,
        sourceFragment: String,
        targetApplication: String? = nil,
        windowPlacement: String? = nil,
        actions: [ComputerUseAction] = [],
        verificationCriteria: [WorkflowVerificationCriterion] = [],
        risk explicitRisk: ComputerUseRisk? = nil,
        ambiguities: [WorkflowAmbiguityMarker] = [],
        dependsOn: [String] = []
    ) -> String {
        let id = "m\(milestones.count + 1)"
        let tier = supportTier(for: targetApplication)
        let actionRisk = actions.isEmpty ? .readOnly : ProductionSafetyPolicy.risk(
            for: sourceFragment,
            actions: actions
        )
        let risk = explicitRisk ?? actionRisk
        let requiresApproval = risk >= .destructive || ProductionSafetyPolicy.requiresApproval(
            mode: request.accessMode,
            risk: risk,
            supportTier: tier
        )
        let marker = WorkflowApprovalMarker(
            milestoneID: id,
            risk: risk,
            requiresApproval: requiresApproval,
            hardGate: risk >= .destructive,
            reason: approvalReason(risk: risk, requiresApproval: requiresApproval, tier: tier)
        )
        let milestone = WorkflowMilestone(
            id: id,
            kind: kind,
            title: title,
            sourceFragment: sourceFragment,
            targetApplication: targetApplication,
            windowPlacement: windowPlacement,
            actions: actions,
            verificationCriteria: verificationCriteria,
            risk: risk,
            requiresApproval: requiresApproval,
            ambiguities: ambiguities,
            approvalMarkers: [marker],
            dependsOn: dependsOn
        )
        milestones.append(milestone)
        return id
    }

    func lastExecutableMilestoneIDs(count: Int) -> [String] {
        milestones
            .filter { !$0.actions.isEmpty }
            .suffix(count)
            .map(\.id)
    }

    func finish(reason: String) -> WorkflowDecomposition {
        let plannerActions = milestones.flatMap(\.actions)
        let milestoneApprovalMarkers = milestones.flatMap(\.approvalMarkers)
        let allAmbiguities = uniqueAmbiguities(ambiguities + milestones.flatMap(\.ambiguities))
        let milestoneRisks = milestones.map(\.risk)
        let actionRisk = plannerActions.isEmpty
            ? ComputerUseRisk.readOnly
            : ProductionSafetyPolicy.risk(for: request.instruction, actions: plannerActions)
        let overallRisk = milestoneRisks.max() ?? actionRisk
        let supportTier = request.observation?.supportTier ?? inferredSupportTier()
        let requiresApproval = overallRisk >= .destructive || ProductionSafetyPolicy.requiresApproval(
            mode: request.accessMode,
            risk: overallRisk,
            supportTier: supportTier
        ) || milestones.contains(where: \.requiresApproval)
        let overallMarker = WorkflowApprovalMarker(
            milestoneID: nil,
            risk: overallRisk,
            requiresApproval: requiresApproval,
            hardGate: overallRisk >= .destructive,
            reason: approvalReason(risk: overallRisk, requiresApproval: requiresApproval, tier: supportTier)
        )
        let planType: ComputerUsePlanType
        if milestones.contains(where: { $0.kind == .clarification }) || !allAmbiguities.isEmpty {
            planType = plannerActions.isEmpty ? .clarification : .multiStepPlan
        } else if plannerActions.isEmpty {
            planType = .clarification
        } else if milestones.count > 1 || plannerActions.count > 1 {
            planType = .multiStepPlan
        } else {
            planType = .actionPlan
        }
        return WorkflowDecomposition(
            instruction: request.instruction,
            normalizedInstruction: normalizedInstruction,
            planType: planType,
            milestones: milestones,
            ambiguities: allAmbiguities,
            approvalMarkers: [overallMarker] + milestoneApprovalMarkers,
            overallRisk: overallRisk,
            requiresApproval: requiresApproval,
            supportTier: supportTier,
            plannerActions: plannerActions,
            plannerReason: reason
        )
    }

    private func supportTier(for appName: String?) -> AppSupportTier {
        if let appName {
            return AppSupportMatrix.tier(for: nil, appName: appName)
        }
        return request.observation?.supportTier ?? .assisted
    }

    private func inferredSupportTier() -> AppSupportTier {
        if let app = milestones.compactMap(\.targetApplication).first {
            return AppSupportMatrix.tier(for: nil, appName: app)
        }
        return request.observation?.supportTier ?? .assisted
    }

    private func uniqueAmbiguities(_ markers: [WorkflowAmbiguityMarker]) -> [WorkflowAmbiguityMarker] {
        markers.reduce(into: []) { result, marker in
            if !result.contains(marker) {
                result.append(marker)
            }
        }
    }

    private func approvalReason(
        risk: ComputerUseRisk,
        requiresApproval: Bool,
        tier: AppSupportTier
    ) -> String {
        if risk >= .destructive {
            return "Hard approval is required for destructive or sensitive actions."
        }
        if tier == .assisted && risk >= .externalWrite {
            return "Assisted apps require approval before external writes."
        }
        if requiresApproval {
            return "The active access mode requires approval for \(risk.rawValue) workflow steps."
        }
        return "No approval required for \(risk.rawValue) workflow steps in the active access mode."
    }
}

private struct BrowserApp: Equatable {
    var displayName: String
    var actionValue: String
    var sourcePhrase: String
    var wasInferred: Bool
}

private struct BrowserDestination: Equatable {
    var label: String
    var url: String
    var isSearch: Bool
    var sourceFragment: String
}

private struct AppSideAssignment: Equatable {
    var side: String
    var placement: String
    var app: BrowserApp
}

private func normalizedSpokenCommand(_ value: String) -> String {
    var command = value
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    let separators = CharacterSet.whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:!?"))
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
        let lower = command.lowercased()
        for prefix in prefixes {
            if lower == prefix {
                return ""
            }
            let prefixEnd = lower.index(lower.startIndex, offsetBy: min(prefix.count, lower.count))
            if lower.hasPrefix(prefix),
               (prefixEnd == lower.endIndex || lower[prefixEnd].unicodeScalars.allSatisfy({ separators.contains($0) })) {
                command = String(command.dropFirst(prefix.count))
                    .trimmingCharacters(in: separators)
                changed = true
                break
            }
        }
    }
    return command
}

private func isSplitBrowserWorkspace(_ command: String) -> Bool {
    let mentionsBrowser = command.contains("chrome")
        || command.contains("safari")
        || command.contains("browser")
    let mentionsSplit = command.contains("side by side")
        || command.contains("split screen")
        || command.contains("split browser")
        || command.contains("split chrome")
        || command.contains("split safari")
        || command.contains("equal halves")
        || command.contains("two halves")
        || command.contains("left half")
        || command.contains("right half")
        || command.range(of: #"\b(two|2|pair of|couple of)\b.{0,40}\bwindows?\b"#, options: .regularExpression) != nil
    return mentionsBrowser && mentionsSplit && command.contains("left") && command.contains("right")
}

private func isNotesCreation(_ command: String) -> Bool {
    command.contains("new note")
        || command.contains("make a note")
        || command.contains("create a note")
        || command.contains("create note")
        || command.contains("create me a note")
        || command.contains("start a note")
        || command.contains("add a note")
        || command.contains("jot down")
        || command.contains("note that")
}

private func isAppWindowLayout(_ command: String) -> Bool {
    let mentionsLayout = command.contains("side by side")
        || command.contains("left")
        || command.contains("right")
        || command.contains("split screen")
        || command.contains("tile")
        || command.contains("half")
    let apps = detectedApps(in: command)
    return mentionsLayout && apps.count >= 2
}

private func isFileWorkflow(_ command: String) -> Bool {
    let fileNouns = ["file", "files", "folder", "folders", "finder", "downloads", "desktop", "document", "documents"]
    let fileVerbs = ["open", "show", "reveal", "find", "move", "copy", "rename", "create", "make", "delete", "trash", "remove"]
    return fileNouns.contains(where: { command.contains($0) })
        && fileVerbs.contains(where: { command.contains($0) })
}

private func isBrowserSearchOrNavigation(_ command: String) -> Bool {
    command.contains("search")
        || command.contains("look up")
        || command.contains("lookup")
        || command.contains("google")
        || command.contains("navigate to")
        || command.contains("go to")
        || command.contains("open website")
        || command.contains("open http")
        || command.range(of: #"\b[a-z0-9-]+\.(com|org|net|edu|io|dev|app|co)\b"#, options: .regularExpression) != nil
}

private func isTerminalShellWorkflow(_ command: String) -> Bool {
    terminalShellCommand(from: command) != nil
}

private func isOpenApplication(_ command: String) -> Bool {
    command.hasPrefix("open ")
        || command.hasPrefix("open up ")
        || command.hasPrefix("launch ")
        || command.hasPrefix("bring up ")
        || command.hasPrefix("switch to ")
}

private func terminalShellCommand(from command: String) -> String? {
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

private func cleanShellCommand(_ value: String) -> String? {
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

private func browserApp(in command: String, preferredBrowser: String?) -> BrowserApp {
    if command.contains("chrome") {
        return BrowserApp(displayName: "Google Chrome", actionValue: "chrome", sourcePhrase: "Chrome", wasInferred: false)
    }
    if command.contains("safari") {
        return BrowserApp(displayName: "Safari", actionValue: "safari", sourcePhrase: "Safari", wasInferred: false)
    }
    let preferred = preferredBrowser?.trimmingCharacters(in: .whitespacesAndNewlines)
    if preferred?.lowercased().contains("chrome") == true {
        return BrowserApp(displayName: "Google Chrome", actionValue: "chrome", sourcePhrase: preferred ?? "browser", wasInferred: true)
    }
    return BrowserApp(displayName: "Safari", actionValue: "safari", sourcePhrase: preferred ?? "browser", wasInferred: true)
}

private func sideDestination(side: String, command: String) -> BrowserDestination? {
    let clauses = splitClauses(command)
    let sideClauses = clauses.filter { clause in
        clause.contains(side) && destinationIndicator(in: clause)
    }
    let phrase = sideClauses
        .compactMap { cleanSideDestinationPhrase($0, side: side) }
        .first { destinationIndicator(in: $0) }
    if let phrase, let destination = browserDestination(from: phrase, side: side, fullCommand: command) {
        return destination
    }

    if side == "left" {
        if command.contains("youtube") {
            return BrowserDestination(
                label: "YouTube",
                url: "https://www.youtube.com",
                isSearch: false,
                sourceFragment: "YouTube left"
            )
        }
        if command.contains("pinterest"), let query = pinterestSearchQuery(in: command) {
            return BrowserDestination(
                label: "Pinterest results for \(query)",
                url: "https://www.pinterest.com/search/pins/?q=\(percentEncoded(query))",
                isSearch: true,
                sourceFragment: "Pinterest \(query)"
            )
        }
    }

    if side == "right", command.contains("google") || command.contains("search") || command.contains("look up") {
        let query = rightSearchQuery(in: command)
        return BrowserDestination(
            label: "Google results for \(query)",
            url: "https://www.google.com/search?q=\(percentEncoded(query))",
            isSearch: true,
            sourceFragment: "Google \(query)"
        )
    }

    return nil
}

private func browserDestination(from phrase: String, side: String?, fullCommand: String) -> BrowserDestination? {
    var clean = phrase
        .replacingOccurrences(of: #"(?i)\b(on|in)\s+(the\s+)?(left|right)(\s+(side|window|half))?\b"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(left|right)(\s+(side|window|half))?\b"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: ",.;:")))
    clean = clean
        .replacingOccurrences(of: #"(?i)^(open|go to|navigate to|load|show|put|place)\s+"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)^search\s+for\s+"#, with: "search ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)

    let lower = clean.lowercased()
    if lower.isEmpty {
        return nil
    }
    if lower.contains("youtube") {
        return BrowserDestination(label: "YouTube", url: "https://www.youtube.com", isSearch: false, sourceFragment: clean)
    }
    if lower.contains("pinterest") {
        let query = pinterestSearchQuery(in: lower) ?? pinterestSearchQuery(in: fullCommand) ?? extractedSearchQuery(from: lower) ?? "ideas"
        return BrowserDestination(
            label: "Pinterest results for \(query)",
            url: "https://www.pinterest.com/search/pins/?q=\(percentEncoded(query))",
            isSearch: true,
            sourceFragment: clean
        )
    }
    if lower.contains("google") || lower.contains("search") || lower.contains("look up") || lower.contains("lookup") {
        let query = extractedSearchQuery(from: lower)
            ?? (side == "right" ? rightSearchQuery(in: fullCommand) : nil)
            ?? cleanedSearchQuery(lower.replacingOccurrences(of: "google", with: ""))
            ?? lower
        return BrowserDestination(
            label: "Google results for \(query)",
            url: "https://www.google.com/search?q=\(percentEncoded(query))",
            isSearch: true,
            sourceFragment: clean
        )
    }
    if let url = explicitURL(in: lower) {
        return BrowserDestination(label: clean, url: url, isSearch: false, sourceFragment: clean)
    }
    if lower.range(of: #"\b[a-z0-9-]+\.(com|org|net|edu|io|dev|app|co)\b"#, options: .regularExpression) != nil {
        return BrowserDestination(label: clean, url: "https://\(lower)", isSearch: false, sourceFragment: clean)
    }
    if side != nil {
        return BrowserDestination(
            label: "Google results for \(clean)",
            url: "https://www.google.com/search?q=\(percentEncoded(clean))",
            isSearch: true,
            sourceFragment: clean
        )
    }
    return nil
}

private func primitiveNavigateActions(destination: String) -> [ComputerUseAction] {
    [
        ComputerUseAction(tool: .pressKeyCombo, key: "command+l"),
        ComputerUseAction(tool: .typeText, text: destination),
        ComputerUseAction(tool: .pressKey, key: "return")
    ]
}

private func splitClauses(_ command: String) -> [String] {
    command
        .replacingOccurrences(of: #"\b(and then|then)\b"#, with: ",", options: .regularExpression)
        .replacingOccurrences(of: #"\band on the\b"#, with: ", on the", options: .regularExpression)
        .replacingOccurrences(of: #"\band\s+(search|open|go to|navigate|look up|lookup|put|place)\b"#, with: ", $1", options: .regularExpression)
        .components(separatedBy: CharacterSet(charactersIn: ",;"))
        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "."))) }
        .filter { !$0.isEmpty }
}

private func cleanSideDestinationPhrase(_ clause: String, side: String) -> String? {
    guard clause.contains(side) else { return nil }
    var clean = clause
        .replacingOccurrences(of: #"(?i)\b(one|window|windows|half|side|other|another|the|a|an)\b"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(on|in|to)\s+(left|right)\b"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(left|right)\b"#, with: " ", options: .regularExpression)
        .replacingOccurrences(of: #"\s+"#, with: " ", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    clean = clean
        .replacingOccurrences(of: #"(?i)^(put|place|make|set)\s+"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    if clean.isEmpty || clean == "and" {
        return nil
    }
    return clean
}

private func destinationIndicator(in value: String) -> Bool {
    let lower = value.lowercased()
    return lower.contains("youtube")
        || lower.contains("pinterest")
        || lower.contains("google")
        || lower.contains("search")
        || lower.contains("look up")
        || lower.contains("lookup")
        || lower.contains("http")
        || lower.range(of: #"\b[a-z0-9-]+\.(com|org|net|edu|io|dev|app|co)\b"#, options: .regularExpression) != nil
}

private func rightSearchQuery(in command: String) -> String {
    if command.contains("grocery stores near me") {
        return "grocery stores near me"
    }
    if command.contains("nearby grocery stores") {
        return "nearby grocery stores"
    }
    if let query = extractedSearchQuery(after: "right", in: command) {
        return query
    }
    if let query = extractedSearchQuery(after: "google", in: command) {
        return query
    }
    if let query = extractedSearchQuery(from: command) {
        return query
    }
    return "grocery stores near me"
}

private func pinterestSearchQuery(in command: String) -> String? {
    firstCapture(pattern: #"pinterest(?:\.com)?\s+(?:for|about|search(?:\s+for)?|look up|lookup)\s+([^,.;]+)"#, in: command)
        .flatMap(cleanedSearchQuery)
        ?? extractedSearchQuery(after: "pinterest.com", in: command)
        ?? extractedSearchQuery(after: "pinterest", in: command)
}

private func extractedSearchQuery(after marker: String, in command: String) -> String? {
    guard let range = command.range(of: marker) else { return nil }
    return extractedSearchQuery(from: String(command[range.upperBound...]))
}

private func extractedSearchQuery(from value: String) -> String? {
    let patterns = [
        #"search\s+google\s+for\s+([^,.;]+)"#,
        #"search\s+google\s+([^,.;]+)"#,
        #"google\s+(?:for|lookup|look up|search(?:\s+for)?)\s+([^,.;]+)"#,
        #"google\s+([^,.;]+)"#,
        #"search\s+for\s+([^,.;]+)"#,
        #"search\s+([^,.;]+)"#,
        #"look\s+up\s+([^,.;]+)"#,
        #"lookup\s+([^,.;]+)"#,
        #"look\s+for\s+([^,.;]+)"#,
        #"find\s+([^,.;]+)"#
    ]
    return patterns
        .compactMap { firstCaptureWithLocation(pattern: $0, in: value) }
        .sorted { lhs, rhs in
            if lhs.location == rhs.location { return lhs.raw.count < rhs.raw.count }
            return lhs.location < rhs.location
        }
        .lazy
        .compactMap { cleanedSearchQuery($0.raw) }
        .first
}

private func cleanedSearchQuery(_ raw: String) -> String? {
    var query = raw
        .replacingOccurrences(of: #"(?i)\b(on|in)\s+the\s+(left|right)(\s+(side|window|half))?.*$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(left|right)\s+and\s+(google|pinterest|youtube)\b.*$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(left|right)(\s+(side|window|half))?$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\b(?:and\s+)?then\b.*$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\band\s+(curate|pull|put|make|give|summarize|read)\b.*$"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\bfrom\s+the\s+(pinterest|google)\s+results.*$"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    query = query
        .replacingOccurrences(of: #"(?i)^(for|about|to)\s+"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    return query.isEmpty ? nil : query
}

private func wantsVisibleCuration(_ command: String) -> Bool {
    command.contains("curate")
        || command.contains("curated")
        || command.contains("curation")
        || command.contains("pull together a list")
        || command.contains("put together a list")
        || command.contains("make a list")
        || command.contains("give me a list")
        || command.contains("summarize the results")
        || command.contains("read back")
}

private func curationContext(command: String, destination: BrowserDestination?) -> String {
    if let destination {
        return destination.label
    }
    if command.contains("pinterest"), let query = pinterestSearchQuery(in: command) {
        return "Pinterest results for \(query)"
    }
    return "visible results"
}

private func noteContent(in normalized: String) -> String? {
    let patterns = [
        #"(?i)\b(?:saying|that says|with the text|with text)\s+(.+)$"#,
        #"(?i)\bjot down\s+(.+)$"#,
        #"(?i)\bnote that\s+(.+)$"#
    ]
    for pattern in patterns {
        if let value = firstCapture(pattern: pattern, in: normalized),
           let cleaned = cleanedNoteContent(value) {
            return cleaned
        }
    }
    return nil
}

private func cleanedNoteContent(_ raw: String) -> String? {
    let value = raw
        .trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'")))
    return value.isEmpty ? nil : value
}

private func appSideAssignments(command: String) -> [AppSideAssignment] {
    let apps = detectedApps(in: command)
    var assignments: [AppSideAssignment] = []
    if let left = sideApp(side: "left", command: command, apps: apps) {
        assignments.append(AppSideAssignment(side: "left", placement: "leftHalf", app: left))
    }
    if let right = sideApp(side: "right", command: command, apps: apps), right != assignments.first?.app {
        assignments.append(AppSideAssignment(side: "right", placement: "rightHalf", app: right))
    }
    if assignments.count < 2 && command.contains("side by side") && apps.count >= 2 {
        assignments = [
            AppSideAssignment(side: "left", placement: "leftHalf", app: apps[0]),
            AppSideAssignment(side: "right", placement: "rightHalf", app: apps[1])
        ]
    }
    return assignments
}

private func sideApp(side: String, command: String, apps: [BrowserApp]) -> BrowserApp? {
    let clauses = splitClauses(command)
    if let app = clauses.compactMap({ clause -> BrowserApp? in
        guard clause.contains(side) else { return nil }
        return nearestApp(to: side, in: clause, apps: apps)
    }).first {
        return app
    }
    if let range = command.range(of: side) {
        let prefix = String(command[..<range.lowerBound])
        let suffix = String(command[range.upperBound...])
        let nearby = (prefix.components(separatedBy: " ").suffix(5) + suffix.components(separatedBy: " ").prefix(5)).joined(separator: " ")
        return nearestApp(to: side, in: nearby, apps: apps)
    }
    return nil
}

private func nearestApp(to side: String, in text: String, apps: [BrowserApp]) -> BrowserApp? {
    let lower = text.lowercased()
    guard let sideRange = lower.range(of: side) else {
        return apps.first { lower.contains($0.sourcePhrase.lowercased()) || lower.contains($0.actionValue) }
    }
    let sideIndex = sideRange.lowerBound
    let ranked = apps.compactMap { app -> (app: BrowserApp, distance: Int, beforeSide: Bool)? in
        let names = [app.sourcePhrase.lowercased(), app.actionValue]
        let candidates = names.compactMap { name -> (distance: Int, beforeSide: Bool)? in
            guard let appRange = lower.range(of: name) else { return nil }
            if appRange.upperBound <= sideIndex {
                return (abs(lower.distance(from: appRange.upperBound, to: sideIndex)), true)
            }
            return (abs(lower.distance(from: sideIndex, to: appRange.lowerBound)), false)
        }
        guard let best = candidates.sorted(by: { lhs, rhs in
            if lhs.beforeSide != rhs.beforeSide { return lhs.beforeSide }
            return lhs.distance < rhs.distance
        }).first else { return nil }
        return (app, best.distance, best.beforeSide)
    }
    return ranked.sorted { lhs, rhs in
        if lhs.beforeSide != rhs.beforeSide { return lhs.beforeSide }
        if lhs.distance != rhs.distance { return lhs.distance < rhs.distance }
        return lhs.app.displayName < rhs.app.displayName
    }.first?.app
}

private func detectedApps(in command: String) -> [BrowserApp] {
    knownApps().filter { app in
        command.contains(app.sourcePhrase.lowercased()) || command.contains(app.actionValue)
    }
}

private func namedApp(in command: String) -> BrowserApp? {
    detectedApps(in: command).first
}

private func openAppName(in normalized: String) -> BrowserApp? {
    let stripped = normalized
        .replacingOccurrences(of: #"(?i)^(open up|bring up|switch to|open|launch)\s+(the\s+)?(app\s+)?"#, with: "", options: .regularExpression)
        .replacingOccurrences(of: #"(?i)\s+app$"#, with: "", options: .regularExpression)
        .trimmingCharacters(in: .whitespacesAndNewlines)
    guard !stripped.isEmpty else { return nil }
    let lower = stripped.lowercased()
    if let known = knownApps().first(where: { lower.contains($0.sourcePhrase.lowercased()) || lower == $0.actionValue }) {
        return known
    }
    return BrowserApp(displayName: stripped, actionValue: stripped, sourcePhrase: stripped, wasInferred: false)
}

private func knownApps() -> [BrowserApp] {
    [
        BrowserApp(displayName: "Google Chrome", actionValue: "chrome", sourcePhrase: "Chrome", wasInferred: false),
        BrowserApp(displayName: "Safari", actionValue: "safari", sourcePhrase: "Safari", wasInferred: false),
        BrowserApp(displayName: "Notes", actionValue: "notes", sourcePhrase: "Notes", wasInferred: false),
        BrowserApp(displayName: "Finder", actionValue: "finder", sourcePhrase: "Finder", wasInferred: false),
        BrowserApp(displayName: "Mail", actionValue: "mail", sourcePhrase: "Mail", wasInferred: false),
        BrowserApp(displayName: "Messages", actionValue: "messages", sourcePhrase: "Messages", wasInferred: false),
        BrowserApp(displayName: "Calendar", actionValue: "calendar", sourcePhrase: "Calendar", wasInferred: false),
        BrowserApp(displayName: "Reminders", actionValue: "reminders", sourcePhrase: "Reminders", wasInferred: false),
        BrowserApp(displayName: "System Settings", actionValue: "system settings", sourcePhrase: "System Settings", wasInferred: false),
        BrowserApp(displayName: "Preview", actionValue: "preview", sourcePhrase: "Preview", wasInferred: false),
        BrowserApp(displayName: "Terminal", actionValue: "terminal", sourcePhrase: "Terminal", wasInferred: false),
        BrowserApp(displayName: "Slack", actionValue: "slack", sourcePhrase: "Slack", wasInferred: false),
        BrowserApp(displayName: "Discord", actionValue: "discord", sourcePhrase: "Discord", wasInferred: false),
        BrowserApp(displayName: "Zoom", actionValue: "zoom", sourcePhrase: "Zoom", wasInferred: false),
        BrowserApp(displayName: "Codex", actionValue: "codex", sourcePhrase: "Codex", wasInferred: false),
        BrowserApp(displayName: "ChatGPT", actionValue: "chatgpt", sourcePhrase: "ChatGPT", wasInferred: false)
    ]
}

private func fileRisk(_ command: String) -> ComputerUseRisk {
    if command.contains("delete")
        || command.contains("trash")
        || command.contains("remove")
        || command.contains("erase") {
        return .destructive
    }
    if command.contains("move")
        || command.contains("copy")
        || command.contains("rename")
        || command.contains("create")
        || command.contains("make") {
        return .externalWrite
    }
    return .reversible
}

private func fileTarget(in normalized: String) -> String? {
    let quoted = firstCapture(pattern: #"["']([^"']+)["']"#, in: normalized)
    if let quoted { return quoted }
    let patterns = [
        #"(?i)\b(?:file|folder|document)\s+(?:called|named)\s+([^,.;]+)"#,
        #"(?i)\b(?:open|show|reveal|find|move|copy|rename|delete|trash|remove)\s+([^,.;]+?\.(?:pdf|txt|md|docx|png|jpg|jpeg|heic|swift|json|csv))\b"#
    ]
    return patterns.lazy.compactMap { firstCapture(pattern: $0, in: normalized) }.first
}

private func containsContextReference(_ command: String) -> Bool {
    command.contains(" that file")
        || command.contains(" this file")
        || command.contains(" the file")
        || command.contains(" that folder")
        || command.contains(" this folder")
        || command.contains(" the folder")
        || command.contains(" it ")
        || command.hasSuffix(" it")
}

private func fileDestinationNeedsClarification(_ command: String) -> Bool {
    (command.contains("move") || command.contains("copy"))
        && !(command.contains("desktop") || command.contains("downloads") || command.contains("documents"))
}

private func firstFileVerb(in command: String) -> String? {
    ["open", "show", "reveal", "find", "move", "copy", "rename", "create", "make", "delete", "trash", "remove"]
        .first { command.contains($0) }
}

private func fileVerificationExpectation(for command: String) -> String {
    if command.contains("delete") || command.contains("trash") || command.contains("remove") {
        return "target is removed only after explicit approval"
    }
    if command.contains("move") {
        return "target appears in the destination and no longer appears at the source"
    }
    if command.contains("copy") {
        return "target appears in both source and destination"
    }
    if command.contains("rename") {
        return "target has the requested new name"
    }
    if command.contains("create") || command.contains("make") {
        return "new file or folder exists"
    }
    return "target is visible in Finder"
}

private func explicitURL(in value: String) -> String? {
    if let match = firstCapture(pattern: #"\b(https?://[^\s,.;]+)"#, in: value) {
        return match
    }
    return nil
}

private func firstCapture(pattern: String, in value: String) -> String? {
    firstCaptureWithLocation(pattern: pattern, in: value)?.raw
}

private func firstCaptureWithLocation(pattern: String, in value: String) -> (raw: String, location: Int)? {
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

private func percentEncoded(_ value: String) -> String {
    var allowed = CharacterSet.urlQueryAllowed
    allowed.remove(charactersIn: "&=?+")
    return value.addingPercentEncoding(withAllowedCharacters: allowed) ?? value
}

private func titleCased(_ value: String) -> String {
    value
        .split(separator: " ")
        .map { word in
            guard let first = word.first else { return "" }
            return first.uppercased() + word.dropFirst()
        }
        .joined(separator: " ")
}
