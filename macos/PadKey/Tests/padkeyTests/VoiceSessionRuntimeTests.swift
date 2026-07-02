import XCTest
@testable import padkey

final class VoiceSessionRuntimeTests: XCTestCase {
    func testCommandSessionMovesThroughApprovalGate() {
        let tracker = VoiceSessionTracker()

        tracker.record(VoiceSessionEvent(type: .finalTranscript, text: "delete the draft"))
        tracker.record(VoiceSessionEvent(type: .normalized, text: "Delete the draft"))
        tracker.record(VoiceSessionEvent(
            type: .intentClassified,
            intent: .command,
            confidence: VoiceConfidence(hardware: nil, asr: nil, intent: 0.88, planRisk: nil)
        ))
        tracker.record(VoiceSessionEvent(
            type: .planProposed,
            risk: .destructive,
            actionCount: 1
        ))
        tracker.record(VoiceSessionEvent(
            type: .approvalRequired,
            reason: "Destructive action",
            risk: .destructive,
            confirmationId: "confirm-1"
        ))

        XCTAssertEqual(tracker.snapshot.state, .awaitingApproval)
        XCTAssertEqual(tracker.snapshot.currentIntent, .command)
        XCTAssertEqual(tracker.snapshot.confidence.planRisk, .destructive)
        XCTAssertEqual(tracker.snapshot.confirmationId, "confirm-1")
    }

    func testIntentBranchesAreExplicitStates() {
        let dictation = VoiceSessionTracker()
        dictation.record(VoiceSessionEvent(type: .intentClassified, intent: .dictation))
        XCTAssertEqual(dictation.snapshot.state, .streamingInsert)

        let conversation = VoiceSessionTracker()
        conversation.record(VoiceSessionEvent(type: .intentClassified, intent: .conversation))
        XCTAssertEqual(conversation.snapshot.state, .awaitingResponse)

        let caption = VoiceSessionTracker()
        caption.record(VoiceSessionEvent(type: .intentClassified, intent: .caption))
        XCTAssertEqual(caption.snapshot.state, .captioning)
    }

    func testLowHardwareConfidenceBecomesDegradedState() {
        let tracker = VoiceSessionTracker()

        tracker.record(VoiceSessionEvent(
            type: .audioFrameReceived,
            confidence: VoiceConfidence(hardware: 0.12, asr: nil, intent: nil, planRisk: nil)
        ))

        XCTAssertEqual(tracker.snapshot.state, .degraded)
        XCTAssertEqual(tracker.snapshot.failureReason, .lowHardwareConfidence)
    }

    func testDisconnectedHardwareConfidenceIsZero() {
        let confidence = VoiceSessionRuntime.hardwareConfidence(
            from: .empty,
            inputSource: .defaultHardware
        )

        XCTAssertEqual(confidence, 0)
    }

    func testFailedVerificationIsTypedFailure() {
        let tracker = VoiceSessionTracker()

        tracker.record(VoiceSessionEvent(type: .intentClassified, intent: .command))
        tracker.record(VoiceSessionEvent(type: .planProposed, risk: .reversible, actionCount: 1))
        tracker.record(VoiceSessionEvent(type: .stepExecuted, actionCount: 1, verified: false))

        XCTAssertEqual(tracker.snapshot.state, .failed)
        XCTAssertEqual(tracker.snapshot.failureReason, .executionVerificationFailed)
    }

    func testCompletedActionKeepsRecentEventTrail() {
        let tracker = VoiceSessionTracker()

        tracker.record(VoiceSessionEvent(type: .intentClassified, intent: .command))
        tracker.record(VoiceSessionEvent(type: .stepExecuted, actionCount: 1, verified: true))
        tracker.record(VoiceSessionEvent(type: .completed, text: "Opened Safari."))

        XCTAssertEqual(tracker.snapshot.state, .complete)
        XCTAssertEqual(tracker.snapshot.recentEvents.suffix(2).map(\.type), [.stepExecuted, .completed])
    }
}
