package cjgui

import std.collection.*

private let CJGUI_SEMANTIC_FOCUS_MAX_ATTEMPTS: Int64 = 3

func cjguiFocusVisibleIntersection(bounds: CjguiComposableUiRect,
    constraints: ArrayList<CjguiComposableUiClipConstraint>): CjguiComposableUiRect {
    var visible = bounds
    for (constraint in constraints) {
        visible = visible.intersect(constraint.rect)
    }
    return visible
}

func cjguiFocusRetryAllowed(attempts: Int64, didFocus: Bool): Bool {
    return !didFocus && attempts < CJGUI_SEMANTIC_FOCUS_MAX_ATTEMPTS
}

func cjguiFocusNextAttemptCount(attempts: Int64, didFocus: Bool): Int64 {
    return if (didFocus) { 0 } else { attempts + 1 }
}

func cjguiFocusBindingEpochMatches(prior: UInt64, current: UInt64): Bool {
    return prior == current
}

func cjguiFocusNativeFailureIsRetryable(status: Int32): Bool {
    return status == CJGUI_INTERNAL_RENDERER_NOT_MAIN_THREAD || status == CJGUI_INTERNAL_RENDERER_VIEW_INVALIDATED
}

/// Public normalized pointer phases. Coordinates are logical layout points,
/// never native event objects. A controller receives them through its normal
/// `applyUiEvent` path and owns the resulting business/local state.

class CjguiReadingLayoutFocus {
    let viewport: CjguiComposableUiScrollViewport
    let generation: Int64
    let declaration: Int64
    let scene: Int64
    let binding: UInt64
    let node: CjguiComposableUiLayoutNode
    let selection: CjguiTextSelectionTicket

    init(viewport: CjguiComposableUiScrollViewport, declaration: Int64, scene: Int64, binding: UInt64,
        node: CjguiComposableUiLayoutNode, selection: CjguiTextSelectionTicket) {
        this.viewport = viewport
        this.generation = viewport.requestGeneration()
        this.declaration = declaration
        this.scene = scene
        this.binding = binding
        this.node = node
        this.selection = selection
    }
}

/// B2: the bounded per-page focus/selection bookmark. It records WHERE a person
/// was (an accepted identity, its resource/kind, and a selection position), never
/// a business value: a value the owner changed while the page was hidden is read
/// from the owner on the next accepted scene, and a stale position is bounded or
/// dropped instead of replayed.
class CjguiComposableUiPageFocusBookmark {
    let groupIdentity: Int64
    let pageKey: String
    let nodeId: Int64
    let resourceId: Int64
    let nodeKind: Int64
    let selectionStart: Int64
    let selectionEnd: Int64
    /// UTF-16 code units, matching AppKit's NSRange selection positions.
    let valueLength: Int64
    let windowSession: String
    let semanticId: String
    let semanticIncarnation: Int64
    let fieldId: String
    let operationResourceId: Int64
    let operationActionName: String
    // Only short ordinary editors retain this body for a failed modal return.
    let modalBody: String

    init(groupIdentity: Int64, pageKey: String, nodeId: Int64, resourceId: Int64, nodeKind: Int64,
        selectionStart: Int64, selectionEnd: Int64, valueLength: Int64,
        windowSession!: String = "", semanticId!: String = "", semanticIncarnation!: Int64 = -1,
        fieldId!: String = "", operationResourceId!: Int64 = -1, operationActionName!: String = "",
        modalBody!: String = "") {
        this.groupIdentity = groupIdentity
        this.pageKey = pageKey
        this.nodeId = nodeId
        this.resourceId = resourceId
        this.nodeKind = nodeKind
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
        this.valueLength = valueLength
        this.windowSession = windowSession; this.semanticId = semanticId
        this.semanticIncarnation = semanticIncarnation; this.fieldId = fieldId
        this.operationResourceId = operationResourceId; this.operationActionName = operationActionName
        this.modalBody = modalBody
    }
}

class CjguiInlineDismissalReturn {
    let interaction: UInt64
    let binding: UInt64
    let scope: String
    let query: CjguiComposableUiLayoutNode
    let selected: CjguiSourceSelectionSnapshot
    let context: Int64
    var carrier: Int64 = -1
    var closedScene: Int64 = -1
    var restore: Int64 = -1
    var transfer: UInt64 = 0u64

    init(interaction: UInt64, binding: UInt64, scope: String, query: CjguiComposableUiLayoutNode,
        selected: CjguiSourceSelectionSnapshot, context: Int64) {
        this.interaction = interaction
        this.binding = binding
        this.scope = scope
        this.query = query
        this.selected = selected
        this.context = context
    }

    func sameSource(value: CjguiSourceSelectionSnapshot, beforeInstallation: Bool): Bool {
        return value.documentId == selected.documentId && value.sessionEpoch == selected.sessionEpoch &&
            value.viewGeneration == selected.viewGeneration && value.version == selected.version &&
            value.anchorByte == selected.anchorByte && value.focusByte == selected.focusByte &&
            (!beforeInstallation || value.revision == selected.revision)
    }
}

// Immutable close intent owned by one existing scene candidate. It has no
// pump/retry loop and changes no accepted modal, focus or owner state in prepare.
class CjguiCandidateModalReturn {
    let request: Int64
    let preparation: UInt64
    let layer: String
    let scene: Int64
    let baseScene: Int64
    let binding: UInt64
    let target: CjguiComposableUiLayoutNode
    let start: Int64
    let end: Int64
    let semantic: ?CjguiTextSelectionTicket
    let refusal: String
    // 0/1 use the existing ordinary/owned text-selection receipt. 2 is
    // nontext focus and 3 is initial text focus, with no selection ticket.
    let focusMode: UInt64
    let opensInlineLayer: Bool
    var contextMenuSelectionTransfer: UInt64 = 0u64
    init(request: Int64, preparation: UInt64, layer: String, scene: Int64, baseScene: Int64, binding: UInt64,
        target: CjguiComposableUiLayoutNode, start: Int64, end: Int64,
        semantic: ?CjguiTextSelectionTicket, refusal: String, focusMode!: UInt64 = 0u64,
        opensInlineLayer!: Bool = false) {
        this.request = request; this.preparation = preparation
        this.layer = layer; this.scene = scene; this.baseScene = baseScene
        this.binding = binding; this.target = target; this.start = start; this.end = end
        this.semantic = semantic; this.refusal = refusal
        this.focusMode = focusMode
        this.opensInlineLayer = opensInlineLayer
    }
    func wire(preparation: UInt64): Array<UInt64> {
        let ticket = semantic
        return [UInt64(request), UInt64(scene), UInt64(baseScene), binding,
            UInt64(target.nodeId), if (target.resourceId == -1) { UInt64.Max } else { UInt64(target.resourceId) }, UInt64(target.nodeKind),
            if (focusMode >= 2u64) { UInt64.Max } else { UInt64(start) },
            if (focusMode >= 2u64) { UInt64.Max } else { UInt64(end) },
            if (focusMode >= 2u64) { focusMode } else if (ticket.isSome()) { 1u64 } else { 0u64 },
            if (let Some(t) <- ticket) { UInt64(t.contentVersion) } else { 0u64 },
            if (let Some(t) <- ticket) { UInt64(t.contextEpoch) } else { 0u64 },
            if (let Some(t) <- ticket) { UInt64(t.mirrorRevision) } else { 0u64 },
            if (let Some(t) <- ticket) { UInt64(t.selectionRevision) } else { 0u64 },
            UInt64(target.semanticIncarnation), preparation]
    }
}


/// Owns the one focus proof reserved for an accepted reading-layout update.
class CjguiWindowReadingLayoutFocus {
    private var readingLayoutFocus: ?CjguiReadingLayoutFocus = None

    func preserve(viewport: CjguiComposableUiScrollViewport, instanceToken: Int64,
        nativeInputScene: CjguiComposableUiScene, focus: (Int64, Int64, Int64), ownedTextSession: ?CjguiTextSession,
        textSessionBindingEpoch: UInt64, isWindowOpen: Bool, closeIntentPending: Bool,
        layerFocus: CjguiWindowLayerFocus, focusRequests: CjguiWindowFocusRequests,
        controller: CjguiComposableUiController): Unit {
        let (focusedNodeId, focusedResourceId, focusedNodeKind) = focus
        readingLayoutFocus = None
        if (!isWindowOpen || closeIntentPending || viewport.ownerWindowToken() != instanceToken ||
            layerFocus.modalLayerId() != "" || focusRequests.hasPendingSemanticFocus() || focusRequests.hasPendingScopedFocus()) { return }
        let session = match (ownedTextSession) { case Some(value) => value; case None => return }
        if (!session.isBound() || session.hasComposition()) { return }
        let node = nativeInputScene.nodeForId(focusedNodeId)
        if (node.nodeId != focusedNodeId || node.resourceId != focusedResourceId || node.nodeKind != focusedNodeKind ||
            node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !node.canReceiveFocus() ||
            !cjguiWindowViewportAncestorsInScene(nativeInputScene, node).any({parent =>
                parent.scrollViewport.getOrThrow().viewStateIdentity() == viewport.viewStateIdentity()})) { return }
        readingLayoutFocus = Some(CjguiReadingLayoutFocus(viewport, controller.uiSceneVersion(), nativeInputScene.version,
            textSessionBindingEpoch, node, session.freezeSelectionTicket()))
    }

    func consume(declaredVersion: Int64, instanceToken: Int64, nativeInputScene: CjguiComposableUiScene,
        focus: (Int64, Int64, Int64), ownedTextSession: ?CjguiTextSession,
        textSessionBindingEpoch: UInt64, layerFocus: CjguiWindowLayerFocus,
        focusRequests: CjguiWindowFocusRequests): Bool {
        let (focusedNodeId, focusedResourceId, focusedNodeKind) = focus
        let intent = match (readingLayoutFocus) { case Some(value) => value; case None => return false }
        let session = match (ownedTextSession) {
            case Some(value) => value
            case None => readingLayoutFocus = None; return false
        }
        let node = nativeInputScene.nodeForId(focusedNodeId)
        let viewport = intent.viewport
        if (viewport.requestGeneration() != intent.generation || textSessionBindingEpoch != intent.binding ||
            focusedNodeId != intent.node.nodeId || focusedResourceId != intent.node.resourceId ||
            focusedNodeKind != intent.node.nodeKind || layerFocus.modalLayerId() != "" ||
            focusRequests.hasPendingSemanticFocus() || focusRequests.hasPendingScopedFocus() ||
            !session.selectionTicketMatches(intent.selection)) {
            readingLayoutFocus = None
            return false
        }
        if (declaredVersion < intent.declaration || nativeInputScene.version <= intent.scene ||
            viewport.acceptedRequestGeneration() != intent.generation) { return false }
        readingLayoutFocus = None
        return viewport.ownerWindowToken() == instanceToken && node.nodeId == focusedNodeId &&
            node.identityKey == intent.node.identityKey && node.value == intent.node.value &&
            node.inputScopeId == intent.node.inputScopeId && node.canReceiveFocus() &&
            cjguiWindowViewportAncestorsInScene(nativeInputScene, node).any({parent =>
                parent.scrollViewport.getOrThrow().viewStateIdentity() == viewport.viewStateIdentity()})
    }
}
