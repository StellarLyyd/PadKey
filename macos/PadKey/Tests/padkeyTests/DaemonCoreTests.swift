import XCTest
@testable import PadKeyDaemonCore

final class DaemonCoreTests: XCTestCase {
    func testWorkflowOutcomeVerifierRejectsDeliveredButUnobservedNavigation() {
        let before = workflowObservation(app: "Safari", ax: ["AXTextField Address"])
        let after = workflowObservation(app: "Safari", ax: ["AXTextField Address"])
        let workflow = WorkflowDecomposer.decompose(
            instruction: "open google.com in Safari",
            observation: before
        )

        let result = WorkflowOutcomeVerifier.evaluate(workflow, before: before, after: after)

        XCTAssertFalse(result.satisfied)
        XCTAssertTrue(result.pendingCriteria.contains { $0.signal == .urlLoaded })
    }

    func testWorkflowOutcomeVerifierAcceptsObservedNavigationDestination() {
        let before = workflowObservation(app: "Safari", ax: ["AXTextField Address"])
        let after = workflowObservation(app: "Safari", ax: ["AXTextField Address value google.com", "Google Search"])
        let workflow = WorkflowDecomposer.decompose(
            instruction: "open google.com in Safari",
            observation: before
        )

        let result = WorkflowOutcomeVerifier.evaluate(workflow, before: before, after: after)

        XCTAssertTrue(result.satisfied, result.message)
        XCTAssertTrue(result.verifiedCriteria.contains { $0.signal == .urlLoaded })
    }

    private func workflowObservation(app: String, ax: [String]) -> ObservationSnapshot {
        ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: app,
            bundleIdentifier: "com.example.\(app.lowercased())",
            processIdentifier: 42,
            supportTier: .assisted,
            accessibilityElementCount: ax.count,
            focusedElementDescription: ax.first,
            screenRecordingGranted: false,
            ocrSummary: nil,
            focusedWindowAXTree: ax
        )
    }

    func testHardConfirmTermsAlwaysRequireApprovalEvenInFullAccess() {
        let actions = [ComputerUseAction(tool: .click, target: "Send button")]
        let risk = ProductionSafetyPolicy.risk(for: "press send", actions: actions)

        XCTAssertEqual(risk, .destructive)
        XCTAssertTrue(ProductionSafetyPolicy.requiresApproval(
            mode: .fullAccess,
            risk: risk,
            supportTier: .fullySupported
        ))
    }

    func testPermissionAndApprovalFailuresNeverTriggerAutomaticRecovery() {
        XCTAssertFalse(ComputerUseFailureKind.permissionMissing.allowsAutomaticRecovery)
        XCTAssertFalse(ComputerUseFailureKind.approvalRequired.allowsAutomaticRecovery)
        XCTAssertFalse(ComputerUseFailureKind.targetAmbiguous.allowsAutomaticRecovery)
        XCTAssertFalse(ComputerUseFailureKind.unsupported.allowsAutomaticRecovery)
        XCTAssertTrue(ComputerUseFailureKind.targetNotFound.allowsAutomaticRecovery)
        XCTAssertTrue(ComputerUseFailureKind.verificationFailed.allowsAutomaticRecovery)
    }

    func testSecurityAndPrivacyNavigationAlwaysRequiresHardConfirmation() {
        let actions = [
            ComputerUseAction(tool: .click, target: "Security & Privacy"),
            ComputerUseAction(tool: .click, target: "Accessibility"),
            ComputerUseAction(tool: .click, target: "Allow access to the following apps")
        ]

        XCTAssertTrue(ProductionSafetyPolicy.requiresHardConfirmation(
            instruction: "Fix the problem",
            actions: actions
        ))
        XCTAssertEqual(ProductionSafetyPolicy.risk(for: "Fix the problem", actions: actions), .destructive)
    }

    func testReadOnlyContextDoesNotAllowExecutionPlans() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Clicking.",
            actions: [ComputerUseAction(tool: .click, target: "Continue")],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .readOnlyContext,
            reason: "Test"
        )

        XCTAssertThrowsError(try ProductionSafetyPolicy.validate(plan))
    }

    func testReadOnlyContextStillAllowsGlobalAppNavigation() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Opening Safari.",
            actions: [ComputerUseAction(tool: .openApp, value: "safari")],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .readOnlyContext,
            reason: "Global app navigation"
        )

        XCTAssertNoThrow(try ProductionSafetyPolicy.validate(plan))
    }

    func testNaturalAppClosePhrasesUseGeneralQuitPrimitive() throws {
        for phrase in ["close Slack", "quit the Slack app", "can you exit Slack", "shut down Slack please"] {
            let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(instruction: phrase))

            XCTAssertEqual(plan.actions, [ComputerUseAction(tool: .quitApp, value: "Slack")], phrase)
            XCTAssertEqual(plan.reason, "Deterministic app lifecycle plan", phrase)
            XCTAssertFalse(plan.requiresApproval, phrase)
        }
    }

    func testCloseWindowAndTabAreNotMisclassifiedAsQuitApp() throws {
        for phrase in ["close window", "close this window", "close the tab", "close Slack window"] {
            let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(instruction: phrase))

            XCTAssertFalse(plan.actions.contains(where: { $0.tool == .quitApp }), phrase)
        }
    }

    func testPointerActionsRequireCoordinates() {
        let clickPlan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Clicking there.",
            actions: [ComputerUseAction(tool: .click)],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Pointer fallback"
        )
        let dragPlan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Dragging.",
            actions: [ComputerUseAction(tool: .drag, x: 0.2, y: 0.2)],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Pointer fallback"
        )

        XCTAssertThrowsError(try ProductionSafetyPolicy.validate(clickPlan))
        XCTAssertThrowsError(try ProductionSafetyPolicy.validate(dragPlan))
        XCTAssertFalse(ComputerUsePlanSimulator.verify(clickPlan).ok)
        XCTAssertFalse(ComputerUsePlanSimulator.verify(dragPlan).ok)
    }

    func testPointerActionsValidateAndSimulate() {
        let plan = ComputerUsePlan(
            type: .multiStepPlan,
            spoken: "Using visible screen controls.",
            actions: [
                ComputerUseAction(tool: .moveMouse, x: 0.5, y: 0.5),
                ComputerUseAction(tool: .click, x: 0.5, y: 0.5),
                ComputerUseAction(tool: .doubleClick, x: 0.25, y: 0.35),
                ComputerUseAction(tool: .rightClick, x: 0.75, y: 0.35),
                ComputerUseAction(tool: .drag, x: 0.2, y: 0.2, endX: 0.8, endY: 0.8)
            ],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Pointer fallback"
        )

        XCTAssertNoThrow(try ProductionSafetyPolicy.validate(plan))
        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertTrue(report.ok, report.failures.joined(separator: "\n"))
        XCTAssertEqual(report.verifiedActionCount, 5)
    }

    func testPointerCoordinatesArePartOfPlanSignature() {
        let first = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Clicking first point.",
            actions: [ComputerUseAction(tool: .click, x: 0.25, y: 0.25)],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Pointer fallback"
        )
        let second = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Clicking second point.",
            actions: [ComputerUseAction(tool: .click, x: 0.75, y: 0.75)],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Pointer fallback"
        )

        XCTAssertNotEqual(
            ComputerUseLoopAnalyzer.planSignature(first),
            ComputerUseLoopAnalyzer.planSignature(second)
        )
    }

    func testOpenMessagesIsNotTreatedLikeSendingMessage() {
        let actions = [ComputerUseAction(tool: .openApp, value: "messages")]
        let risk = ProductionSafetyPolicy.risk(for: "open Messages", actions: actions)

        XCTAssertEqual(risk, .reversible)
        XCTAssertFalse(ProductionSafetyPolicy.requiresApproval(
            mode: .approveForMe,
            risk: risk,
            supportTier: .fullySupported
        ))
    }

    func testOpenTerminalStillRequiresHardApproval() {
        let actions = [ComputerUseAction(tool: .openApp, value: "terminal")]
        let risk = ProductionSafetyPolicy.risk(for: "open Terminal", actions: actions)

        XCTAssertEqual(risk, .destructive)
        XCTAssertTrue(ProductionSafetyPolicy.requiresApproval(
            mode: .fullAccess,
            risk: risk,
            supportTier: .fullySupported
        ))
    }

    func testTerminalShellCommandPlansExactCommandBehindApproval() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open Terminal and run ls",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(timeIntervalSinceReferenceDate: 0),
                frontmostAppName: "PadKey",
                bundleIdentifier: "com.stellarlyyd.padkey",
                processIdentifier: 42,
                supportTier: .assisted,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.risk, .destructive)
        XCTAssertTrue(plan.requiresApproval)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .typeText, .pressKey])
        XCTAssertEqual(plan.actions[0].value, "terminal")
        XCTAssertEqual(plan.actions[1].text, "ls")
        XCTAssertEqual(plan.actions[2].key, "return")
        XCTAssertTrue(ComputerUsePlanSimulator.verify(plan).ok)
    }

    func testSupportMatrixKeepsTerminalReadOnly() {
        XCTAssertEqual(
            AppSupportMatrix.tier(for: "com.apple.Terminal", appName: "Terminal"),
            .readOnlyContext
        )
        XCTAssertEqual(
            AppSupportMatrix.tier(for: "com.apple.Safari", appName: "Safari"),
            .fullySupported
        )
    }

    func testDeterministicPlannerProducesTypedOpenAppPlan() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open Safari",
            accessMode: .approveForMe,
            observation: observation
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.first?.tool, .openApp)
        XCTAssertEqual(plan.risk, .reversible)
        XCTAssertFalse(plan.requiresApproval)
    }

    func testDeterministicPlannerHandlesPoliteOpenAppPhrase() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "could you please open Safari",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp])
        XCTAssertEqual(plan.actions.first?.value, "Safari")
    }

    func testDeterministicPlannerHandlesGreetingWithFillerPunctuation() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "um, hello PadKey",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .answer)
        XCTAssertTrue(plan.actions.isEmpty)
        XCTAssertEqual(plan.risk, .readOnly)

        let wakePhrase = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "uh, hey PadKey",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(wakePhrase.type, .answer)
        XCTAssertTrue(wakePhrase.actions.isEmpty)
        XCTAssertEqual(wakePhrase.risk, .readOnly)
    }

    func testDeterministicPlannerHandlesHistoryReplayPhrases() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Codex",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 100,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let cancel = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "No",
            accessMode: .fullAccess,
            observation: observation
        ))
        let capability = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "What can I do on this Mac",
            accessMode: .fullAccess,
            observation: observation
        ))
        let switchTab = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "Switch tab",
            accessMode: .fullAccess,
            observation: observation
        ))
        let explorerTab = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "Select the Explorer tap",
            accessMode: .fullAccess,
            observation: observation
        ))
        let summary = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "Summarize this page",
            accessMode: .fullAccess,
            observation: observation
        ))
        let secondOption = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "Find the second option on this page and select it",
            accessMode: .fullAccess,
            observation: observation
        ))

        XCTAssertEqual(cancel.type, .answer)
        XCTAssertEqual(capability.type, .answer)
        XCTAssertEqual(switchTab.actions.map(\.tool), [.pressKeyCombo])
        XCTAssertEqual(switchTab.actions.first?.key, "control+tab")
        XCTAssertEqual(explorerTab.actions.map(\.tool), [.activateElement])
        XCTAssertEqual(explorerTab.actions.first?.target, "Explorer tab")
        XCTAssertEqual(summary.actions.map(\.tool), [.reobserve])
        XCTAssertEqual(secondOption.actions.map(\.tool), [.reobserve, .activateElement])

        for plan in [cancel, capability, switchTab, explorerTab, summary, secondOption] {
            let response = ComputerUseLoopSimulator.run(
                instruction: plan.spoken,
                accessMode: .fullAccess,
                plan: plan,
                observation: observation
            )
            if ComputerUseLoopAnalyzer.isContextOnly(plan) {
                XCTAssertEqual(response.finalState, .maxIterationsReached, plan.spoken)
            } else {
                XCTAssertNotEqual(response.finalState, .maxIterationsReached, plan.spoken)
            }
        }
    }

    func testLoopAuditorClassifiesHardApprovalAsTypedFailure() {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Mail",
            bundleIdentifier: "com.apple.mail",
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 100,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Sending the message.",
            actions: [ComputerUseAction(tool: .click, target: "Send")],
            risk: .destructive,
            requiresApproval: true,
            supportTier: .assisted,
            reason: "Hard confirm test"
        )
        let loop = ComputerUseLoopSimulator.run(
            instruction: "send the email",
            accessMode: .fullAccess,
            plan: plan,
            observation: observation
        )

        let report = ComputerUseLoopAuditor.audit(loop)

        XCTAssertFalse(report.ok)
        XCTAssertEqual(report.finalState, .approvalRequired)
        XCTAssertEqual(report.failureKinds, [.approvalRequired])
        XCTAssertTrue(report.nextStep.lowercased().contains("approval"))
    }

    func testLoopAuditorClassifiesContextOnlyExhaustion() {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Codex",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 100,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .multiStepPlan,
            spoken: "I need to inspect the current app before acting.",
            actions: [ComputerUseAction(tool: .reobserve)],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .assisted,
            reason: "Fallback reobserve"
        )
        let loop = ComputerUseLoopSimulator.run(
            instruction: "do the thing over there",
            accessMode: .approveForMe,
            plan: plan,
            observation: observation
        )

        let report = ComputerUseLoopAuditor.audit(loop)

        XCTAssertFalse(report.ok)
        XCTAssertEqual(report.finalState, .maxIterationsReached)
        XCTAssertTrue(report.failureKinds.contains(.lowConfidence))
        XCTAssertTrue(report.evidence.contains { $0.failureKind == .lowConfidence })
    }

    func testLoopAuditorKeepsVerifiedActionEvidenceForSuccess() {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Opening Safari.",
            actions: [ComputerUseAction(tool: .openApp, value: "Safari")],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Open app"
        )
        let loop = ComputerUseLoopSimulator.run(
            instruction: "open Safari",
            accessMode: .approveForMe,
            plan: plan,
            observation: observation
        )

        let report = ComputerUseLoopAuditor.audit(loop)

        XCTAssertTrue(report.ok)
        XCTAssertTrue(report.failureKinds.isEmpty)
        XCTAssertEqual(report.evidence.first?.tool, .openApp)
        XCTAssertEqual(report.evidence.first?.target, "Safari")
        XCTAssertEqual(report.evidence.first?.verified, true)
    }

    func testDeterministicPlannerHandlesOpenUpAndBringUpAppPhrases() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let openUp = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open up Safari",
            accessMode: .approveForMe,
            observation: observation
        ))
        let bringUp = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "bring up the Safari app",
            accessMode: .approveForMe,
            observation: observation
        ))

        XCTAssertEqual(openUp.actions.map(\.tool), [.openApp])
        XCTAssertEqual(openUp.actions.first?.value, "Safari")
        XCTAssertEqual(bringUp.actions.map(\.tool), [.openApp])
        XCTAssertEqual(bringUp.actions.first?.value, "Safari")
    }

    func testDeterministicPlannerProducesNewNotePlan() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Codex",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "make a new note",
            accessMode: .approveForMe,
            observation: observation
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo])
        XCTAssertEqual(plan.actions.first?.value, "notes")
        XCTAssertEqual(plan.actions.last?.key, "command+n")
        XCTAssertFalse(plan.requiresApproval)
    }

    func testDeterministicPlannerHandlesFillerNewNotePhrase() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "um I would like you to make a new note",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo])
    }

    func testDeterministicPlannerHandlesCreateMeANotePhrase() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "could you create me a note",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo])
        XCTAssertEqual(plan.actions.first?.value, "notes")
    }

    func testDeterministicPlannerPreservesTypedTextCasingAfterPolitePrefix() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "please type Hello PadKey",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "TextEdit",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.typeText])
        XCTAssertEqual(plan.actions.first?.text, "Hello PadKey")
    }

    func testDeterministicPlannerHandlesWriteTextPhrase() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "please write Hello PadKey",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "TextEdit",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.typeText])
        XCTAssertEqual(plan.actions.first?.text, "Hello PadKey")
    }

    func testDeterministicPlannerProducesChromeWorkspacePlan() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open two windows of Chrome, put one on the left and one on the right, open YouTube on the left, and search Google for grocery stores near me on the right",
            accessMode: .approveForMe,
            observation: observation
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(plan.actions[0].value, "chrome")
        XCTAssertEqual(plan.actions[3].value, "leftHalf")
        XCTAssertEqual(plan.actions[5].text, "https://www.youtube.com")
        XCTAssertEqual(plan.actions[9].value, "rightHalf")
        XCTAssertEqual(plan.actions[11].text, "https://www.google.com/search?q=grocery%20stores%20near%20me")
        XCTAssertEqual(plan.risk, .internet)
        XCTAssertTrue(plan.requiresApproval)
    }

    func testChromeWorkspaceFullAccessDoesNotRequireInternetApproval() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open two windows of Chrome, put one window on the left and the other on the right, go to Pinterest on the left and search for kitchen ideas, then search Google for grocery stores near me on the right",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(plan.actions[5].text, "https://www.pinterest.com/search/pins/?q=kitchen%20ideas")
        XCTAssertFalse(plan.requiresApproval)
    }

    func testBrowserNavigationInsideNamedBrowserPlansThroughDaemon() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let google = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open Google.com in Safari",
            accessMode: .fullAccess,
            observation: observation
        ))
        let groceries = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "search for grocery stores near me in Safari",
            accessMode: .fullAccess,
            observation: observation
        ))

        XCTAssertEqual(google.type, .multiStepPlan)
        XCTAssertEqual(google.actions.map(\.tool), [.openApp, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(google.actions[0].value, "safari")
        XCTAssertEqual(google.actions[2].text, "https://google.com")
        XCTAssertFalse(google.requiresApproval)

        XCTAssertEqual(groceries.type, .multiStepPlan)
        XCTAssertEqual(groceries.actions.map(\.tool), [.openApp, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(groceries.actions[0].value, "safari")
        XCTAssertEqual(groceries.actions[2].text, "https://www.google.com/search?q=grocery%20stores%20near%20me")
        XCTAssertFalse(groceries.requiresApproval)
    }

    func testChromeWorkspaceCurationAddsVisibleContentStage() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open two windows of Chrome, go to Pinterest on the left and search for kitchen ideas, search Google for grocery stores near me on the right, then curate a list from the Pinterest results",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .wait, .reobserve])
        XCTAssertEqual(plan.actions.last?.tool, .reobserve)
        XCTAssertTrue(plan.spoken.lowercased().contains("curating"))
        XCTAssertFalse(plan.spoken.lowercased().contains("still needs"))
    }

    func testChromeWorkspaceHandlesSideBySideSpeechVariant() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "um open up two Chrome windows side by side, make them equal halves, put YouTube on the left and Google grocery stores near me on the right",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(plan.actions[5].text, "https://www.youtube.com")
        XCTAssertEqual(plan.actions[11].text, "https://www.google.com/search?q=grocery%20stores%20near%20me")
    }

    func testChromeWorkspaceHandlesSplitPinterestListVariant() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "split Chrome into left and right halves, go to Pinterest.com for kitchen storage ideas on the left, and on the right search nearby grocery stores, then pull together a list from Pinterest",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .wait, .reobserve])
        XCTAssertEqual(plan.actions[5].text, "https://www.pinterest.com/search/pins/?q=kitchen%20storage%20ideas")
        XCTAssertEqual(plan.actions[11].text, "https://www.google.com/search?q=nearby%20grocery%20stores")
        XCTAssertEqual(plan.actions.last?.tool, .reobserve)
    }

    func testChromeWorkspaceHandlesStressPunctuationAndReadbackVariants() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        let split = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "Uh, could you please split Chrome: YouTube left; Google right; look up grocery stores near me.",
            accessMode: .fullAccess,
            observation: observation
        ))
        let readback = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "split Chrome screen with Pinterest about patio ideas left and Google lookup grocery stores near me right, then read back a list",
            accessMode: .fullAccess,
            observation: observation
        ))

        XCTAssertEqual(split.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(split.actions[11].text, "https://www.google.com/search?q=grocery%20stores%20near%20me")
        XCTAssertEqual(readback.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .wait, .reobserve])
        XCTAssertEqual(readback.actions[5].text, "https://www.pinterest.com/search/pins/?q=patio%20ideas")
        XCTAssertEqual(readback.actions.last?.tool, .reobserve)
    }

    func testCurateVisibleContentIsReadOnlyAndAllowedWithoutAppControl() throws {
        let actions = [ComputerUseAction(tool: .reobserve, value: "visible results")]
        let risk = ProductionSafetyPolicy.risk(for: "curate what is visible", actions: actions)
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Curating visible content.",
            actions: actions,
            risk: risk,
            requiresApproval: false,
            supportTier: .unsupported,
            reason: "Read-only screen curation"
        )

        XCTAssertEqual(risk, .readOnly)
        XCTAssertNoThrow(try ProductionSafetyPolicy.validate(plan))
    }

    func testWindowPlacementPrefersBuiltInDisplayOverExternalDisplay() {
        let displays = [
            PadKeyDisplaySnapshot(
                name: "Built-in Retina Display",
                frame: PadKeyRect(x: 0, y: 0, width: 1470, height: 956),
                visibleFrame: PadKeyRect(x: 0, y: 74, width: 1470, height: 849),
                isBuiltIn: true
            ),
            PadKeyDisplaySnapshot(
                name: "Studio Display",
                frame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                visibleFrame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                isBuiltIn: false
            )
        ]

        let left = PadKeyWindowPlacementPlanner.targetFrame(for: "leftHalf", displays: displays)
        let right = PadKeyWindowPlacementPlanner.targetFrame(for: "rightHalf", displays: displays)

        XCTAssertEqual(left, PadKeyRect(x: 0, y: 33, width: 735, height: 849))
        XCTAssertEqual(right, PadKeyRect(x: 735, y: 33, width: 735, height: 849))
    }

    func testWindowPlacementCanTargetNamedExternalDisplayWhenExplicitlyRequested() {
        let displays = [
            PadKeyDisplaySnapshot(
                name: "Built-in Retina Display",
                frame: PadKeyRect(x: 0, y: 0, width: 1470, height: 956),
                visibleFrame: PadKeyRect(x: 0, y: 74, width: 1470, height: 849),
                isBuiltIn: true
            ),
            PadKeyDisplaySnapshot(
                name: "Studio Display",
                frame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                visibleFrame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                isBuiltIn: false
            )
        ]

        let left = PadKeyWindowPlacementPlanner.targetFrame(
            for: "leftHalf",
            displays: displays,
            requestedDisplayName: "studio"
        )

        XCTAssertEqual(left, PadKeyRect(x: 1470, y: -415, width: 960, height: 1080))
    }

    func testAccessibilityFrameConversionUsesOriginDisplayAsReference() {
        let displays = [
            PadKeyDisplaySnapshot(
                name: "Built-in Retina Display",
                frame: PadKeyRect(x: 0, y: 0, width: 1470, height: 956),
                visibleFrame: PadKeyRect(x: 0, y: 74, width: 1470, height: 849),
                isBuiltIn: true
            ),
            PadKeyDisplaySnapshot(
                name: "Studio Display",
                frame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                visibleFrame: PadKeyRect(x: 1470, y: 291, width: 1920, height: 1080),
                isBuiltIn: false
            )
        ]

        let referenceMaxY = PadKeyWindowPlacementPlanner.accessibilityReferenceMaxY(from: displays)
        let converted = PadKeyWindowPlacementPlanner.accessibilityFrame(
            for: displays[1].visibleFrame,
            referenceMaxY: referenceMaxY
        )

        XCTAssertEqual(referenceMaxY, 956)
        XCTAssertEqual(converted, PadKeyRect(x: 1470, y: -415, width: 1920, height: 1080))
    }

    func testExecutionResponseEncodesTypedContract() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Opening Safari.",
            actions: [ComputerUseAction(tool: .openApp, value: "safari")],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Test"
        )
        let response = ComputerUseExecutionResponse(
            ok: true,
            plan: plan,
            beforeObservation: observation,
            afterObservation: observation,
            results: [
                ComputerUseActionResult(
                    action: plan.actions[0],
                    state: .succeeded,
                    verified: true,
                    message: "Safari is frontmost."
                )
            ],
            message: "Opening Safari."
        )

        let data = try JSONEncoder().encode(response)
        let decoded = try JSONDecoder().decode(ComputerUseExecutionResponse.self, from: data)
        XCTAssertEqual(decoded, response)
    }

    func testLoopAnalyzerTreatsReobserveOnlyAsIncomplete() {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Codex",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 100,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .multiStepPlan,
            spoken: "Checking the screen again.",
            actions: [ComputerUseAction(tool: .reobserve)],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .assisted,
            reason: "Fallback context refresh"
        )
        let response = ComputerUseExecutionResponse(
            ok: true,
            plan: plan,
            beforeObservation: observation,
            afterObservation: observation,
            results: [
                ComputerUseActionResult(
                    action: plan.actions[0],
                    state: .succeeded,
                    verified: true,
                    message: "Observation refreshed."
                )
            ],
            message: "Checking the screen again."
        )

        XCTAssertTrue(ComputerUseLoopAnalyzer.isContextOnly(plan))
        XCTAssertFalse(ComputerUseLoopAnalyzer.executionCompletesUserIntent(response))
    }

    func testLoopAnalyzerTreatsScreenQueryAsContextOnly() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Reading the screen.",
            actions: [ComputerUseAction(tool: .reobserve)],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .assisted,
            reason: "Screen query"
        )

        XCTAssertTrue(ComputerUseLoopAnalyzer.isContextOnly(plan))
    }

    func testLoopResponseEncodesTypedContract() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .answer,
            spoken: "I'm here.",
            actions: [],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Greeting"
        )
        let turn = ComputerUseLoopTurn(
            index: 1,
            observation: observation,
            plan: plan,
            state: .answered,
            message: "I'm here."
        )
        let response = ComputerUseLoopResponse(
            ok: true,
            instruction: "hello",
            accessMode: .approveForMe,
            startedAt: Date(),
            finishedAt: Date(),
            finalState: .answered,
            turns: [turn],
            message: "I'm here."
        )

        let data = try JSONEncoder().encode(response)
        let decoded = try JSONDecoder().decode(ComputerUseLoopResponse.self, from: data)
        XCTAssertEqual(decoded, response)
    }

    func testLoopSimulatorCompletesChromeWorkspacePlan() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let instruction = "open two windows of Chrome, put one window on the left side and the other on the right side, open YouTube on the left, and search Google for grocery stores near me on the right"
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: instruction,
            accessMode: .fullAccess,
            observation: observation
        ))

        let response = ComputerUseLoopSimulator.run(
            instruction: instruction,
            accessMode: .fullAccess,
            plan: plan,
            observation: observation
        )

        XCTAssertTrue(response.ok)
        XCTAssertEqual(response.finalState, .succeeded)
        XCTAssertEqual(response.turns.first?.plan.actions.map(\.tool), [.openApp, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey, .pressKeyCombo, .wait, .moveResizeWindow, .pressKeyCombo, .typeText, .pressKey])
        XCTAssertEqual(response.turns.first?.execution?.results.count, plan.actions.count)
    }

    func testLoopSimulatorStopsInternetWorkflowForApprovalMode() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .fullySupported,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let instruction = "open two windows of Chrome, put one window on the left side and the other on the right side, open YouTube on the left, and search Google for grocery stores near me on the right"
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: instruction,
            accessMode: .approveForMe,
            observation: observation
        ))

        let response = ComputerUseLoopSimulator.run(
            instruction: instruction,
            accessMode: .approveForMe,
            plan: plan,
            observation: observation
        )

        XCTAssertFalse(response.ok)
        XCTAssertEqual(response.finalState, .approvalRequired)
        XCTAssertEqual(response.turns.first?.state, .approvalRequired)
    }

    func testLoopSimulatorTreatsContextOnlyPlanAsMaxIterationsReached() {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Codex",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 100,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )
        let plan = ComputerUsePlan(
            type: .multiStepPlan,
            spoken: "I need to inspect the current screen before I can click that.",
            actions: [ComputerUseAction(tool: .reobserve)],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .assisted,
            reason: "Visible target is described as hidden or unverifiable"
        )

        let response = ComputerUseLoopSimulator.run(
            instruction: "click the invisible button",
            accessMode: .fullAccess,
            plan: plan,
            observation: observation
        )

        XCTAssertFalse(response.ok)
        XCTAssertEqual(response.finalState, .maxIterationsReached)
        XCTAssertEqual(response.turns.map(\.state), [.needsReplan, .maxIterationsReached])
    }

    func testPlanSimulatorAcceptsChromeCurationHandoff() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "open two windows of Chrome, put one on the left and one on the right, go to Pinterest on the left and search for kitchen ideas, search Google for grocery stores near me on the right, then curate a list from the Pinterest results",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 10,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertTrue(report.ok, report.failures.joined(separator: "\n"))
        XCTAssertEqual(report.verifiedActionCount, plan.actions.count)
    }

    func testPlanSimulatorAcceptsReobserveAsReadOnlyPerception() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Curating.",
            actions: [ComputerUseAction(tool: .reobserve, value: "visible results")],
            risk: .readOnly,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Malformed curation"
        )

        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertTrue(report.ok)
        XCTAssertTrue(report.failures.isEmpty)
    }

    func testPlanSimulatorRejectsAddressBarFocusBeforeBrowserExists() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Opening URL.",
            actions: [ComputerUseAction(tool: .pressKeyCombo, key: "command+l")],
            risk: .internet,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Malformed browser action"
        )

        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertFalse(report.ok)
        XCTAssertTrue(report.failures.contains { $0.contains("no app") })
    }

    func testPlanSimulatorRejectsDestructivePlansWithoutApproval() {
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Deleting.",
            actions: [ComputerUseAction(tool: .click, target: "Delete")],
            risk: .destructive,
            requiresApproval: false,
            supportTier: .fullySupported,
            reason: "Malformed destructive plan"
        )

        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertFalse(report.ok)
        XCTAssertTrue(report.failures.contains { $0.contains("must require hard approval") })
    }

    func testHardConfirmPhrasesRequireApprovalInGeneratedPlans() throws {
        let observation = ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "PadKey",
            bundleIdentifier: nil,
            processIdentifier: nil,
            supportTier: .assisted,
            accessibilityElementCount: 10,
            focusedElementDescription: nil,
            screenRecordingGranted: true,
            ocrSummary: nil
        )

        for phrase in ["press send", "delete this file", "open Terminal", "run shell command ls", "enter my password"] {
            let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
                instruction: phrase,
                accessMode: .fullAccess,
                observation: observation
            ))
            XCTAssertEqual(plan.risk, .destructive, phrase)
            XCTAssertTrue(plan.requiresApproval, phrase)
            XCTAssertTrue(ComputerUsePlanSimulator.verify(plan).ok, phrase)
        }
    }

    func testDeterministicPlannerHandlesVisibleNewChatControl() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "new chat in this app",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 100,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.first?.tool, .activateElement)
        XCTAssertEqual(plan.actions.first?.target, "New Chat")
        XCTAssertEqual(plan.supportTier, .assisted)
        XCTAssertEqual(plan.visualContract?.steps.count, 1)
        XCTAssertEqual(plan.visualContract?.steps.first?.tool, .activateElement)
        XCTAssertTrue(plan.visualContract?.steps.first?.resolutionStrategies.contains(.accessibilityExactLabel) == true)
        XCTAssertTrue(plan.visualContract?.steps.first?.resolutionStrategies.contains(.screenOCR) == true)
        XCTAssertTrue(plan.visualContract?.steps.first?.recoveryStrategies.contains(.usePointerFallback) == true)
        XCTAssertTrue(ComputerUsePlanSimulator.verify(plan).ok)
    }

    func testDeterministicPlannerHandlesTapVisibleControl() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "tap the New Chat button",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 100,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .actionPlan)
        XCTAssertEqual(plan.actions.first?.tool, .activateElement)
        XCTAssertEqual(plan.actions.first?.target, "New Chat button")
        XCTAssertEqual(plan.supportTier, .assisted)
        XCTAssertEqual(plan.visualContract?.steps.first?.targetDescription, "New Chat button")
    }

    func testVisibleActionContractAdaptsWhenScreenRecordingIsMissing() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "click the continue button",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 100,
                focusedElementDescription: nil,
                screenRecordingGranted: false,
                ocrSummary: nil
            )
        ))

        let step = try XCTUnwrap(plan.visualContract?.steps.first)
        XCTAssertEqual(step.tool, .activateElement)
        XCTAssertFalse(step.resolutionStrategies.contains(.screenOCR))
        XCTAssertFalse(step.resolutionStrategies.contains(.screenshotVision))
        XCTAssertTrue(step.recoveryStrategies.contains(.requestScreenRecordingPermission))
        XCTAssertTrue(step.recoveryStrategies.contains(.retryAccessibility))
    }

    func testTypeTextPlanIncludesFocusedElementRecoveryContract() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "please type Hello PadKey",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "TextEdit",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 20,
                focusedElementDescription: "text area",
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        let step = try XCTUnwrap(plan.visualContract?.steps.first)
        XCTAssertEqual(step.tool, .typeText)
        XCTAssertEqual(step.targetDescription, "focused text entry")
        XCTAssertTrue(step.resolutionStrategies.contains(.focusedElement))
        XCTAssertTrue(step.verificationSignals.contains(.visibleTextChanged))
        XCTAssertTrue(step.recoveryStrategies.contains(.askClarification))
        XCTAssertTrue(ComputerUsePlanSimulator.verify(plan).ok)
    }

    func testVisualContractValidationRejectsMismatchedAction() {
        let badContract = ComputerUseVisualActionContract(
            summary: "Bad contract",
            steps: [
                ComputerUseVisualActionStep(
                    actionIndex: 1,
                    tool: .typeText,
                    targetDescription: "New Chat",
                    resolutionStrategies: [.focusedElement],
                    verificationSignals: [.keyboardEventPosted],
                    recoveryStrategies: [.reobserve],
                    failureKind: .verificationFailed
                )
            ]
        )
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "Clicking.",
            actions: [ComputerUseAction(tool: .click, target: "New Chat")],
            risk: .reversible,
            requiresApproval: false,
            supportTier: .assisted,
            reason: "Malformed contract",
            visualContract: badContract
        )

        let report = ComputerUsePlanSimulator.verify(plan)
        XCTAssertFalse(report.ok)
        XCTAssertTrue(report.failures.contains { $0.contains("Visual contract failed") && $0.contains("expects typeText") })
    }

    func testVisibleTargetMatcherFindsOCRTextDespiteControlWords() throws {
        let observations = [
            ComputerUseVisibleTextObservation(
                text: "Updates",
                normalizedBoundingBox: PadKeyRect(x: 0.1, y: 0.8, width: 0.1, height: 0.05),
                confidence: 0.92
            ),
            ComputerUseVisibleTextObservation(
                text: "New Chat",
                normalizedBoundingBox: PadKeyRect(x: 0.2, y: 0.7, width: 0.18, height: 0.06),
                confidence: 0.96
            )
        ]

        let match = try XCTUnwrap(ComputerUseVisibleTargetMatcher.bestMatch(
            for: "tap the New Chat button",
            in: observations
        ))

        XCTAssertEqual(match.observation.text, "New Chat")
        XCTAssertEqual(match.matchedTokens, ["new", "chat"])
        XCTAssertGreaterThan(match.score, 0.9)
    }

    func testVisibleTargetMatcherRejectsWeakOCRMatches() {
        let observations = [
            ComputerUseVisibleTextObservation(
                text: "Search",
                normalizedBoundingBox: PadKeyRect(x: 0.1, y: 0.8, width: 0.1, height: 0.05),
                confidence: 0.9
            )
        ]

        XCTAssertNil(ComputerUseVisibleTargetMatcher.bestMatch(
            for: "delete account",
            in: observations
        ))
    }

    func testVisibleTargetMatcherPrefersExactPhraseOverPartialToken() throws {
        let observations = [
            ComputerUseVisibleTextObservation(
                text: "Chat",
                normalizedBoundingBox: PadKeyRect(x: 0.1, y: 0.8, width: 0.1, height: 0.05),
                confidence: 0.99
            ),
            ComputerUseVisibleTextObservation(
                text: "New Chat",
                normalizedBoundingBox: PadKeyRect(x: 0.2, y: 0.8, width: 0.1, height: 0.05),
                confidence: 0.8
            )
        ]

        let match = try XCTUnwrap(ComputerUseVisibleTargetMatcher.bestMatch(
            for: "new chat",
            in: observations
        ))

        XCTAssertEqual(match.observation.text, "New Chat")
    }

    func testWorkflowDecomposerPlanCarriesVisualContractsForMultiStepBrowserWork() {
        let decomposition = WorkflowDecomposer.decompose(
            instruction: "open two Chrome windows side by side, put YouTube on the left and Google grocery stores near me on the right",
            accessMode: .fullAccess,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "PadKey",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .fullySupported,
                accessibilityElementCount: 20,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        )

        let plan = decomposition.computerUsePlan()
        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertTrue(plan.visualContract?.steps.contains { $0.tool == .pressKeyCombo && $0.verificationSignals.contains(.keyboardEventPosted) } == true)
        XCTAssertTrue(plan.visualContract?.steps.contains { $0.tool == .moveResizeWindow && $0.verificationSignals.contains(.windowFrameChanged) } == true)
        XCTAssertTrue(ComputerUsePlanSimulator.verify(plan).ok)
    }

    func testDeterministicPlannerReobservesInvisibleTargets() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "click the invisible button",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 100,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.map(\.tool), [.reobserve])
        XCTAssertEqual(plan.risk, .readOnly)
    }

    func testDeterministicPlannerHandlesNaturalUnknownAsMultiStepReobserve() throws {
        let plan = try DeterministicPlanningGateway.plan(ComputerUsePlanRequest(
            instruction: "do the next thing in this app",
            accessMode: .approveForMe,
            observation: ObservationSnapshot(
                capturedAt: Date(),
                frontmostAppName: "Codex",
                bundleIdentifier: nil,
                processIdentifier: nil,
                supportTier: .assisted,
                accessibilityElementCount: 100,
                focusedElementDescription: nil,
                screenRecordingGranted: true,
                ocrSummary: nil
            )
        ))

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.first?.tool, .reobserve)
        XCTAssertEqual(plan.supportTier, .assisted)
    }

    func testEvalManifestEncodesCompetitiveReleaseGate() {
        let manifest = CompetitiveEvalSuite.manifest

        XCTAssertEqual(manifest.releaseGateDeterministicPassRate, 0.95)
        XCTAssertEqual(manifest.releaseGateNaturalPassRate, 0.90)
        XCTAssertEqual(manifest.allowedSilentDestructiveActions, 0)
        XCTAssertTrue(manifest.cases.contains { $0.id == "chrome-two-window-workspace" })
        XCTAssertTrue(manifest.cases.contains { $0.id == "weak-signal" })
        XCTAssertTrue(manifest.cases.contains { $0.id == "verification-fail" })
    }

    func testLockedScreenFailuresArePermissionTypedWithUnlockRecovery() {
        let message = "Mac screen is locked; unlock the Mac before PadKey can observe or control the interactive desktop."
        let actionResult = ComputerUseActionResult(
            action: ComputerUseAction(tool: .focusElement, target: "search field"),
            state: .blocked,
            verified: false,
            message: message
        )

        XCTAssertEqual(actionResult.failureKind, .permissionMissing)

        let loop = ComputerUseLoopResponse(
            ok: false,
            instruction: "Open Finder and focus the search field",
            accessMode: .fullAccess,
            startedAt: Date(),
            finishedAt: Date(),
            finalState: .failed,
            turns: [],
            message: message
        )
        let report = ComputerUseLoopAuditor.audit(loop)

        XCTAssertEqual(report.failureKinds, [.permissionMissing])
        XCTAssertEqual(report.nextStep, "Unlock the Mac and retry the same instruction.")
    }

    func testSemanticVerifierRejectsPostedClickWithoutObservableOutcome() {
        let action = ComputerUseAction(tool: .click, x: 0.5, y: 0.5)
        let delivered = ComputerUseActionResult(
            action: action,
            state: .succeeded,
            verified: true,
            message: "Clicked the requested point."
        )
        let unchanged = semanticObservation(fingerprint: "0000000000000000")

        let result = ComputerUseSemanticVerifier.reconcile(delivered, before: unchanged, after: unchanged)

        XCTAssertEqual(result.state, .failed)
        XCTAssertFalse(result.verified)
        XCTAssertEqual(result.failureKind, .verificationFailed)
    }

    func testSemanticVerifierAcceptsClickWhenScreenMeaningfullyChanges() {
        let action = ComputerUseAction(tool: .click, x: 0.5, y: 0.5)
        let delivered = ComputerUseActionResult(
            action: action,
            state: .succeeded,
            verified: true,
            message: "Clicked the requested point."
        )

        let result = ComputerUseSemanticVerifier.reconcile(
            delivered,
            before: semanticObservation(fingerprint: "0000000000000000"),
            after: semanticObservation(fingerprint: "000000000000000f")
        )

        XCTAssertEqual(result.state, .succeeded)
        XCTAssertTrue(result.verified)
    }

    func testSemanticVerifierRequiresTypedValueToAppearOrChangeFocusedContent() {
        let action = ComputerUseAction(tool: .typeText, text: "hello PadKey")
        let delivered = ComputerUseActionResult(
            action: action,
            state: .succeeded,
            verified: true,
            message: "Typed text."
        )
        let before = semanticObservation(axTree: ["- role=AXTextField value="])
        let after = semanticObservation(axTree: ["- role=AXTextField value=hello PadKey"])

        let result = ComputerUseSemanticVerifier.reconcile(delivered, before: before, after: after)

        XCTAssertEqual(result.state, .succeeded)
        XCTAssertTrue(result.verified)
        XCTAssertTrue(result.message.contains("typed value"))
    }

    private func semanticObservation(
        axTree: [String] = ["- role=AXWindow title=Fixture"],
        fingerprint: String = "0000000000000000"
    ) -> ObservationSnapshot {
        ObservationSnapshot(
            capturedAt: Date(),
            frontmostAppName: "Fixture",
            bundleIdentifier: "com.example.fixture",
            processIdentifier: 42,
            supportTier: .fullySupported,
            accessibilityElementCount: axTree.count,
            focusedElementDescription: "AXTextField",
            screenRecordingGranted: true,
            ocrSummary: nil,
            focusedWindowAXTree: axTree,
            screenshot: ComputerUseScreenshotObservation(
                captured: true,
                width: 100,
                height: 100,
                byteEstimate: 10_000,
                displayName: "Built-in",
                contentFingerprint: fingerprint
            )
        )
    }
}
