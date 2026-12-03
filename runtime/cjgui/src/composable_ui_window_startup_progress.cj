package cjgui

/// The first startup failure and a first frame still awaiting native acceptance.
class CjguiWindowStartupProgress {
    private var failureValue = "none"
    private var awaitingFirstFrame = false
    private var currentPhase = "none"

    prop failure: String { get() { return failureValue } }
    prop pending: Bool { get() { return awaitingFirstFrame } }

    prop phase: String { get() { return currentPhase } }

    func recordPhase(value: String): Unit { currentPhase = value }

    func recordStartFailure(reason: String): Unit { failureValue = reason }

    func clearFailure(): Unit { failureValue = "none" }

    func acceptPendingFirstFrame(): Unit { awaitingFirstFrame = true }

    func settleAcceptedFirstFrame(): Unit {
        if (awaitingFirstFrame) { awaitingFirstFrame = false }
    }

    func recordProjectionFailure(phase: String, reason: String, acceptedSceneVersion: Int64): Unit {
        if (acceptedSceneVersion <= 0 && failureValue == "none") {
            failureValue = "${phase}_${reason}"
        }
    }

    func recordUnexplainedStartupFailure(): Unit {
        if (failureValue == "none") { failureValue = "refresh_unknown_failure" }
    }
}
