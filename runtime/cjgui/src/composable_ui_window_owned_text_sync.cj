package cjgui

/// Owned-text horizontal navigation, plain-selection proxy synchronisation,
/// terminal Present selection-handoff retirement and the first source-stale
/// trace, extracted from `CjguiComposableUiWindow`.
///
/// The window stays the single owner of every mutable scalar it declares.
/// Each helper below receives the values it may read and returns a small plan
/// that the host applies at its original point in the sequence (refresh
/// request, focused-selection write, bookmark refresh, ticket signature,
/// restore finish). Nothing here registers a callback or allocates a closure,
/// so a sync decision cannot outlive the window state that produced it.

/// The owned text surface: the exact input-node identity the window's session
/// is bound to. One rule answers both questions every sync helper asks —
/// whether an accepted-layout node is still this surface, and whether the
/// window's real responder is still on it.
struct CjguiOwnedTextSurface {
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64

    init(nodeId: Int64, resourceId: Int64, nodeKind: Int64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
    }

    func matches(node: CjguiComposableUiLayoutNode): Bool {
        return node.nodeId == nodeId && node.resourceId == resourceId && node.nodeKind == nodeKind
    }

    func hasFocus(focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Bool {
        return focusedNodeId == nodeId && focusedResourceId == resourceId && focusedNodeKind == nodeKind
    }
}

// -------------------------------------------------------------------------
// Horizontal visual navigation on the accepted layout.
// -------------------------------------------------------------------------

/// Decision for one visual horizontal neighbour query, plus the exact stop the
/// window must retain as its next candidate.
struct CjguiAcceptedHorizontalNeighborPlan {
    let result: CjguiVisualNeighborResult
    let candidate: ?CjguiAcceptedTextPosition

    init(result: CjguiVisualNeighborResult, candidate: ?CjguiAcceptedTextPosition) {
        this.result = result
        this.candidate = candidate
    }
}

/// Visual left/right neighbour of one accepted caret position. The caller has
/// already proven the node/text binding and resolved `start`; a `Ready` result
/// also carries the stop the window records, so the returned result and the
/// retained candidate cannot disagree. `AtBoundary` is the proven visual edge
/// (the same byte), never a failed query.
func cjguiPlanAcceptedLayoutHorizontalNeighbor(sessionToken: UInt64, nodeId: Int64, left: Bool,
    start: CjguiAcceptedTextPosition): CjguiAcceptedHorizontalNeighborPlan {
    if (start.status != CJGUI_INTERNAL_RENDERER_OK) {
        let reason = cjguiTextGeometryReasonForStatus(start.status)
        return CjguiAcceptedHorizontalNeighborPlan(if (start.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
            CjguiVisualNeighborResult.NeedPrepare(reason)
        } else { CjguiVisualNeighborResult.Rejected(reason) }, None)
    }
    let target = cjguiQueryAcceptedPosition(sessionToken, nodeId, start.sceneVersion, 2u32,
        start.displayByte, start.affinity, start.layoutLease, start.stopId, !left, start.x, start.y)
    if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiAcceptedHorizontalNeighborPlan(
            CjguiVisualNeighborResult.Rejected(cjguiTextGeometryReasonForStatus(target.status)), None)
    }
    if (target.atBoundary) {
        return CjguiAcceptedHorizontalNeighborPlan(CjguiVisualNeighborResult.AtBoundary, None)
    }
    return CjguiAcceptedHorizontalNeighborPlan(
        CjguiVisualNeighborResult.Ready(target.displayByte, target.affinity), Some(target))
}

// -------------------------------------------------------------------------
// Plain-selection proxy sync.
// -------------------------------------------------------------------------

/// Only a newly accepted choice in this original binding invalidates the
/// selection projection. Endpoint equality does not erase its new revision;
/// rejected/no-change intents and a different owner/mirror do not create one.
func cjguiPlainSelectionChangedInBinding(session: CjguiTextSession, binding: UInt64,
    before: CjguiTextSelectionTicket, beforeSource: ?CjguiSourceSelectionSnapshot,
    bindingEpoch: UInt64, ownerNodeId: Int64): Bool {
    if (binding != bindingEpoch || !session.isBound() || session.boundNode() != ownerNodeId) { return false }
    let after = session.freezeSelectionTicket()
    if (after.contextEpoch != before.contextEpoch || after.mirrorRevision != before.mirrorRevision ||
        after.contentVersion != before.contentVersion || after.sourceVersion != before.sourceVersion ||
        after.selectionRevision == before.selectionRevision) { return false }
    let afterSource = session.sourceSelectionSnapshot()
    return match ((beforeSource, afterSource)) {
        case (Some(a), Some(b)) =>
            a.documentId == b.documentId && a.sessionEpoch == b.sessionEpoch &&
            a.viewGeneration == b.viewGeneration && a.version == b.version &&
            a.revision == before.selectionRevision && b.revision == after.selectionRevision
        case (None, None) => true
        case _ => false
    }
}

/// Result of one plain-selection proxy push. The window performs the scalar
/// writes and the bookmark refresh, so this helper stays a decision plus one
/// native restore call.
enum CjguiOwnedPlainSelectionPush {
    | Idle
    | RefreshRequired
    | Installed(Int64, Int64, CjguiComposableUiLayoutNode)
}

/// Push the session's current plain selection to the owned proxy after a
/// selection-only intent. The accepted scene and body are unchanged, so the
/// same accepted identity restores it directly; anything else hands the turn
/// back to the window's accepted-boundary chain through a refresh.
func cjguiSyncOwnedPlainSelectionToProxy(session: CjguiTextSession, surface: CjguiOwnedTextSurface,
    node: CjguiComposableUiLayoutNode, focusInstalled: Bool, sceneVersion: Int64,
    sessionToken: UInt64): CjguiOwnedPlainSelectionPush {
    if (!session.needsNativeSelectionRestore() || session.boundNode() != surface.nodeId || !focusInstalled) {
        return CjguiOwnedPlainSelectionPush.Idle
    }
    let mirror = session.mirrorSnapshot()
    if (!surface.matches(node) || node.value != mirror.text || !mirror.prepared) {
        return CjguiOwnedPlainSelectionPush.RefreshRequired
    }
    let selected = session.selection16()
    let nativeSelection = internalRendererRestoreComposableSelection(sessionToken, node.nodeId,
        node.resourceId, node.nodeKind, sceneVersion, node.value, selected[0], selected[1])
    if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK &&
        session.confirmNativeSelectionRestored(mirror.contentVersion, nativeSelection[1], nativeSelection[2])) {
        return CjguiOwnedPlainSelectionPush.Installed(nativeSelection[1], nativeSelection[2], node)
    }
    return CjguiOwnedPlainSelectionPush.RefreshRequired
}

/// Eligibility of an unconditional reinstall: the session must be bound to the
/// owned node, that exact node must hold the real native focus, and the
/// accepted body must equal the prepared mirror. A mode switch makes the
/// platform reset the proxy selection to collapsed, so the caller may not rely
/// on `needsNativeSelectionRestore` here.
func cjguiOwnedProxyReinstallEligible(session: ?CjguiTextSession, surface: CjguiOwnedTextSurface,
    node: CjguiComposableUiLayoutNode, focusInstalled: Bool): Bool {
    let bound = match (session) {
        case Some(value) => value
        case None => return false
    }
    if (!bound.isBound() || bound.boundNode() != surface.nodeId || !focusInstalled) { return false }
    let mirror = bound.mirrorSnapshot()
    return surface.matches(node) && node.value == mirror.text && mirror.prepared
}

/// The accepted scene is the only trigger for an owner write this window did
/// not submit itself (external client, Undo, another editor). The session
/// mirror is read lazily, which leaves a stale base/version for the next
/// keystroke, so it is re-read here before any selection decision; the
/// source's own rebase policy still decides the new range.
func cjguiOwnedTextMirrorRefreshEligible(session: CjguiTextSession, surface: CjguiOwnedTextSurface,
    node: CjguiComposableUiLayoutNode): Bool {
    if (!session.isBound() || session.boundNode() != surface.nodeId ||
        session.hasComposition() || session.awaitingCalibration()) {
        return false
    }
    return surface.matches(node)
}

/// What the window must do after an accepted scene, before any later queued
/// selection. `Stop` covers both an ineligible turn and an already signed
/// ticket; neither may pump. `RequestRefresh` is an observation of the old
/// accepted body, not another owner edit, and must not re-mark a requested
/// candidate. Both continue cases pump synchronously when asked to install.
enum CjguiOwnedTextRestorePlan {
    | Stop
    | RequestRefresh
    | PumpPending
    | SignAndPump(CjguiTextSelectionTicket)
}

/// Decide the selection restore for one accepted scene. A requested candidate
/// must finish before its exact restore can install, and an in-flight mapped
/// request or a failed request keeps its identity and attempt budget instead of
/// being re-signed every owner turn.
func cjguiPlanOwnedTextRestoreAfterAcceptedScene(session: CjguiTextSession, surface: CjguiOwnedTextSurface,
    mirror: CjguiTextSessionMirrorSnapshot, node: CjguiComposableUiLayoutNode, focusInstalled: Bool,
    parkedEmptySource: Bool, installInProgress: Bool, restorePending: Bool, refreshRequested: Bool,
    previousTicket: ?CjguiTextSelectionTicket, previousBindingMatches: Bool): CjguiOwnedTextRestorePlan {
    // An empty source is a real [0,0] target even when its previous TEXT
    // fragment disappeared. The frozen actual responder proves eligibility;
    // only the same installed B receipt will publish the new logical focus, so
    // `parkedEmptySource` already carries `sourceByteLength == 0`.
    if (installInProgress || session.hasComposition() || session.awaitingCalibration() ||
        !session.needsNativeSelectionRestore() || session.boundNode() != surface.nodeId ||
        (!focusInstalled && !parkedEmptySource)) {
        return CjguiOwnedTextRestorePlan.Stop
    }
    if (!surface.matches(node) || node.value != mirror.text || !mirror.prepared ||
        mirror.contentVersion != mirror.sourceVersion) {
        // Do not replace an in-flight mapped request or re-sign a failed
        // request each turn: its identity and attempt budget must survive.
        return if (refreshRequested) { CjguiOwnedTextRestorePlan.Stop } else {
            CjguiOwnedTextRestorePlan.RequestRefresh
        }
    }
    if (restorePending) { return CjguiOwnedTextRestorePlan.PumpPending }
    if (previousBindingMatches) {
        if (let Some(previous) <- previousTicket) {
            if (session.selectionTicketMatches(previous)) { return CjguiOwnedTextRestorePlan.Stop }
        }
    }
    return CjguiOwnedTextRestorePlan.SignAndPump(session.freezeSelectionTicket())
}

// -------------------------------------------------------------------------
// Terminal Present selection-handoff retirement.
// -------------------------------------------------------------------------

/// The only two owner-side retirements a terminal Present rejection can still
/// perform after every identity and settlement guard matched. `Kept` means the
/// rejected candidate was not the exact live owner handoff, so successor
/// handoffs and unresolved restore work stay live untouched.
enum CjguiTerminalHandoffRetirement {
    | Kept
    | FinishRestore(Int64)
    | RetireOwner
}

/// Retire only the exact owner handoff carried by the rejected candidate. The
/// native transfer is already aborted by the caller; this helper never replays
/// an abort or changes the owner body/selection. It clears exactly the owner
/// transfer reservation and restore transfer the matching candidate owns.
func cjguiPlanTerminalHandoffRetirement(transfer: CjguiCandidateSelectionTransfer,
    handoff: ?CjguiOwnerSelectionHandoff, session: ?CjguiTextSession, bindingEpoch: UInt64,
    sessionToken: UInt64, transferState: CjguiWindowSelectionTransfer,
    restoreState: CjguiWindowSelectionRestoreState,
    restore: ?CjguiPendingSelectionRestore): CjguiTerminalHandoffRetirement {
    let transferId = transfer.context.candidate.transferId
    let live = match (handoff) {
        case Some(value) => value
        case None => return CjguiTerminalHandoffRetirement.Kept
    }
    let projection = transfer.projection
    if (transferId == 0u64 || transfer.ownerHandoffIdentity == 0u64 ||
        live.identity != transfer.ownerHandoffIdentity) {
        return CjguiTerminalHandoffRetirement.Kept
    }
    let owner = match (session) {
        case Some(value) => value
        case None => return CjguiTerminalHandoffRetirement.Kept
    }
    let currentChoice = match (owner.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return CjguiTerminalHandoffRetirement.Kept
    }
    let handoffTarget = match (live.target) {
        case Some(value) => value
        case None => return CjguiTerminalHandoffRetirement.Kept
    }
    if (owner.contextEpochValue() != live.context || !owner.selectionTicketMatches(projection.semantic) ||
        !cjguiSameSourceChoice(currentChoice, projection.selection) ||
        !cjguiSameSourceChoice(handoffTarget, projection.selection) ||
        live.sourceForCandidate(projection.selection, projection.semantic, sessionToken).isNone()) {
        return CjguiTerminalHandoffRetirement.Kept
    }
    if (let Some(proof) <- transferState.prepared()) {
        if (proof.candidate.transferId != transferId) {
            return CjguiTerminalHandoffRetirement.Kept
        }
    }
    if (restoreState.transferId() != 0u64 && restoreState.transferId() != transferId) {
        return CjguiTerminalHandoffRetirement.Kept
    }

    if (live.requestId >= 0) {
        let request = match (restore) {
            case Some(value) => value
            case None => return CjguiTerminalHandoffRetirement.Kept
        }
        let sourceChoice = match (request.frozenSourceChoice) {
            case Some(value) => value
            case None => return CjguiTerminalHandoffRetirement.Kept
        }
        let requestSemantic = request.semantic
        let projectedSemantic = projection.semantic
        if (request.id != live.requestId || request.bindingEpoch != bindingEpoch ||
            !owner.selectionTicketMatches(requestSemantic) ||
            requestSemantic.contextEpoch != projectedSemantic.contextEpoch ||
            requestSemantic.mirrorRevision != projectedSemantic.mirrorRevision ||
            requestSemantic.contentVersion != projectedSemantic.contentVersion ||
            requestSemantic.sourceVersion != projectedSemantic.sourceVersion ||
            requestSemantic.selectionRevision != projectedSemantic.selectionRevision ||
            !cjguiSameSourceChoice(sourceChoice, projection.selection) ||
            !live.matchesRequestedChoice(requestSemantic, sourceChoice.anchorByte, sourceChoice.focusByte) ||
            request.nodeId != projection.targetNodeId || request.resourceId != projection.targetResourceId ||
            request.nodeKind != projection.targetNodeKind || request.value != projection.targetBody ||
            (request.sourceCoordinatesAreBytes && (request.sourceAnchor16 != projection.selection.anchorByte ||
                request.sourceFocus16 != projection.selection.focusByte))) {
            return CjguiTerminalHandoffRetirement.Kept
        }
    } else {
        // A requestless handoff is terminal only when the exact candidate,
        // owner choice, and non-foreign transfer guards above all match.
        if (restore.isSome()) {
            return CjguiTerminalHandoffRetirement.Kept
        }
    }

    if (let Some(proof) <- transferState.prepared()) {
        if (proof.candidate.transferId != transferId) {
            return CjguiTerminalHandoffRetirement.Kept
        }
        owner.settleReservedSelectionRevision(transferState.reservationRevision())
        transferState.clearReservationRevision()
        transferState.clearPrepared()
    }
    if (restoreState.transferId() == transferId) {
        restoreState.clearTransfer()
    }

    if (let Some(request) <- restore) { return CjguiTerminalHandoffRetirement.FinishRestore(request.id) }
    return CjguiTerminalHandoffRetirement.RetireOwner
}

// -------------------------------------------------------------------------
// First source-stale trace.
// -------------------------------------------------------------------------

/// One bounded "first observation of this request going source-stale" frame.
/// The window records `requestId` and prints `line`; building the line here
/// keeps the trace decision free of window state.
struct CjguiSourceStaleTraceFrame {
    let requestId: Int64
    let line: String

    init(requestId: Int64, line: String) {
        this.requestId = requestId
        this.line = line
    }
}

/// Trace exactly one source scene-stale observation per pending restore
/// request. `prepared` is the window's current prepared candidate, if any.
func cjguiPlanFirstSourceStaleTrace(enabled: Bool, status: Int32, stage: String, reason: String,
    pending: ?CjguiPendingSelectionRestore, tracedRequest: Int64, sessionToken: UInt64,
    sceneVersion: Int64, bindingEpoch: UInt64, transferId: UInt64,
    prepared: ?CjguiComposableUiPreparedCandidate): ?CjguiSourceStaleTraceFrame {
    if (!enabled || status != CJGUI_INTERNAL_RENDERER_SCENE_STALE) { return None }
    let request = match (pending) {
        case Some(value) => value
        case None => return None
    }
    if (request.id == tracedRequest) { return None }
    let preparation = match (prepared) {
        case Some(candidate) => "${candidate.preparationId}:${candidate.paintScene.version}"
        case None => "none"
    }
    return Some(CjguiSourceStaleTraceFrame(request.id,
        "CJGUI_SOURCE_FIRST_MANAGED_STALE session=${sessionToken} request=${request.id} " +
        "stage=${stage} reason=${reason} scene=${sceneVersion} prepared=${preparation} " +
        "target=${request.nodeId}:${request.resourceId}:${request.nodeKind} " +
        "binding=${request.bindingEpoch}:${bindingEpoch} transfer=${transferId}"))
}
