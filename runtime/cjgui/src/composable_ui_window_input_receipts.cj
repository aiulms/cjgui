package cjgui

import std.env.*

/// The native input head can own a command, paired activation or edit receipt.
/// Their mutable state stays with the existing owners. This object orders
/// admission, retry and acknowledgement without taking ownership of the event loop.
class CjguiWindowInputReceipts {
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding
    private let rangeInput: CjguiWindowCapturedRangeInput
    private let restoration: CjguiWindowSelectionRestoreLifecycle
    private let textOwners: CjguiWindowTextOwnerOperations
    private let pointerInput: CjguiWindowPointerInput
    private let prefixGate: CjguiMacActivationPrefixGate
    private let turns: CjguiWindowOwnerTurns
    private let commands: CjguiWindowCommandState
    private let modalReturns: CjguiWindowModalReturn
    private let counters: CjguiWindowTextSessionCounters

    init(scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding, rangeInput: CjguiWindowCapturedRangeInput, restoration: CjguiWindowSelectionRestoreLifecycle,
        textOwners: CjguiWindowTextOwnerOperations, pointerInput: CjguiWindowPointerInput,
        prefixGate: CjguiMacActivationPrefixGate, turns: CjguiWindowOwnerTurns, commands: CjguiWindowCommandState,
        modalReturns: CjguiWindowModalReturn, counters: CjguiWindowTextSessionCounters) {
        this.scenes = scenes
        this.textBinding = textBinding
        this.rangeInput = rangeInput
        this.restoration = restoration
        this.textOwners = textOwners
        this.pointerInput = pointerInput
        this.prefixGate = prefixGate
        this.turns = turns
        this.commands = commands
        this.modalReturns = modalReturns
        this.counters = counters
    }

    /// Repair a failed installation before collecting another native event.
    /// A held acknowledgement still owns the original FIFO head.
    func blockedBeforeDrain(): String {
        if (!restoration.retryTransferRecoveryBeforeInput()) { return "selection_recovery" }
        if (!rangeInput.retryPendingInputSettlement()) { return "range_ack" }
        if (!textOwners.retryHeldCaretOwnerReceipt()) { return "caret_ack" }
        return ""
    }

    func mayDequeueNext(): Bool {
        return rangeInput.retryPendingInputSettlement() && textOwners.retryHeldCaretOwnerReceipt()
    }

    func noteInputBoundary(wheelBatch: CjguiWindowWheelBatch): Unit {
        wheelBatch.reachedInputBoundary()
        prefixGate.notePumpBoundary(turns)
    }

    func admitDequeued(event: InternalRendererPumpResult, wheelBatch: CjguiWindowWheelBatch): ?CjguiDequeuedInputAdmission {
        let (policy, retired, modalProjection) = commands.classifyConsumedInput(event.eventKind, modalReturns)
        if (modalReturns.traceEnabled()) { restoration.traceConsumedModalInput(event) }
        if (event.eventKind == 51u32 && getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
            rangeInput.traceConsumedRange(event)
        }
        wheelBatch.recordInput(event)
        if (event.eventKind == 51u32 && textBinding.rejectCapturedLegacyRange(event)) { return None }
        let (target, member) = prefixGate.admitPumpedInput(event, scenes, textBinding, turns)
        return Some(CjguiDequeuedInputAdmission(target, member, policy, retired, modalProjection))
    }

    func retireCommandIfRequired(retired: Bool, kind: UInt32, version: UInt64): Bool {
        if (!retired) { return false }
        commands.retireConsumedInput(kind, version, modalReturns)
        return true
    }

    /// Captured ranges resolve against the original installation. A stale
    /// claim is consumed by this ledger and never enters ordinary dispatch.
    func dispatchCapturedRange(event: InternalRendererPumpResult): Bool {
        if (getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()) {
            println("CJGUI_EVENT51_INSTALLED_ROUTE node=${event.nodeId} claim=${event.installedRangeClaim.isSome()}")
        }
        return rangeInput.routeCapturedInstalledRange(event)
    }

    func abandonDispatch(prefixMember: Int64): Unit {
        restoration.terminateFailedInputModalExit()
        if (prefixMember > 0) { prefixGate.cancel() }
    }

    func finishDispatch(event: InternalRendererPumpResult, dragEdgeFractionConsumed: Bool, prefixMember: Int64): Unit {
        if (event.eventKind == 30u32 && event.bindingEpoch != 0u64) {
            pointerInput.settlePumpedDragEdgeWheel(event, dragEdgeFractionConsumed)
        }
        textOwners.finishPumpedInput(event.eventKind, event.inputSequence, event.inputPreviousSequence, counters)
        if (prefixMember == 2) {
            prefixGate.finishPumpMember(event.activationPrefix, turns)
        }
    }
}

/// Small facts already fixed by admission of this exact native event. No
/// session, binding, scene or copy of the native packet survives on this value.
struct CjguiDequeuedInputAdmission {
    let target: CjguiComposableUiLayoutNode
    let prefixMember: Int64
    let commandPolicy: UInt32
    let retiredCommand: Bool
    let owesModalProjection: Bool

    init(target: CjguiComposableUiLayoutNode, prefixMember: Int64, commandPolicy: UInt32, retiredCommand: Bool,
        owesModalProjection: Bool) {
        this.target = target
        this.prefixMember = prefixMember
        this.commandPolicy = commandPolicy
        this.retiredCommand = retiredCommand
        this.owesModalProjection = owesModalProjection
    }
}
