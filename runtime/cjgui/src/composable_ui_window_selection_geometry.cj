package cjgui

import std.collection.*
import std.env.*

/// The last accepted geometry and the completion signed for one original
/// selection gesture. Neither receipt grants authority to change the choice.
class CjguiWindowSelectionGeometryState {
    private var acceptedGeometry: ?CjguiAcceptedSelectionGeometry = None
    private var signedGestureRequest: ?CjguiSelectionGeometryRequest = None
    private var signedGestureIdentity: Array<UInt64> = []

    func accepted(): ?CjguiAcceptedSelectionGeometry { return acceptedGeometry }

    func currentRequest(): ?CjguiSelectionGeometryRequest {
        if (let Some(value) <- acceptedGeometry) { return Some(value.request) }
        return None
    }

    func beginPromotion(): ?CjguiAcceptedSelectionGeometry {
        let previous = acceptedGeometry
        acceptedGeometry = None
        return previous
    }

    func publishAccepted(observation: CjguiAcceptedSelectionGeometry): Unit {
        acceptedGeometry = Some(observation)
    }

    func recordGesture(fact: Array<UInt64>, accepted: Bool, choice: ?CjguiSelectionGeometryRequest): Unit {
        if (fact.size != 19) { return }
        signedGestureIdentity = fact
        signedGestureRequest = if (accepted) { choice } else { None }
    }

    func readGesture(windowOpen: Bool, fact: Array<UInt64>):
        (CjguiSelectionGestureReading, ?CjguiSelectionGeometryRequest) {
        let reading = cjguiReadSelectionGesture(windowOpen, fact, signedGestureIdentity, signedGestureRequest)
        let request: ?CjguiSelectionGeometryRequest = match (reading) {
            case CjguiSelectionGestureReading.OwnerCandidate => signedGestureRequest
            case _ => None
        }
        return (reading, request)
    }

    func resetBinding(): Unit {
        acceptedGeometry = None
        signedGestureRequest = None
        signedGestureIdentity = []
    }
}

func cjguiFindSelectionObservationNode(root: CjguiComposableUiNode, node: Int64): ?CjguiComposableUiNode {
    if (root.nodeId == node) { return Some(root) }
    for (child in root.children()) {
        let found = cjguiFindSelectionObservationNode(child, node)
        if (found.isSome()) { return found }
    }
    return None
}

func cjguiSelectionObservationForInteraction(previous: CjguiAcceptedSelectionGeometry,
    scene: CjguiComposableUiScene, resize: UInt64, transform: Int64, bindingEpoch: UInt64,
    bindings: CjguiWindowSemanticBindings): ?CjguiSelectionGeometryRequest {
    let node = scene.nodeForId(previous.request.nodeId)
    if (previous.scene != scene.version || previous.resize != resize ||
        previous.transform != transform ||
        previous.nativeBinding != bindings.currentEpoch(node) ||
        previous.request.binding != bindingEpoch || node.nodeId != previous.request.nodeId ||
        node.resourceId != previous.request.resourceId || node.nodeKind != previous.request.nodeKind ||
        node.value != previous.request.mirror.text) { return None }
    return Some(previous.request)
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

/// Bounded diagnostics for the request, its deferral and its first stale source.
class CjguiWindowSelectionRestoreTrace {
    private let sourceStaleEnabled: Bool
    private var requestSerial: UInt64 = 0u64
    private var lastGate = ""
    private var gateRows: Int64 = 0
    private var firstStaleRequest: Int64 = -1

    init(sourceStaleEnabled: Bool) { this.sourceStaleEnabled = sourceStaleEnabled }

    func traceRequest(handoff: CjguiWindowOwnerHandoff, restore: CjguiWindowSelectionRestoreState,
        sessionToken: UInt64, bindingEpoch: UInt64, phase: String, caller: String, node: Int64,
        resource: Int64, kind: Int64, a: Int64, b: Int64): Unit {
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isNone() || requestSerial >= 96u64) { return }
        let next = requestSerial + 1u64
        let pending = match (restore.pending()) { case Some(request) => request.id; case None => -1 }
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
        requestSerial = next
    }

    func admitGate(restore: CjguiWindowSelectionRestoreState, reason: String, enabled: Bool): ?Int64 {
        if (!enabled || gateRows >= 48) { return None }
        if (let Some(request) <- restore.pending()) {
            let key = "${request.id}:${reason}"
            if (key == lastGate) { return None }
            lastGate = key
            gateRows += 1
            return Some(request.id)
        }
        return None
    }

    func observeFirstStale(status: Int32, stage: String, reason: String, pending: ?CjguiPendingSelectionRestore,
        sessionToken: UInt64, sceneVersion: Int64, bindingEpoch: UInt64, transferId: UInt64,
        prepared: ?CjguiComposableUiPreparedCandidate): Unit {
        if (!sourceStaleEnabled || status != CJGUI_INTERNAL_RENDERER_SCENE_STALE) { return }
        let request = match (pending) { case Some(value) => value; case None => return }
        if (request.id == firstStaleRequest) { return }
        let preparation = match (prepared) {
            case Some(candidate) => "${candidate.preparationId}:${candidate.paintScene.version}"
            case None => "none"
        }
        let line = "CJGUI_SOURCE_FIRST_MANAGED_STALE session=${sessionToken} request=${request.id} " +
            "stage=${stage} reason=${reason} scene=${sceneVersion} prepared=${preparation} " +
            "target=${request.nodeId}:${request.resourceId}:${request.nodeKind} " +
            "binding=${request.bindingEpoch}:${bindingEpoch} transfer=${transferId}"
        firstStaleRequest = request.id
        println(line)
    }
}
