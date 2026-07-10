import AppKit
import PadKeyDaemonCore
import XCTest
@testable import padkey

final class MacCommandTests: XCTestCase {
    func testDeterministicCommandParsing() {
        XCTAssertEqual(
            MacCommandParser.parse("Make a note about the BLE test"),
            .makeNote("about the BLE test")
        )
        XCTAssertEqual(MacCommandParser.parse("Make new note"), .newNote)
        XCTAssertEqual(MacCommandParser.parse("Create a new note"), .newNote)
        XCTAssertEqual(MacCommandParser.parse("Open FaceTime"), .openFaceTime)
        XCTAssertEqual(MacCommandParser.parse("Hello"), .conversation("Hello"))
        XCTAssertEqual(MacCommandParser.parse("What can you do"), .conversation("What can you do"))
        XCTAssertEqual(
            MacCommandParser.parse("Call Chukwudi on FaceTime"),
            .faceTimeContact("Chukwudi")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Fill the name field with Chukwudi"),
            .genericUI(.fill(target: "name field", value: "Chukwudi"))
        )
        XCTAssertEqual(
            MacCommandParser.parse("Type hello into the message field"),
            .genericUI(.fill(target: "message field", value: "hello"))
        )
        XCTAssertEqual(
            MacCommandParser.parse("Click the continue button"),
            .genericUI(.click(target: "continue button"))
        )
        XCTAssertEqual(
            MacCommandParser.parse("Find the second option in whatever app is open and choose it"),
            .computerControl("Find the second option in whatever app is open and choose it")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Choose the second option in this app"),
            .computerControl("Choose the second option in this app")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Do the next engineering step in this app"),
            .computerControl("Do the next engineering step in this app")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Implement that"),
            .computerControl("Implement that")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Tell me about local speech recognition"),
            .conversation("local speech recognition")
        )
        XCTAssertEqual(
            MacCommandParser.parse("PadKey what should I test next"),
            .conversation("what should I test next")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Make a diagram of the PadKey voice pipeline"),
            .diagram("the PadKey voice pipeline")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Open two windows of Chrome and put one on the left and one on the right"),
            .computerControl("Open two windows of Chrome and put one on the left and one on the right")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Open Google.com in Safari"),
            .computerControl("Open Google.com in Safari")
        )
        XCTAssertEqual(
            MacCommandParser.parse("Search for grocery stores near me in Safari"),
            .computerControl("Search for grocery stores near me in Safari")
        )
    }

    func testOrdinaryDictationIsNotIntercepted() {
        XCTAssertFalse(MacCommandParser.looksLikeVoiceCommand("This is an ordinary paragraph for my document."))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Open Notes"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Hello"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Make new note"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Open Safari"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Open app Safari"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Scroll down"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Paste that"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Confirm"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Find the second option in whatever app is open and choose it"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("New chat in this app"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Choose the second option in this app"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Tell me about accents and punctuation"))
        XCTAssertTrue(MacCommandParser.looksLikeVoiceCommand("Make a diagram of PadKey voice control"))
    }

    func testHoldToTalkDirectCommandParsing() {
        XCTAssertEqual(MacCommandParser.parse("Open app Safari"), .computerControl("Open app Safari"))
        XCTAssertEqual(MacCommandParser.parse("Can you open Safari"), .computerControl("open Safari"))
        XCTAssertEqual(MacCommandParser.parse("Please launch Safari"), .openApplication("Safari"))
        XCTAssertEqual(MacCommandParser.parse("Launch Chrome"), .openApplication("Chrome"))
        XCTAssertEqual(MacCommandParser.parse("Switch to Google Chrome"), .openApplication("Google Chrome"))
        XCTAssertEqual(MacCommandParser.parse("Open the app FaceTime"), .openFaceTime)
        XCTAssertEqual(MacCommandParser.parse("Copy that"), .copy)
        XCTAssertEqual(MacCommandParser.parse("Paste that"), .paste)
        XCTAssertEqual(MacCommandParser.parse("Scroll down"), .scroll(direction: "down"))
        XCTAssertEqual(MacCommandParser.parse("Go back"), .goBack)
        XCTAssertEqual(MacCommandParser.parse("Close window"), .closeWindow)
    }

    func testVoiceRoutingTreatsNoTargetSpeechAsAgentInput() {
        XCTAssertEqual(
            VoiceRoutingPolicy.route(
                transcript: "hello",
                commandModeEnabled: true,
                hasFocusedTextTarget: false
            ).destination,
            .agent
        )
        XCTAssertEqual(
            VoiceRoutingPolicy.route(
                transcript: "Can you open Safari",
                commandModeEnabled: true,
                hasFocusedTextTarget: true
            ).destination,
            .agent
        )
        XCTAssertEqual(
            VoiceRoutingPolicy.route(
                transcript: "The current build still needs a cleaner explanation.",
                commandModeEnabled: true,
                hasFocusedTextTarget: true
            ).destination,
            .dictation
        )
        XCTAssertEqual(
            VoiceRoutingPolicy.route(
                transcript: "The current build still needs a cleaner explanation.",
                commandModeEnabled: true,
                hasFocusedTextTarget: false
            ).destination,
            .agent
        )
        XCTAssertEqual(
            VoiceRoutingPolicy.route(
                transcript: "Open Safari",
                commandModeEnabled: false,
                hasFocusedTextTarget: false
            ).destination,
            .dictation
        )
    }

    func testSafetyPolicyRequiresConfirmationForConsequentialActions() {
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(command: "press send", target: "Send button"))
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(command: "submit the form", target: "Continue"))
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(command: "call Chukwudi", target: "FaceTime"))
        XCTAssertFalse(MacActionSafetyPolicy.requiresConfirmation(command: "click continue", target: "Continue button"))
        XCTAssertFalse(MacActionSafetyPolicy.requiresConfirmation(command: "fill the search field", target: "Search"))
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(
            command: "fill the search field",
            target: "Search",
            mode: .askForApproval,
            scope: .externalApp
        ))
        XCTAssertFalse(MacActionSafetyPolicy.requiresConfirmation(
            command: "fill the search field",
            target: "Search",
            mode: .fullAccess,
            scope: .externalApp
        ))
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(
            command: "delete the file",
            target: "Trash",
            mode: .fullAccess,
            scope: .externalWrite
        ))
        XCTAssertTrue(MacActionSafetyPolicy.requiresConfirmation(
            command: "search the web for assistive speech devices",
            target: "Browser search",
            mode: .askForApproval,
            scope: .internet
        ))
    }

    func testDaemonApprovalLoopMapsToConfirmableMacResponse() {
        let observation = ObservationSnapshot(
            capturedAt: Date(timeIntervalSinceReferenceDate: 0),
            frontmostAppName: "Safari",
            bundleIdentifier: "com.apple.Safari",
            processIdentifier: 42,
            supportTier: .fullySupported,
            accessibilityElementCount: 12,
            focusedElementDescription: "Search field",
            screenRecordingGranted: true,
            ocrSummary: "Send"
        )
        let plan = ComputerUsePlan(
            type: .actionPlan,
            spoken: "I can press Send, but I need approval first.",
            actions: [ComputerUseAction(tool: .click, target: "Send")],
            risk: .communication,
            requiresApproval: true,
            supportTier: .fullySupported,
            reason: "Sending is hard-confirmed."
        )
        let turn = ComputerUseLoopTurn(
            index: 1,
            observation: observation,
            plan: plan,
            state: .approvalRequired,
            message: "Approval is required before PadKey can run this communication plan."
        )
        let loop = ComputerUseLoopResponse(
            ok: false,
            instruction: "press send",
            accessMode: .fullAccess,
            startedAt: Date(timeIntervalSinceReferenceDate: 0),
            finishedAt: Date(timeIntervalSinceReferenceDate: 1),
            finalState: .approvalRequired,
            turns: [turn],
            message: "Approval is required before PadKey can run this communication plan."
        )
        let audited = ComputerUseAuditedLoopResponse(
            loop: loop,
            report: ComputerUseCompletionReport(
                instruction: "press send",
                ok: false,
                finalState: .approvalRequired,
                supportTier: .fullySupported,
                failureKinds: [.approvalRequired],
                evidence: [],
                nextStep: "Ask the user to approve or cancel."
            )
        )

        let response = PadKeyDaemonCommandMapper.response(from: audited, confirmationId: "confirm-1")

        XCTAssertFalse(response.ok)
        XCTAssertEqual(response.intent, "daemon_approvalRequired")
        XCTAssertTrue(response.confirmationRequired)
        XCTAssertEqual(response.confirmationId, "confirm-1")
        XCTAssertEqual(response.frontmostApp, "Safari")
        XCTAssertEqual(response.selectedTarget, "Send")
        XCTAssertEqual(response.clarification, "Confirm if you want PadKey to continue.")
    }

    func testAccessibilityMatcherPrioritizesExactAccessibleLabel() {
        let nodes = [
            node(id: "node_1", role: "AXTextField", label: "Message field"),
            node(id: "node_2", role: "AXSearchField", label: "Search field"),
            node(id: "node_3", role: "AXButton", label: "Search")
        ]
        let matches = AccessibilityMatcher.matches(
            nodes: nodes,
            query: "search field",
            preferredRoles: ["AXTextField", "AXSearchField"]
        )
        XCTAssertEqual(matches.first?.id, "node_2")
    }

    func testPlannerRejectsInventedNodeAndUnsafeTool() throws {
        let validNode = node(id: "node_12", role: "AXTextField", label: "Search")
        let invented = """
        {"type":"ui_action","spoken":"Typing.","actions":[{"tool":"set_element_value","args":{"nodeId":"node_99","text":"hello"}}]}
        """
        XCTAssertThrowsError(try AppActionPlanner.decodeAndValidate(invented, validNodes: [validNode]))

        let unsafe = """
        {"type":"ui_action","spoken":"Running.","actions":[{"tool":"run_shell","args":{"nodeId":"node_12","text":"rm"}}]}
        """
        XCTAssertThrowsError(try AppActionPlanner.decodeAndValidate(unsafe, validNodes: [validNode]))
    }

    func testPlannerAcceptsKnownNodeAndAllowedTool() throws {
        let validNode = node(id: "node_12", role: "AXTextField", label: "Search")
        let json = """
        {"type":"ui_action","spoken":"Filling the search field.","actions":[{"tool":"set_element_value","args":{"nodeId":"node_12","text":"silent speech devices"}}]}
        """
        let plan = try AppActionPlanner.decodeAndValidate(json, validNodes: [validNode])
        XCTAssertEqual(plan.actions.first?.args.nodeId, "node_12")
    }

    func testPlannerAcceptsUniversalSafeToolsAndAnswers() throws {
        let shortcut = """
        {"type":"ui_action","spoken":"Opening a new item.","actions":[{"tool":"keyboard_shortcut","args":{"key":"n"}}]}
        """
        XCTAssertEqual(try AppActionPlanner.decodeAndValidate(shortcut, validNodes: []).actions.first?.tool, "keyboard_shortcut")

        let keyPress = """
        {"type":"ui_action","spoken":"Pressing enter.","actions":[{"tool":"press_key","args":{"key":"enter"}}]}
        """
        XCTAssertEqual(try AppActionPlanner.decodeAndValidate(keyPress, validNodes: []).actions.first?.tool, "press_key")

        let scroll = """
        {"type":"ui_action","spoken":"Scrolling down.","actions":[{"tool":"scroll","args":{"direction":"down"}}]}
        """
        XCTAssertEqual(try AppActionPlanner.decodeAndValidate(scroll, validNodes: []).actions.first?.tool, "scroll")

        let answer = """
        {"type":"answer","spoken":"You are currently in Safari.","actions":[]}
        """
        XCTAssertEqual(try AppActionPlanner.decodeAndValidate(answer, validNodes: []).type, "answer")
    }

    func testPlannerRejectsUnsafeUniversalTools() {
        let unsupportedShortcut = """
        {"type":"ui_action","spoken":"Running terminal.","actions":[{"tool":"keyboard_shortcut","args":{"key":"q"}}]}
        """
        XCTAssertThrowsError(try AppActionPlanner.decodeAndValidate(unsupportedShortcut, validNodes: []))

        let answerWithAction = """
        {"type":"answer","spoken":"Sure.","actions":[{"tool":"scroll","args":{"direction":"down"}}]}
        """
        XCTAssertThrowsError(try AppActionPlanner.decodeAndValidate(answerWithAction, validNodes: []))
    }

    func testRuntimeInspectorParsesOllamaModels() {
        let output = """
        NAME                ID              SIZE      MODIFIED
        gemma4:12b-mlx      197a75677efb    6.8 GB    9 days ago
        qwen3:4b            359d7dd4bcda    2.5 GB    10 days ago
        """
        let models = AgentRuntimeInspector.parseOllamaList(output)

        XCTAssertEqual(models.count, 2)
        XCTAssertEqual(models.first?.name, "gemma4:12b-mlx")
        XCTAssertEqual(models.first?.size, "6.8 GB")
        XCTAssertEqual(models.first?.modified, "9 days ago")
    }

    func testRuntimeInspectorShellTimeoutDoesNotCrash() {
        let result = AgentRuntimeInspector.runShellForTesting("/bin/sleep", ["2"], timeout: 0.01)

        XCTAssertNotEqual(result.exitCode, 0)
    }

    func testSafariResolvesThroughLaunchServicesWhenInstalled() throws {
        guard NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Safari") != nil else {
            throw XCTSkip("Safari is not installed on this test Mac.")
        }

        let app = try UIAutomation.resolveApplication(named: "Safari")
        XCTAssertEqual(app.displayName, "Safari")
    }

    func testAppStateSnapshotIncludesRefsAndRedactsSecrets() {
        let app = FrontmostAppInfo(name: "Test App", bundleIdentifier: "com.example.test", processIdentifier: 123)
        let search = node(id: "node_1", role: "AXTextField", label: "Search", value: "assistive speech", focused: true)
        let password = node(id: "node_2", role: "AXTextField", label: "Password", value: "hunter2", focused: false)
        let button = node(id: "node_3", role: "AXButton", label: "Continue", value: nil, focused: false, actions: ["AXPress"])

        let snapshot = AppStateSnapshotBuilder.snapshot(app: app, nodes: [search, password, button])

        XCTAssertEqual(snapshot.focusedElement?.ref, "@e1")
        XCTAssertTrue(snapshot.actionableElements.contains { $0.ref == "@e3" && $0.nodeId == "node_3" })
        XCTAssertEqual(snapshot.actionableElements.first(where: { $0.nodeId == "node_2" })?.value, "[redacted]")
        XCTAssertTrue(snapshot.compactDescription.contains("nodeId=node_3"))
    }

    private func node(
        id: String,
        role: String,
        label: String,
        value: String? = nil,
        focused: Bool = false,
        actions: [String] = []
    ) -> AccessibilityNode {
        AccessibilityNode(
            id: id,
            role: role,
            title: nil,
            label: label,
            value: value,
            placeholder: nil,
            description: nil,
            help: nil,
            enabled: true,
            focused: focused,
            bounds: nil,
            actions: actions
        )
    }
}
