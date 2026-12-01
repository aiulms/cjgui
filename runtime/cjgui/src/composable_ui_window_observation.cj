package cjgui


// Opt-in startup correlation. Capacity is fixed, consecutive unchanged
// retains are aggregated, and export occurs once after the selected real
// body scene is accepted. CPU samples are joined to native trace thread IDs;
// different threads are never subtracted from each other.
class CjguiPreparationCorrelationRow {
    let key: String
    let facts: String
    let firstNs: UInt64
    let firstCpuNs: UInt64
    let firstThread: UInt64
    let traceBegin: UInt64
    var lastNs: UInt64
    var lastCpuNs: UInt64
    var lastThread: UInt64
    var traceEnd: UInt64
    var repeats: Int64 = 1
    init(key: String, facts: String, now: UInt64, cpu: UInt64, trace: UInt64, thread: UInt64) {
        this.key = key; this.facts = facts; this.firstNs = now; this.lastNs = now
        this.firstCpuNs = cpu; this.lastCpuNs = cpu; this.traceBegin = trace; this.traceEnd = trace
        this.firstThread = thread; this.lastThread = thread
    }
}

public var CJGUI_WINDOW_GATE_ROLLBACK_THROW = false
