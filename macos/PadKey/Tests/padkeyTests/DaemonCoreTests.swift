import XCTest
@testable import PadKeyDaemonCore

final class DaemonCoreTests: XCTestCase {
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

    func testDeterministicPlannerHandlesNaturalUnknownAsMultiStepReobserve() throws {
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

        XCTAssertEqual(plan.type, .multiStepPlan)
        XCTAssertEqual(plan.actions.first?.tool, .reobserve)
        XCTAssertEqual(plan.supportTier, .assisted)
    }

    func testEvalManifestEncodesCompetitiveReleaseGate() {
        let manifest = CompetitiveEvalSuite.manifest

        XCTAssertEqual(manifest.releaseGateDeterministicPassRate, 0.95)
        XCTAssertEqual(manifest.releaseGateNaturalPassRate, 0.90)
        XCTAssertEqual(manifest.allowedSilentDestructiveActions, 0)
        XCTAssertTrue(manifest.cases.contains { $0.id == "weak-signal" })
        XCTAssertTrue(manifest.cases.contains { $0.id == "verification-fail" })
    }
}
