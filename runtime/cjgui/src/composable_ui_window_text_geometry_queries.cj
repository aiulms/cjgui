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

/// Reads positions and carets against the currently accepted text. Presented pointer
/// samples retain their own target while selection callbacks may replace the live binding.
class CjguiWindowTextGeometryQueries {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let pointerInput: CjguiWindowPointerInput
    private let pointerAccess: CjguiWindowPointerContext
    private let inputLinkTrace: CjguiWindowInputLinkTracer
    private let textPositions: CjguiWindowTextPositions
    private let textBinding: CjguiWindowTextBinding
    private let candidateSelectionState: CjguiWindowCandidateSelectionState
    private let instanceToken: Int64

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        pointerInput: CjguiWindowPointerInput, pointerAccess: CjguiWindowPointerContext,
        inputLinkTrace: CjguiWindowInputLinkTracer, textPositions: CjguiWindowTextPositions,
        textBinding: CjguiWindowTextBinding, candidateSelectionState: CjguiWindowCandidateSelectionState,
        instanceToken: Int64) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.pointerInput = pointerInput
        this.pointerAccess = pointerAccess
        this.inputLinkTrace = inputLinkTrace
        this.textPositions = textPositions
        this.textBinding = textBinding
        this.candidateSelectionState = candidateSelectionState
        this.instanceToken = instanceToken
    }

    func eligibleSelectionNode(request: CjguiSelectionGeometryRequest): ?CjguiComposableUiLayoutNode {
        let session = match (textBinding.session) { case Some(value) => value; case None => return None }
        let node = scenes.input.nodeForId(request.nodeId)
        if (!nativeLifetime.isOpen || !session.isBound() || session.hasComposition() || session.awaitingCalibration() ||
            request.window != instanceToken || request.binding != textBinding.nativeEpoch ||
            request.nodeId != textBinding.surface.nodeId || request.resourceId != textBinding.surface.resourceId ||
            request.nodeKind != textBinding.surface.nodeKind || node.nodeId != request.nodeId ||
            node.resourceId != request.resourceId || node.nodeKind != request.nodeKind ||
            node.value != request.mirror.text) { return None }
        return Some(node)
    }

    /// Reuse a reveal only for the same accepted choice. Recheck the live text
    /// owner before calling native, which may require another refresh.
    func revealAcceptedChoice(previous: ?CjguiAcceptedSelectionGeometry, basis: CjguiAcceptedSelectionGeometry,
        revisions: CjguiWindowProjectionRevisions, selectionGeometry: CjguiWindowSelectionGeometryState,
        projectionRefresh: CjguiWindowProjectionRefresh): ?(Bool, UInt64) {
        let request = basis.request
        // A completed identical choice stays complete through paint/wheel turns.
        // Navigation transports the new directed active end through this actual
        // acceptance seam; queries never initiate scrolling or refresh.
        let alreadyRevealed = match (previous) {
            case Some(value) => value.isRevealedIn(scenes.input.version, revisions.acceptedResizeVersion, request)
            case None => false
        }
        let revealLease = match (previous) { case Some(value) => value.nativeLayoutLease; case None => 0u64 }
        if (!alreadyRevealed) {
            let current = selectionGeometry.freezeSelectionGeometryRequest(textBinding, nativeLifetime, instanceToken)
            if (current.isNone() || !cjguiSameSelectionGeometryRequest(request, current.getOrThrow())) { return None }
            let retainedLease = match (previous) {
                case Some(value) => value.leaseFor(request)
                case None => 0u64
            }
            let (status, changed, lease) = cjguiRevealAcceptedSelectionNative(nativeLifetime.sessionToken, basis, retainedLease)
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                // The existing refresh epoch owns this bounded pending work.
                // Its original choice remains unready; no input is replayed.
                projectionRefresh.request()
                return None
            }
            return Some((changed, lease))
        }
        return Some((false, revealLease))
    }

    func hitTestComposableTextDetailed(nodeId: Int64, x: Float64, y: Float64,
        sceneTicket!: UInt64 = 0, clampToVisible!: Bool = false): (Int32, Int64, Int64) {
        let target = cjguiDetailedTextHitTarget(scenes.input, pointerInput, scenes.input.version, nodeId, x, y,
            sceneTicket, clampToVisible)
        if (target.status != CJGUI_INTERNAL_RENDERER_OK) {
            return (target.status, -1, 2)
        }
        var queryX = x
        var queryY = y
        if (let Some(presentation) <- target.presented) {
            let mapping = pointerInput.mapPresentedTextPoint(pointerAccess, presentation, nodeId,
                clampToVisible)
            if (inputLinkTrace.isEnabled()) {
                inputLinkTrace.trace("pointer_presented_hit", "available=${mapping.isSome()} node=${nodeId} " +
                    "event_ns=${presentation.eventTime} shown_scene=${presentation.scene} " +
                    "shown_frame=${presentation.frame} accepted_scene=${scenes.input.version}", nativeLifetime.sessionToken)
            }
            let point = match (mapping) {
                case Some(value) => value
                case None => return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            queryX = point[0]
            queryY = point[1]
        } else if (let Some(node) <- target.visibleNode) {
            let point = match (this.acceptedVisibleTextPoint(node, x, y)) {
                case Some(value) => value
                case None => return (CJGUI_INTERNAL_RENDERER_SCENE_STALE, -1, 2)
            }
            queryX = point[0]
            queryY = point[1]
        }
        let hit = cjguiQueryAcceptedPosition(nativeLifetime.sessionToken, nodeId, target.scene, 1u32, 0, 2u32,
            0u64, 0u64, false, queryX, queryY)
        if (hit.status == CJGUI_INTERNAL_RENDERER_OK) { textPositions.recordPositionCandidate(textBinding, hit) }
        return (hit.status, hit.displayByte, Int64(hit.affinity))
    }

    private func acceptedVisibleTextPoint(node: CjguiComposableUiLayoutNode,
        x: Float64, y: Float64): ?(Float64, Float64) {
        let geometry = match (scenes.input.visualGeometryForId(node.nodeId)) {
            case Some(value) => value; case None => return None
        }
        return cjguiVisibleTextPoint(node, geometry, x, y)
    }

    func hitTestComposableTextStatus(nodeId: Int64, x: Float64, y: Float64): Int64 {
        var offset: UInt32 = 0
        var affinity: UInt32 = 0
        var status: Int32 = CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        unsafe {
            status = cjgui_internal_renderer_hit_test_composable_text(nativeLifetime.sessionToken, UInt64(nodeId), x, y,
                UInt64(scenes.input.version), inout offset, inout affinity)
        }
        return Int64(status)
    }

    func acceptedCaret(identity: CjguiComposableTextGeometryIdentity, displayByte: Int64,
        affinity: UInt32): CjguiComposableTextGeometry {
        let nodeId = identity.fragmentNodeId
        let declaration = match (candidateSelectionState.current()) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_unpublished")
        }
        let candidate = match (declaration.projection) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_absent")
        }
        let text = match (textBinding.session) {
            case Some(value) => value; case None => return CjguiComposableTextGeometry.pending(identity, "caret_unbound")
        }
        let selected = text.sourceSelectionSnapshot()
        if (!text.isBound() || text.hasComposition() || text.awaitingCalibration() ||
            !text.selectionTicketMatches(candidate.semantic) || selected.isNone() ||
            !cjguiSameSourceChoice(candidate.selection, selected.getOrThrow()) ||
            candidate.targetNodeId != nodeId || candidate.localCaretByte != displayByte || candidate.affinity != affinity) {
            return CjguiComposableTextGeometry.pending(identity, "caret_selection_superseded")
        }
        let key = cjguiCandidateCaretIdentity(candidate, UInt64(instanceToken), textBinding.nativeEpoch)
        let (status, meta, rect) = internalRendererAcceptedCaretValue(nativeLifetime.sessionToken,
            UInt64(scenes.input.version), nodeId, displayByte, affinity, key)
        if (status != CJGUI_INTERNAL_RENDERER_OK || meta[5] == 0u64 || meta[6] == 0u64 || rect[3] <= 0.0) {
            return CjguiComposableTextGeometry.pending(identity, cjguiTextGeometryReasonForStatus(status))
        }
        return CjguiComposableTextGeometry(true, false, "", identity, rect[0], rect[1], rect[2], rect[3])
    }

    func acceptedTextPosition(nodeId: Int64, byte: Int64,
        affinity!: UInt32 = CJGUI_TEXT_AFFINITY_AUTO): CjguiAcceptedTextPosition {
        let position = textPositions.acceptedPosition(nativeLifetime, scenes, nodeId, byte, affinity)
        if (position.status == CJGUI_INTERNAL_RENDERER_OK) { textPositions.recordPositionCandidate(textBinding, position) }
        return position
    }

    func textInteraction(request: CjguiTextInteractionRequest, affinity: UInt32,
        caretWidthPt: Float64): CjguiComposableTextGeometry {
        let identity = cjguiTextInteractionIdentity(request)
        let refusal = cjguiTextInteractionRefusal(request)
        if (!refusal.isEmpty()) { return CjguiComposableTextGeometry.pending(identity, refusal) }
        return cjguiTextInteractionGeometry(identity, textPositions.acceptedPosition(nativeLifetime, scenes,
            request.nodeId, request.focusDisplayByte, affinity),
            caretWidthPt)
    }
}
