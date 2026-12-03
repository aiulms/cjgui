package cjgui

/// Tracks the active projection phase, the first startup failure, and the
/// first native frame still awaiting an accepted settlement.
class CjguiWindowStartupProgress {
    private var phaseValue = "none"
    private var failureValue = "none"
    private var awaitingFirstFrame = false

    prop phase: String { get() { return phaseValue } }
    prop failure: String { get() { return failureValue } }
    prop pending: Bool { get() { return awaitingFirstFrame } }

    func enterPhase(value: String): Unit { phaseValue = value }

    func recordStartFailure(reason: String): Unit { failureValue = reason }

    func beginViewport(): Unit {
        failureValue = "none"
        phaseValue = "viewport"
    }

    func acceptPendingFirstFrame(): Unit {
        awaitingFirstFrame = true
        phaseValue = "starting_pending"
        failureValue = "none"
    }

    func settleAcceptedFirstFrame(): Unit {
        if (awaitingFirstFrame) { awaitingFirstFrame = false }
    }

    func recordProjectionFailure(reason: String, acceptedSceneVersion: Int64): Unit {
        if (acceptedSceneVersion <= 0 && failureValue == "none") {
            failureValue = "${phaseValue}_${reason}"
        }
    }

    func recordUnexplainedStartupFailure(): Unit {
        if (failureValue == "none") { failureValue = "refresh_unknown_failure" }
    }
}
