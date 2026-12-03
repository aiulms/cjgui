package cjgui

import std.collection.*
import std.env.*

/// Selection-geometry observation, scroll-origin anchor freezing, selection
/// ticket refusal and selection-restore request tracing.
///
/// Split out of `CjguiComposableUiWindow` (task B13). Every declaration here is
/// package-private and reads only facts its caller already owns: the window
/// stays the single writer of `acceptedSelectionGeometry`,
/// `geometryTransformVersion`, `selectionPaintPublication`,
/// `lastNativeFailure` and the restore-trace serial, and applies the returned
/// values itself. No helper takes a callback, so the split allocates no
/// closure and exports no symbol outside this package.

/// One promotion decision for the accepted selection geometry. `geometry` is
/// the complete new observation slot (None retires the old one) and
/// `revealedTransformAdvance` is the one window scalar the caller must add.
class CjguiSelectionGeometryPromotion {
    let geometry: ?CjguiAcceptedSelectionGeometry
    let revealedTransformAdvance: Bool

    init(geometry: ?CjguiAcceptedSelectionGeometry, revealedTransformAdvance!: Bool = false) {
        this.geometry = geometry
        this.revealedTransformAdvance = revealedTransformAdvance
    }
}

/// Experimental read-only expectation; no setter, owner lock or UI call.
func cjguiFreezeSelectionGeometryRequest(isWindowOpen: Bool, session: Option<CjguiTextSession>,
    window: Int64, bindingEpoch: UInt64, nodeId: Int64, resourceId: Int64,
    nodeKind: Int64): ?CjguiSelectionGeometryRequest {
    let bound = match (session) { case Some(value) => value; case None => return None }
    if (!isWindowOpen || !bound.isBound() || bound.hasComposition() ||
        bound.awaitingCalibration() || nodeId < 0) { return None }
    let ticket = bound.freezeSelectionTicket()
    let mirror = bound.mirrorSnapshot()
    if (!mirror.prepared || mirror.sourceVersion != ticket.contentVersion ||
        mirror.contentVersion != ticket.contentVersion || mirror.text.size > 65536) { return None }
    let source = bound.sourceSelectionSnapshot()
    let (a16, f16) = bound.directedSelection16()
    let local = match (bound.sourceBytesForSelection16(a16, f16)) {
        case Some(value) => value; case None => return None
    }
    if (let Some(choice) <- source) {
        if (choice.version != ticket.contentVersion || choice.revision != ticket.selectionRevision ||
            choice.anchorByte != local[0] || choice.focusByte != local[1]) { return None }
    }
    if (!bound.selectionTicketMatches(ticket)) { return None }
    return Some(CjguiSelectionGeometryRequest(window, bindingEpoch, nodeId, resourceId, nodeKind,
        ticket, source, mirror, local[0], local[1], a16, f16))
}

func cjguiFindSelectionObservationNode(root: CjguiComposableUiNode, node: Int64): ?CjguiComposableUiNode {
    if (root.nodeId == node) { return Some(root) }
    for (child in root.children()) {
        let found = cjguiFindSelectionObservationNode(child, node)
        if (found.isSome()) { return found }
    }
    return None
}

/// The accepted binding epoch of one node. It reuses the package-local lookup
/// over the window's published table instead of adding a second definition.
func cjguiCurrentAcceptedBindingEpoch(bindings: HashMap<Int64, (String, UInt64)>,
    node: CjguiComposableUiLayoutNode): UInt64 {
    return cjguiAcceptedBindingEpochIn(bindings, node.nodeId, cjguiWindowNativeSemanticBindingKey(node))
}

func cjguiPromoteAcceptedSelectionGeometry(window: CjguiComposableUiWindow,
    observation: ?CjguiSelectionGeometryRequest, previous: ?CjguiAcceptedSelectionGeometry,
    isWindowOpen: Bool, session: Option<CjguiTextSession>, scene: CjguiComposableUiScene,
    windowToken: Int64, sessionToken: UInt64, bindingEpoch: UInt64, ownedNodeId: Int64,
    ownedResourceId: Int64, ownedNodeKind: Int64, bindings: HashMap<Int64, (String, UInt64)>,
    resize: UInt64, transform: Int64): CjguiSelectionGeometryPromotion {
    // This function runs only after successful acceptance. Absence or loss of
    // source eligibility retires the old observation; cancellation never calls
    // it. Do not fill a missing candidate from the live session.
    let request = match (observation) {
        case Some(value) => value
        case None => return CjguiSelectionGeometryPromotion(None)
    }
    let bound = match (session) {
        case Some(value) => value
        case None => return CjguiSelectionGeometryPromotion(None)
    }
    let node = scene.nodeForId(request.nodeId)
    if (!isWindowOpen || !bound.isBound() || bound.hasComposition() || bound.awaitingCalibration() ||
        request.window != windowToken || request.binding != bindingEpoch ||
        request.nodeId != ownedNodeId || request.resourceId != ownedResourceId ||
        request.nodeKind != ownedNodeKind || node.nodeId != request.nodeId ||
        node.resourceId != request.resourceId || node.nodeKind != request.nodeKind ||
        node.value != request.mirror.text) { return CjguiSelectionGeometryPromotion(None) }
    // Only the candidate's immutable request is promoted. A newer live
    // choice makes this observation pending/refused for that new caller.
    let basis = CjguiAcceptedSelectionGeometry(request, scene.version,
        resize, transform, cjguiCurrentAcceptedBindingEpoch(bindings, node))
    // A completed identical choice stays complete through paint/wheel turns.
    // Navigation transports the new directed active end through this actual
    // acceptance seam; queries never initiate scrolling or refresh.
    let alreadyRevealed = match (previous) {
        case Some(value) => value.scene == scene.version && value.resize == resize &&
            cjguiSameSelectionGeometryRequest(value.request, request)
        case None => false
    }
    var revealLease = match (previous) { case Some(value) => value.nativeLayoutLease; case None => 0u64 }
    var revealedAdvance = false
    if (!alreadyRevealed) {
        let current = window.freezeSelectionGeometryRequest()
        if (current.isNone() || !cjguiSameSelectionGeometryRequest(request, current.getOrThrow())) {
            return CjguiSelectionGeometryPromotion(None)
        }
        let retainedLease = match (previous) {
            case Some(value) => if (cjguiSameSelectionGeometryRequest(value.request, request)) { value.nativeLayoutLease } else { 0u64 }
            case None => 0u64
        }
        let (status, changed, lease) = cjguiRevealAcceptedSelectionNative(sessionToken, basis, retainedLease)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            // The existing refresh epoch owns this bounded pending work.
            // Its original choice remains unready; no input is replayed.
            window.requestRefresh()
            return CjguiSelectionGeometryPromotion(None)
        }
        if (changed) { revealedAdvance = true }
        revealLease = lease
    }
    let acceptedTransform = if (revealedAdvance) { transform + 1 } else { transform }
    return CjguiSelectionGeometryPromotion(Some(CjguiAcceptedSelectionGeometry(request,
        scene.version, resize, acceptedTransform,
        cjguiCurrentAcceptedBindingEpoch(bindings, node), nativeLayoutLease: revealLease)),
        revealedTransformAdvance: revealedAdvance)
}

func cjguiSelectionObservationForInteraction(previous: CjguiAcceptedSelectionGeometry,
    scene: CjguiComposableUiScene, resize: UInt64, transform: Int64, bindingEpoch: UInt64,
    bindings: HashMap<Int64, (String, UInt64)>): ?CjguiSelectionGeometryRequest {
    let node = scene.nodeForId(previous.request.nodeId)
    if (previous.scene != scene.version || previous.resize != resize ||
        previous.transform != transform ||
        previous.nativeBinding != cjguiCurrentAcceptedBindingEpoch(bindings, node) ||
        previous.request.binding != bindingEpoch || node.nodeId != previous.request.nodeId ||
        node.resourceId != previous.request.resourceId || node.nodeKind != previous.request.nodeKind ||
        node.value != previous.request.mirror.text) { return None }
    return Some(previous.request)
}

/// One original expectation, one protected UI query, then an owner-side
/// recheck. No owner lock is held across the dispatcher. This observation
/// cannot acknowledge native installation or authorize input.
func cjguiReadAcceptedSelectionGeometry(window: CjguiComposableUiWindow,
    expected: CjguiSelectionGeometryRequest, localByte: Int64,
    acceptedGeometry: ?CjguiAcceptedSelectionGeometry, scene: CjguiComposableUiScene, resize: UInt64,
    transform: Int64, bindings: HashMap<Int64, (String, UInt64)>,
    sessionToken: UInt64): CjguiSelectionGeometryObservation {
    let current = match (window.freezeSelectionGeometryRequest()) {
        case Some(value) => value
        case None => return CjguiSelectionGeometryObservation("selection_unavailable", expected)
    }
    if (!cjguiSameSelectionGeometryRequest(expected, current)) {
        return CjguiSelectionGeometryObservation("selection_superseded", expected)
    }
    let accepted = match (acceptedGeometry) {
        case Some(value) => value
        case None => return CjguiSelectionGeometryObservation("pending_selection_publication", expected)
    }
    if (!cjguiSameSelectionGeometryRequest(expected, accepted.request)) {
        return CjguiSelectionGeometryObservation("pending_selection_publication", expected)
    }
    let node = scene.nodeForId(expected.nodeId)
    if (accepted.scene != scene.version || accepted.resize != resize ||
        accepted.transform != transform ||
        accepted.nativeBinding != cjguiCurrentAcceptedBindingEpoch(bindings, node) ||
        node.nodeId != expected.nodeId ||
        node.resourceId != expected.resourceId || node.nodeKind != expected.nodeKind ||
        node.value != expected.mirror.text) {
        return CjguiSelectionGeometryObservation("accepted_selection_basis_changed", expected)
    }
    if (localByte < 0 || localByte > expected.mirror.text.size ||
        cjguiUtf8OffsetToUtf16(expected.mirror.text, localByte).isNone()) {
        return CjguiSelectionGeometryObservation("invalid_utf8_boundary", expected)
    }
    let (position, rect, dpi, bodyHash, nativeRange) = cjguiReadSelectionGeometryNative(sessionToken, accepted,
        cjguiCurrentAcceptedBindingEpoch(bindings, node), localByte)
    let after = window.freezeSelectionGeometryRequest()
    if (after.isNone() || !cjguiSameSelectionGeometryRequest(expected, after.getOrThrow()) ||
        scene.version != accepted.scene || transform != accepted.transform) {
        return CjguiSelectionGeometryObservation("selection_superseded_during_query", expected)
    }
    if (position.status != CJGUI_INTERNAL_RENDERER_OK || position.sceneVersion != UInt64(accepted.scene) ||
        position.nodeId != expected.nodeId || position.layoutLease == 0u64 || dpi == 0u64) {
        return CjguiSelectionGeometryObservation(cjguiTextGeometryReasonForStatus(position.status), expected)
    }
    return CjguiSelectionGeometryObservation("ready", expected, position: Some(position),
        screenX: rect[4], screenY: rect[5], dpi: dpi, bodyHash: bodyHash, nativeRange: nativeRange,
        visibleBounds: rect[6..10])
}

/// Fresh accepted-layout resolution for one display byte. The caller's
/// committed position is only a lease reuse hint; a stale stop is re-resolved
/// once instead of moving an in-flight candidate to another identity.
func cjguiAcceptedPosition(committed: HashMap<Int64, CjguiAcceptedTextPosition>, sessionToken: UInt64,
    sceneVersion: Int64, nodeId: Int64, byte: Int64, affinity: UInt32): CjguiAcceptedTextPosition {
    var lease = 0u64
    var stop = 0u64
    if (let Some(old) <- committed.get(nodeId)) {
        if (old.displayByte == byte && old.affinity == affinity && affinity != CJGUI_TEXT_AFFINITY_AUTO) {
            lease = old.layoutLease
            stop = old.stopId
        }
    }
    var position = cjguiQueryAcceptedPosition(sessionToken, nodeId, UInt64(sceneVersion),
        0u32, byte, affinity, lease, stop, false, 0.0, 0.0)
    // Persistent source selection survives relayout; its old stop does not.
    // This is fresh resolution before freezing a geometry query, never an
    // in-flight candidate being moved to another semantic identity.
    if (position.status == CJGUI_INTERNAL_RENDERER_SCENE_STALE && stop != 0u64) {
        position = cjguiQueryAcceptedPosition(sessionToken, nodeId, UInt64(sceneVersion),
            0u32, byte, affinity, 0u64, 0u64, false, 0.0, 0.0)
    }
    return position
}

/// Freeze a passive source-window anchor from this window's real accepted
/// text layout. The product supplies its source identity and mapping; the
/// framework supplies all coordinate facts and owns their later promotion.
func cjguiFreezeScrollOriginAnchor(viewport: CjguiComposableUiScrollViewport, nodeId: Int64,
    localByte: Int64, sourceAnchor: String, binding: CjguiComposableUiScrollOriginBinding,
    isWindowOpen: Bool, settlementPending: Bool, windowToken: Int64, scene: CjguiComposableUiScene,
    committed: HashMap<Int64, CjguiAcceptedTextPosition>,
    sessionToken: UInt64): ?CjguiComposableUiScrollOriginAnchor {
    if (!isWindowOpen || settlementPending || viewport.ownerWindowToken() != windowToken ||
        sourceAnchor.size == 0 || viewport.acceptedSolveCount() <= 0) { return None }
    let acceptedBinding = match (viewport.acceptedCoordinateOrigin()) {
        case Some(value) => value
        case None => return None
    }
    if (!acceptedBinding.matches(binding)) { return None }
    let node = scene.nodeForId(nodeId)
    if (node.nodeId != nodeId || node.value.size == 0 || localByte < 0 ||
        localByte > node.value.toArray().size || node.bounds.width <= 0 || node.bounds.height <= 0) { return None }
    var innerTop: Int64 = 0
    var hasViewport = false
    for (scroll in scene.nodes()) {
        if (let Some(state) <- scroll.scrollViewport) {
            if (state.viewStateIdentity() == viewport.viewStateIdentity()) {
                innerTop = scroll.bounds.y + scroll.style.padding
                hasViewport = true
                break
            }
        }
    }
    if (!hasViewport) { return None }
    let position = cjguiAcceptedPosition(committed, sessionToken, scene.version, nodeId, localByte,
        CJGUI_TEXT_AFFINITY_AUTO)
    if (position.status != CJGUI_INTERNAL_RENDERER_OK || position.layoutLease == 0u64 ||
        position.sceneVersion != UInt64(scene.version) || position.height <= 0.0 ||
        node.clip.width <= 0 || node.clip.height <= 0 ||
        position.y + position.height <= Float64(node.clip.y) ||
        position.y >= Float64(node.clip.y + node.clip.height)) { return None }
    return Some(CjguiComposableUiScrollOriginAnchor(viewport.viewStateIdentity(), windowToken,
        viewport.acceptedSolveCount(), viewport.requestGeneration(), acceptedBinding, sourceAnchor,
        localByte, nodeId, node.value, "accepted_layout:${position.layoutLease}:${position.stopId}",
        node.bounds.width, node.bounds.y - innerTop, position.y - Float64(innerTop),
        position.y - Float64(node.bounds.y), node,
        acceptedOffset: viewport.acceptedOffset(), requestedOffset: viewport.offset()))
}

func cjguiRecordInstalledScrollOriginSource(scene: CjguiComposableUiScene,
    scroll: CjguiWindowScrollState, session: CjguiTextSession, targetNodeId: Int64,
    sourceEpoch: UInt64): Unit {
    let nodes = scene.nodes()
    var targetIndex: Int64 = -1
    var index: Int64 = 0
    for (node in nodes) {
        if (node.nodeId == targetNodeId) { targetIndex = index; break }
        index += 1
    }
    if (targetIndex < 0) { return }
    for (bindingIndex in 0..scroll.acceptedScrollBindingCount()) {
        let binding = scroll.acceptedBindingAt(bindingIndex)
        var scrollIndex: Int64 = -1
        index = 0
        for (node in nodes) {
            if (node.nodeId == binding.nodeId) { scrollIndex = index; break }
            index += 1
        }
        if (scrollIndex >= 0 && targetIndex > scrollIndex &&
            targetIndex < scrollIndex + nodes[scrollIndex].subtreeNodeCount) {
            binding.viewport.recordAcceptedOriginSource(session, sourceEpoch)
        }
    }
}

/// Preserve the original short-circuit order and single semantic observation.
/// A negative admission names the actual first guard instead of one label.
func cjguiAcceptedSelectionTicketRefusal(ticket: CjguiAcceptedSelectionTicket,
    session: Option<CjguiTextSession>, bindingEpoch: UInt64,
    scene: CjguiComposableUiScene): String {
    let bound = match (session) { case Some(s) => s; case None => return "session_missing" }
    let node = scene.nodeForId(ticket.nodeId)
    if (bindingEpoch != ticket.bindingEpoch) { return "binding_epoch" }
    if (!bound.selectionTicketMatches(ticket.semantic)) { return "semantic_ticket" }
    if (scene.version != ticket.sceneVersion) { return "accepted_scene" }
    if (node.nodeId != ticket.nodeId) { return "target_node" }
    if (node.resourceId != ticket.resourceId) { return "target_resource" }
    if (node.nodeKind != ticket.nodeKind) { return "target_kind" }
    if (node.value != ticket.value) { return "target_body" }
    return ""
}

/// Read-only input provenance for an accepted surface. The opaque identity
/// confers no source range and authorizes no edit; the owner choice and the
/// captured native range still have to pass both checks.
func cjguiAcceptedSelectionTransferId(nodeId: Int64, resourceId: Int64,
    transfer: CjguiWindowSelectionTransfer, bindingEpoch: UInt64): UInt64 {
    if (nodeId <= 0) { return 0u64 }
    let context = match (transfer.active()) {
        case Some(value) => value
        case None => return 0u64
    }
    let receipt = context.receipt
    if (!context.active || receipt.nodeId != UInt64(nodeId) || receipt.resourceId != resourceId ||
        receipt.bindingEpoch != bindingEpoch || receipt.firstResponder != 1u8 ||
        receipt.proxyGeneration == 0u64) { return 0u64 }
    return context.candidate.transferId
}

// An explicit B install can advance the text binding without presenting
// another scene. Publish new declarations for that actual completion; never
// rewrite an old identity at command admission.
@When[os == "macOS"]
func cjguiStageInstalledHistoryContinuity(sessionToken: UInt64,
    value: CjguiInstalledSelectionCompletion, commandState: CjguiWindowCommandState): Unit {
    if (commandState.acceptedCount() != commandState.stagedCount()) { return }
    var index: Int64 = 0
    while (index < commandState.stagedCount()) {
        let previous = commandState.acceptedAt(index)
        let replacement = commandState.stagedAt(index)
        if (previous.originToken != 0u64 && previous.originToken != replacement.originToken &&
            previous.identity.isSome() && replacement.identity.isSome()) {
            let before = previous.identity.getOrThrow()
            let after = replacement.identity.getOrThrow()
            // The real B installation may have changed the binding while
            // an already-produced key still holds the prior token. All
            // of the managed command's business identity stays exact.
            if (after.completionPolicy == 1u32 && after.isEnabled &&
                after.textSessionBindingEpoch == value.targetBindingEpoch &&
                before.textSessionBindingEpoch != after.textSessionBindingEpoch &&
                before.sameAs(after, throughSelectionBinding: true)) {
                let _ = internalRendererStageInstalledHistoryContinuity(sessionToken, UInt32(index),
                    value.transferId, previous.originToken, replacement.originToken)
            }
        }
        index += 1
    }
}

/// Carry an already accepted caret prefix through the existing restore path
/// while a new presenter maps the same history choice.
func cjguiPendingCaretSourceChoiceMatches(ticket: CjguiAcceptedSelectionTicket,
    sourceAnchorByte: Int64, sourceFocusByte: Int64, caret: CjguiWindowCaretInput,
    restore: CjguiWindowSelectionRestoreState, session: Option<CjguiTextSession>): Bool {
    if (!caret.editApplied() || caret.prefix().isNone() || restore.pending().isNone()) { return false }
    let prior = restore.pending().getOrThrow()
    let bound = match (session) { case Some(value) => value; case None => return false }
    return caret.restoreRequestId() == prior.id && bound.selectionTicketMatches(prior.semantic) &&
        bound.selectionTicketMatches(ticket.semantic) &&
        prior.matchesCaretSourceRemap(ticket.semantic, ticket.bindingEpoch,
            caret.prefix().getOrThrow().sequence, sourceAnchorByte, sourceFocusByte)
}

/// Bounded (96 lines) diagnostic projection of one restore-request admission.
/// The updated serial is returned so the window keeps the only counter; the
/// helper reads the pending slot and the owner handoff without changing them.
func cjguiTraceSelectionRestoreRequest(serial: UInt64, window: CjguiComposableUiWindow,
    handoff: CjguiWindowOwnerHandoff, restore: CjguiWindowSelectionRestoreState,
    sessionToken: UInt64, bindingEpoch: UInt64, phase: String, caller: String, node: Int64,
    resource: Int64, kind: Int64, a: Int64, b: Int64): UInt64 {
    if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isNone() || serial >= 96u64) { return serial }
    let next = serial + 1u64
    let pending = window.pendingSelectionRestoreId()
    let handoffIdentity = match (handoff.current()) { case Some(value) => value.identity; case None => 0u64 }
    let associated = match (handoff.current()) { case Some(value) => value.requestId; case None => -1 }
    getStdOut().writeln("CJGUI_RESTORE_REQUEST serial=${next} phase=${phase} caller=${caller} window=${sessionToken} binding=${bindingEpoch} pending=${pending} handoff=${handoffIdentity} associated=${associated} transfer=${restore.transferId()} target=${node}:${resource}:${kind} proxy=${a}:${b}")
    if (let Some(prior) <- restore.pending()) {
        let t = prior.semantic
        getStdOut().writeln("CJGUI_RESTORE_FROZEN serial=${next} id=${prior.id} context=${t.contextEpoch} mirror=${t.mirrorRevision} version=${t.contentVersion}:${t.sourceVersion} revision=${t.selectionRevision} mapped=${prior.commitSourceSelection} source=${prior.sourceAnchor16}:${prior.sourceFocus16} bytes=${prior.sourceCoordinatesAreBytes} foreground=${prior.foregroundOnly} paint=${prior.proxyOnlyPaint} caret=${prior.caretInputSequence}")
        if (let Some(choice) <- prior.frozenSourceChoice) {
            getStdOut().writeln("CJGUI_RESTORE_CHOICE serial=${next} document=[${choice.documentId}] epoch=${choice.sessionEpoch} view=${choice.viewGeneration} version=${choice.version} revision=${choice.revision} source=${choice.anchorByte}:${choice.focusByte}")
        }
    }
    getStdOut().flush()
    return next
}