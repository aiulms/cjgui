package cjgui

import std.collection.*
import std.env.*

/// Selection-restore request planning/validation, initial text-focus intent
/// pumping, installed-selection completion recording, explicit selection
/// publication planning, finish-restore cleanup planning and the restore
/// traces.
///
/// Split out of `CjguiComposableUiWindow` (task B18). Every declaration here is
/// package-private. The window stays the only writer of its own fields: each
/// helper reads the collaborators it is given, performs the same native or
/// collaborator calls in the same order, and returns one small value describing
/// the window scalars the caller must still apply. No helper creates a closure
/// or takes a callback, so the split adds no allocation and no symbol outside
/// this package; the closure-capturing calls stay in the window.

/// One command-republication decision for an installed selection completion.
/// `declarations` is always the complete accepted set; `stale` reports whether
/// any accepted binding still names another text-session epoch.
class CjguiInstalledSelectionCommandRepublishPlan {
    let stale: Bool
    let declarations: ArrayList<CjguiComposableUiCommand>

    init(stale: Bool, declarations: ArrayList<CjguiComposableUiCommand>) {
        this.stale = stale; this.declarations = declarations
    }
}

func cjguiPlanInstalledSelectionCommandRepublish(commandState: CjguiWindowCommandState,
    targetBindingEpoch: UInt64): CjguiInstalledSelectionCommandRepublishPlan {
    var stale = false
    let declarations = ArrayList<CjguiComposableUiCommand>()
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        declarations.add(binding.declaration)
        if (binding.identity.isNone() ||
            binding.identity.getOrThrow().textSessionBindingEpoch != targetBindingEpoch) {
            stale = true
        }
    }
    return CjguiInstalledSelectionCommandRepublishPlan(stale, declarations)
}

/// The recording result for one actual installed selection completion. `None`
/// with `statusApplied` false means no live transfer/choice was recorded and the
/// window keeps its previous native status and failure.
class CjguiInstalledSelectionRecordPlan {
    let completion: ?CjguiInstalledSelectionCompletion
    let pointerDispatch: ?CjguiMacTextPointerSelectionDispatch
    let statusApplied: Bool
    let nativeStatus: Int32
    let failure: String
    let published: ?CjguiInstalledSelectionCompletion

    init(completion: ?CjguiInstalledSelectionCompletion,
        pointerDispatch: ?CjguiMacTextPointerSelectionDispatch, statusApplied: Bool,
        nativeStatus: Int32, failure: String, published: ?CjguiInstalledSelectionCompletion) {
        this.completion = completion; this.pointerDispatch = pointerDispatch
        this.statusApplied = statusApplied; this.nativeStatus = nativeStatus
        this.failure = failure; this.published = published
    }

    static func missing(): CjguiInstalledSelectionRecordPlan {
        return CjguiInstalledSelectionRecordPlan(None, None, false, 0, "", None)
    }

    static func publishFailed(status: Int32): CjguiInstalledSelectionRecordPlan {
        return CjguiInstalledSelectionRecordPlan(None, None, true, status,
            "installed_owner_publication:${status}", None)
    }
}

/// Build and publish the immutable completion of the currently active transfer.
/// The window applies the returned native status, failure, owner-publication slot
/// and later pointer tail exactly where it applied them before.
func cjguiPlanInstalledSelectionRecord(requestId: Int64, session: CjguiTextSession,
    transfer: CjguiWindowSelectionTransfer, publication: CjguiSelectionCompletionPublication,
    sessionToken: UInt64, bindingEpoch: UInt64, ownedNodeId: Int64, ownedResourceId: Int64,
    ownedNodeKind: Int64): CjguiInstalledSelectionRecordPlan {
    let context = match (transfer.active()) {
        case Some(value) => value; case None => return CjguiInstalledSelectionRecordPlan.missing()
    }
    if (!context.active) { return CjguiInstalledSelectionRecordPlan.missing() }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value; case None => return CjguiInstalledSelectionRecordPlan.missing()
    }
    let semantic = session.freezeSelectionTicket()
    let completed = CjguiInstalledSelectionCompletion(requestId, sessionToken, selected, semantic,
        context.candidate, context.receipt, context.sourceBody, context.currentTargetBody,
        sourceSemantic: context.sourceSemantic)
    if (!publication.record(completed, selected, semantic, bindingEpoch, sessionToken)) {
        return CjguiInstalledSelectionRecordPlan.missing()
    }
    let status = internalRendererPublishInstalledSelectionOwner(completed)
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiInstalledSelectionRecordPlan.publishFailed(status)
    }
    let published: ?CjguiInstalledSelectionCompletion = if (completed.targetNodeId == ownedNodeId &&
        completed.targetResourceId == ownedResourceId &&
        completed.targetNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
        ownedNodeKind == completed.targetNodeKind) { Some(completed) } else { None }
    return CjguiInstalledSelectionRecordPlan(Some(completed), context.pointerDispatch, true, status,
        "", published)
}

/// The one terminal decision of the post-publication tail: an expired native
/// confirmation aborts before any owner trace or pointer completion runs.
class CjguiInstalledSelectionTailPlan {
    let failed: Bool
    let failure: String
    let pointerBasis: ?CjguiMacTextPointerSelectionDispatch

    init(failed: Bool, failure: String, pointerBasis: ?CjguiMacTextPointerSelectionDispatch) {
        this.failed = failed; this.failure = failure; this.pointerBasis = pointerBasis
    }
}

/// Apply the confirmation and pointer-completion obligations of an already
/// published completion. The caller owns the scroll-origin recording, the
/// installation-seen scalar, the pointer-basis memory write and the returned
/// completion.
func cjguiPlanInstalledSelectionTail(completed: CjguiInstalledSelectionCompletion,
    session: CjguiTextSession, ownedNodeId: Int64, ownedResourceId: Int64, ownedNodeKind: Int64,
    pointer: CjguiWindowPointerInput, pointerBasis: ?CjguiMacTextPointerSelectionDispatch,
    sessionToken: UInt64, budget: ?CjguiOwnerTurnBudget): CjguiInstalledSelectionTailPlan {
    let selected = completed.sourceSelection
    if (completed.targetNodeId == ownedNodeId &&
        completed.targetResourceId == ownedResourceId &&
        completed.targetNodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
        ownedNodeKind == completed.targetNodeKind && session.needsNativeSelectionRestore()) {
        let mirror = session.mirrorSnapshot()
        if (mirror.prepared && mirror.contentVersion == selected.version && mirror.sourceVersion == selected.version &&
            mirror.contextEpoch == completed.sourceContextEpoch && mirror.text == completed.targetBody &&
            !session.confirmNativeSelectionRestored(selected.version, completed.targetSelectionStart16,
                completed.targetSelectionEnd16)) {
            return CjguiInstalledSelectionTailPlan(true,
                "installed_source_selection_confirmation_failed", pointerBasis)
        }
    }
    // Both explicit/AUTO installs and candidate successor installs expose the
    // same immutable actual receipt. Never read current geometry here.
    // Optional fixed-slot projection of the same actual completion. This
    // replaces formatted input logs in the light return-wait experiment;
    // it never requests or modifies a selection, source or native state.
    if (getVariable("CJGUI_OWNER_RETURN_SOURCE_TRACE") == Some("1")) {
        let turn = match (budget) {
            case Some(turnBudget) => if (turnBudget.isActive()) { UInt64(turnBudget.turnIdentity()) }
                else { cjguiOrdinaryOwnerCostObservation.identity() }
            case None => cjguiOrdinaryOwnerCostObservation.identity()
        }
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
            UInt64(selected.version), completed.rendererSessionGeneration, 465u32, UInt64(completed.targetSceneVersion))
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
            UInt64(selected.anchorByte), completed.rendererSessionGeneration, 466u32, UInt64(completed.targetSceneVersion))
        let _ = cjguiOwnerTraceRecord(21u32, sessionToken, turn, completed.transferId,
            UInt64(selected.focusByte), completed.rendererSessionGeneration, 467u32, UInt64(completed.targetSceneVersion))
    }
    if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
        getStdOut().writeln("CJGUI_SELECTION_OWNER_RECEIPT mono_ns=${unsafe { cjgui_internal_renderer_owner_clock_ns() }} " +
            "session=${completed.windowSession} renderer_session=${completed.rendererSessionGeneration} window_instance=${completed.windowInstanceToken} " +
            "transfer=${completed.transferId} session_epoch=${selected.sessionEpoch} owner_version=${selected.version} owner_revision=${selected.revision} " +
            "source_anchor=${selected.anchorByte} source_focus=${selected.focusByte} context_epoch=${completed.sourceContextEpoch} " +
            "scene=${completed.targetSceneVersion} projection=${completed.targetProjectionVersion} binding=${completed.targetBindingEpoch} " +
            "node=${completed.targetNodeId} resource=${completed.targetResourceId} kind=${completed.targetNodeKind} " +
            "proxy_generation=${completed.targetProxyGeneration} native_selection_revision=${completed.targetSelectionRevision} " +
            "proxy_start16=${completed.targetSelectionStart16} proxy_end16=${completed.targetSelectionEnd16}")
    }
    var failure = ""
    if (let Some(original) <- pointerBasis) {
        if (original.nativeIdentity != 0u64) {
            let pointerStatus = internalRendererCompletePointerSelectionDispatch(original.nativeIdentity,
                completed, if (original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) { 1u8 } else { 0u8 })
            if (pointerStatus == CJGUI_INTERNAL_RENDERER_OK) {
                pointer.completeDispatch(original.nativeIdentity)
            } else {
                failure = "pointer_completion:${pointerStatus}"
                let _ = internalRendererRefusePointerSelectionDispatch(sessionToken, original.nativeIdentity)
            }
        }
    }
    return CjguiInstalledSelectionTailPlan(false, failure, pointerBasis)
}

/// The reaffirmation answer for an already pending plain restore request. The
/// retained case also carries the exact admission line the caller must emit in
/// its original trace position.
class CjguiTextSelectionRestoreRetention {
    let refusal: String
    let retainedId: Int64
    let message: String

    init(refusal: String, retainedId: Int64, message: String) {
        this.refusal = refusal; this.retainedId = retainedId; this.message = message
    }
}

/// A menu can close before an already mapped selection reaches native. Its
/// captured proxy range may still be the old installed range. The unchanged
/// semantic ticket is not a new selection: retain the mapped installation and
/// its publish callback instead of replacing them. `None` means no request is
/// pending; a non-negative `retainedId` is the reused request.
func cjguiPlanTextSelectionRestoreRetention(restore: CjguiWindowSelectionRestoreState,
    session: CjguiTextSession, bindingEpoch: UInt64, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
    value: String, start16: Int64, end16: Int64, initialTextFocusRestoreId: Int64,
    preserveInitialIntent: Bool): ?CjguiTextSelectionRestoreRetention {
    let request = match (restore.pending()) { case Some(value) => value; case None => return None }
    let reuseRefusal = request.reassertionRefusal(bindingEpoch,
        session.selectionTicketMatches(request.semantic), session.sourceSelectionSnapshot(),
        nodeId, resourceId, nodeKind, value, start16, end16,
        session.plainSelectionAnchorValue(), session.plainSelectionFocusValue(),
        preserveInitialIntent == (initialTextFocusRestoreId == request.id))
    if (reuseRefusal.size == 0) {
        return Some(CjguiTextSelectionRestoreRetention(reuseRefusal, request.id,
            "CJGUI_SEL_RESTORE_RETAIN id=${request.id} reason=${if (request.commitSourceSelection) { "mapped_restore_pending" } else { "same_restore_pending" }} " +
                "requested_proxy=${start16}:${end16} retained_proxy=${request.anchor16}:${request.focus16}"))
    }
    return Some(CjguiTextSelectionRestoreRetention(reuseRefusal, -1, ""))
}

/// Carry the admitted request through the caret prefix and owner handoff, then
/// emit the admission line. The window keeps the executable gate arming.
func cjguiFinishTextSelectionRestoreAdmission(restore: CjguiWindowSelectionRestoreState,
    caret: CjguiWindowCaretInput, handoff: CjguiWindowOwnerHandoff, nodeId: Int64, start16: Int64,
    end16: Int64, bindingEpoch: UInt64): Unit {
    if (caret.editApplied() && caret.prefix().isSome()) {
        caret.associateRestore(restore.latestRequestId())
    }
    if (handoff.current().isSome()) {
        handoff.associateRestore(restore.pending().getOrThrow().semantic, restore.latestRequestId())
    }
    getStdOut().writeln("CJGUI_SEL_RESTORE_REQ id=${restore.latestRequestId()} epoch=${bindingEpoch} node=${nodeId} sel=${start16}:${end16}")
    getStdOut().flush()
}

/// Everything one accepted source restore must know before it may retire its
/// predecessor: whether the same sealed owner choice is being re-mapped, the
/// caret prefix that decision preserves, the frozen choice the new request has
/// to carry, and the pointer/presentation dispatch it freezes.
class CjguiAcceptedSelectionRestorePlan {
    let sameChoice: Bool
    let sameCaretChoice: Bool
    let frozenChoice: ?CjguiSourceSelectionSnapshot
    let presentationRestore: ?CjguiPointerPresentationCommit
    let pointerDispatch: ?CjguiMacTextPointerSelectionDispatch
    let preservedPointerIdentity: UInt64

    init(sameChoice: Bool, sameCaretChoice: Bool, frozenChoice: ?CjguiSourceSelectionSnapshot,
        presentationRestore: ?CjguiPointerPresentationCommit,
        pointerDispatch: ?CjguiMacTextPointerSelectionDispatch, preservedPointerIdentity: UInt64) {
        this.sameChoice = sameChoice; this.sameCaretChoice = sameCaretChoice
        this.frozenChoice = frozenChoice; this.presentationRestore = presentationRestore
        this.pointerDispatch = pointerDispatch
        this.preservedPointerIdentity = preservedPointerIdentity
    }
}

func cjguiPlanAcceptedSelectionRestore(ticket: CjguiAcceptedSelectionTicket, sourceAnchor16: Int64,
    sourceFocus16: Int64, sourceCoordinatesAreBytes: Bool, session: CjguiTextSession,
    handoff: CjguiWindowOwnerHandoff, restore: CjguiWindowSelectionRestoreState,
    caret: CjguiWindowCaretInput, composition: CjguiWindowComposition,
    pointer: CjguiWindowPointerInput, context: CjguiWindowPointerContext): CjguiAcceptedSelectionRestorePlan {
    // An unmapped source restore and its accepted SourceMap restore may describe
    // the very same sealed owner choice. Retire only the former geometry
    // request, carrying the original producer barrier forward.
    let sameChoice = if (sourceCoordinatesAreBytes && handoff.current().isSome() &&
        restore.pending().isSome()) {
        let current = handoff.current().getOrThrow()
        let prior = restore.pending().getOrThrow()
        current.requestId == prior.id && session.selectionTicketMatches(prior.semantic) &&
            current.matchesRequestedChoice(ticket.semantic, sourceAnchor16, sourceFocus16)
    } else { false }
    let sameCaretChoice = sourceCoordinatesAreBytes &&
        cjguiPendingCaretSourceChoiceMatches(ticket, sourceAnchor16, sourceFocus16, caret, restore,
            Some(session))
    let frozenChoice = if (sameCaretChoice) {
        restore.pending().getOrThrow().frozenSourceChoice
    } else { session.sourceSelectionSnapshot() }
    let presentationRestore: ?CjguiPointerPresentationCommit = if (sourceCoordinatesAreBytes) {
        composition.pointerPresentationRestoreFor(ticket, frozenChoice, sourceAnchor16, sourceFocus16)
    } else { None }
    let pointerDispatch = pointer.freezeMacTextRestoreDispatch(context, ticket, frozenChoice,
        sourceAnchor16, sourceFocus16, sourceCoordinatesAreBytes)
    let preservedPointerIdentity = match (pointerDispatch) {
        case Some(value) => value.nativeIdentity
        case None => 0u64
    }
    return CjguiAcceptedSelectionRestorePlan(sameChoice, sameCaretChoice, frozenChoice,
        presentationRestore, pointerDispatch, preservedPointerIdentity)
}

/// Retire or retain the one-shot opening intent before a scene can restore it.
/// `retire` asks the caller to clear the intent; otherwise `session` is the bound
/// session whose node the caller may still queue.
class CjguiInitialTextFocusPumpPlan {
    let retire: Bool
    let session: ?CjguiTextSession

    init(retire: Bool, session: ?CjguiTextSession) {
        this.retire = retire; this.session = session
    }
}

func cjguiPlanInitialTextFocusIntent(ticket: CjguiTextSelectionTicket, session: ?CjguiTextSession,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64, ownedNodeId: Int64,
    ownedResourceId: Int64, ownedNodeKind: Int64): CjguiInitialTextFocusPumpPlan {
    let bound = match (session) {
        case Some(value) => value
        case None => return CjguiInitialTextFocusPumpPlan(true, None)
    }
    let _ = bound.refreshMirror()
    if (!bound.isBound() || !bound.selectionTicketMatches(ticket)) {
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            let current = bound.freezeSelectionTicket()
            println("CJGUI_FIRST_FOCUS_TICKET phase=retired context=${ticket.contextEpoch}:${current.contextEpoch} " +
                "mirror=${ticket.mirrorRevision}:${current.mirrorRevision} " +
                "content=${ticket.contentVersion}:${current.contentVersion} " +
                "source=${ticket.sourceVersion}:${current.sourceVersion} " +
                "selection=${ticket.selectionRevision}:${current.selectionRevision}")
        }
        return CjguiInitialTextFocusPumpPlan(true, None)
    }
    if (focusedNodeId > 0 && (focusedNodeId != ownedNodeId ||
        focusedResourceId != ownedResourceId || focusedNodeKind != ownedNodeKind)) {
        return CjguiInitialTextFocusPumpPlan(true, None)
    }
    return CjguiInitialTextFocusPumpPlan(false, Some(bound))
}

/// The one-shot opening intent retained before the first scene exists.
class CjguiInitialTextFocusRetention {
    let issued: Bool
    let ticket: ?CjguiTextSelectionTicket

    init(issued: Bool, ticket: ?CjguiTextSelectionTicket) {
        this.issued = issued; this.ticket = ticket
    }
}

/// Freeze the exact opening ticket and report it; the window keeps the issued
/// flag and the restore slot, so this observation cannot re-arm itself.
func cjguiPlanInitialTextFocusRetention(session: ?CjguiTextSession): CjguiInitialTextFocusRetention {
    let bound = match (session) {
        case Some(value) => value
        case None => return CjguiInitialTextFocusRetention(false, None)
    }
    if (!bound.isBound()) { return CjguiInitialTextFocusRetention(false, None) }
    let ticket = bound.freezeSelectionTicket()
    getStdOut().writeln("CJGUI_FIRST_FOCUS_INTENT phase=retained before_scene=true")
    if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
        println("CJGUI_FIRST_FOCUS_TICKET phase=frozen context=${ticket.contextEpoch} mirror=${ticket.mirrorRevision} " +
            "content=${ticket.contentVersion} source=${ticket.sourceVersion} selection=${ticket.selectionRevision}")
    }
    getStdOut().flush()
    return CjguiInitialTextFocusRetention(true, Some(ticket))
}

/// The accepted node must still be the owned text surface with this mirror.
func cjguiInitialTextFocusNodeEligible(scene: CjguiComposableUiScene, session: CjguiTextSession,
    ownedNodeId: Int64, ownedResourceId: Int64, ownedNodeKind: Int64): Bool {
    let node = scene.nodeForId(ownedNodeId)
    if (node.nodeId != ownedNodeId || node.resourceId != ownedResourceId ||
        node.nodeKind != ownedNodeKind || node.value != session.mirrorText() ||
        !session.selectionCoordinatesMatchMirror()) { return false }
    return true
}

/// Read the one live completion for the current owner choice. The publication
/// slot is cleared only when its transfer no longer matches the accepted one;
/// reading never revives a ticket or authorizes input.
func cjguiInstalledSelectionCompletion(publication: CjguiSelectionCompletionPublication,
    session: ?CjguiTextSession, bindingEpoch: UInt64, sessionToken: UInt64,
    transfer: CjguiWindowSelectionTransfer): ?CjguiInstalledSelectionCompletion {
    let bound = match (session) { case Some(value) => value; case None => return None }
    let selected = match (bound.sourceSelectionSnapshot()) {
        case Some(value) => value; case None => return None
    }
    let completion = publication.current(selected, bound.freezeSelectionTicket(), bindingEpoch,
        sessionToken)
    if (let Some(value) <- completion) {
        if (cjguiAcceptedSelectionTransferId(value.targetNodeId, value.targetResourceId, transfer,
            bindingEpoch) != value.transferId) {
            publication.clear()
            return None
        }
    }
    return completion
}

/// Deliver complete records to the actual consumer, then acknowledge removal.
/// The method name remains compatible; logging alone never ACKs.
func cjguiDrainSourceInstallRecoveryLog(controller: CjguiComposableUiController,
    sessionToken: UInt64): Int64 {
    if (!internalRendererWindowsSourceSettlementSupported()) { return 0 }
    let receiver = match (controller as CjguiComposableUiSourceRecoveryProvider) {
        case Some(value) => value
        case None => return 0
    }
    var accepted: Int64 = 0
    while (accepted < 64) {
        let (status, pending) = internalRendererPeekSourceInstallRecovery(sessionToken)
        if (status != CJGUI_INTERNAL_RENDERER_OK || pending.isNone()) { break }
        let record = pending.getOrThrow()
        try {
            if (!receiver.receiveSourceInstallRecovery(record)) { break }
        } catch (error: Exception) { break }
        if (internalRendererAckSourceInstallRecovery(sessionToken, record.recordId) !=
            CJGUI_INTERNAL_RENDERER_OK) { break }
        accepted += 1
    }
    return accepted
}

/// The pre-settlement work of one finished restore request. `abortRetained` means
/// the native transfer refused retirement: the caller traces the wait and returns
/// with the request still pending. `matched` says the pending request is this id
/// and its native settlement still has to run.
class CjguiSelectionRestoreSettlementPlan {
    let matched: Bool
    let abortRetained: Bool

    init(matched: Bool, abortRetained: Bool) {
        this.matched = matched; this.abortRetained = abortRetained
    }
}

func cjguiPlanSelectionRestoreSettlement(id: Int64, reason: String, preservePointerIdentity: UInt64,
    restore: CjguiWindowSelectionRestoreState, transfer: CjguiWindowSelectionTransfer,
    caret: CjguiWindowCaretInput, budget: ?CjguiOwnerTurnBudget,
    sessionToken: UInt64): CjguiSelectionRestoreSettlementPlan {
    let request = match (restore.pending()) { case Some(value) => value; case None => return CjguiSelectionRestoreSettlementPlan(false, false) }
    if (request.id != id) { return CjguiSelectionRestoreSettlementPlan(false, false) }
    if (reason != "installed") {
        if (let Some(original) <- request.pointerDispatch) {
            if ((original.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                    original.nativeIdentity != 0u64 && original.nativeIdentity != preservePointerIdentity) ||
                (original.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE &&
                    reason != "superseded" && reason != "human_selection_superseded")) {
                let _ = internalRendererRefusePointerSelectionDispatch(sessionToken, original.nativeIdentity)
            }
        }
    }
    if (restore.transferId() != 0u64) {
        if (reason != "installed" && !transfer.abort(restore.transferId(), sessionToken, caret)) {
            return CjguiSelectionRestoreSettlementPlan(true, true)
        }
        restore.clearTransfer()
        transfer.clearPrepared()
    }
    if (let Some(turnBudget) <- budget) {
        turnBudget.releasePreparedOwner(sessionToken + 0x8000000000000000u64)
    }
    return CjguiSelectionRestoreSettlementPlan(true, false)
}

func cjguiTraceSelectionRestoreWait(id: Int64, reason: String,
    restore: CjguiWindowSelectionRestoreState, sceneVersion: Int64, nativeStatus: Int32): Unit {
    let enabled = match (getVariable("CJGUI_TRACE_IME_PUMP")) {
        case Some(value) => value == "1"
        case None => false
    }
    if (enabled) {
        getStdOut().writeln("CJGUI_SEL_RESTORE_WAIT id=${id} attempts=${restore.attemptCount()} scene=${sceneVersion} reason=${reason} native_status=${nativeStatus}")
        getStdOut().flush()
    }
}

/// The updated bounded defer-trace slot, returned only when this reason was
/// actually reported.
class CjguiSelectionRestoreGateTrace {
    let key: String
    let count: Int64

    init(key: String, count: Int64) {
        this.key = key; this.count = count
    }
}

func cjguiTraceSelectionRestoreGate(reason: String, restore: CjguiWindowSelectionRestoreState,
    sceneVersion: Int64, transferId: UInt64, budget: ?CjguiOwnerTurnBudget, previousKey: String,
    previousCount: Int64): ?CjguiSelectionRestoreGateTrace {
    if (getVariable("CJGUI_TRACE_RESTORE_DEFER") != Some("1") || previousCount >= 48) { return None }
    let request = match (restore.pending()) { case Some(value) => value; case None => return None }
    let key = "${request.id}:${reason}"
    if (key == previousKey) { return None }
    let remaining = if (let Some(turnBudget) <- budget) { turnBudget.remainingMicroseconds() } else { -1 }
    println("CJGUI_SELECTION_RESTORE_GATE id=${request.id} reason=${reason} scene=${sceneVersion} " +
        "budget_us=${remaining} transfer=${transferId}")
    return Some(CjguiSelectionRestoreGateTrace(key, previousCount + 1))
}