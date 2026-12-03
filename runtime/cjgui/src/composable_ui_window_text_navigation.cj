package cjgui

/// Accepted-layout text navigation and resident text-source proofs, extracted
/// from `CjguiComposableUiWindow`.
///
/// Every helper here is a plain function: the window keeps ownership of its
/// state and only applies the value results these helpers return. None
/// of them registers a callback, so a navigation intent cannot outlive the
/// window state that produced it. Reads that may publish or clear a completion
/// (`installedSelectionCompletion()`) stay at their original point in the
/// sequence by receiving the window itself instead of a pre-read value.

/// Outcome of one horizontal-row move on an accepted layout, plus the exact
/// position the window must retain as its next stop candidate.
struct CjguiVerticalMovePlan {
    let result: CjguiVerticalMoveResult
    let candidate: ?CjguiAcceptedTextPosition

    init(result: CjguiVerticalMoveResult, candidate: ?CjguiAcceptedTextPosition) {
        this.result = result
        this.candidate = candidate
    }
}

/// Hit the first or last visual row of an accepted TEXT node at a retained
/// preferred X. Cross-node movement cannot use the row move above because that
/// operation correctly stops at this node's own row boundary. The window owns
/// the caret/edge query; this plan only carries the resulting decision.
func cjguiPlanAcceptedLayoutVerticalMove(sessionToken: UInt64, nodeId: Int64, down: Bool,
    preferredX: Float64, start: CjguiAcceptedTextPosition): CjguiVerticalMovePlan {
    if (start.status != CJGUI_INTERNAL_RENDERER_OK) {
        let reason = cjguiTextGeometryReasonForStatus(start.status)
        return CjguiVerticalMovePlan(if (start.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
            CjguiVerticalMoveResult.NeedPrepare(reason)
        } else { CjguiVerticalMoveResult.Rejected(reason) }, None)
    }
    let column = if (preferredX < 0.0) { start.x } else { preferredX }
    let target = cjguiQueryAcceptedPosition(sessionToken, nodeId, start.sceneVersion, 3u32,
        start.displayByte, start.affinity, start.layoutLease, start.stopId, down, column, start.y)
    if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiVerticalMovePlan(CjguiVerticalMoveResult.Rejected(cjguiTextGeometryReasonForStatus(target.status)),
            None)
    }
    if (target.atBoundary) { return CjguiVerticalMovePlan(CjguiVerticalMoveResult.AtLineBoundary, None) }
    return CjguiVerticalMovePlan(CjguiVerticalMoveResult.Ready(target.displayByte, column, target.affinity),
        Some(target))
}

/// The display byte of a valid node edge, or None when the caller's text does
/// not describe this exact enabled TEXT node.
func cjguiAcceptedNodeEdgeByte(node: CjguiComposableUiLayoutNode, nodeId: Int64, lastVisualLine: Bool,
    expectedText: String): ?Int64 {
    if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || node.value != expectedText) {
        return None
    }
    return Some(if (lastVisualLine) { cjguiUtf8Length(expectedText) } else { 0 })
}

/// Cross-node edge landing decision, plus the checked stop the window retains.
struct CjguiNodeEdgeLandingPlan {
    let result: CjguiNodeEdgeLandingResult
    let candidate: ?CjguiAcceptedTextPosition

    init(result: CjguiNodeEdgeLandingResult, candidate: ?CjguiAcceptedTextPosition) {
        this.result = result
        this.candidate = candidate
    }
}

/// Resolve the node edge first, use its row center for op=1, then re-resolve
/// the hit under the same accepted scene, layout lease, and concrete stop.
/// op=1 does not consume its lease/stop arguments in native code, so the
/// lineId and the second op=0 validation below are required before returning a
/// candidate. A mismatch is rejected instead of guessing a nearby row.
func cjguiPlanAcceptedNodeEdgeLanding(sessionToken: UInt64, nodeId: Int64, sceneVersion: UInt64,
    preferredX: Float64, edge: CjguiAcceptedTextPosition): CjguiNodeEdgeLandingPlan {
    if (edge.status != CJGUI_INTERNAL_RENDERER_OK) {
        let reason = cjguiTextGeometryReasonForStatus(edge.status)
        return CjguiNodeEdgeLandingPlan(if (edge.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
            CjguiNodeEdgeLandingResult.NeedPrepare(reason)
        } else { CjguiNodeEdgeLandingResult.Rejected(reason) }, None)
    }
    if (edge.nodeId != nodeId || edge.sceneVersion != sceneVersion ||
        edge.layoutLease == 0u64 || edge.stopId == 0u64) {
        return CjguiNodeEdgeLandingPlan(CjguiNodeEdgeLandingResult.Rejected("edge_position_stale"), None)
    }
    let edgeY = edge.y + edge.height / 2.0
    let hit = cjguiQueryAcceptedPosition(sessionToken, nodeId, edge.sceneVersion, 1u32,
        edge.displayByte, edge.affinity, edge.layoutLease, edge.stopId, false, preferredX, edgeY)
    if (hit.status != CJGUI_INTERNAL_RENDERER_OK) {
        let reason = cjguiTextGeometryReasonForStatus(hit.status)
        return CjguiNodeEdgeLandingPlan(if (hit.status == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
            CjguiNodeEdgeLandingResult.NeedPrepare(reason)
        } else { CjguiNodeEdgeLandingResult.Rejected(reason) }, None)
    }
    if (hit.nodeId != nodeId || hit.sceneVersion != edge.sceneVersion ||
        hit.layoutLease != edge.layoutLease || hit.lineId != edge.lineId || hit.stopId == 0u64) {
        return CjguiNodeEdgeLandingPlan(CjguiNodeEdgeLandingResult.Rejected("target_line_mismatch"), None)
    }
    let checked = cjguiQueryAcceptedPosition(sessionToken, nodeId, edge.sceneVersion, 0u32,
        hit.displayByte, hit.affinity, hit.layoutLease, hit.stopId, false, 0.0, 0.0)
    if (checked.status != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiNodeEdgeLandingPlan(
            CjguiNodeEdgeLandingResult.Rejected(cjguiTextGeometryReasonForStatus(checked.status)), None)
    }
    if (checked.nodeId != nodeId || checked.sceneVersion != edge.sceneVersion ||
        checked.layoutLease != edge.layoutLease || checked.stopId != hit.stopId ||
        checked.lineId != edge.lineId || checked.displayByte != hit.displayByte ||
        checked.affinity != hit.affinity) {
        return CjguiNodeEdgeLandingPlan(CjguiNodeEdgeLandingResult.Rejected("target_stop_mismatch"), None)
    }
    return CjguiNodeEdgeLandingPlan(
        CjguiNodeEdgeLandingResult.Ready(checked.displayByte, preferredX, checked.affinity), Some(checked))
}

/// The resident source is usable only while it still describes this exact
/// installed completion, binding epoch and focused node of this window.
func cjguiResidentInstalledSelectionSourceIsCurrent(resident: CjguiResidentInstalledSelectionSource,
    completion: ?CjguiInstalledSelectionCompletion, bindingEpoch: UInt64, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, instanceToken: Int64): Bool {
    let current = match (completion) { case Some(value) => value; case None => return false }
    return current.transferId == resident.completed.transferId &&
        current.targetProxyGeneration == resident.completed.targetProxyGeneration &&
        current.targetBindingEpoch == bindingEpoch &&
        current.targetSelectionRevision == resident.completed.targetSelectionRevision &&
        current.semantic.contextEpoch == resident.completed.semantic.contextEpoch &&
        focusedNodeId == current.targetNodeId && focusedResourceId == current.targetResourceId &&
        focusedNodeKind == current.targetNodeKind && resident.viewport.ownerWindowToken() == instanceToken
}

/// Only a genuine passive-origin candidate can first acquire the resident
/// source role. The accepted scroll binding must still own this window, the
/// previous scene must describe the original source and container, and the
/// coordinate origin must be committed for the same owner revision.
func cjguiResidentSourceForCandidate(window: CjguiComposableUiWindow,
    candidate: CjguiComposableUiPreparedCandidate, bindingEpoch: UInt64, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, instanceToken: Int64,
    proofContext: ?CjguiSelectionTransferProofContext,
    existingResident: ?CjguiResidentInstalledSelectionSource,
    scrollState: CjguiWindowScrollState): ?CjguiResidentInstalledSelectionSource {
    let completed = match (window.installedSelectionCompletion()) { case Some(value) => value; case None => return None }
    let proof = match (proofContext) { case Some(value) => value; case None => return None }
    if (!proof.active || completed.transferId != proof.candidate.transferId ||
        completed.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
        completed.targetNodeId != focusedNodeId || completed.targetResourceId != focusedResourceId ||
        completed.targetNodeKind != focusedNodeKind || completed.targetBindingEpoch != candidate.bindingEpoch ||
        completed.targetProxyGeneration != proof.receipt.proxyGeneration ||
        completed.targetSelectionRevision != proof.receipt.selectionRevision ||
        candidate.paintScene.nodeForId(completed.targetNodeId).nodeId >= 0) { return None }
    var oldResident: ?CjguiResidentInstalledSelectionSource = None
    if (let Some(resident) <- existingResident) {
        if (cjguiResidentInstalledSelectionSourceIsCurrent(resident, window.installedSelectionCompletion(),
            bindingEpoch, focusedNodeId, focusedResourceId, focusedNodeKind, instanceToken)) {
            oldResident = Some(resident)
        }
    }
    let oldSource = candidate.previousScene.nodeForId(completed.targetNodeId)
    if (oldResident.isNone() && (oldSource.nodeId != completed.targetNodeId ||
        oldSource.resourceId != completed.targetResourceId || oldSource.nodeKind != completed.targetNodeKind ||
        oldSource.value != completed.targetBody || !oldSource.isEnabled || oldSource.isReadOnly ||
        !oldSource.style.pointerInteractive)) { return None }
    let previousNodes = candidate.previousScene.nodes()
    for (bindingIndex in 0..scrollState.acceptedScrollBindingCount()) {
        let binding = scrollState.acceptedBindingAt(bindingIndex)
        let viewport = binding.viewport
        if (viewport.ownerWindowToken() != instanceToken ||
            (oldResident.isSome() && oldResident.getOrThrow().viewport.viewStateIdentity() !=
                viewport.viewStateIdentity())) { continue }
        let previous = candidate.previousScene.nodeForId(binding.nodeId)
        let container = candidate.paintScene.nodeForId(binding.nodeId)
        if (previous.nodeId != binding.nodeId || container.nodeId != binding.nodeId ||
            previous.nodeKind != CJGUI_COMPOSABLE_UI_SCROLL_AREA || container.nodeKind != previous.nodeKind ||
            container.resourceId != previous.resourceId || container.identityKey != previous.identityKey ||
            container.semanticIncarnation != previous.semanticIncarnation ||
            container.inputScopeId != previous.inputScopeId || !container.isEnabled || container.isReadOnly ||
            container.scrollViewport.isNone() ||
            container.scrollViewport.getOrThrow().viewStateIdentity() != viewport.viewStateIdentity()) { continue }
        if (oldResident.isNone()) {
            var ownerIndex: Int64 = -1
            var sourceIndex: Int64 = -1
            var index: Int64 = 0
            for (node in previousNodes) {
                if (node.nodeId == previous.nodeId) { ownerIndex = index }
                if (node.nodeId == completed.targetNodeId) { sourceIndex = index }
                index += 1
            }
            if (ownerIndex < 0 || sourceIndex <= ownerIndex ||
                sourceIndex >= ownerIndex + previous.subtreeNodeCount) { continue }
        }
        let accepted = match (viewport.acceptedCoordinateOrigin()) { case Some(value) => value; case None => continue }
        let next = match (viewport.layoutCoordinateOriginBinding()) { case Some(value) => value; case None => continue }
        if (accepted.ownerIdentity != next.ownerIdentity || accepted.ownerVersion != completed.sourceSelection.version ||
            next.ownerVersion != accepted.ownerVersion || !viewport.canCommitCoordinateOrigin()) { continue }
        if (oldResident.isNone() || accepted.layoutOrigin != next.layoutOrigin) {
            let anchor = match (viewport.pendingOriginAnchor()) { case Some(value) => value; case None => continue }
            if (anchor.windowToken != instanceToken || anchor.viewportIdentity != viewport.viewStateIdentity() ||
                !anchor.acceptedBinding.matches(accepted) || anchor.requestGeneration != viewport.requestGeneration() ||
                anchor.acceptedSolve != viewport.acceptedSolveCount()) { continue }
        }
        return if (let Some(value) <- oldResident) { Some(value) }
            else { Some(CjguiResidentInstalledSelectionSource(completed, viewport, previous)) }
    }
    return None
}

/// A staged resident source stays current only while its completion, binding
/// epoch, focus identity and viewport request are all unchanged.
func cjguiResidentSourceCandidateStillCurrent(resident: CjguiResidentInstalledSelectionSource,
    completion: ?CjguiInstalledSelectionCompletion, candidateBindingEpoch: UInt64,
    residentSourceGeneration: Int64, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64): Bool {
    let completed = match (completion) { case Some(value) => value; case None => return false }
    return completed.transferId == resident.completed.transferId &&
        completed.targetProxyGeneration == resident.completed.targetProxyGeneration &&
        completed.targetBindingEpoch == candidateBindingEpoch &&
        completed.targetSelectionRevision == resident.completed.targetSelectionRevision &&
        focusedNodeId == completed.targetNodeId && focusedResourceId == completed.targetResourceId &&
        focusedNodeKind == completed.targetNodeKind &&
        resident.viewport.requestGeneration() == residentSourceGeneration &&
        resident.viewport.canCommitCoordinateOrigin()
}

/// Resident-source check for a caller that already knows the optional source.
/// An absent source is never current and must not query the completion.
func cjguiOptionalResidentIsCurrent(resident: ?CjguiResidentInstalledSelectionSource,
    window: CjguiComposableUiWindow, bindingEpoch: UInt64, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64, instanceToken: Int64): Bool {
    let source = match (resident) { case Some(value) => value; case None => return false }
    return cjguiResidentInstalledSelectionSourceIsCurrent(source, window.installedSelectionCompletion(),
        bindingEpoch, focusedNodeId, focusedResourceId, focusedNodeKind, instanceToken)
}

/// Presentation fragments legitimately carry resourceId=-1. The native query
/// checks the exact installed identity and actual first responder; a numeric
/// resource sign is not an input ownership test.
func cjguiHasParkedOwnerTextFocus(window: CjguiComposableUiWindow,
    resident: ?CjguiResidentInstalledSelectionSource, bindingEpoch: UInt64, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, instanceToken: Int64, sessionToken: UInt64,
    caretEditApplied: Bool, handoffActive: Bool, ownedSession: ?CjguiTextSession,
    ownedTextSessionNodeId: Int64): Bool {
    if (focusedNodeId <= 0 || focusedNodeKind < 0 ||
        (!caretEditApplied && !handoffActive &&
            !cjguiOptionalResidentIsCurrent(resident, window, bindingEpoch, focusedNodeId, focusedResourceId,
                focusedNodeKind, instanceToken))) { return false }
    let session = match (ownedSession) { case Some(value) => value; case None => return false }
    if (!session.isBound() || session.boundNode() != ownedTextSessionNodeId) { return false }
    return internalRendererHasParkedTextFocus(sessionToken, instanceToken, session.contextEpochValue(),
        focusedNodeId, focusedResourceId, focusedNodeKind)
}

/// Freeze the original input prefix and the exact native source of a physical
/// installed-input intent. The proof is accepted only when every identity in
/// the completion, session selection, transfer receipt and native provenance
/// still describes this same event.
func cjguiCaptureResidentTextIntent(window: CjguiComposableUiWindow, event: InternalRendererPumpResult,
    resident: ?CjguiResidentInstalledSelectionSource, bindingEpoch: UInt64, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, instanceToken: Int64,
    input: ?InternalRendererInputProvenance, sessionToken: UInt64, ownedSession: ?CjguiTextSession,
    transferProof: ?CjguiSelectionTransferProofContext): ?CjguiInstalledTextIntentProof {
    let residentSource = match (resident) { case Some(value) => value; case None => return None }
    if (!cjguiResidentInstalledSelectionSourceIsCurrent(residentSource, window.installedSelectionCompletion(),
        bindingEpoch, focusedNodeId, focusedResourceId, focusedNodeKind, instanceToken)) { return None }
    let completed = residentSource.completed
    let source = match (input) { case Some(value) => value; case None => return None }
    let owner = match (ownedSession) { case Some(value) => value; case None => return None }
    let selected = match (owner.sourceSelectionSnapshot()) { case Some(value) => value; case None => return None }
    let context = match (transferProof) { case Some(value) => value; case None => return None }
    let (status, meta, body) = internalRendererResidentCaretSource(sessionToken, source, completed.targetBody.size)
    if (status != CJGUI_INTERNAL_RENDERER_OK || !context.active ||
        !cjguiSameSourceChoice(selected, completed.sourceSelection) ||
        completed.targetBindingEpoch != bindingEpoch ||
        !owner.selectionTicketMatches(completed.semantic) ||
        context.candidate.transferId != completed.transferId ||
        context.receipt.proxyGeneration != completed.targetProxyGeneration ||
        context.receipt.selectionRevision != completed.targetSelectionRevision ||
        body != completed.targetBody || body != context.currentTargetBody ||
        UInt64(meta[0]) != source.sessionGeneration || UInt64(meta[1]) != source.sequence ||
        UInt64(meta[2]) != source.previousSequence || UInt64(meta[3]) != completed.transferId ||
        UInt64(meta[4]) != completed.targetProxyGeneration ||
        UInt64(meta[5]) != completed.windowInstanceToken || meta[6] != completed.semantic.contextEpoch ||
        UInt64(meta[7]) != completed.targetBindingEpoch || UInt64(meta[8]) != completed.targetSelectionRevision ||
        meta[9] != selected.version || meta[11] != completed.targetSceneVersion ||
        meta[12] != completed.targetNodeId || meta[13] != completed.targetResourceId ||
        meta[14] != completed.targetNodeKind || meta[15] != completed.targetSelectionStart16 ||
        meta[16] != completed.targetSelectionEnd16 ||
        Int64(event.nodeId) != completed.targetNodeId || event.resourceId != completed.targetResourceId ||
        Int64(event.nodeKind) != completed.targetNodeKind || Int64(event.projectionVersion) != completed.targetSceneVersion) {
        return None
    }
    return Some(CjguiInstalledTextIntentProof(completed, source,
        internalRendererFormEventText(sessionToken), Int64(event.modifierFlags), meta))
}

/// A captured resident intent stays current only while the same physical key,
/// session selection and native source are still the ones the proof captured.
func cjguiResidentTextIntentIsCurrent(proof: CjguiInstalledTextIntentProof,
    input: ?InternalRendererInputProvenance, ownedSession: ?CjguiTextSession, sessionToken: UInt64): Bool {
    let source = match (input) { case Some(value) => value; case None => return false }
    let owner = match (ownedSession) { case Some(value) => value; case None => return false }
    let selected = match (owner.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
    if (source.sequence != proof.sequence || source.previousSequence != proof.previousSequence ||
        source.sessionGeneration != proof.rendererSessionGeneration || source.eventKind != 35u32 ||
        !owner.selectionTicketMatches(proof.completed.semantic) ||
        !cjguiSameSourceChoice(selected, proof.completed.sourceSelection)) { return false }
    let (status, meta, body) = internalRendererResidentCaretSource(sessionToken, source,
        proof.completed.targetBody.size)
    if (status != CJGUI_INTERNAL_RENDERER_OK || body != proof.completed.targetBody) { return false }
    for (index in 0..20) { if (meta[index] != proof.nativeSource[index]) { return false } }
    return true
}

/// The retained position candidate is usable for this exact submission only
/// when the query binding, semantic selection and accepted scene still agree
/// with the ticket and its proxy focus.
func cjguiPositionCandidateForSelection(position: ?CjguiAcceptedTextPosition,
    semantic: ?CjguiTextSelectionTicket, ownedSession: ?CjguiTextSession, queryBinding: UInt64,
    ticket: CjguiAcceptedSelectionTicket, proxyFocus16: Int64): ?CjguiAcceptedTextPosition {
    let candidate = match (position) { case Some(value) => value; case None => return None }
    let positionSemantic = match (semantic) { case Some(value) => value; case None => return None }
    let session = match (ownedSession) { case Some(value) => value; case None => return None }
    if (queryBinding != ticket.bindingEpoch || !session.selectionTicketMatches(positionSemantic) ||
        candidate.nodeId != ticket.nodeId || candidate.status != CJGUI_INTERNAL_RENDERER_OK ||
        candidate.sceneVersion != UInt64(ticket.sceneVersion)) { return None }
    let offset16 = cjguiUtf8OffsetToUtf16(ticket.value, candidate.displayByte)
    return if (offset16.isSome() && offset16.getOrThrow() == proxyFocus16) { Some(candidate) } else { None }
}

/// The owned session still bound to this node is the only source of a plain
/// position intent.
func cjguiPlainPositionApplies(session: CjguiTextSession, ownedTextSessionNodeId: Int64): Bool {
    return session.isBound() && session.boundNode() == ownedTextSessionNodeId
}

/// A new click/edit/binding retires the old concrete stop even when the new
/// byte happens to equal the old byte.
func cjguiPlainPositionBranchRetired(revision: Int64, binding: UInt64, currentBinding: UInt64,
    semantic: CjguiTextSelectionTicket): Bool {
    return revision != semantic.selectionRevision || binding != currentBinding
}

/// A binding epoch or semantic selection that moved during the refresh refuses
/// this intent instead of projecting an old caret into the new scene.
func cjguiPlainPositionTicketRefusal(binding: UInt64, currentBinding: UInt64,
    session: CjguiTextSession, semantic: CjguiTextSelectionTicket): ?CjguiPlainIntentDisposition {
    if (binding != currentBinding || !session.selectionTicketMatches(semantic)) {
        return Some(CjguiPlainIntentDisposition.Refused("selection_ticket_stale"))
    }
    return None
}

/// Extend from the session's plain anchor when shifting; otherwise the caret
/// becomes the anchor of a zero-length selection.
func cjguiPlainPositionFocus16(session: CjguiTextSession, lo: Int64, shift: Bool): Int64 {
    return if (shift) { session.plainSelectionFocusValue() } else { lo }
}

/// A non-empty selection without shift first collapses to its forward or
/// backward focus before any visual move is attempted.
struct CjguiPlainCollapsePlan {
    let applies: Bool
    let valid: Bool
    let byte: Int64

    init(applies: Bool, valid: Bool, byte: Int64) {
        this.applies = applies
        this.valid = valid
        this.byte = byte
    }
}

func cjguiPlainPlanCollapse(text: String, lo: Int64, hi: Int64, shift: Bool,
    forward: Bool): CjguiPlainCollapsePlan {
    if (shift || hi <= lo) { return CjguiPlainCollapsePlan(false, true, -1) }
    let collapsed = if (forward) { hi } else { lo }
    let byte = match (cjguiUtf16OffsetToUtf8(text, collapsed)) {
        case Some(value) => value
        case None => return CjguiPlainCollapsePlan(true, false, -1)
    }
    return CjguiPlainCollapsePlan(true, true, byte)
}

/// The submission fields one resolved plain intent must carry, or the named
/// refusal that keeps the caret where it was.
struct CjguiPlainSelectionRange {
    let disposition: ?CjguiPlainIntentDisposition
    let target16: Int64
    let anchor: Int64
    let start: Int64
    let end: Int64
    let name: String

    init(disposition: ?CjguiPlainIntentDisposition, target16: Int64, anchor: Int64, start: Int64,
        end: Int64, name: String) {
        this.disposition = disposition
        this.target16 = target16
        this.anchor = anchor
        this.start = start
        this.end = end
        this.name = name
    }
}

func cjguiPlanPlainSelectionRange(session: CjguiTextSession, text: String, targetByte: Int64,
    shift: Bool, horizontal: Bool, forward: Bool): CjguiPlainSelectionRange {
    let target16 = match (cjguiUtf8OffsetToUtf16(text, targetByte)) {
        case Some(value) => value
        case None => return CjguiPlainSelectionRange(
            Some(CjguiPlainIntentDisposition.Refused("target_not_utf8_boundary")), 0, 0, 0, 0, "")
    }
    let anchor = if (shift) { session.plainSelectionAnchorValue() } else { target16 }
    let start = if (anchor < target16) { anchor } else { target16 }
    let end = if (anchor < target16) { target16 } else { anchor }
    let name = if (horizontal) { if (forward) { "right" } else { "left" } } else { if (forward) { "down" } else { "up" } }
    return CjguiPlainSelectionRange(None, target16, anchor, start, end, name)
}