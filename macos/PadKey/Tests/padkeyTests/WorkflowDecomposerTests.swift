import XCTest
@testable import PadKeyDaemonCore

final class WorkflowDecomposerTests: XCTestCase {
    func testSplitBrowserWorkspaceProducesMilestonesAndVerifierCriteria() {
        let decomposition = WorkflowDecomposer.decompose(
            instruction: "open two Chrome windows side by side, put YouTube on the left, search Google for grocery stores near me on the right, then curate a list",
            accessMode: .fullAccess,
            preferredBrowser: "Google Chrome"
        )

        XCTAssertEqual(decomposition.planType, .multiStepPlan)
        XCTAssertEqual(decomposition.overallRisk, .internet)
        XCTAssertFalse(decomposition.requiresApproval)
        XCTAssertTrue(decomposition.ambiguities.isEmpty)
        XCTAssertEqual(decomposition.milestones.map(\.kind), [
            .openApplication,
            .createWindow,
            .arrangeWindow,
            .browserNavigation,
            .createWindow,
            .arrangeWindow,
            .browserSearch,
            .observeAndVerify
        ])
        XCTAssertEqual(decomposition.plannerActions.map(\.tool), [
            .openApp,
            .pressKeyCombo,
            .wait,
            .moveResizeWindow,
            .pressKeyCombo,
            .typeText,
            .pressKey,
            .pressKeyCombo,
            .wait,
            .moveResizeWindow,
            .pressKeyCombo,
            .typeText,
            .pressKey,
            .wait,
            .reobserve
        ])
        XCTAssertTrue(decomposition.milestones.allSatisfy { !$0.verificationCriteria.isEmpty })
        XCTAssertTrue(decomposition.plannerActions.compactMap { $0.value ?? $0.text }.contains { $0.contains("grocery%20stores%20near%20me") })
    }

    func testNaturalNoteWorkflowSupportsContentEntry() {
        let decomposition = WorkflowDecomposer.decompose(
            instruction: "um create me a note saying buy coffee tomorrow",
            accessMode: .fullAccess
        )

        XCTAssertEqual(decomposition.planType, .multiStepPlan)
        XCTAssertEqual(decomposition.milestones.map(\.kind), [.openApplication, .noteCreation, .contentEntry])
        XCTAssertEqual(decomposition.plannerActions.map(\.tool), [.openApp, .pressKeyCombo, .typeText])
        XCTAssertEqual(decomposition.plannerActions.last?.text, "buy coffee tomorrow")
        XCTAssertEqual(decomposition.overallRisk, .externalWrite)
        XCTAssertFalse(decomposition.requiresApproval)
    }

    func testDestructiveWorkflowKeepsHardApprovalMarker() {
        let decomposition = WorkflowDecomposer.decompose(
            instruction: "put Terminal on the left and Notes on the right",
            accessMode: .fullAccess
        )

        XCTAssertEqual(decomposition.planType, .multiStepPlan)
        XCTAssertEqual(decomposition.overallRisk, .destructive)
        XCTAssertTrue(decomposition.requiresApproval)
        XCTAssertTrue(decomposition.approvalMarkers.contains { $0.hardGate && $0.requiresApproval })
        XCTAssertTrue(decomposition.milestones.contains { $0.targetApplication == "Terminal" && $0.requiresApproval })
    }

    func testTerminalShellWorkflowKeepsCommandSeparateFromAppName() {
        let decomposition = WorkflowDecomposer.decompose(
            instruction: "open Terminal and run ls",
            accessMode: .fullAccess
        )

        XCTAssertEqual(decomposition.planType, .multiStepPlan)
        XCTAssertEqual(decomposition.overallRisk, .destructive)
        XCTAssertTrue(decomposition.requiresApproval)
        XCTAssertEqual(decomposition.milestones.map(\.kind), [.openApplication, .contentEntry])
        XCTAssertEqual(decomposition.plannerActions.map(\.tool), [.openApp, .typeText, .pressKey])
        XCTAssertEqual(decomposition.plannerActions[0].value, "terminal")
        XCTAssertEqual(decomposition.plannerActions[1].text, "ls")
        XCTAssertEqual(decomposition.plannerActions[2].key, "return")
        XCTAssertFalse(decomposition.plannerActions.contains { $0.value == "terminal and run ls" })
    }
}
