package cjgui

import std.env.*

// Opt-in startup correlation. Capacity is fixed, consecutive unchanged
// retains are aggregated, and export occurs once after the selected real
// body scene is accepted. CPU samples are joined to native trace thread IDs;
// different threads are never subtracted from each other.
private class CjguiPreparationCorrelationRow {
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

/// Owns the fixed-capacity preparation correlation log. Clock, thread, owner
/// budget, and session reads stay with the window at their original call sites.
class CjguiWindowPreparationCorrelation {
    private static let capacity: Int64 = 1024
    private let enabled: Bool
    private let endSemantic: String
    private let selection: Bool
    private var armed: Bool = false
    private var transfer: UInt64 = 0u64
    private var target: Int64 = -1
    private let rows: Array<?CjguiPreparationCorrelationRow> =
        Array<?CjguiPreparationCorrelationRow>(capacity, repeat: None)
    private var count: Int64 = 0
    private var overflow: Bool = false
    private var ended: Bool = false

    init(enabled!: Bool, endSemantic!: String, selection!: Bool) {
        this.enabled = enabled
        this.endSemantic = endSemantic
        this.selection = selection
    }

    func isOpen(): Bool { return enabled && !ended }

    func shouldArmSelection(): Bool { return enabled && selection && !armed }

    func armSelection(transferId: UInt64, nodeId: Int64): Unit {
        armed = true
        transfer = transferId
        target = nodeId
    }

    func shouldRecord(): Bool {
        return this.isOpen() && (!selection || armed)
    }

    /// A full log can still extend its last row. The window reads the budget
    /// only when a new row is needed, after the owner trace has finished.
    func prepareToAppend(key: String, now: UInt64, cpu: UInt64, trace: UInt64, thread: UInt64): Bool {
        if (count > 0) {
            let previous = rows[count - 1].getOrThrow()
            if (previous.key == key && previous.lastThread == thread) {
                previous.repeats += 1
                previous.lastNs = now
                previous.lastCpuNs = cpu
                previous.lastThread = thread
                previous.traceEnd = trace
                return false
            }
        }
        if (count == capacity) {
            overflow = true
            return false
        }
        return true
    }

    func append(key: String, facts: String, now: UInt64, cpu: UInt64, trace: UInt64,
        thread: UInt64, deadline: UInt64): Unit {
        rows[count] = Some(CjguiPreparationCorrelationRow(key,
            "${facts} deadline_ns=${deadline}", now, cpu, trace, thread))
        count += 1
    }

    func matchesAcceptedBody(scene: CjguiComposableUiScene): Bool {
        if (!this.shouldRecord() || (!selection && endSemantic.isEmpty())) { return false }
        for (node in scene.nodes()) {
            let matches = if (selection) { node.nodeId == target } else { node.semanticId.startsWith(endSemantic) }
            if (matches && node.value.size > 0) { return true }
        }
        return false
    }

    func promoteDetails(scene: Int64, frame: Int64, request: Int64, currentTransfer: UInt64): String {
        return "phase=promote reason=first_body_accepted scene=${scene} frame=${frame} request=${request} " +
            "original_transfer=${transfer} current_active_transfer=${currentTransfer} " +
            "same_transfer=${currentTransfer == transfer}"
    }

    func finish(session: UInt64, scene: Int64, frame: Int64): Unit {
        if (ended) { return }
        ended = true
        println("CJGUI_PREPARATION_CORRELATION_BEGIN session=${session} scene=${scene} frame=${frame} " +
            "records=${count} capacity=${capacity} overflow=${overflow} cpu_basis=native_trace_same_thread_only")
        var index: Int64 = 0
        while (index < count) {
            let row = rows[index].getOrThrow()
            println("CJGUI_PREPARATION_CORRELATION session=${session} row=${index} " +
                "first_ns=${row.firstNs} last_ns=${row.lastNs} first_cpu_ns=${row.firstCpuNs} last_cpu_ns=${row.lastCpuNs} " +
                "first_tid=${row.firstThread} last_tid=${row.lastThread} " +
                "trace_begin=${row.traceBegin} trace_end=${row.traceEnd} repeats=${row.repeats} ${row.facts}")
            index += 1
        }
        println("CJGUI_PREPARATION_CORRELATION_END session=${session} overflow=${overflow}")
        getStdOut().flush()
    }
}

public var CJGUI_WINDOW_GATE_ROLLBACK_THROW = false
