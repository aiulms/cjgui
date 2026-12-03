package cjgui

import std.convert.*
import std.env.*
import std.io.*

private func cjguiOwnerTraceTargetNumber(name: String): UInt64 {
    if (let Some(value) <- getVariable(name)) { return UInt64.tryParse(value) ?? 0u64 }
    return 0u64
}

/// Value cursor for 4096 ordinary records and one truncation marker.
struct CjguiInputLinkTraceRows {
    private static let capacity: UInt64 = 4096u64
    private var used: UInt64 = 0u64

    init() {}

    func usedRows(): UInt64 { return used }

    func canWriteRecord(): Bool { return used < capacity }

    func needsTruncation(): Bool { return used == capacity }

    func advance(): CjguiInputLinkTraceRows {
        var next = this
        if (next.used <= capacity) { next.used += 1u64 }
        return next
    }

    func write(stage: String, details: String, sessionToken: UInt64,
        output!: ?OutputStream = None): CjguiInputLinkTraceRows {
        if (used > capacity) { return this }
        if (this.needsTruncation()) {
            this.writeLine("CJGUI_INPUT_LINK stage=truncated source=owner", output)
            return this.advance()
        }
        let generation = cjguiInputLinkTraceGeneration(sessionToken)
        this.writeLine("CJGUI_INPUT_LINK session=${sessionToken} generation=${generation} stage=${stage} " +
            "ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} ${details}", output)
        return this.advance()
    }

    private func writeLine(line: String, output: ?OutputStream): Unit {
        if (let Some(stream) <- output) {
            stream.write((line + "\n").toArray())
        } else {
            getStdOut().writeln(line)
        }
    }
}

/// Opt-in input-link/owner-target observation. It owns the bounded row cursor,
/// the nonzero-event ordinal and the target chosen by the configured raw or
/// selected sideband. The window still decides which pump, dispatch and accept
/// boundary may record or advance them; nothing here stages a scene or a
/// selection decoration and nothing here changes business state.
class CjguiWindowInputLinkTracer {
    private let inputLinkTraceEnabled: Bool
    private let output: ?OutputStream
    private let ownerTraceTargetRaw: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_RAW")
    private let ownerTraceTargetSession: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_SESSION")
    private let ownerTraceTargetGeneration: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_GENERATION")
    private let ownerTraceTargetUserdata: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_EVENT_USERDATA")
    private let ownerTraceTargetSourcePid: UInt64 = cjguiOwnerTraceTargetNumber("CJGUI_OWNER_TRACE_TARGET_EVENT_SOURCE_PID")
    private var ownerTraceChosenRaw: UInt64 = 0u64
    private var inputLinkTraceRows = CjguiInputLinkTraceRows()
    private var inputLinkEventOrdinal: UInt64 = 0u64

    init(enabled!: Bool = getVariable("CJGUI_INPUT_LINK_TRACE").isSome(), output!: ?OutputStream = None) {
        this.inputLinkTraceEnabled = enabled
        this.output = output
    }

    func isEnabled(): Bool { return inputLinkTraceEnabled }

    func isActive(): Bool { return inputLinkTraceEnabled && inputLinkTraceRows.canWriteRecord() }

    func trace(stage: String, details: String, sessionToken: UInt64): Unit {
        if (!inputLinkTraceEnabled) { return }
        inputLinkTraceRows = inputLinkTraceRows.write(stage, details, sessionToken, output: output)
    }

    // Scalar pump admission: only an enabled nonzero event takes an ordinal,
    // and the ordinal keeps advancing after the row stream is truncated.
    func traceConsumedTextPointer(ownerTurns: CjguiWindowOwnerTurns, lifetime: CjguiWindowNativeLifetime,
        ordinal: UInt64, kind: UInt32, node: UInt64, scene: UInt64): Unit {
        let inputKey = ownerTurns.consumedPointerTraceIdentity(Int64(kind))
        if (inputKey.size > 0) {
            this.trace("pointer_consumed", "ordinal=${ordinal} kind=${kind} node=${node} scene=${scene} input_key=${inputKey}",
                lifetime.sessionToken)
        }
    }

    func nextPumpOrdinal(eventKind: UInt32): UInt64 {
        if (!inputLinkTraceEnabled || eventKind == 0u32) { return 0u64 }
        inputLinkEventOrdinal += 1u64
        return inputLinkEventOrdinal
    }

    // The full event is a large value; the pump passes it only while one
    // ordinary row is writable. The single truncation row needs no event.
    func canRecordPumpRow(ordinal: UInt64): Bool {
        return ordinal != 0u64 && inputLinkTraceRows.canWriteRecord()
    }

    func canRecordPumpTruncation(ordinal: UInt64): Bool {
        return ordinal != 0u64 && inputLinkTraceRows.needsTruncation()
    }

    func recordPumpEvent(event: InternalRendererPumpResult, ordinal: UInt64, sessionToken: UInt64): Unit {
        this.trace("pump", "ordinal=${ordinal} available=${cjguiInputLinkTraceAvailable()} " +
            "status=${event.status} kind=${event.eventKind} " +
            "node=${event.nodeId}:${event.resourceId}:${event.nodeKind} " +
            "projection=${event.projectionVersion} raw=${event.traceRawId} " +
            "received_ns=${event.traceReceivedNs} dequeue=${event.traceDequeueSerial} " +
            "dequeue_ns=${event.traceDequeueNs} origin=${event.traceOrigin} " +
            "pump_path=${event.tracePumpPath}", sessionToken)
    }

    func recordPumpTruncation(sessionToken: UInt64): Unit {
        this.trace("pump", "", sessionToken)
    }

    /// Keeps the original guard order, including the session match before the
    /// generation FFI and the selected-raw fallback only after an explicit
    /// raw target was absent.
    func tryBeginTarget(rawId: UInt64, receivedNs: UInt64, sessionToken: UInt64): Unit {
        if (!inputLinkTraceEnabled || (ownerTraceTargetRaw == 0u64 && ownerTraceTargetUserdata == 0u64 &&
            ownerTraceTargetSourcePid == 0u64)) { return }
        if (sessionToken != ownerTraceTargetSession ||
            cjguiInputLinkTraceGeneration(sessionToken) != ownerTraceTargetGeneration) { return }
        let targetRaw = if (ownerTraceTargetRaw != 0u64) { ownerTraceTargetRaw } else {
            cjguiOwnerTraceTargetSelectedRaw(sessionToken, ownerTraceTargetGeneration)
        }
        if (targetRaw != 0u64 && rawId == targetRaw) {
            ownerTraceChosenRaw = targetRaw
            cjguiOwnerTraceTargetBegin(sessionToken, ownerTraceTargetGeneration, rawId, receivedNs)
        }
    }

    func matchesChosenTarget(rawId: UInt64, sessionToken: UInt64): Bool {
        return ownerTraceChosenRaw != 0u64 && rawId == ownerTraceChosenRaw &&
            sessionToken == ownerTraceTargetSession
    }

    func bindAccepted(applied: Bool, eventCount: UInt64, requestEpochAfter: Int64,
        requestEpochBefore: Int64, sessionToken: UInt64): Unit {
        if (applied && eventCount == 1u64 && requestEpochAfter > requestEpochBefore &&
            sessionToken == ownerTraceTargetSession &&
            cjguiInputLinkTraceGeneration(sessionToken) == ownerTraceTargetGeneration) {
            cjguiOwnerTraceTargetBind(sessionToken, ownerTraceTargetGeneration, UInt64(requestEpochAfter))
        }
    }

    func acceptedIfTarget(sessionToken: UInt64, consumedRequestEpoch: Int64, sceneVersion: Int64,
        frameIndex: Int64): Unit {
        if (ownerTraceChosenRaw != 0u64 && sessionToken == ownerTraceTargetSession &&
            cjguiInputLinkTraceGeneration(sessionToken) == ownerTraceTargetGeneration &&
            consumedRequestEpoch > 0 && sceneVersion > 0 && frameIndex >= 0) {
            cjguiOwnerTraceTargetAccepted(sessionToken, ownerTraceTargetGeneration,
                UInt64(consumedRequestEpoch), UInt64(sceneVersion), UInt64(frameIndex))
        }
    }
}
