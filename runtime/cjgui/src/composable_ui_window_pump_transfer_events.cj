package cjgui

import cjgui_shared_operation_core.*
import std.env.*

/// The binding one data-transfer event resolved to. `nativeFormat` is the
/// format the native event carried; `receiptFormat` is the accepted
/// declaration's format, which is what the receipt records.
struct CjguiPumpDataTransferBinding {
    let node: CjguiComposableUiLayoutNode
    let nativeFormat: String
    let receiptFormat: String

    init(node!: CjguiComposableUiLayoutNode, nativeFormat!: String, receiptFormat!: String) {
        this.node = node
        this.nativeFormat = nativeFormat
        this.receiptFormat = receiptFormat
    }
}

enum CjguiPumpDataTransferAdmission {
    | Dispatch
    | Consumed
    | NotifyRejection(String)
}

/// Result of one transfer event. The event owner performs receipt/claim/drop
/// work; the host only decides whether to continue, close, or project.
struct CjguiPumpDataTransferOutcome {
    let continuePump: Bool
    let requiresProjection: Bool
    let dispatch: ?CjguiComposableUiDispatchResult
    let nativeStatus: ?Int32

    init(continuePump!: Bool = false, requiresProjection!: Bool = false,
        dispatch!: ?CjguiComposableUiDispatchResult = None, nativeStatus!: ?Int32 = None) {
        this.continuePump = continuePump
        this.requiresProjection = requiresProjection
        this.dispatch = dispatch
        this.nativeStatus = nativeStatus
    }
}

/// Match the receiver's accepted incarnation rather than the global scene
/// version: unrelated redraws do not revoke it, while disable/rebind/re-add
/// invalidates an older FIFO item.
func cjguiPumpDataTransferBinding(nativeEvent: InternalRendererPumpResult, nodeId: Int64,
    dataTransferState: CjguiWindowDataTransferState, lifetime: CjguiWindowNativeLifetime): CjguiPumpDataTransferBinding {
    let nativeFormat = internalRendererDataTransferEventFormat(lifetime.sessionToken)
    var resolved = CjguiComposableUiLayoutNode.missing()
    var receiptFormat = nativeFormat
    let wantedRole = if (nativeEvent.eventKind == 48u32) { "SOURCE" } else { "TARGET" }
    for (binding in dataTransferState.acceptedBindings()) {
        if (binding.bindingEpoch == nativeEvent.bindingEpoch &&
            binding.declaration.role == wantedRole && binding.nativeFormat == nativeFormat &&
            binding.node.nodeId == nodeId && binding.node.resourceId == nativeEvent.resourceId &&
            binding.node.nodeKind == Int64(nativeEvent.nodeKind)) {
            resolved = binding.node
            receiptFormat = binding.declaration.format.identifier
            break
        }
    }
    return CjguiPumpDataTransferBinding(node: resolved, nativeFormat: nativeFormat, receiptFormat: receiptFormat)
}

/// Admit the receipt for one data-transfer event before the owner call. Every
/// refusal that ends the event says whether it changed consumer-visible state;
/// an admitted event has already claimed its dispatch for the owner call.
func cjguiPumpDataTransferReceipt(nativeEvent: InternalRendererPumpResult,
    transferLedger: CjguiComposableUiTransferLedger, resolved: CjguiComposableUiLayoutNode,
    receiptFormat: String, eventKind: Int64, eventId: UInt64, dropCompletion: UInt64,
    sourceKind: String, capturedOwnerVersion: Int64, deliveryOrdinal: UInt64,
    lifetime: CjguiWindowNativeLifetime, eventSessionIdentity: String): CjguiPumpDataTransferAdmission {
    var receiptAdmission = "copy"
    if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
        let originKind = if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN ||
            eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_REJECTED) {
            Int64(nativeEvent.recordIndex)
        } else { eventKind }
        receiptAdmission = transferLedger.beginTransferReceipt(lifetime.windowIdentity, eventSessionIdentity,
            eventId, deliveryOrdinal, originKind, resolved, nativeEvent.bindingEpoch,
            sourceKind, capturedOwnerVersion,
            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN) {
                "reading"
            } else { "queued" }, format: receiptFormat)
        if (receiptAdmission == "capacity_rejected") {
            internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, false)
            return CjguiPumpDataTransferAdmission.NotifyRejection("receipt_capacity_exceeded")
        }
        if (receiptAdmission == "replayed" || receiptAdmission == "invalid_delivery" ||
            receiptAdmission == "capacity_unobservable") {
            internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, false)
            return CjguiPumpDataTransferAdmission.Consumed
        }
    }
    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_BEGIN) {
        return CjguiPumpDataTransferAdmission.Consumed
    }
    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_FILE_TRANSFER_REJECTED) {
        let prior = transferLedger.transferReceipt(eventSessionIdentity, eventId)
        if (let Some(value) <- prior.receipt) {
            if (CjguiComposableUiTransferLedger.isFinal(value)) {
                return CjguiPumpDataTransferAdmission.Consumed
            }
        }
        let reason = internalRendererFormEventText(lifetime.sessionToken)
        transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen, eventSessionIdentity, eventId,
            "rejected", reason, "", None)
        return CjguiPumpDataTransferAdmission.NotifyRejection(reason)
    }
    let existingReceipt = transferLedger.transferReceipt(eventSessionIdentity, eventId)
    if (let Some(prior) <- existingReceipt.receipt) {
        if (prior.state == "owner_accepted" || CjguiComposableUiTransferLedger.isFinal(prior)) {
            internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, false)
            return CjguiPumpDataTransferAdmission.Consumed
        }
    }
    if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_DROP &&
        !internalRendererDropCanDispatch(lifetime.sessionToken, eventId, sourceKind)) {
        transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen, eventSessionIdentity, eventId,
            "cancelled", "drop_retired", "", None)
        internalRendererFinishDrop(lifetime.sessionToken, dropCompletion, false)
        return CjguiPumpDataTransferAdmission.Consumed
    }
    if (eventKind != CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY &&
        !transferLedger.beginDispatch(eventSessionIdentity, eventId)) {
        return CjguiPumpDataTransferAdmission.Consumed
    }
    return CjguiPumpDataTransferAdmission.Dispatch
}

/// A delivery whose accepted binding is gone is settled from the captured
/// binding history. Returns true when the event is consumed without reaching
/// the owner's rejection path.
func cjguiPumpDataTransferStaleDelivery(nativeEvent: InternalRendererPumpResult, nodeId: Int64,
    dataTransferState: CjguiWindowDataTransferState, transferLedger: CjguiComposableUiTransferLedger,
    deliveryOrdinal: UInt64, lifetime: CjguiWindowNativeLifetime, eventSessionIdentity: String): Bool {
    let eventId = nativeEvent.dataTransferEventId
    internalRendererFinishDrop(lifetime.sessionToken, eventId, false)
    var staleAdmission = "unbound"
    for (captured in dataTransferState.bindingHistory()) {
        if (captured.bindingEpoch == nativeEvent.bindingEpoch &&
            captured.node.nodeId == nodeId &&
            captured.node.resourceId == nativeEvent.resourceId &&
            captured.node.nodeKind == Int64(nativeEvent.nodeKind)) {
            let originKind = if (nativeEvent.eventKind == 53u32 ||
                nativeEvent.eventKind == 54u32) {
                Int64(nativeEvent.recordIndex)
            } else { Int64(nativeEvent.eventKind) }
            staleAdmission = transferLedger.beginTransferReceipt(lifetime.windowIdentity, eventSessionIdentity,
                eventId, deliveryOrdinal, originKind, captured.node,
                nativeEvent.bindingEpoch,
                internalRendererDataTransferEventSourceKind(lifetime.sessionToken),
                internalRendererDataTransferEventExpectedOwnerVersion(lifetime.sessionToken),
                "queued", format: captured.declaration.format.identifier)
            break
        }
    }
    if (staleAdmission == "replayed" || staleAdmission == "invalid_delivery" ||
        staleAdmission == "capacity_unobservable") {
        return true
    }
    if (staleAdmission == "existing") {
        let prior = transferLedger.transferReceipt(eventSessionIdentity, eventId)
        if (let Some(value) <- prior.receipt) {
            if (CjguiComposableUiTransferLedger.isFinal(value)) { return true }
        }
    }
    transferLedger.settleTransferReceipt(lifetime.windowIdentity, lifetime.isOpen, eventSessionIdentity, eventId,
        "cancelled", "stale_target", "", None)
    return false
}

/// Adoption decision for one native selection callback (kind 33) on the bound
/// text session. The owner-version-guarded commit stays in the window loop
/// because it installs through a verification closure.
struct CjguiNativeSelectionAdoption {
    let accepted: Bool
    let needsPacedCommit: Bool
    let humanSourceSelection: Bool

    init(accepted!: Bool, needsPacedCommit!: Bool, humanSourceSelection!: Bool) {
        this.accepted = accepted
        this.needsPacedCommit = needsPacedCommit
        this.humanSourceSelection = humanSourceSelection
    }
}

func cjguiNativeSelectionRefused(): CjguiNativeSelectionAdoption {
    return CjguiNativeSelectionAdoption(accepted: false, needsPacedCommit: false, humanSourceSelection: false)
}

func cjguiNativeSelectionAccepted(humanSourceSelection!: Bool,
    needsPacedCommit!: Bool): CjguiNativeSelectionAdoption {
    return CjguiNativeSelectionAdoption(accepted: true, needsPacedCommit: needsPacedCommit,
        humanSourceSelection: humanSourceSelection)
}

/// Decide whether this native selection callback may be adopted. A caret or
/// selection move is view state: it must not become a range transaction or a
/// content version, and a refused adoption is named rather than guessed.
func cjguiAdoptNativeSelection(nativeEvent: InternalRendererPumpResult, session: CjguiTextSession,
    resolved: CjguiComposableUiLayoutNode, nativeInputScene: CjguiComposableUiScene, sessionToken: UInt64,
    ownerBudgetPresent: Bool): CjguiNativeSelectionAdoption {
    // Keep the bound session's UTF-16 selection in step with the accepted
    // native proxy.
    let pendingNative = session.needsNativeSelectionRestore()
    let pacedSource = ownerBudgetPresent &&
        resolved.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
    let humanSourceSelection = pacedSource && nativeEvent.pointerGeometryAccepted
    if (!pacedSource) {
        // Preserve the existing recovery path for consumers that have not
        // opted into source installation pacing.
        if (pendingNative) { return cjguiNativeSelectionRefused() }
        let current = internalRendererReadComposableSelection(sessionToken,
            resolved.nodeId, resolved.resourceId, resolved.nodeKind,
            nativeInputScene.version, resolved.value)
        if (current[0] != CJGUI_INTERNAL_RENDERER_OK ||
            current[1] != Int64(nativeEvent.selectionStart) ||
            current[2] != Int64(nativeEvent.selectionEnd) ||
            session.contentVersion() != session.mirrorSnapshot().sourceVersion) {
            return cjguiNativeSelectionRefused()
        }
        session.setSelection16(current[1], current[2])
        return cjguiNativeSelectionAccepted(humanSourceSelection: false, needsPacedCommit: false)
    }
    if ((pendingNative && !humanSourceSelection) || session.hasComposition() ||
        session.awaitingCalibration() || session.mirrorText() != resolved.value ||
        session.contentVersion() != session.mirrorSnapshot().sourceVersion) {
        // Named attribution: a refused selection adoption also skips
        // `registerInstalledRangeForNativeFocus`, so the NEXT keystroke is
        // refused as an unclaimed range callback. Which sub-condition said no?
        if (getVariable("CJGUI_SELECTION_ADOPT_TRACE").isSome()) {
            getStdOut().writeln("CJGUI_SELECTION_ADOPT_REFUSED pendingNative=${pendingNative} " +
                "humanSource=${humanSourceSelection} composition=${session.hasComposition()} " +
                "calibration=${session.awaitingCalibration()} " +
                "mirrorTextMatch=${session.mirrorText() == resolved.value} " +
                "versionMatch=${session.contentVersion() == session.mirrorSnapshot().sourceVersion} " +
                "sessionVersion=${session.contentVersion()} mirrorSource=${session.mirrorSnapshot().sourceVersion}")
            getStdOut().flush()
        }
        return cjguiNativeSelectionRefused()
    }
    return cjguiNativeSelectionAccepted(humanSourceSelection: humanSourceSelection,
        needsPacedCommit: true)
}
