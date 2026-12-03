package cjgui

import std.collection.*

// Window geometry/hit-test queries, preview-vs-ordinary selection paint
// restaging, and accepted caret/text-range geometry.
//
// Everything here is package-private. The window keeps ownership of its session
// token, accepted scene, owned text session and paint publication; it calls in
// with immutable facts and applies the small update answer that comes back. No
// function in this file writes a window field, allocates a callback, or accepts
// a new selection: the same committed state answers the same question.

// ---------------------------------------------------------------------------
// Part A: window/scene geometry and hit-test queries
// ---------------------------------------------------------------------------

/// Accepted rect of one scene node as (x, y, width, height).
func cjguiWindowNodeRect(session: UInt64, nodeId: Int64): ?(Int64, Int64, Int64, Int64) {
    var x: Int64 = 0
    var y: Int64 = 0
    var w: Int64 = 0
    var h: Int64 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_node_rect(session, UInt64(nodeId), inout x, inout y, inout w, inout h)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return None
    }
    return (x, y, w, h)
}

/// (isKey, isMain, isAppActive) for this window.
func cjguiWindowActivationState(session: UInt64): ?(Bool, Bool, Bool) {
    var key: Int32 = 0
    var mainWindow: Int32 = 0
    var active: Int32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_window_activation_state(session, inout key, inout mainWindow,
            inout active)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return None
    }
    return (key != 0, mainWindow != 0, active != 0)
}

/// Bring this window to the front and make it key.
func cjguiWindowActivate(session: UInt64): Bool {
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_activate_window(session)
    }
    return status == CJGUI_INTERNAL_RENDERER_OK
}

/// The window's on-screen frame as (x, y, width, height) with a top-left origin.
func cjguiWindowScreenFrame(session: UInt64): ?(Int64, Int64, Int64, Int64) {
    var x: Int64 = 0
    var y: Int64 = 0
    var w: Int64 = 0
    var h: Int64 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_window_frame(session, inout x, inout y, inout w, inout h)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return None
    }
    return (x, y, w, h)
}

/// Read-only hit test: a scene point becomes a UTF-8 display byte offset plus a
/// caret affinity. Geometry comes from the same attributed text the raster path
/// draws, so a hit and a painted glyph cannot disagree.
func cjguiHitTestComposableText(session: UInt64, sceneVersion: Int64, nodeId: Int64, x: Float64,
    y: Float64): ?(Int64, Int64) {
    var offset: UInt32 = 0
    var affinity: UInt32 = 0
    var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
    unsafe {
        status = cjgui_internal_renderer_hit_test_composable_text(session, UInt64(nodeId), x, y,
            UInt64(sceneVersion), inout offset, inout affinity)
    }
    if (status != CJGUI_INTERNAL_RENDERER_OK) {
        return None
    }
    return (Int64(offset), Int64(affinity))
}

/// What a detailed text hit must do next. A non-OK `status` answers immediately;
/// otherwise `presented` must be mapped with the window's real pointer context,
/// or `visibleNode` must be clamped through the window's accepted text geometry,
/// before the position query runs against `scene`.
struct CjguiDetailedTextHitTarget {
    let scene: UInt64
    let status: Int32
    let presented: ?CjguiWindowPresentedTextEvent
    let visibleNode: ?CjguiComposableUiLayoutNode

    init(scene: UInt64, status: Int32, presented!: ?CjguiWindowPresentedTextEvent = None,
        visibleNode!: ?CjguiComposableUiLayoutNode = None) {
        this.scene = scene
        this.status = status
        this.presented = presented
        this.visibleNode = visibleNode
    }
}

/// Resolve the scene ticket, the physically presented text evidence and the
/// captured-point clamp eligibility. Mapping and clamping stay with the caller
/// so a real pointer context and the accepted text geometry are only read on the
/// branches that need them.
func cjguiDetailedTextHitTarget(scene: CjguiComposableUiScene, pointerInput: CjguiWindowPointerInput,
    sceneVersion: Int64, nodeId: Int64, x: Float64, y: Float64, sceneTicket: UInt64,
    clampToVisible: Bool): CjguiDetailedTextHitTarget {
    let ticket = if (sceneTicket != 0) { sceneTicket } else { UInt64(sceneVersion) }
    let presented: ?CjguiWindowPresentedTextEvent = if (sceneTicket == 0) {
        pointerInput.presentedTextAt(x, y, sceneVersion)
    } else { None }
    if (presented.isSome()) {
        return CjguiDetailedTextHitTarget(ticket, CJGUI_INTERNAL_RENDERER_OK, presented: presented)
    }
    if (clampToVisible) {
        if (ticket != UInt64(sceneVersion) ||
            !CjguiComposableUiEffectValidation.isFinite(x) || !CjguiComposableUiEffectValidation.isFinite(y)) {
            return CjguiDetailedTextHitTarget(ticket, CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        let node = scene.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.isEnabled ||
            (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && !node.style.pointerInteractive) ||
            (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT &&
             node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
             node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT_INPUT)) {
            return CjguiDetailedTextHitTarget(ticket, CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        return CjguiDetailedTextHitTarget(ticket, CJGUI_INTERNAL_RENDERER_OK, visibleNode: Some(node))
    }
    return CjguiDetailedTextHitTarget(ticket, CJGUI_INTERNAL_RENDERER_OK)
}

/// One mapped presented hit: the accepted point (None when this window may not
/// map it) plus the owner-link trace line the window records through its tracer.
struct CjguiPresentedTextHitMapping {
    let point: ?(Float64, Float64)
    let traceStage: String
    let traceDetails: String

    init(point: ?(Float64, Float64), traceStage: String, traceDetails: String) {
        this.point = point
        this.traceStage = traceStage
        this.traceDetails = traceDetails
    }
}

/// Map one physically presented text point to the current binding. The trace
/// line is reported even on refusal: a hit that cannot be mapped is the fact the
/// diagnostics need.
func cjguiMapPresentedTextHit(pointerInput: CjguiWindowPointerInput, context: CjguiWindowPointerContext,
    presentation: CjguiWindowPresentedTextEvent, nodeId: Int64, clampToVisible: Bool,
    sceneVersion: Int64): CjguiPresentedTextHitMapping {
    let mapped = pointerInput.mapPresentedTextPoint(context, presentation, nodeId, clampToVisible)
    let details = "node=${nodeId} event_ns=${presentation.eventTime} shown_scene=${presentation.scene} " +
        "shown_frame=${presentation.frame} accepted_scene=${sceneVersion}"
    return match (mapped) {
        case Some(value) => CjguiPresentedTextHitMapping(Some(value), "pointer_presented_hit",
            "available=true ${details}")
        case None => CjguiPresentedTextHitMapping(None, "pointer_presented_hit",
            "available=false ${details}")
    }
}

// ---------------------------------------------------------------------------
// Part B: accepted caret, text-range and selection-paint restaging queries
// ---------------------------------------------------------------------------

/// The publication the window must store after one restaging attempt. `keep`
/// means the existing publication still describes the owner's logical choice;
/// `failure` is empty unless the attempt has a named native failure to record.
struct CjguiPaintPublicationUpdate {
    let keep: Bool
    let publication: ?CjguiPreviewSelectionPaintPublication
    let failure: String

    init(keep: Bool, publication: ?CjguiPreviewSelectionPaintPublication, failure: String) {
        this.keep = keep
        this.publication = publication
        this.failure = failure
    }

    static func retained(): CjguiPaintPublicationUpdate {
        return CjguiPaintPublicationUpdate(true, None, "")
    }

    static func cleared(): CjguiPaintPublicationUpdate {
        return CjguiPaintPublicationUpdate(false, None, "")
    }

    static func written(value: CjguiPreviewSelectionPaintPublication): CjguiPaintPublicationUpdate {
        return CjguiPaintPublicationUpdate(false, Some(value), "")
    }

    static func failed(reason: String): CjguiPaintPublicationUpdate {
        return CjguiPaintPublicationUpdate(true, None, reason)
    }
}

/// Immutable inputs for one accepted-preview selection-decoration restage.
struct CjguiPreviewSelectionRestageFacts {
    let session: UInt64
    let sceneVersion: Int64
    let isWindowOpen: Bool
    let renderedScene: CjguiComposableUiScene
    let publication: ?CjguiPreviewSelectionPaintPublication
    let ownedTextSession: ?CjguiTextSession
    let bindingEpoch: UInt64
    let controller: CjguiComposableUiController

    init(session: UInt64, sceneVersion: Int64, isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
        publication: ?CjguiPreviewSelectionPaintPublication, ownedTextSession: ?CjguiTextSession,
        bindingEpoch: UInt64, controller: CjguiComposableUiController) {
        this.session = session
        this.sceneVersion = sceneVersion
        this.isWindowOpen = isWindowOpen
        this.renderedScene = renderedScene
        this.publication = publication
        this.ownedTextSession = ownedTextSession
        this.bindingEpoch = bindingEpoch
        this.controller = controller
    }
}

/// One restaging answer. `OrdinaryRestore` asks the window to run its own
/// ordinary restore path, which needs the frozen basis and its clear debt.
enum CjguiPreviewSelectionRestage {
    | Update(CjguiPaintPublicationUpdate)
    | OrdinaryRestore(CjguiAcceptedSelectionPaintBasis, Bool)
}

@When[os == "Windows"]
func cjguiRestageAcceptedPreviewSelectionDecoration(
    facts: CjguiPreviewSelectionRestageFacts): CjguiPreviewSelectionRestage {
    let publication = match (facts.publication) {
        case Some(value) => value
        case None => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.retained())
    }
    match (publication) {
        case CjguiPreviewSelectionPaintPublication.Clear =>
            if (internalRendererClearPreviewSelectionDecoration(facts.session) == CJGUI_INTERNAL_RENDERER_OK) {
                return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
            }
            return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.retained())
        case CjguiPreviewSelectionPaintPublication.Restore(basis, clearPending) =>
            return CjguiPreviewSelectionRestage.OrdinaryRestore(basis, clearPending)
        case _ => ()
    }
    let completion = match (publication) {
        case CjguiPreviewSelectionPaintPublication.Transfer(value) => value
        case _ => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.retained())
    }
    let session = match (facts.ownedTextSession) {
        case Some(value) => value
        case None => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    if (!session.isBound() || completion.windowSession != facts.session ||
        completion.targetBindingEpoch != facts.bindingEpoch ||
        completion.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT) {
        return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    let original = completion.sourceSelection
    if (selected.documentId != original.documentId ||
        selected.sessionEpoch != original.sessionEpoch ||
        selected.viewGeneration != original.viewGeneration ||
        selected.version < completion.sourceOwnerVersion ||
        selected.version != session.contentVersion() ||
        selected.revision != session.selectionRevisionValue()) {
        return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    let provider = match (facts.controller as CjguiComposableUiSelectionDecorationProvider) {
        case Some(value) => value
        case None => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    let decoration = match (provider.acceptedSelectionDecoration(completion)) {
        case Some(value) => value
        case None => return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    let result = internalRendererStagePreviewSelectionDecorationForCurrentOwner(facts.session, completion,
        selected, decoration, facts.sceneVersion, cjguiAcceptedSceneNodes(facts.isWindowOpen, facts.renderedScene))
    if (result != CJGUI_INTERNAL_RENDERER_OK) {
        // This scene already carries its application-authored selection runs.
        // Retire the stale fast path; a later accepted owner selection may stage
        // a fresh batch against its own mapping.
        return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.cleared())
    }
    return CjguiPreviewSelectionRestage.Update(CjguiPaintPublicationUpdate.retained())
}

/// Immutable inputs for the ordinary restore paint path. `closeStopsWork` is the
/// window's own close/retry admission for NEW owner work, read before the call;
/// `transferInstalling` is the competing install that retains the publication.
struct CjguiOrdinarySelectionPaintFacts {
    let session: UInt64
    let sceneVersion: Int64
    let isWindowOpen: Bool
    let renderedScene: CjguiComposableUiScene
    let ownedTextSession: ?CjguiTextSession
    let bindingEpoch: UInt64
    let controller: CjguiComposableUiController
    let transferInstalling: Bool
    let closeStopsWork: Bool

    init(session: UInt64, sceneVersion: Int64, isWindowOpen: Bool, renderedScene: CjguiComposableUiScene,
        ownedTextSession: ?CjguiTextSession, bindingEpoch: UInt64, controller: CjguiComposableUiController,
        transferInstalling: Bool, closeStopsWork: Bool) {
        this.session = session
        this.sceneVersion = sceneVersion
        this.isWindowOpen = isWindowOpen
        this.renderedScene = renderedScene
        this.ownedTextSession = ownedTextSession
        this.bindingEpoch = bindingEpoch
        this.controller = controller
        this.transferInstalling = transferInstalling
        this.closeStopsWork = closeStopsWork
    }
}

/// The publication invalidation one ordinary restore writes when its frozen
/// basis no longer describes the owner's accepted choice.
func cjguiOrdinaryRestorePaintInvalidation(session: UInt64): CjguiPaintPublicationUpdate {
    if (internalRendererClearPreviewSelectionDecoration(session) == CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiPaintPublicationUpdate.cleared()
    }
    return CjguiPaintPublicationUpdate.written(CjguiPreviewSelectionPaintPublication.Clear)
}

/// A temporary mapping/prepare refusal retains this logical publication.
/// Only an identity change retires it; a normal scene is not an ACK.
func cjguiRestageOrdinaryRestoreSelectionPaint(facts: CjguiOrdinarySelectionPaintFacts,
    basis: CjguiAcceptedSelectionPaintBasis, clearPending: Bool): CjguiPaintPublicationUpdate {
    if (facts.transferInstalling) { return CjguiPaintPublicationUpdate.retained() }
    var pending: ?CjguiPreviewSelectionPaintPublication = None
    if (clearPending) {
        let status = internalRendererClearPreviewSelectionDecoration(facts.session)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiPaintPublicationUpdate.failed("selection_paint_clear_retained:${status}")
        }
        pending = Some(CjguiPreviewSelectionPaintPublication.Restore(basis, false))
    }
    let retained = match (pending) {
        case Some(value) => CjguiPaintPublicationUpdate.written(value)
        case None => CjguiPaintPublicationUpdate.retained()
    }
    let session = match (facts.ownedTextSession) {
        case Some(value) => value
        case None => return cjguiOrdinaryRestorePaintInvalidation(facts.session)
    }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return cjguiOrdinaryRestorePaintInvalidation(facts.session)
    }
    if (facts.closeStopsWork || !session.isBound() ||
        !basis.matches(selected, facts.session, facts.bindingEpoch) ||
        selected.version != session.contentVersion() || selected.revision != session.selectionRevisionValue()) {
        return cjguiOrdinaryRestorePaintInvalidation(facts.session)
    }
    let provider = match (facts.controller as CjguiComposableUiSelectionPaintProvider) {
        case Some(value) => value
        case None => return retained
    }
    let decoration = provider.acceptedSelectionPaint(basis)
    // A provider is an external callback too. Never rewrite the frozen
    // basis with whatever choice/body/binding it may have installed.
    let after = session.sourceSelectionSnapshot()
    if (facts.closeStopsWork || after.isNone() ||
        !basis.matches(after.getOrThrow(), facts.session, facts.bindingEpoch) ||
        after.getOrThrow().version != session.contentVersion() ||
        after.getOrThrow().revision != session.selectionRevisionValue()) {
        return cjguiOrdinaryRestorePaintInvalidation(facts.session)
    }
    if (let Some(value) <- decoration) {
        let status = internalRendererStagePreviewSelectionPaint(facts.session, basis, value,
            facts.sceneVersion, cjguiAcceptedSceneNodes(facts.isWindowOpen, facts.renderedScene))
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return CjguiPaintPublicationUpdate(retained.keep, retained.publication,
                "selection_paint_retained:${status}")
        }
    }
    return retained
}

/// The identity and counters one ordinary restore freezes against.
struct CjguiSelectionPaintFreezeFacts {
    let session: UInt64
    let instanceToken: Int64
    let scene: CjguiComposableUiScene
    let bindingEpoch: UInt64
    let sequence: UInt64

    init(session: UInt64, instanceToken: Int64, scene: CjguiComposableUiScene, bindingEpoch: UInt64,
        sequence: UInt64) {
        this.session = session
        this.instanceToken = instanceToken
        this.scene = scene
        this.bindingEpoch = bindingEpoch
        this.sequence = sequence
    }
}

/// One frozen publication: whether it froze, the publication to store and the
/// sequence it consumed. A refusal keeps every input untouched.
struct CjguiSelectionPaintFreezeOutcome {
    let frozen: Bool
    let update: CjguiPaintPublicationUpdate
    let sequence: UInt64

    init(frozen: Bool, update: CjguiPaintPublicationUpdate, sequence: UInt64) {
        this.frozen = frozen
        this.update = update
        this.sequence = sequence
    }

    static func refused(sequence: UInt64): CjguiSelectionPaintFreezeOutcome {
        return CjguiSelectionPaintFreezeOutcome(false, CjguiPaintPublicationUpdate.retained(), sequence)
    }
}

func cjguiFreezeOrdinaryRestoreSelectionPaint(facts: CjguiSelectionPaintFreezeFacts,
    request: CjguiPendingSelectionRestore, session: CjguiTextSession,
    native: ?CjguiSelectionPaintNativeRestore,
    before: ?CjguiSourceSelectionSnapshot): CjguiSelectionPaintFreezeOutcome {
    let actual = match (native) {
        case Some(value) => value
        case None => return CjguiSelectionPaintFreezeOutcome.refused(facts.sequence)
    }
    let selected = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return CjguiSelectionPaintFreezeOutcome.refused(facts.sequence)
    }
    let original = match (before) {
        case Some(value) => value
        case None => return CjguiSelectionPaintFreezeOutcome.refused(facts.sequence)
    }
    if (!internalRendererSupportsStagedPreviewSelectionPaint() || request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
        actual.requestId != request.id || actual.commandId == 0u64 || actual.rendererGeneration == 0u64 ||
        actual.bindingEpoch != request.bindingEpoch || actual.sceneVersion != facts.scene.version ||
        actual.nodeId != request.nodeId || actual.resourceId != request.resourceId || actual.nodeKind != request.nodeKind ||
        actual.start16 != request.anchor16 || actual.end16 != request.focus16 ||
        selected.documentId != original.documentId || selected.sessionEpoch != original.sessionEpoch ||
        selected.viewGeneration != original.viewGeneration || selected.version != request.semantic.contentVersion ||
        selected.version != session.contentVersion() || selected.revision != session.selectionRevisionValue() ||
        (request.commitSourceSelection && request.sourceCoordinatesAreBytes &&
            (selected.anchorByte != request.sourceAnchor16 || selected.focusByte != request.sourceFocus16))) {
        return CjguiSelectionPaintFreezeOutcome.refused(facts.sequence)
    }
    let node = facts.scene.nodeForId(request.nodeId)
    if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
        node.nodeKind != request.nodeKind || node.value != request.value) {
        return CjguiSelectionPaintFreezeOutcome.refused(facts.sequence)
    }
    var sequence = facts.sequence + 1u64
    if (sequence == 0u64) { sequence = 1u64 }
    let basis = CjguiAcceptedSelectionPaintBasis(sequence, facts.session, UInt64(facts.instanceToken), actual,
        facts.bindingEpoch, request.value, selected)
    // A new accepted choice invalidates the previous native range even
    // while its new accepted mapping is temporarily unavailable.
    let clearStatus = internalRendererClearPreviewSelectionDecoration(facts.session)
    let publication = CjguiPreviewSelectionPaintPublication.Restore(basis,
        clearStatus != CJGUI_INTERNAL_RENDERER_OK)
    return CjguiSelectionPaintFreezeOutcome(true, CjguiPaintPublicationUpdate.written(publication), sequence)
}

/// One atomic text-interaction declaration, in display-byte units, with the
/// geometry version set it is judged against.
struct CjguiTextInteractionRequest {
    let nodeId: Int64
    let anchorDisplayByte: Int64
    let focusDisplayByte: Int64
    let contentVersion: Int64
    let layoutVersion: Int64
    let sceneTicket: UInt64
    let sceneVersion: Int64
    let geometryContentVersion: Int64
    let geometryLayoutVersion: Int64
    let geometryTransformVersion: Int64

    init(nodeId: Int64, anchorDisplayByte: Int64, focusDisplayByte: Int64, contentVersion: Int64,
        layoutVersion: Int64, sceneTicket: UInt64, sceneVersion: Int64, geometryContentVersion: Int64,
        geometryLayoutVersion: Int64, geometryTransformVersion: Int64) {
        this.nodeId = nodeId
        this.anchorDisplayByte = anchorDisplayByte
        this.focusDisplayByte = focusDisplayByte
        this.contentVersion = contentVersion
        this.layoutVersion = layoutVersion
        this.sceneTicket = sceneTicket
        this.sceneVersion = sceneVersion
        this.geometryContentVersion = geometryContentVersion
        this.geometryLayoutVersion = geometryLayoutVersion
        this.geometryTransformVersion = geometryTransformVersion
    }
}

/// The identity this declaration answers under, in the units the query contract
/// names (fragment + content/layout/transform versions).
func cjguiTextInteractionIdentity(
    request: CjguiTextInteractionRequest): CjguiComposableTextGeometryIdentity {
    return CjguiComposableTextGeometryIdentity(request.nodeId, request.contentVersion, request.layoutVersion,
        request.geometryTransformVersion)
}

/// Empty when the declaration may query accepted geometry; otherwise the NAMED
/// refusal. A half-open display-byte range always carries an identity.
func cjguiTextInteractionRefusal(request: CjguiTextInteractionRequest): String {
    if (request.contentVersion != request.geometryContentVersion) {
        return "stale_layout"
    }
    if (request.layoutVersion != request.geometryLayoutVersion) {
        return "stale_layout"
    }
    if (request.nodeId <= 0 || request.anchorDisplayByte < 0 || request.focusDisplayByte < 0) {
        return "out_of_coverage"
    }
    // M1(2026-09-30):native 调用内验场景版本票,不再“仓颉查旧版本、原生读新节点”。
    if (request.sceneTicket != UInt64(request.sceneVersion)) {
        return "scene_stale"
    }
    return ""
}

/// One answer built from an already-queried accepted caret position. Only a real
/// accepted rect becomes `available`; every refusal keeps its named reason.
func cjguiTextInteractionGeometry(identity: CjguiComposableTextGeometryIdentity,
    point: CjguiAcceptedTextPosition, caretWidthPt: Float64): CjguiComposableTextGeometry {
    if (point.status == CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiComposableTextGeometry(true, false, "", identity, point.x, point.y, caretWidthPt, point.height)
    }
    return CjguiComposableTextGeometry.pending(identity, cjguiTextGeometryReasonForStatus(point.status))
}

/// Immutable inputs for observing the caret the common accepted candidate
/// published. Observation never dispatches to AppKit or sets pixels.
struct CjguiAcceptedCaretFacts {
    let session: UInt64
    let instanceToken: Int64
    let sceneVersion: Int64
    let bindingEpoch: UInt64
    let isWindowOpen: Bool
    let geometryContentVersion: Int64
    let geometryLayoutVersion: Int64
    let geometryTransformVersion: Int64
    let declaration: ?CjguiCandidateSelectionDeclaration
    let ownedTextSession: ?CjguiTextSession

    init(session: UInt64, instanceToken: Int64, sceneVersion: Int64, bindingEpoch: UInt64, isWindowOpen: Bool,
        geometryContentVersion: Int64, geometryLayoutVersion: Int64, geometryTransformVersion: Int64,
        declaration: ?CjguiCandidateSelectionDeclaration, ownedTextSession: ?CjguiTextSession) {
        this.session = session
        this.instanceToken = instanceToken
        this.sceneVersion = sceneVersion
        this.bindingEpoch = bindingEpoch
        this.isWindowOpen = isWindowOpen
        this.geometryContentVersion = geometryContentVersion
        this.geometryLayoutVersion = geometryLayoutVersion
        this.geometryTransformVersion = geometryTransformVersion
        this.declaration = declaration
        this.ownedTextSession = ownedTextSession
    }
}

func cjguiAcceptedInputCaret(facts: CjguiAcceptedCaretFacts, nodeId: Int64, displayByte: Int64,
    contentVersion: Int64, layoutVersion: Int64, affinity: UInt32): CjguiComposableTextGeometry {
    let identity = CjguiComposableTextGeometryIdentity(nodeId, contentVersion, layoutVersion,
        facts.geometryTransformVersion)
    if (!facts.isWindowOpen || contentVersion != facts.geometryContentVersion ||
        layoutVersion != facts.geometryLayoutVersion) {
        return CjguiComposableTextGeometry.pending(identity, "stale_layout")
    }
    let declaration = match (facts.declaration) {
        case Some(value) => value
        case None => return CjguiComposableTextGeometry.pending(identity, "caret_unpublished")
    }
    let candidate = match (declaration.projection) {
        case Some(value) => value
        case None => return CjguiComposableTextGeometry.pending(identity, "caret_absent")
    }
    let text = match (facts.ownedTextSession) {
        case Some(value) => value
        case None => return CjguiComposableTextGeometry.pending(identity, "caret_unbound")
    }
    let selected = text.sourceSelectionSnapshot()
    if (!text.isBound() || text.hasComposition() || text.awaitingCalibration() ||
        !text.selectionTicketMatches(candidate.semantic) || selected.isNone() ||
        !cjguiSameSourceChoice(candidate.selection, selected.getOrThrow()) ||
        candidate.targetNodeId != nodeId || candidate.localCaretByte != displayByte || candidate.affinity != affinity) {
        return CjguiComposableTextGeometry.pending(identity, "caret_selection_superseded")
    }
    let key = cjguiCandidateCaretIdentity(candidate, UInt64(facts.instanceToken), facts.bindingEpoch)
    let (status, meta, rect) = internalRendererAcceptedCaretValue(facts.session, UInt64(facts.sceneVersion),
        nodeId, displayByte, affinity, key)
    if (status != CJGUI_INTERNAL_RENDERER_OK || meta[5] == 0u64 || meta[6] == 0u64 || rect[3] <= 0.0) {
        return CjguiComposableTextGeometry.pending(identity, cjguiTextGeometryReasonForStatus(status))
    }
    return CjguiComposableTextGeometry(true, false, "", identity, rect[0], rect[1], rect[2], rect[3])
}

/// The session, scene ticket and geometry versions a text-range query answers
/// under.
struct CjguiTextRangeRectsFacts {
    let session: UInt64
    let sceneVersion: Int64
    let contentVersion: Int64
    let layoutVersion: Int64
    let transformVersion: Int64

    init(session: UInt64, sceneVersion: Int64, contentVersion: Int64, layoutVersion: Int64,
        transformVersion: Int64) {
        this.session = session
        this.sceneVersion = sceneVersion
        this.contentVersion = contentVersion
        this.layoutVersion = layoutVersion
        this.transformVersion = transformVersion
    }
}

func cjguiTextRangeRects(facts: CjguiTextRangeRectsFacts, nodeId: Int64, startDisplayByte: Int64,
    endDisplayByte: Int64, maxRects: Int64): Array<CjguiComposableTextGeometry> {
    let out = ArrayList<CjguiComposableTextGeometry>()
    if (maxRects <= 0 || endDisplayByte < startDisplayByte) {
        // 无效范围 / 无容量:具名失败(绝不静默零矩形)。
        let guardIdentity = CjguiComposableTextGeometryIdentity(nodeId, facts.contentVersion,
            facts.layoutVersion, facts.transformVersion)
        out.add(CjguiComposableTextGeometry.pending(guardIdentity, "out_of_coverage"))
        return out.toArray()
    }
    let identity = CjguiComposableTextGeometryIdentity(nodeId, facts.contentVersion, facts.layoutVersion,
        facts.transformVersion)
    // 2026-09-26(B2/B3):逐行选择框(正常流程)—— 只读行矩形查询构造选择覆盖层几何;不重排。
    // M1(2026-09-30):入参保持 UTF-8 display byte 半开范围,同一 native 调用内验场景版本票;
    // native 精确换算 UTF-16 并用 Apple 选区原语枚举真实选区矩形(选区终点参与右边界)。
    let (lineStatus, lineFlat, linePartial) = cjguiTextLineRects(facts.session, nodeId, startDisplayByte,
        endDisplayByte, Int32(maxRects), UInt64(facts.sceneVersion))
    if (lineStatus == 0 && Int64(lineFlat.size) >= 4) {
        var row = Int64(0)
        let total = Int64(lineFlat.size) / 4
        while (row < total) {
            out.add(CjguiComposableTextGeometry(true, linePartial, if (linePartial) {
                "partial"
            } else {
                ""
            }, identity, lineFlat[row * 4], lineFlat[row * 4 + 1], lineFlat[row * 4 + 2], lineFlat[row * 4 + 3]))
            row += 1
        }
        return out.toArray()
    }
    let reason = cjguiTextGeometryReasonForStatus(lineStatus)
    out.add(CjguiComposableTextGeometry.pending(identity, reason))
    return out.toArray()
}
