package cjgui

/// Each application host and window keeps its own consecutive-duplicate history.
class CjguiCloseLifecycleTrace {
    private let enabled: Bool
    private var last = ""
    private var rows: Int64 = 0

    init(enabled!: Bool) {
        this.enabled = enabled
    }

    func isEnabled(): Bool { return enabled }

    func recordIfNew(state: String): Bool {
        if (!enabled || rows >= 64 || state == last) { return false }
        last = state
        rows += 1
        return true
    }
}
