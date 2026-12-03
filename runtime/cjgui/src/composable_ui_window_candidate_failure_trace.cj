package cjgui

import std.env.*

/// Retains the most recent records until the first failure in one handoff.
class CjguiWindowCandidateFailureTrace {
    private static let capacity: Int64 = 96
    private let enabled: Bool
    private let records: Array<String> = Array<String>(capacity, repeat: "")
    private var cursor: Int64 = 0
    private var count: Int64 = 0
    private var latched: Bool = false
    private var handoff: UInt64 = 0u64
    private var operation: String = "operation=startup"

    init(enabled!: Bool) {
        this.enabled = enabled
    }

    func isEnabled(): Bool { return enabled }
    func isLatched(): Bool { return latched }
    func isActive(): Bool { return enabled && !latched }
    func operationDetails(): String { return operation }

    func arm(handoffId: UInt64): Bool {
        if (!enabled || handoff == handoffId) { return false }
        handoff = handoffId
        cursor = 0
        count = 0
        latched = false
        return true
    }

    func beginOperation(operation: String, sessionToken: UInt64): Unit {
        this.operation = operation
        println("CJGUI_CANDIDATE_OPERATION_BEGIN session=${sessionToken} ${operation}")
    }

    /// Reports the transition to the first failure so the window samples its
    /// live session identity only when the frozen history needs to be printed.
    func append(record: String, failure: Bool): Bool {
        if (!this.isActive()) { return false }
        records[cursor] = record
        cursor = (cursor + 1) % capacity
        if (count < capacity) { count += 1 }
        if (failure) { latched = true }
        return failure
    }

    func exportFirstFailure(sessionToken: UInt64, phase: String, reason: String): Unit {
        println("CJGUI_CANDIDATE_FIRST_FAILURE session=${sessionToken} ${operation} phase=${phase} reason=${reason} " +
            "records=${count} capacity=${capacity}")
        for (index in 0..count) {
            println(records[(cursor + capacity - count + index) % capacity])
        }
        getStdOut().flush()
    }
}
