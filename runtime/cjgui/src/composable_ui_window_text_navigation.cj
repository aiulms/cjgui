package cjgui

import std.collection.*
import std.env.*

/// Accepted-layout text navigation and resident text-source proofs, extracted
/// from `CjguiComposableUiWindow`.
///
/// Queries use the live renderer, scene and text binding. A concrete stop
/// remains eligible only for the layout on which it was resolved.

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
func cjguiResolveResidentSourceLayout(candidate: CjguiComposableUiPreparedCandidate,
    completed: CjguiInstalledSelectionCompletion, oldResident: ?CjguiResidentInstalledSelectionSource,
    instanceToken: Int64, scrollState: CjguiWindowScrollState): ?CjguiResidentInstalledSelectionSource {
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

/// The owned session still bound to this node is the only source of a plain
/// position intent.
func cjguiPlainPositionApplies(session: CjguiTextSession, ownedTextSessionNodeId: Int64): Bool {
    return session.isBound() && session.boundNode() == ownedTextSessionNodeId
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


/// Owns the position offered by the accepted layout, the concrete stop kept
/// by a committed selection, and the preferred column of ordinary navigation.
class CjguiWindowTextPositions {
    private var queryCandidate: ?CjguiAcceptedTextPosition = None
    private var querySemantic: ?CjguiTextSelectionTicket = None
    private var queryBinding: UInt64 = 0u64
    private let committed = HashMap<Int64, CjguiAcceptedTextPosition>()
    private var plainRevision: Int64 = -1
    private var plainBinding: UInt64 = 0u64
    private var plainAffinity: UInt32 = CJGUI_TEXT_AFFINITY_AUTO
    private var preferredX: Float64 = -1.0

    func beginCandidate(position: CjguiAcceptedTextPosition, binding: UInt64): Unit {
        queryCandidate = Some(position)
        queryBinding = binding
    }

    func finishCandidate(ownedSession: ?CjguiTextSession): Unit {
        // The source callback can reenter or throw. The new query identity is
        // already visible and its semantic ticket changes only on return.
        querySemantic = match (ownedSession) {
            case Some(session) => Some(session.freezeSelectionTicket())
            case None => None
        }
    }

    func candidateForSelection(ownedSession: ?CjguiTextSession, ticket: CjguiAcceptedSelectionTicket,
        proxyFocus16: Int64): ?CjguiAcceptedTextPosition {
        let candidate = match (queryCandidate) { case Some(value) => value; case None => return None }
        let positionSemantic = match (querySemantic) { case Some(value) => value; case None => return None }
        let session = match (ownedSession) { case Some(value) => value; case None => return None }
        if (queryBinding != ticket.bindingEpoch || !session.selectionTicketMatches(positionSemantic) ||
            candidate.nodeId != ticket.nodeId || candidate.status != CJGUI_INTERNAL_RENDERER_OK ||
            candidate.sceneVersion != UInt64(ticket.sceneVersion)) { return None }
        let offset16 = cjguiUtf8OffsetToUtf16(ticket.value, candidate.displayByte)
        return if (offset16.isSome() && offset16.getOrThrow() == proxyFocus16) { Some(candidate) } else { None }
    }

    func commit(nodeId: Int64, candidate: ?CjguiAcceptedTextPosition): Unit {
        committed.remove(nodeId)
        if (let Some(position) <- candidate) { committed[nodeId] = position }
        queryCandidate = None
        querySemantic = None
    }

    func stopFor(nodeId: Int64, byte: Int64, affinity: UInt32): (UInt64, UInt64) {
        if (let Some(old) <- committed.get(nodeId)) {
            if (old.displayByte == byte && old.affinity == affinity && affinity != CJGUI_TEXT_AFFINITY_AUTO) {
                return (old.layoutLease, old.stopId)
            }
        }
        return (0u64, 0u64)
    }

    func retirePlainBranchIfChanged(semantic: CjguiTextSelectionTicket, binding: UInt64, nodeId: Int64): Unit {
        if (plainRevision == semantic.selectionRevision && plainBinding == binding) { return }
        invalidatePlainAffinity()
        resetPreferredX()
        let _ = committed.remove(nodeId)
    }

    func plainNavigationInputs(): (UInt32, Float64) { return (plainAffinity, preferredX) }
    func resetPreferredX(): Unit { preferredX = -1.0 }
    func invalidatePlainAffinity(): Unit { plainAffinity = CJGUI_TEXT_AFFINITY_AUTO }

    func adoptPlainNavigation(session: CjguiTextSession, column: Float64, affinity: UInt32): Unit {
        preferredX = column
        plainAffinity = affinity
        plainRevision = session.selectionRevisionValue()
    }

    func stampPlainBinding(binding: UInt64): Unit {
        plainBinding = binding
    }

    func acceptedPosition(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        nodeId: Int64, byte: Int64, affinity: UInt32): CjguiAcceptedTextPosition {
        let (lease, stop) = this.stopFor(nodeId, byte, affinity)
        var position = cjguiQueryAcceptedPosition(nativeLifetime.sessionToken, nodeId, UInt64(scenes.input.version),
            0u32, byte, affinity, lease, stop, false, 0.0, 0.0)
        // Persistent source selection survives relayout; its old stop does not.
        // This is fresh resolution before freezing a geometry query, never an
        // in-flight candidate being moved to another semantic identity.
        if (position.status == CJGUI_INTERNAL_RENDERER_SCENE_STALE && stop != 0u64) {
            position = cjguiQueryAcceptedPosition(nativeLifetime.sessionToken, nodeId, UInt64(scenes.input.version),
                0u32, byte, affinity, 0u64, 0u64, false, 0.0, 0.0)
        }
        return position
    }

    func recordPositionCandidate(textBinding: CjguiWindowTextBinding, position: CjguiAcceptedTextPosition): Unit {
        this.beginCandidate(position, textBinding.nativeEpoch)
        this.finishCandidate(textBinding.session)
    }

    func verticalMoveOnAcceptedLayout(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        textBinding: CjguiWindowTextBinding, nodeId: Int64, caretDisplayByte: Int64, down: Bool,
        preferredX!: Float64 = -1.0, expectedText!: String = "",
        caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVerticalMoveResult {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId || (expectedText != "" && node.value != expectedText)) {
            return CjguiVerticalMoveResult.Rejected("text_binding_stale")
        }
        let start = this.acceptedPosition(nativeLifetime, scenes, nodeId, caretDisplayByte, caretAffinity)
        let plan = cjguiPlanAcceptedLayoutVerticalMove(nativeLifetime.sessionToken, nodeId, down, preferredX, start)
        if (let Some(candidate) <- plan.candidate) { this.recordPositionCandidate(textBinding, candidate) }
        return plan.result
    }

    func landingOnAcceptedNodeEdge(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        textBinding: CjguiWindowTextBinding, nodeId: Int64, lastVisualLine: Bool,
        preferredX: Float64, expectedText: String): CjguiNodeEdgeLandingResult {
        let edgeByte = match (cjguiAcceptedNodeEdgeByte(scenes.input.nodeForId(nodeId), nodeId,
            lastVisualLine, expectedText)) {
            case Some(value) => value
            case None => return CjguiNodeEdgeLandingResult.Rejected("text_binding_stale")
        }
        let edge = this.acceptedPosition(nativeLifetime, scenes, nodeId, edgeByte, CJGUI_TEXT_AFFINITY_AUTO)
        let plan = cjguiPlanAcceptedNodeEdgeLanding(nativeLifetime.sessionToken, nodeId, UInt64(scenes.input.version),
            preferredX, edge)
        if (let Some(candidate) <- plan.candidate) { this.recordPositionCandidate(textBinding, candidate) }
        return plan.result
    }

    func visualHorizontalNeighborOnAcceptedLayout(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        textBinding: CjguiWindowTextBinding, nodeId: Int64, caretDisplayByte: Int64,
        left: Bool, expectedText!: String = "", caretAffinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiVisualNeighborResult {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId || (expectedText != "" && node.value != expectedText)) {
            return CjguiVisualNeighborResult.Rejected("text_binding_stale")
        }
        let plan = cjguiPlanAcceptedLayoutHorizontalNeighbor(nativeLifetime.sessionToken, nodeId, left,
            this.acceptedPosition(nativeLifetime, scenes, nodeId, caretDisplayByte, caretAffinity))
        if (let Some(candidate) <- plan.candidate) { this.recordPositionCandidate(textBinding, candidate) }
        return plan.result
    }

    func freezeScrollOriginAnchor(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        presentSettlement: CjguiWindowPresentSettlement, instanceToken: Int64,
        viewport: CjguiComposableUiScrollViewport, nodeId: Int64,
        localByte: Int64, sourceAnchor: String,
        binding: CjguiComposableUiScrollOriginBinding): ?CjguiComposableUiScrollOriginAnchor {
        if (!nativeLifetime.isOpen || presentSettlement.hasPending() || viewport.ownerWindowToken() != instanceToken ||
            sourceAnchor.size == 0 || viewport.acceptedSolveCount() <= 0) { return None }
        let acceptedBinding = match (viewport.acceptedCoordinateOrigin()) {
            case Some(value) => value
            case None => return None
        }
        if (!acceptedBinding.matches(binding)) { return None }
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId || node.value.size == 0 || localByte < 0 ||
            localByte > node.value.toArray().size || node.bounds.width <= 0 || node.bounds.height <= 0) { return None }
        var innerTop: Int64 = 0
        var hasViewport = false
        for (scroll in scenes.input.nodes()) {
            if (let Some(state) <- scroll.scrollViewport) {
                if (state.viewStateIdentity() == viewport.viewStateIdentity()) {
                    innerTop = scroll.bounds.y + scroll.style.padding
                    hasViewport = true
                    break
                }
            }
        }
        if (!hasViewport) { return None }
        let position = this.acceptedPosition(nativeLifetime, scenes, nodeId, localByte, CJGUI_TEXT_AFFINITY_AUTO)
        if (position.status != CJGUI_INTERNAL_RENDERER_OK || position.layoutLease == 0u64 ||
            position.sceneVersion != UInt64(scenes.input.version) || position.height <= 0.0 ||
            node.clip.width <= 0 || node.clip.height <= 0 ||
            position.y + position.height <= Float64(node.clip.y) ||
            position.y >= Float64(node.clip.y + node.clip.height)) { return None }
        return Some(CjguiComposableUiScrollOriginAnchor(viewport.viewStateIdentity(), instanceToken,
            viewport.acceptedSolveCount(), viewport.requestGeneration(), acceptedBinding, sourceAnchor,
            localByte, nodeId, node.value, "accepted_layout:${position.layoutLease}:${position.stopId}",
            node.bounds.width, node.bounds.y - innerTop, position.y - Float64(innerTop),
            position.y - Float64(node.bounds.y), node,
            acceptedOffset: viewport.acceptedOffset(), requestedOffset: viewport.offset()))
    }
}

/// Completes a plain-text position intent after the window has refreshed the
/// accepted layout. A refresh can replace either the scene or the binding.
/// Drives a synchronous refresh at its original point in a text operation. Implementations are not retained.
interface CjguiWindowRefreshDriver {
    func requestRefresh(): Unit
    func refreshIfNeeded(): Bool
}

class CjguiWindowPlainNavigation {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding
    private let textSelectionTransfer: CjguiWindowSelectionTransfer
    private let textPositions: CjguiWindowTextPositions
    private let selectionSubmission: CjguiWindowSelectionSubmission
    private let textSessionCounters: CjguiWindowTextSessionCounters
    private let composition: CjguiWindowComposition

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        textBinding: CjguiWindowTextBinding, textSelectionTransfer: CjguiWindowSelectionTransfer,
        textPositions: CjguiWindowTextPositions, selectionSubmission: CjguiWindowSelectionSubmission,
        textSessionCounters: CjguiWindowTextSessionCounters, composition: CjguiWindowComposition) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.textBinding = textBinding
        this.textSelectionTransfer = textSelectionTransfer
        this.textPositions = textPositions
        this.selectionSubmission = selectionSubmission
        this.textSessionCounters = textSessionCounters
        this.composition = composition
    }

    func horizontal(left: Bool, shift: Bool, refresh: CjguiWindowRefreshDriver): CjguiPlainIntentDisposition {
        let outcome = this.handlePositionIntent(true, !left, shift, refresh)
        if (getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            let reason = match (outcome) {
                case Refused(value) => value
                case NeedPrepare(value) => value
                case NotApplicable => "not_applicable"
                case _ => "settled_or_retained"
            }
            println("CJGUI_PLAIN_HORIZONTAL left=${left} shift=${shift} reason=${reason} " +
                "node=${textBinding.surface.nodeId} scene=${scenes.input.version}")
        }
        return outcome
    }

    func handlePositionIntent(horizontal: Bool, forward: Bool, shift: Bool,
        refresh: CjguiWindowRefreshDriver): CjguiPlainIntentDisposition {
        let session = match (textBinding.session) { case Some(s) => s; case None => return CjguiPlainIntentDisposition.NotApplicable }
        if (!cjguiPlainPositionApplies(session, textBinding.surface.nodeId)) {
            return CjguiPlainIntentDisposition.NotApplicable
        }
        let semantic = session.freezeSelectionTicket()
        let text = session.mirrorText()
        let (lo, hi) = session.selection16()
        // A new click/edit/binding retires the old concrete stop even when the
        // new byte happens to equal the old byte. Own navigation publications
        // explicitly carry the new revision below.
        textPositions.retirePlainBranchIfChanged(semantic, textBinding.nativeEpoch, textBinding.surface.nodeId)
        let binding = textBinding.nativeEpoch
        let current = scenes.input.nodeForId(textBinding.surface.nodeId)
        if (current.nodeId != textBinding.surface.nodeId || current.value != text) {
            refresh.requestRefresh()
            if (!refresh.refreshIfNeeded()) { return CjguiPlainIntentDisposition.NeedPrepare("refresh_failed") }
        }
        return this.continueAfterRefresh(session, semantic, binding, text, lo, hi, horizontal, forward, shift)
    }

    func continueAfterRefresh(session: CjguiTextSession, semantic: CjguiTextSelectionTicket, binding: UInt64,
        text: String, lo: Int64, hi: Int64, horizontal: Bool, forward: Bool, shift: Bool): CjguiPlainIntentDisposition {
        if (let Some(disposition) <- cjguiPlainPositionTicketRefusal(binding, textBinding.nativeEpoch,
            session, semantic)) { return disposition }
        let ticket = match (textSelectionTransfer.freezeAcceptedSelection(textBinding, scenes, textBinding.surface.nodeId)) {
            case Some(t) => t
            case None => return CjguiPlainIntentDisposition.Refused("binding_stale")
        }
        let focus = cjguiPlainPositionFocus16(session, lo, shift)
        let byte = match (cjguiUtf16OffsetToUtf8(text, focus)) {
            case Some(b) => b
            case None => return CjguiPlainIntentDisposition.Refused("focus_not_utf8_boundary")
        }
        var targetByte = byte
        let (affinity, preferredX) = textPositions.plainNavigationInputs()
        var targetAffinity = affinity
        var preferred = preferredX
        let collapse = cjguiPlainPlanCollapse(text, lo, hi, shift, forward)
        if (collapse.applies && !collapse.valid) {
            return CjguiPlainIntentDisposition.Refused("collapse_not_utf8_boundary")
        }
        if (collapse.applies) {
            let point = textPositions.acceptedPosition(nativeLifetime, scenes,
                textBinding.surface.nodeId, collapse.byte, CJGUI_TEXT_AFFINITY_AUTO)
            if (point.status != CJGUI_INTERNAL_RENDERER_OK) { return CjguiPlainIntentDisposition.NeedPrepare("collapse_geometry") }
            textPositions.recordPositionCandidate(textBinding, point)
            targetByte = collapse.byte
            targetAffinity = point.affinity
        } else if (horizontal) {
            match (textPositions.visualHorizontalNeighborOnAcceptedLayout(nativeLifetime, scenes, textBinding,
                textBinding.surface.nodeId, byte, !forward,
                expectedText: text, caretAffinity: affinity)) {
                case Ready(b, a) => targetByte = b; targetAffinity = a
                case AtBoundary => return CjguiPlainIntentDisposition.AtBoundary
                case NeedPrepare(r) => return CjguiPlainIntentDisposition.NeedPrepare(r)
                case Rejected(r) => return CjguiPlainIntentDisposition.Refused(r)
            }
        } else {
            match (textPositions.verticalMoveOnAcceptedLayout(nativeLifetime, scenes, textBinding,
                textBinding.surface.nodeId, byte, forward,
                preferredX: preferred, expectedText: text, caretAffinity: affinity)) {
                case Ready(b, p, a) => targetByte = b; preferred = p; targetAffinity = a
                case AtLineBoundary => return CjguiPlainIntentDisposition.AtBoundary
                case NeedPrepare(r) => return CjguiPlainIntentDisposition.NeedPrepare(r)
                case Rejected(r) => return CjguiPlainIntentDisposition.Refused(r)
            }
        }
        let range = cjguiPlanPlainSelectionRange(session, text, targetByte, shift, horizontal, forward)
        if (let Some(disposition) <- range.disposition) { return disposition }
        let acceptedPreferred = preferred
        let acceptedAffinity = targetAffinity
        let submission = selectionSubmission.submit(ticket, range.anchor, range.target16,
            range.start, range.end, { =>
            textPositions.adoptPlainNavigation(session, if (horizontal) { -1.0 } else { acceptedPreferred },
                acceptedAffinity)
            textPositions.stampPlainBinding(textBinding.nativeEpoch)
            textSessionCounters.recordZeroWriteDecision()
            composition.noteReason("plain_intent")
        }, proxyOnlyPaint: false)
        let disposition = match (submission) {
            case CjguiSelectionSubmission.Committed => CjguiPlainIntentDisposition.Success
            case CjguiSelectionSubmission.Retained(id) => CjguiPlainIntentDisposition.Retained(id)
            case CjguiSelectionSubmission.NotAdmitted(reason) => CjguiPlainIntentDisposition.Refused(reason)
        }
        getStdOut().writeln("CJGUI_PLAIN_INTENT text=${range.name} wrote_owner=false sel=${session.selection16()[0]}:${session.selection16()[1]}")
        getStdOut().flush()
        return disposition
    }
}
