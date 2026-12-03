package cjgui

/// Refresh demand belongs to the live window. Each submitted transaction
/// separately retains the revision it consumed.
class CjguiWindowRefreshState {
    private var owed: Bool = false
    private var requestEpoch: Int64 = 0
    private var pendingReason: String = "none"

    prop requested: Bool { get() { return owed } }
    prop epoch: Int64 { get() { return requestEpoch } }
    prop reason: String { get() { return pendingReason } }

    func requestRefresh(): Unit {
        owed = true
        requestEpoch += 1
    }

    func retainViewportRefresh(): Unit {
        requestEpoch += 1
        owed = true
    }

    func retain(): Unit { owed = true }

    func retainFor(reason: String): Unit {
        owed = true
        pendingReason = reason
    }

    func recordReason(reason: String): Unit { pendingReason = reason }

    // A failure can report its reason before this point in the host sequence.
    func stop(): Unit { owed = false }

    func pause(reason: String): Unit {
        owed = false
        pendingReason = reason
    }

    func settleAccepted(consumedEpoch: Int64): Unit {
        if (requestEpoch > consumedEpoch) {
            pendingReason = "refresh_after_pending_settlement"
        } else {
            pause("none")
        }
    }

    func settleSynchronousInteractionPaint(): Unit {
        if (pendingReason.startsWith("interaction_paint_")) {
            pendingReason = if (owed) { "refresh_after_pending_settlement" } else { "none" }
        }
    }
}
