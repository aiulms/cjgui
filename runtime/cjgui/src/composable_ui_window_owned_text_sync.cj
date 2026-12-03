package cjgui

/// Owned-text horizontal navigation, plain-selection proxy synchronisation,
/// terminal Present selection-handoff retirement and the first source-stale
/// trace, extracted from `CjguiComposableUiWindow`.
///
/// The window supplies live input facts at the original call sites. It
/// coordinates focus, native synchronization and owner callbacks.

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

struct CjguiPresentationTextSurface {
    let nodeId: Int64
    let resourceId: Int64
    let sceneVersion: Int64

    init(nodeId: Int64, resourceId: Int64, sceneVersion: Int64) {
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.sceneVersion = sceneVersion
    }

    static func absent(): CjguiPresentationTextSurface {
        return CjguiPresentationTextSurface(-1, -1, -1)
    }
}

/// The source session and the native surface that currently receives input.
/// Presentation changes may advance the native binding while the logical
/// source remains live.
class CjguiWindowTextBinding {
    private var sourceSession: ?CjguiTextSession = None
    private var sourceGeneration: UInt64 = 0u64
    private var sourceIdentity = CjguiOwnedTextSurface(-1, -1, -1)
    private var rendererBindingEpoch: UInt64 = 0u64
    private var presentationValue = CjguiPresentationTextSurface.absent()

    prop nativeEpoch: UInt64 { get() { return rendererBindingEpoch } }
    prop presentation: CjguiPresentationTextSurface { get() { return presentationValue } }
    prop session: ?CjguiTextSession { get() { return sourceSession } }
    prop sourceEpoch: UInt64 { get() { return sourceGeneration } }
    prop surface: CjguiOwnedTextSurface { get() { return sourceIdentity } }

    func matchesSession(expected: CjguiTextSession): Bool {
        if (let Some(current) <- sourceSession) {
            return refEq(current, expected)
        }
        return false
    }

    func publishSource(session: CjguiTextSession, nodeId: Int64, resourceId: Int64, nodeKind: Int64): Unit {
        sourceSession = Some(session)
        sourceGeneration += 1u64
        sourceIdentity = CjguiOwnedTextSurface(nodeId, resourceId, nodeKind)
    }

    func retireSession(): Unit {
        sourceSession = None
        sourceGeneration += 1u64
    }

    // The window clears its accepted geometry between the two retire steps.
    func clearSourceIdentity(): Unit {
        sourceIdentity = CjguiOwnedTextSurface(-1, -1, -1)
    }

    func nativeDeclaration(): (Bool, UInt64, Int64, UInt32) {
        if (sourceSession.isNone() || sourceIdentity.nodeId == 0 || sourceIdentity.nodeKind < 0) {
            return (false, 0u64, -1, 0u32)
        }
        if (presentationValue.nodeId >= 0) {
            return (true, UInt64(presentationValue.nodeId), presentationValue.resourceId, UInt32(CJGUI_COMPOSABLE_UI_TEXT))
        }
        return (true, UInt64(sourceIdentity.nodeId), sourceIdentity.resourceId, UInt32(sourceIdentity.nodeKind))
    }

    func advanceNativeEpoch(): Unit { rendererBindingEpoch += 1u64 }

    /// The native declaration uses this target before its scene is published.
    func stagePresentationTarget(nodeId: Int64, resourceId: Int64): Bool {
        if (presentationValue.nodeId == nodeId && presentationValue.resourceId == resourceId) { return false }
        presentationValue = CjguiPresentationTextSurface(nodeId, resourceId, presentationValue.sceneVersion)
        advanceNativeEpoch()
        return true
    }

    func recordPresentationScene(sceneVersion: Int64): Unit {
        presentationValue = CjguiPresentationTextSurface(presentationValue.nodeId, presentationValue.resourceId,
            sceneVersion)
    }

    /// A refused declaration clears its target and retains the prior scene version.
    func refusePresentationTarget(): Unit {
        presentationValue = CjguiPresentationTextSurface(-1, -1, presentationValue.sceneVersion)
        advanceNativeEpoch()
    }

    func recordPresentationSurface(surface: CjguiPresentationTextSurface): Unit { presentationValue = surface }
    func clearPresentation(): Unit { presentationValue = CjguiPresentationTextSurface.absent() }

    func adoptSelectionReceipt(bindingEpoch: UInt64, surface: CjguiPresentationTextSurface): Unit {
        rendererBindingEpoch = bindingEpoch
        recordPresentationSurface(surface)
    }

    func beginSourceHandoff(bindingEpoch: UInt64): (UInt64, CjguiPresentationTextSurface) {
        let prior = (rendererBindingEpoch, presentationValue)
        adoptSelectionReceipt(bindingEpoch, CjguiPresentationTextSurface.absent())
        return prior
    }

    func restoreSourceHandoff(prior: (UInt64, CjguiPresentationTextSurface)): Unit {
        adoptSelectionReceipt(prior[0], prior[1])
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
