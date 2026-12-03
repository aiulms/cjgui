package cjgui

import cjgui_shared_operation_core.*
import std.env.*

enum CjguiOwnerChangeAdmission {
    | Refused
    | Uninstalled
    | Prepared(UInt64)
}

enum CjguiOwnerHandoffPurpose {
    | BodyMutation
    | SelectionOnly
    func isSelectionOnly(): Bool { return match (this) { case SelectionOnly => true; case BodyMutation => false } }
    func acceptsTarget(before: CjguiSourceSelectionSnapshot, target: CjguiSourceSelectionSnapshot): Bool {
        if (target.documentId != before.documentId || target.sessionEpoch != before.sessionEpoch ||
            target.viewGeneration != before.viewGeneration) { return false }
        return if (this.isSelectionOnly()) {
            target.version == before.version && target.revision > before.revision
        } else { target.version > before.version }
    }
}

@When[os == "macOS"]
foreign {
    func cjgui_internal_renderer_owner_handoff_begin(session: UInt64, document: CString, epoch: Int64, window: UInt64,
        context: UInt64, binding: UInt64, before: Int64, nonce: UInt64, sequence: UInt64, identity: CPointer<UInt64>): Int32

    func cjgui_internal_renderer_owner_handoff_begin_with_purpose(session: UInt64, document: CString, epoch: Int64,
        window: UInt64, context: UInt64, binding: UInt64, before: Int64, nonce: UInt64, sequence: UInt64,
        purpose: UInt32, identity: CPointer<UInt64>): Int32

    func cjgui_internal_renderer_owner_handoff_seal(session: UInt64, identity: UInt64, after: Int64, revision: Int64,
        anchor: Int64, focus: Int64, receipt: Int64): Int32

    func cjgui_internal_renderer_owner_handoff_bind(session: UInt64, identity: UInt64, transfer: UInt64): Int32

    func cjgui_internal_renderer_owner_handoff_complete(session: UInt64, identity: UInt64, transfer: UInt64,
        version: Int64, revision: Int64, anchor: Int64, focus: Int64): Int32

    func cjgui_internal_renderer_owner_handoff_abort(session: UInt64, identity: UInt64): Int32

    func cjgui_internal_renderer_owner_handoff_state(session: UInt64, identity: UInt64): Int32

    func cjgui_internal_renderer_parked_text_input_focus(session: UInt64, window: UInt64, context: UInt64, node: UInt64,
        resource: Int64, kind: UInt32): Int32
}

@When[os == "macOS"]
func internalRendererOwnerHandoffSupported(): Bool {
    return true
}

@When[os != "macOS"]
func internalRendererOwnerHandoffSupported(): Bool {
    return false
}

@When[os == "macOS"]
func internalRendererHasParkedTextFocus(session: UInt64, window: Int64, context: Int64, node: Int64, resource: Int64,
    kind: Int64): Bool {
    return unsafe { cjgui_internal_renderer_parked_text_input_focus(session, UInt64(window), UInt64(context),
        UInt64(node), resource, UInt32(kind)) } == CJGUI_INTERNAL_RENDERER_OK
}

@When[os != "macOS"]
func internalRendererHasParkedTextFocus(session: UInt64, window: Int64, context: Int64, node: Int64, resource: Int64,
    kind: Int64): Bool {
    return false
}

@When[os == "macOS"]
func internalRendererBeginOwnerHandoff(session: UInt64, window: Int64, context: Int64, binding: UInt64,
    selected: CjguiSourceSelectionSnapshot, nonce: UInt64, sequence: UInt64,
    purpose!: CjguiOwnerHandoffPurpose = CjguiOwnerHandoffPurpose.BodyMutation): (Int32, UInt64) {
    let document = unsafe { LibC.mallocCString(selected.documentId) }
    var identity = 0u64
    try {
        let status = if (purpose.isSelectionOnly()) {
            unsafe { cjgui_internal_renderer_owner_handoff_begin_with_purpose(session, document, selected.sessionEpoch,
                UInt64(window), UInt64(context), binding, selected.version, nonce, sequence, 1u32, inout identity) }
        } else {
            unsafe { cjgui_internal_renderer_owner_handoff_begin(session, document, selected.sessionEpoch,
                UInt64(window), UInt64(context), binding, selected.version, nonce, sequence, inout identity) }
        }
        return (status, identity)
    } finally {
        unsafe { LibC.free(document) }
    }
}

@When[os != "macOS"]
func internalRendererBeginOwnerHandoff(session: UInt64, window: Int64, context: Int64, binding: UInt64,
    selected: CjguiSourceSelectionSnapshot, nonce: UInt64, sequence: UInt64,
    purpose!: CjguiOwnerHandoffPurpose = CjguiOwnerHandoffPurpose.BodyMutation): (Int32, UInt64) {
    return (CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED, 0u64)
}

@When[os == "macOS"]
func internalRendererSealOwnerHandoff(session: UInt64, identity: UInt64, selected: CjguiSourceSelectionSnapshot,
    receipt: Int64): Int32 {
    return unsafe { cjgui_internal_renderer_owner_handoff_seal(session, identity, selected.version, selected.revision,
        selected.anchorByte, selected.focusByte, receipt) }
}

@When[os != "macOS"]
func internalRendererSealOwnerHandoff(session: UInt64, identity: UInt64, selected: CjguiSourceSelectionSnapshot,
    receipt: Int64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererBindOwnerHandoff(session: UInt64, identity: UInt64, transfer: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_owner_handoff_bind(session, identity, transfer) }
}

@When[os != "macOS"]
func internalRendererBindOwnerHandoff(session: UInt64, identity: UInt64, transfer: UInt64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererCompleteOwnerHandoff(session: UInt64, identity: UInt64,
    completed: CjguiInstalledSelectionCompletion, revision: Int64): Int32 {
    return unsafe { cjgui_internal_renderer_owner_handoff_complete(session, identity, completed.transferId,
        completed.sourceSelection.version, revision, completed.sourceSelection.anchorByte,
        completed.sourceSelection.focusByte) }
}

@When[os != "macOS"]
func internalRendererCompleteOwnerHandoff(session: UInt64, identity: UInt64,
    completed: CjguiInstalledSelectionCompletion, revision: Int64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os == "macOS"]
func internalRendererAbortOwnerHandoff(session: UInt64, identity: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_owner_handoff_abort(session, identity) }
}

@When[os == "macOS"]
func internalRendererOwnerHandoffState(session: UInt64, identity: UInt64): Int32 {
    return unsafe { cjgui_internal_renderer_owner_handoff_state(session, identity) }
}

@When[os != "macOS"]
func internalRendererOwnerHandoffState(session: UInt64, identity: UInt64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

@When[os != "macOS"]
func internalRendererAbortOwnerHandoff(session: UInt64, identity: UInt64): Int32 {
    return CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
}

// Only the final sealed target is immutable. Original pre-cutoff range writes
// may drain in their existing source FIFO before that target can be sealed.
class CjguiOwnerSelectionHandoff {
    let purpose: CjguiOwnerHandoffPurpose
    let identity: UInt64
    let before: CjguiSourceSelectionSnapshot
    let presentationBefore: CjguiSourceSelectionSnapshot
    let precedingOwnerReceipt: ?CjguiOwnerCommandReceipt
    private var ownerCommandReceiptValue: ?CjguiOwnerCommandReceipt = None
    prop ownerCommandReceipt: ?CjguiOwnerCommandReceipt { get() { return ownerCommandReceiptValue } }
    private var ownerReceiptAcceptedValue: Bool = false
    prop ownerReceiptAccepted: Bool { get() { return ownerReceiptAcceptedValue } }
    let context: Int64
    // The actual installation preceding the owner operation. This private
    // bounded reference is never a replacement for the public current query.
    let sourceCompletion: ?CjguiInstalledSelectionCompletion
    private var targetValue: ?CjguiSourceSelectionSnapshot = None
    prop target: ?CjguiSourceSelectionSnapshot { get() { return targetValue } }
    private var latestReceiptSelectionValue: ?CjguiSourceSelectionSnapshot = None
    prop latestReceiptSelection: ?CjguiSourceSelectionSnapshot { get() { return latestReceiptSelectionValue } }
    private var installedCompletionValue: ?CjguiInstalledSelectionCompletion = None
    prop installedCompletion: ?CjguiInstalledSelectionCompletion { get() { return installedCompletionValue } }
    private var requestedSemanticValue: ?CjguiTextSelectionTicket = None
    prop requestedSemantic: ?CjguiTextSelectionTicket { get() { return requestedSemanticValue } }
    private var requestIdValue: Int64 = -1
    prop requestId: Int64 { get() { return requestIdValue } }
    init(identity: UInt64, before: CjguiSourceSelectionSnapshot, context: Int64,
        sourceCompletion!: ?CjguiInstalledSelectionCompletion = None,
        presentationBefore!: ?CjguiSourceSelectionSnapshot = None,
        precedingOwnerReceipt!: ?CjguiOwnerCommandReceipt = None,
        purpose!: CjguiOwnerHandoffPurpose = CjguiOwnerHandoffPurpose.BodyMutation) {
        this.purpose = purpose
        this.identity = identity
        this.before = before
        this.presentationBefore = match (presentationBefore) { case Some(value) => value; case None => before }
        this.precedingOwnerReceipt = precedingOwnerReceipt
        this.context = context
        this.sourceCompletion = sourceCompletion
    }

    func rememberSeal(value: CjguiSourceSelectionSnapshot, accepted: Bool): Unit {
        latestReceiptSelectionValue = Some(value)
        if (accepted) { targetValue = Some(value) }
    }

    func rememberCompletion(completed: CjguiInstalledSelectionCompletion, requested: CjguiTextSelectionTicket): Unit {
        installedCompletionValue = Some(completed)
        requestedSemanticValue = Some(requested)
    }

    func recordCommandReceipt(receipt: CjguiOwnerCommandReceipt): Unit { ownerCommandReceiptValue = Some(receipt) }
    func acknowledgeCommandReceipt(): Unit { ownerReceiptAcceptedValue = true }
    func associateRestore(id: Int64): Unit { requestIdValue = id }

    func sourceForCandidate(selected: CjguiSourceSelectionSnapshot, semantic: CjguiTextSelectionTicket, window: UInt64): ?CjguiInstalledSelectionCompletion {
        let source = match (sourceCompletion) {
            case Some(value) => value;
            case None => return None
        }
        let result = match (target) {
            case Some(value) => value;
            case None => return None
        }
        if (!cjguiSameSourceChoice(result, selected) ||
            !this.matchesRequestedChoice(semantic, selected.anchorByte, selected.focusByte) || source.windowSession !=
            window || source.sourceSelection.version != presentationBefore.version || source.sourceSelection.documentId != before
            .documentId || source.sourceSelection.sessionEpoch != before.sessionEpoch || source.semantic.contextEpoch !=
            context || !source.matches(source.sourceSelection, source.semantic, source.targetBindingEpoch, window)) {
            return None
        }
        return Some(source)
    }

    func matchesRequestedChoice(requested: CjguiTextSelectionTicket, anchor: Int64, focus: Int64): Bool {
        let selected = match (target) {
            case Some(value) => value;
            case None => return false
        }
        return requested.contentVersion == selected.version && requested.sourceVersion == selected.version &&
            requested.contextEpoch == context && requested.selectionRevision == selected.revision && anchor == selected
            .anchorByte && focus == selected.focusByte
    }

    func matchesCompletion(completed: CjguiInstalledSelectionCompletion, requested: CjguiTextSelectionTicket): Bool {
        let selected = match (target) {
            case Some(value) => value;
            case None => return false
        }
        let actual = completed.sourceSelection
        return actual.documentId == selected.documentId && actual.sessionEpoch == selected.sessionEpoch &&
            actual.viewGeneration == selected.viewGeneration && actual.version == selected.version &&
            actual.anchorByte == selected.anchorByte && actual.focusByte == selected.focusByte &&
            completed.semantic.contextEpoch == context && this.matchesRequestedChoice(requested, actual.anchorByte,
            actual.focusByte)
    }
}

/// Owns the native actual-A/predecessor and the successor selection until B's
/// receipt, abort or source retirement. The window still runs the owner edit.
class CjguiWindowOwnerHandoff {
    private var ownerSelectionHandoff: ?CjguiOwnerSelectionHandoff = None
    private var lastCompletedOwnerHandoffIdentity: UInt64 = 0u64
    private var lastCompletedOwnerCommandReceipt: ?CjguiOwnerCommandReceipt = None
    private var ownerHandoffBeginStatus: Int32 = CJGUI_INTERNAL_RENDERER_OK
    private var ownerBoundaryObservationCount: Int64 = 0

    private let lifetime: CjguiWindowNativeLifetime
    private let instanceToken: Int64
    private let textBinding: CjguiWindowTextBinding
    private let transfer: CjguiWindowSelectionTransfer
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let caretInput: CjguiWindowCaretInput
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let completionPublication: CjguiSelectionCompletionPublication
    private let detachedSourceReading: CjguiWindowDetachedSourceReading

    init(lifetime: CjguiWindowNativeLifetime, instanceToken: Int64, textBinding: CjguiWindowTextBinding,
        transfer: CjguiWindowSelectionTransfer, nativeOutcome: CjguiWindowNativeOutcome, caretInput: CjguiWindowCaretInput,
        selectionRestore: CjguiWindowSelectionRestoreState, completionPublication: CjguiSelectionCompletionPublication,
        detachedSourceReading: CjguiWindowDetachedSourceReading) {
        this.lifetime = lifetime
        this.instanceToken = instanceToken
        this.textBinding = textBinding
        this.transfer = transfer
        this.nativeOutcome = nativeOutcome
        this.caretInput = caretInput
        this.selectionRestore = selectionRestore
        this.completionPublication = completionPublication
        this.detachedSourceReading = detachedSourceReading
    }

    func current(): ?CjguiOwnerSelectionHandoff { return ownerSelectionHandoff }
    func beginStatus(): Int32 { return ownerHandoffBeginStatus }

    func isSelectionOnlyFor(identity: UInt64): Bool {
        if (identity == 0u64) { return false }
        if (let Some(handoff) <- ownerSelectionHandoff) {
            return handoff.identity == identity && handoff.purpose.isSelectionOnly()
        }
        return false
    }

    func clearAfterBoundaryAcknowledgement(): Unit { ownerSelectionHandoff = None }

    func acknowledgeCommandReceipt(identity: UInt64): Unit {
        if (let Some(handoff) <- ownerSelectionHandoff) {
            if (handoff.identity == identity) { handoff.acknowledgeCommandReceipt() }
        }
    }

    func recordCommandReceipt(identity: UInt64, receipt: CjguiOwnerCommandReceipt): Unit {
        if (let Some(handoff) <- ownerSelectionHandoff) {
            if (handoff.identity == identity) { handoff.recordCommandReceipt(receipt) }
        }
    }

    func associateRestore(semantic: CjguiTextSelectionTicket, requestId: Int64): Unit {
        if (let Some(handoff) <- ownerSelectionHandoff) {
            if (let Some(target) <- handoff.target) {
                if (semantic.contentVersion == target.version && semantic.selectionRevision == target.revision) {
                    handoff.associateRestore(requestId)
                }
            }
        }
    }

    @When[os == "macOS"]
    func beginSourceComposition(sessionToken: UInt64, instanceToken: Int64, event: InternalRendererPumpResult,
        receipt: CjguiTextSessionEdit, before: CjguiSourceSelectionSnapshot,
        installation: CjguiInstalledSelectionCompletion): UInt64 {
        let document = unsafe { LibC.mallocCString(before.documentId) }
        var status = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        var identity = 0u64
        try (resource = document.asResource()) {
            status = unsafe { cjgui_internal_renderer_begin_source_composition_handoff(sessionToken, event.compositionId,
                event.bindingEpoch, resource.value, before.sessionEpoch, UInt64(instanceToken),
                UInt64(receipt.contextEpoch), before.version, before.revision, before.anchorByte, before.focusByte,
                installation.transferId, inout identity) }
        }
        ownerHandoffBeginStatus = status
        if (status == CJGUI_INTERNAL_RENDERER_OK && identity != 0u64) {
            ownerSelectionHandoff = Some(CjguiOwnerSelectionHandoff(identity, before, receipt.contextEpoch,
                sourceCompletion: Some(installation)))
        }
        return identity
    }

    func traceBoundary(stage: String, changeCalled: Bool): Unit {
        let sessionToken = lifetime.sessionToken
        let textSessionBindingEpoch = textBinding.nativeEpoch
        let ownedTextSession = textBinding.session
        if (ownerBoundaryObservationCount >= 64 || getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) {
            return
        }
        ownerBoundaryObservationCount += 1
        let version = match (ownedTextSession) { case Some(value) => value.contentVersion(); case None => -1 }
        let transferId = match (transfer.active()) { case Some(value) => value.candidate.transferId; case None => 0u64 }
        cjguiTraceCaretInputSettlement(
            "CJGUI_OWNER_BOUNDARY mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
                "observation=${ownerBoundaryObservationCount} stage=${stage} change_called=${changeCalled} " +
                "session=${sessionToken} binding=${textSessionBindingEpoch} owner_version=${version} " +
                "active_transfer=${transferId} restore_pending=${selectionRestore.pending().isSome()} " +
                "transfer_pending=${transfer.prepared().isSome()} commit_active=${transfer.installInProgress()} " +
                "native_begin_status=${ownerHandoffBeginStatus}")
    }

    func validate(): Unit {
        let sessionToken = lifetime.sessionToken
        let textSessionBindingEpoch = textBinding.nativeEpoch
        let ownedTextSession = textBinding.session
        let handoff = match (ownerSelectionHandoff) {
            case Some(value) => value;
            case None => return
        }
        let session = match (ownedTextSession) {
            case Some(value) => value;
            case None =>
                this.retire("session_retired")
                return
        }
        let selected = session.sourceSelectionSnapshot()
        if (let Some(completed) <- handoff.installedCompletion) {
            if (selected.isNone() || !cjguiSameSourceChoice(selected.getOrThrow(), completed.sourceSelection) ||
                !session.selectionTicketMatches(completed.semantic) || completed.targetBindingEpoch !=
                textSessionBindingEpoch) {
                this.retire("completed_result_superseded")
            } else if (let Some(requested) <- handoff.requestedSemantic) {
                this.complete(completed, requested)
            }
            return
        }
        let expected = if (handoff.target.isSome()) {
            handoff.target
        } else {
            handoff.latestReceiptSelection
        }
        if (internalRendererOwnerHandoffState(sessionToken, handoff.identity) != CJGUI_INTERNAL_RENDERER_OK ||
            selected.isNone() || session.contextEpochValue() != handoff.context || selected.getOrThrow().documentId != handoff
            .before
            .documentId || selected.getOrThrow().sessionEpoch != handoff.before.sessionEpoch) {
            this.retire("source_or_native_identity_changed")
            return
        }
        if (expected.isSome()) {
            let actual = selected.getOrThrow()
            let wanted = expected.getOrThrow()
            if (actual.version != wanted.version || actual.revision != wanted.revision ||
                actual.anchorByte != wanted.anchorByte || actual.focusByte != wanted.focusByte) {
                this.retire("owner_choice_changed")
            }
        }
    }

    func retire(reason: String): Unit {
        let sessionToken = lifetime.sessionToken
        lastCompletedOwnerCommandReceipt = None
        if (let Some(handoff) <- ownerSelectionHandoff) {
            let cancelledSourceClick = isSelectionOnlyFor(caretInput.handoffIdentity()) &&
                caretInput.prefix().isSome() && caretInput.prefix().getOrThrow().isValidFor(35u32)
            let _ = internalRendererAbortOwnerHandoff(sessionToken, handoff.identity)
            ownerSelectionHandoff = None
            if (cancelledSourceClick) {
                // Retire this selector's managed side too. An independent
                // restore may be cancelled before any B or restore ID admits
                // an ACK. Finish the original input as refused, preserving
                // any native recovery payload under its original binding.
                let _ = caretInput.finish(3u32, this)
            } else {
                let _ = caretInput.collectRecovery()
            }
            cjguiTraceCaretInputSettlement(
                "CJGUI_OWNER_HANDOFF_RETIRE id=${handoff.identity} reason=${reason}")
            nativeOutcome.recordFailure("owner_handoff_retired_${reason.replace(":", "_")}")
        }
    }

    func beginSelectionChange(before: CjguiSourceSelectionSnapshot): CjguiOwnerChangeAdmission {
        if (!this.begin(before, 0u64, 0u64, CjguiOwnerHandoffPurpose.BodyMutation)) {
            if (cjguiOwnerSelectionNeverInstalledBootstrap(this.beginStatus(), completionPublication.installationSeen(),
                transfer.active().isSome())) {
                this.traceBoundary("never_installed_bootstrap", true)
                return CjguiOwnerChangeAdmission.Uninstalled
            }
            this.traceBoundary(cjguiOwnerSelectionBeginRefusalStage(transfer.active().isSome()), false)
            return CjguiOwnerChangeAdmission.Refused
        }
        return CjguiOwnerChangeAdmission.Prepared(this.current().getOrThrow().identity)
    }

    func begin(before: CjguiSourceSelectionSnapshot, nonce: UInt64, sequence: UInt64,
        purpose: CjguiOwnerHandoffPurpose): Bool {
        // Token, binding and active-proof availability were admitted together.
        // The actual installed receipt is observed at the original later point.
        let sessionToken = lifetime.sessionToken
        let textSessionBindingEpoch = textBinding.nativeEpoch
        let ownedTextSession = textBinding.session
        let hasActiveProof = transfer.active().isSome()
        let session = match (ownedTextSession) {
            case Some(value) => value;
            case None => return false
        }
        // Capture before any Sink/owner operation can advance the public
        // current identity. A pre-cutoff continuation keeps its original A.
        let source = if (ownerSelectionHandoff.isSome()) {
            ownerSelectionHandoff.getOrThrow().sourceCompletion
        } else {
            completionPublication.installedSelectionCompletion(textBinding, lifetime, transfer)
        }
        if (ownerSelectionHandoff.isNone() && source.isNone()) {
            ownerHandoffBeginStatus = if (!hasActiveProof) {
                CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED
            } else {
                CJGUI_INTERNAL_RENDERER_SCENE_STALE
            }
            nativeOutcome.recordFailure("owner_handoff_actual_A_unavailable_before_write")
            traceBoundary(if (!hasActiveProof) {
                "installed_completion_absent_no_active_proof" } else { "installed_completion_mismatch_active_proof" }, false)
            return false
        }
        let (status, identity) = internalRendererBeginOwnerHandoff(sessionToken, instanceToken,
            session.contextEpochValue(), textSessionBindingEpoch, before, nonce, sequence, purpose: purpose)
        ownerHandoffBeginStatus = status
        if (status != CJGUI_INTERNAL_RENDERER_OK || identity == 0u64) {
            nativeOutcome.recordFailure("owner_handoff_begin:${status}")
            traceBoundary("native_begin_refused", false)
            return false
        }
        if (ownerSelectionHandoff.isNone() || ownerSelectionHandoff.getOrThrow().identity != identity) {
            let predecessor = ownerSelectionHandoff
            let receipt: ?CjguiOwnerCommandReceipt = if (predecessor.isSome() && predecessor.getOrThrow().ownerReceiptAccepted) {
                predecessor.getOrThrow().ownerCommandReceipt
            } else { None }
            let presentationBefore: ?CjguiSourceSelectionSnapshot = if (receipt.isSome()) {
                Some(predecessor.getOrThrow().presentationBefore)
            } else { None }
            ownerSelectionHandoff = Some(
                CjguiOwnerSelectionHandoff(identity, before, session.contextEpochValue(), sourceCompletion: source,
                    presentationBefore: presentationBefore, precedingOwnerReceipt: receipt, purpose: purpose))
            cjguiTraceCaretInputSettlement(
                "CJGUI_OWNER_HANDOFF_SOURCE id=${identity} " +
                    "transfer=${source.getOrThrow().transferId} owner=${source.getOrThrow().sourceSelection.version} " +
                    "revision=${source.getOrThrow().sourceSelection.revision}")
        }
        return true
    }

    func seal(identity: UInt64, selected: ?CjguiSourceSelectionSnapshot, receipt: Int64):
        ?CjguiOwnerSelectionHandoff {
        let sessionToken = lifetime.sessionToken
        let ownedTextSession = textBinding.session
        let handoff = match (ownerSelectionHandoff) {
            case Some(value) => value;
            case None => return None
        }
        if (identity != handoff.identity) {
            return None
        }
        let target = match (selected) {
            case Some(value) => value;
            case None =>
                this.retire("accepted_result_selection_unavailable")
                return None
        }
        let session = match (ownedTextSession) { case Some(value) => value; case None =>
            this.retire("session_retired")
            return None }
        if (target.documentId != handoff.before.documentId || target.sessionEpoch != handoff.before.sessionEpoch ||
            session.contextEpochValue() != handoff.context || session.contentVersion() != target.version) {
            this.retire("result_identity_changed")
            return None
        }
        if (handoff.purpose.isSelectionOnly() && !handoff.purpose.acceptsTarget(handoff.before, target)) {
            this.retire("selection_only_result_mismatch")
            return None
        }
        let status = internalRendererSealOwnerHandoff(sessionToken, identity, target, receipt)
        handoff.rememberSeal(target, status == CJGUI_INTERNAL_RENDERER_OK)
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            return Some(handoff)
        } else if (status != CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
            this.retire("seal:${status}")
        }
        return None
    }

    func installationPending(initialTextFocus: CjguiWindowInitialTextFocus, includeCaretPrefix!: Bool = true): Bool {
        return transfer.installInProgress() || initialTextFocus.hasIntent() || selectionRestore.pending().isSome() ||
            transfer.prepared().isSome() || transfer.installedRangeSettlement().isSome() ||
            (includeCaretPrefix && caretInput.prefix().isSome()) || ownerSelectionHandoff.isSome()
    }

    func admitOwnerWrite(previous: ?CjguiSharedOperationOwnerWriteAdmission,
        initialTextFocus: CjguiWindowInitialTextFocus): CjguiSharedOperationOwnerWriteAdmission {
        let sessionToken = lifetime.sessionToken
        let unavailable = lifetime.closeStopsNewOwnerWork() || !lifetime.isOpen
        let ownedTextSession = textBinding.session
        let installationSeen = completionPublication.installationSeen() || transfer.active().isSome()
        let binding = Int64(sessionToken)
        if (unavailable) {
            return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                binding: binding, reason: "owner_window_closed")
        }
        if (let Some(original) <- previous) {
            if (original.binding != binding) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                    reason: "owner_window_replaced")
            }
            if (original.predecessor != 0u64 && original.predecessor != lastCompletedOwnerHandoffIdentity &&
                (ownerSelectionHandoff.isNone() ||
                ownerSelectionHandoff.getOrThrow().identity != original.predecessor)) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                    reason: "owner_predecessor_retired")
            }
        }
        if (let Some(handoff) <- ownerSelectionHandoff) {
            if (internalRendererOwnerHandoffState(sessionToken, handoff.identity) != CJGUI_INTERNAL_RENDERER_OK) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                    reason: "owner_predecessor_invalid")
            }
            return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.WaitOriginal,
                predecessor: handoff.identity, binding: binding)
        }
        if (internalRendererOwnerHandoffSupported() && ownedTextSession.isSome()) {
            if (this.installationPending(initialTextFocus)) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.WaitOriginal,
                    binding: binding, reason: "owner_selection_install_pending")
            }
            if (ownedTextSession.getOrThrow().sourceSelectionSnapshot().isNone()) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                    binding: binding, reason: "owner_source_choice_unavailable")
            }
            if (installationSeen &&
                completionPublication.installedSelectionCompletion(textBinding, lifetime, transfer).isNone()) {
                return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.TerminalRefusal,
                    binding: binding, reason: "owner_installed_source_unavailable")
            }
        }
        return CjguiSharedOperationOwnerWriteAdmission(CjguiSharedOperationOwnerWriteAdmissionKind.Ready,
            binding: binding)
    }

    func ownerCommandBusinessConversion(declared: Int64, actual: Int64, ownedTextSession: ?CjguiTextSession,
        textSessionBindingEpoch: UInt64): Bool {
        if (declared == actual) { return true }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
        let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        let receipt = if (ownerSelectionHandoff.isSome() && ownerSelectionHandoff.getOrThrow().ownerReceiptAccepted) {
            ownerSelectionHandoff.getOrThrow().ownerCommandReceipt
        } else { lastCompletedOwnerCommandReceipt }
        return receipt.isSome() && receipt.getOrThrow().convertsBusinessRevision(declared, actual,
            selected, session.contextEpochValue(), textSessionBindingEpoch)
    }

    func complete(completed: CjguiInstalledSelectionCompletion, requested: CjguiTextSelectionTicket): Unit {
        let sessionToken = lifetime.sessionToken
        let handoff = match (ownerSelectionHandoff) {
            case Some(value) => value;
            case None => return
        }
        let target = match (handoff.target) {
            case Some(value) => value;
            case None => return
        }
        if (!handoff.matchesCompletion(completed, requested)) {
            return
        }
        handoff.rememberCompletion(completed, requested)
        let status = internalRendererCompleteOwnerHandoff(sessionToken, handoff.identity, completed, target.revision)
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            let sourceReadingClick = isSelectionOnlyFor(caretInput.handoffIdentity())
            if (sourceReadingClick && caretInput.completionTransferId() == 0u64) {
                if (let Some(input) <- caretInput.prefix()) {
                    if (input.isValidFor(35u32)) {
                        // Independent source restores publish the same true B
                        // here, without the scene candidate's restore ID. Keep
                        // the original click alive until the owner pump settles B.
                        caretInput.retainCompletionTransfer(completed.transferId)
                    }
                }
            }
            cjguiTraceCaretInputSettlement(
                "CJGUI_OWNER_CANDIDATE_COMPLETED id=${handoff.identity} " +
                    "transfer=${completed.transferId} owner=${completed.sourceSelection.version} " +
                    "requested_revision=${requested.selectionRevision} adopted_revision=${completed.semantic.selectionRevision}")
            lastCompletedOwnerHandoffIdentity = handoff.identity
            lastCompletedOwnerCommandReceipt = if (handoff.ownerReceiptAccepted) { handoff.ownerCommandReceipt } else { None }
            if (let Some(receipt) <- lastCompletedOwnerCommandReceipt) { receipt.retirePresentedPredecessors() }
            ownerSelectionHandoff = None
            if (sourceReadingClick) {
                // The same accepted target now owns input. Reuse its actual
                // source viewport so retiring the reader does not expose the
                // top of the new mirror, away from the clicked line.
                detachedSourceReading.clear()
                let revealed = detachedSourceReading.measureOwnedMultilineSourceViewport(completed.targetNodeId,
                    target.focusByte, None)
                if (getVariable("CJGUI_SOURCE_VIEWPORT_TRACE").isSome()) {
                    println("CJGUI_SOURCE_READING_CLICK_REVEAL byte=${target.focusByte} transfer=${completed.transferId} applied=${revealed.isSome()}")
                }
            }
        } else if (status == CJGUI_INTERNAL_RENDERER_PRESENT_PENDING) {
            nativeOutcome.recordFailure("owner_handoff_completion_ack_pending")
        } else {
            this.retire("completion:${status}")
        }
    }
}
