package cjgui

/// Owner-selection change admission, held-caret command receipts, candidate
/// selection observation and Windows gesture completion reading, extracted from
/// `CjguiComposableUiWindow` (task B17).
///
/// The window stays the single writer of the owner handoff, the caret FIFO, the
/// selection transfer/restore state and the Windows gesture slots. Every helper
/// here receives facts its caller already read and answers with a precondition,
/// a native reason or a small plan the host applies at the original point of its
/// sequence. No helper takes, stores or allocates a callback: the owner `change`
/// closure is still invoked exactly once by the window itself, so this split can
/// neither move the invocation nor retain a reference to it.

// -------------------------------------------------------------------------
// Pure-selection move target verdict.
// -------------------------------------------------------------------------

/// The native fact a refused selection-only target names, or None when that
/// target may be sealed. A missing target is not a mismatch: the two retirements
/// report different native observations and must not be merged.
func cjguiSelectionOnlyTargetRefusal(target: ?CjguiSourceSelectionSnapshot, contextUnchanged: Bool,
    contentVersionUnchanged: Bool, before: CjguiSourceSelectionSnapshot): ?String {
    let selected = match (target) {
        case Some(value) => value
        case None => return Some("selection_only_target_missing")
    }
    if (!contextUnchanged || !contentVersionUnchanged ||
        !CjguiOwnerHandoffPurpose.SelectionOnly.acceptsTarget(before, selected)) {
        return Some("selection_only_result_mismatch")
    }
    return None
}

// -------------------------------------------------------------------------
// Owner handoff slot identity.
// -------------------------------------------------------------------------

/// Whether this exact identity's successor is sealed. A retired, replaced or
/// target-less handoff is not sealed even while its identity still matches.
func cjguiOwnerHandoffSealed(current: ?CjguiOwnerSelectionHandoff, identity: UInt64): Bool {
    let handoff = match (current) {
        case Some(value) => value
        case None => return false
    }
    return handoff.identity == identity && handoff.target.isSome()
}

/// The owned multiline node needs its own source restore only while no
/// presentation session owns the visible node; a presented node restores there.
func cjguiOwnedSelectionRestoreRequired(nodeKind: Int64, presentationNodeId: Int64): Bool {
    return nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && presentationNodeId < 0
}

// -------------------------------------------------------------------------
// Owner body-mutation admission.
// -------------------------------------------------------------------------

/// What a body-mutation boundary must do before its owner may run. `direct`
/// keeps the unbound call and that call's applied flag, `forwardCaret` leaves
/// the accepted caret FIFO as the only caller that may answer this change, and
/// `refusalStage` is the exact trace stage a refused boundary reports.
class CjguiTextOwnerBoundary {
    let direct: Bool
    let forwardCaret: Bool
    let refusalStage: ?String

    init(direct: Bool, forwardCaret: Bool, refusalStage: ?String) {
        this.direct = direct
        this.forwardCaret = forwardCaret
        this.refusalStage = refusalStage
    }
}

/// Admission of one owner body mutation in the original guard order. An unbound
/// or unsupported window is not an owner boundary at all. `caretEventKind` is 0
/// when no caret input is held; no caret event kind is 0.
func cjguiTextOwnerBoundary(supported: Bool, sessionBound: Bool, installInProgress: Bool,
    closing: Bool, caretDispatching: Bool, caretEventKind: UInt32,
    installationPending: Bool): CjguiTextOwnerBoundary {
    if (!supported || !sessionBound) { return CjguiTextOwnerBoundary(true, false, None) }
    if (installInProgress) { return CjguiTextOwnerBoundary(false, false, Some("selection_commit_active")) }
    if (closing) { return CjguiTextOwnerBoundary(false, false, Some("window_closing")) }
    if (caretDispatching && caretEventKind == 34u32) { return CjguiTextOwnerBoundary(false, true, None) }
    if (installationPending) {
        return CjguiTextOwnerBoundary(false, false, Some("original_install_or_input_pending"))
    }
    return CjguiTextOwnerBoundary(false, false, None)
}

/// Whether a failed native begin may still run the owner directly. With no
/// installed A there is no old admitted text stream, so the normal first-focus
/// path still establishes its actual source; an installed source may not.
func cjguiOwnerSelectionNeverInstalledBootstrap(beginStatus: Int32, installationSeen: Bool,
    transferActive: Bool): Bool {
    return beginStatus == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED && !installationSeen && !transferActive
}

/// The trace stage a refused begin reports. It distinguishes a stale installed
/// source from an unavailable native begin; the bootstrap case never asks.
func cjguiOwnerSelectionBeginRefusalStage(transferActive: Bool): String {
    return if (transferActive) { "installed_source_or_native_begin_unavailable" } else { "native_begin_unavailable" }
}

// -------------------------------------------------------------------------
// Owner receipt and settlement planning.
// -------------------------------------------------------------------------

/// One owner-callback receipt plan: retire with this native reason and answer
/// `result`, or continue to the target check.
class CjguiOwnerSelectionReceipt {
    let retireReason: ?String
    let result: Bool

    init(retireReason: ?String, result: Bool) {
        this.retireReason = retireReason
        this.result = result
    }
}

/// Receipt planning for one owner callback. The owner's own applied flag is the
/// only fact that may answer false here. A receipt that does not continue this
/// operation's version is a mismatch, never a silent success, and it still
/// reports the owner's applied flag.
func cjguiOwnerSelectionReceiptPlan(applied: Bool, beforeVersion: Int64, receiptBefore: Int64,
    receiptAfter: Int64): CjguiOwnerSelectionReceipt {
    if (!applied) { return CjguiOwnerSelectionReceipt(Some("owner_no_change"), false) }
    if (receiptBefore != beforeVersion || receiptAfter <= receiptBefore) {
        return CjguiOwnerSelectionReceipt(Some("owner_receipt_mismatch"), true)
    }
    return CjguiOwnerSelectionReceipt(None, true)
}

/// The post-owner settlement of one body mutation: either the session published
/// a different version than the receipt, or this exact target is sealed. `draft`
/// is the one recovery-draft fact; that draft applies only to a byte-identical
/// original selection, so a moved selection can never carry it.
class CjguiOwnerSelectionSettlement {
    let superseded: Bool
    let draft: Bool
    let target: ?CjguiSourceSelectionSnapshot

    init(superseded: Bool, draft: Bool, target: ?CjguiSourceSelectionSnapshot) {
        this.superseded = superseded
        this.draft = draft
        this.target = target
    }
}

/// Decide the target the owner actually published; the owner separately verifies
/// the recovery before submitting it.
func cjguiOwnerSelectionSettlement(selected: ?CjguiSourceSelectionSnapshot, receiptVersion: Int64,
    recoveryDraft: UInt64, before: CjguiSourceSelectionSnapshot): CjguiOwnerSelectionSettlement {
    let target = match (selected) {
        case Some(value) => value
        case None => return CjguiOwnerSelectionSettlement(true, false, None)
    }
    if (target.version != receiptVersion) { return CjguiOwnerSelectionSettlement(true, false, None) }
    return CjguiOwnerSelectionSettlement(false,
        recoveryDraft != 0u64 && cjguiOpeningRecoveryDraftTargetUnchanged(before, target), Some(target))
}

/// Whether the recovery draft still belongs to this operation's original
/// selection. The owner separately verifies the recovery before submitting it.
func cjguiOpeningRecoveryDraftTargetUnchanged(before: CjguiSourceSelectionSnapshot,
    target: CjguiSourceSelectionSnapshot): Bool {
    return target.documentId == before.documentId && target.sessionEpoch == before.sessionEpoch &&
        target.viewGeneration == before.viewGeneration && target.revision == before.revision &&
        target.anchorByte == before.anchorByte && target.focusByte == before.focusByte
}

// -------------------------------------------------------------------------
// Caret-aware owner command receipts.
// -------------------------------------------------------------------------

/// Whether this caret command may use the presented predecessor. An unaccepted
/// or non-extending predecessor is refused before any native presentation
/// retires; an admitted one retires exactly that presentation once.
func cjguiOwnerCommandPredecessorRetired(previous: ?CjguiOwnerSelectionHandoff, sequence: UInt64,
    selected: CjguiSourceSelectionSnapshot, currentContext: Int64, currentBinding: UInt64,
    sessionToken: UInt64): Bool {
    let handoff = match (previous) {
        case Some(value) => value
        case None => return true
    }
    if (!handoff.ownerReceiptAccepted) { return false }
    let extendsPresentation = match (handoff.ownerCommandReceipt) {
        case Some(receipt) => receipt.isTailFor(sequence, selected, currentContext, currentBinding)
        case None => false
    }
    if (!extendsPresentation) { return false }
    return internalRendererRetireOwnerCommandPresentation(sessionToken, handoff.identity) == CJGUI_INTERNAL_RENDERER_OK
}

/// Receipt comparison for a caret owner command. A history command moves by
/// exactly one content version when applied and by none on a no-op; anything
/// else is a mismatch that keeps the owner's answer but not the handoff.
func cjguiCaretOwnerReceiptMatches(applied: Bool, beforeVersion: Int64, receiptBefore: Int64,
    receiptAfter: Int64): Bool {
    if (receiptBefore != beforeVersion) { return false }
    return if (applied) { beforeVersion != Int64.Max && receiptAfter == beforeVersion + 1 }
        else { receiptAfter == beforeVersion }
}

/// Whether this sealed command receipt still belongs to the exact handoff. A
/// receipt that a later handoff replaced must not be recorded.
func cjguiOwnerCommandReceiptHeld(valid: Bool, current: ?CjguiOwnerSelectionHandoff,
    identity: UInt64): Bool {
    if (!valid) { return false }
    return match (current) {
        case Some(value) => value.identity == identity
        case None => false
    }
}

// -------------------------------------------------------------------------
// Selection-gesture completion reading.
// -------------------------------------------------------------------------

/// One read-only reading of the popped original gesture. Only `OwnerCandidate`
/// leaves the current choice to be compared; every other reading is a refusal
/// with its own native reason.
enum CjguiSelectionGestureReading {
    | Unavailable
    | NoGesture
    | PendingOwner
    | Cancelled
    | EnqueueFailed
    | OwnerRefused
    | CompletionMissing
    | OwnerCandidate

    /// The exact reason reported for this reading, or None when the caller must
    /// still prove the signed choice is the current original one.
    func refusalReason(): ?String {
        return match (this) {
            case Unavailable => Some("gesture_unavailable")
            case NoGesture => Some("gesture_none")
            case PendingOwner => Some("pending_gesture_owner")
            case Cancelled => Some("gesture_cancelled")
            case EnqueueFailed => Some("gesture_enqueue_failed")
            case OwnerRefused => Some("gesture_owner_refused")
            case CompletionMissing => Some("gesture_completion_unavailable")
            case OwnerCandidate => None
        }
    }
}

/// Read the native gesture fact (19 UInt64 slots: [1] serial, [15] owner state)
/// without querying live selection geometry. A signed identity only counts while
/// it equals the fact this slot signed, so a newer gesture cannot inherit an
/// older completion.
func cjguiReadSelectionGesture(windowOpen: Bool, fact: Array<UInt64>, signedIdentity: Array<UInt64>,
    signedRequest: ?CjguiSelectionGeometryRequest): CjguiSelectionGestureReading {
    if (!windowOpen || fact.size != 19) { return CjguiSelectionGestureReading.Unavailable }
    if (fact[1] == 0u64) { return CjguiSelectionGestureReading.NoGesture }
    if (fact[15] == 1u64 || fact[15] == 2u64) { return CjguiSelectionGestureReading.PendingOwner }
    if (fact[15] == 5u64) { return CjguiSelectionGestureReading.Cancelled }
    if (fact[15] == 6u64) { return CjguiSelectionGestureReading.EnqueueFailed }
    if (fact[15] != 3u64) { return CjguiSelectionGestureReading.OwnerRefused }
    var sameFact = signedIdentity.size == fact.size
    if (sameFact) {
        for (i in 0..fact.size) { if (signedIdentity[i] != fact[i]) { sameFact = false } }
    }
    if (!sameFact || signedRequest.isNone()) {
        return CjguiSelectionGestureReading.CompletionMissing
    }
    return CjguiSelectionGestureReading.OwnerCandidate
}

/// The completion belongs to the frozen original only while that exact choice is
/// still current; a superseding live choice is another gesture, never this
/// completion.
func cjguiSelectionGestureCompletionSuperseded(original: CjguiSelectionGeometryRequest,
    current: ?CjguiSelectionGeometryRequest): Bool {
    return match (current) {
        case Some(value) => !cjguiSameSelectionGeometryRequest(original, value)
        case None => true
    }
}

/// A popped original MOVE fact decides only the event that produced it: slots 3
/// (kind), 15 (owner state) and 4/5/6/8/11/12 (node identity and both 16-bit
/// ends) must equal the dispatched event.
@When[os == "Windows"]
func cjguiSelectionGestureFactMatches(fact: Array<UInt64>, event: InternalRendererPumpResult): Bool {
    return fact.size == 19 && fact[3] == 3u64 && fact[15] == 2u64 &&
        fact[4] == event.nodeId && fact[5] == UInt64(event.resourceId) &&
        fact[6] == UInt64(event.nodeKind) && fact[8] == event.projectionVersion &&
        fact[11] == UInt64(event.selectionStart) && fact[12] == UInt64(event.selectionEnd)
}

/// The accepted flag answers only for this frozen choice of the same event: the
/// source choice must have been accepted and must still be this event's node,
/// resource, kind and directed 16-bit endpoints.
@When[os == "Windows"]
func cjguiSelectionGestureChoiceAccepted(acceptedSourceChoice: Bool,
    choice: ?CjguiSelectionGeometryRequest, event: InternalRendererPumpResult): Bool {
    let frozen = match (choice) {
        case Some(value) => value
        case None => return false
    }
    return acceptedSourceChoice && frozen.nodeId == Int64(event.nodeId) &&
        frozen.resourceId == event.resourceId && frozen.nodeKind == Int64(event.nodeKind) &&
        frozen.anchor16 == Int64(event.selectionStart) && frozen.focus16 == Int64(event.selectionEnd)
}

// -------------------------------------------------------------------------
// Candidate selection observation.
// -------------------------------------------------------------------------

/// The common source/range observation of a candidate node: its own mirror must
/// equal the node value. A visual SourceMap needs its own supplied mapping and
/// cannot borrow this mirror by equality.
@When[os == "Windows"]
func cjguiCandidateSelectionObservation(root: CjguiComposableUiNode,
    request: CjguiSelectionGeometryRequest): ?CjguiSelectionGeometryRequest {
    let node = match (cjguiFindSelectionObservationNode(root, request.nodeId)) {
        case Some(value) => value
        case None => return None
    }
    if (node.nodeKind != request.nodeKind || node.resourceId != request.resourceId ||
        node.value != request.mirror.text) { return None }
    return Some(request)
}
