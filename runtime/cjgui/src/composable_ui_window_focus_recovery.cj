package cjgui

import std.collection.*
import std.convert.*
import std.env.*

/// Opt-in developer observation for focus/scroll and viewport commit. It owns
/// only bounded scalar counters and the last observed wheel raw id; the window
/// still decides which accepted boundary asks it to write a line. Nothing here
/// changes focus, selection, scroll or submit state.
class CjguiWindowFocusScrollTracer {
    private let focusScrollTraceEnabled: Bool = getVariable("CJGUI_FOCUS_SCROLL_TRACE") == Some("1")
    private let viewportCommitTraceId = getVariable("CJGUI_VIEWPORT_COMMIT_TRACE") ?? ""
    private let viewportCommitTraceTarget: Int64 = Int64.tryParse(getVariable("CJGUI_VIEWPORT_COMMIT_TARGET") ?? "") ?? -1
    private let viewportCommitTraceAcceptedOnly = getVariable("CJGUI_VIEWPORT_COMMIT_ACCEPTED_ONLY") == Some("1")
    private var viewportCommitTraceRows: Int64 = 0
    private var focusScrollTraceRows: Int64 = 0
    private var focusScrollTraceRaw: UInt64 = 0u64
    private var focusScrollTraceOrdinal: UInt64 = 0u64
    private var focusScrollTraceNode: Int64 = -1

    func isFocusScrollEnabled(): Bool { return focusScrollTraceEnabled }

    /// True while one wheel trace is still worth following. Callers use this
    /// as the same cheap gate the tracer itself applies before formatting.
    func isFocusScrollActive(): Bool {
        return focusScrollTraceEnabled && focusScrollTraceRaw != 0u64 && focusScrollTraceRows < 128
    }

    /// An unrelated accepted input ends the old wheel trace instead of letting
    /// later restore lines attribute themselves to a stale wheel.
    func onInterveningEvent(eventKind: UInt32, traceRawId: UInt64, windowSessionIdentity: String,
        sessionToken: UInt64, turnIdentity: Int64, refreshRequestEpoch: Int64): Unit {
        if (!focusScrollTraceEnabled || focusScrollTraceRaw == 0u64 || eventKind == 0u32 ||
            traceRawId == focusScrollTraceRaw) {
            return
        }
        if (focusScrollTraceRows < 128) {
            this.traceFocusScrollLine("intervening_event", "kind=${eventKind} next_raw=${traceRawId}",
                windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
        }
        focusScrollTraceRaw = 0u64
    }

    func beginWheel(raw: UInt64, ordinal: UInt64, nodeId: Int64): Unit {
        focusScrollTraceRaw = raw
        focusScrollTraceOrdinal = ordinal
        focusScrollTraceNode = nodeId
    }

    // Bounded, opt-in scalar observation only. A virtual list exposes its
    // current mutable offset, not a separate accepted-offset receipt.
    func traceFocusScrollLine(stage: String, details: String, windowSessionIdentity: String,
        sessionToken: UInt64, turnIdentity: Int64, refreshRequestEpoch: Int64): Unit {
        if (!focusScrollTraceEnabled || focusScrollTraceRows >= 128) { return }
        focusScrollTraceRows += 1
        if (focusScrollTraceRows == 128) {
            getStdOut().writeln("CJGUI_FOCUS_SCROLL stage=truncated session=${sessionToken}")
            return
        }
        getStdOut().writeln("CJGUI_FOCUS_SCROLL stage=${stage} window=${windowSessionIdentity} " +
            "session=${sessionToken} generation=${cjguiInputLinkTraceGeneration(sessionToken)} turn=${turnIdentity} " +
            "raw=${focusScrollTraceRaw} ordinal=${focusScrollTraceOrdinal} scroll_node=${focusScrollTraceNode} " +
            "request_epoch=${refreshRequestEpoch} ${details}")
    }

    func traceViewportCommit(phase: String, scene: CjguiComposableUiScene, basis: Int64, frame: Int64,
        windowSessionIdentity: String, sessionToken: UInt64, geometryLayoutVersion: Int64, focusedNodeId: Int64,
        focusedResourceId: Int64, focusedNodeKind: Int64): Unit {
        if (viewportCommitTraceId == "" || (viewportCommitTraceAcceptedOnly && phase != "accepted")) { return }
        let limit = if (viewportCommitTraceAcceptedOnly) { 512 } else { 150 }
        if (viewportCommitTraceRows >= limit) {
            if (viewportCommitTraceRows == limit && viewportCommitTraceAcceptedOnly) {
                viewportCommitTraceRows += 1
                println("CJGUI_VIEWPORT_COMMIT_LIMIT session=${sessionToken} truncated=true limit=${limit}")
            }
            return
        }
        for (node in scene.nodes()) {
            if (node.semanticId != viewportCommitTraceId) { continue }
            if (let Some(viewport) <- node.scrollViewport) {
                viewportCommitTraceRows += 1
                if (viewportCommitTraceAcceptedOnly) {
                    println("CJGUI_VIEWPORT_COMMIT phase=accepted basis=${basis} frame=${frame} " +
                        "session=${sessionToken} generation=${cjguiInputLinkTraceGeneration(sessionToken)} node=${node.nodeId} " +
                        "window_session=${windowSessionIdentity} layout_scene=${geometryLayoutVersion} " +
                        cjguiFocusScrollViewportTargetFacts(viewport, scene.version,
                            unsafe { cjgui_internal_renderer_owner_clock_ns() }) +
                        " projected=${viewport.projectedOffset()}")
                    return
                }
                let target = scene.nodeForId(viewportCommitTraceTarget)
                let focused = scene.nodeForId(focusedNodeId)
                let position = scene.visualGeometryForId(target.nodeId)
                let visualY = match (position) {
                    case Some(value) => value.visualBounds(target.bounds).y
                    case None => Float64(target.bounds.y)
                }
                println("CJGUI_VIEWPORT_COMMIT phase=${phase} basis=${basis} " +
                    cjguiFocusScrollViewportTargetFacts(viewport, scene.version,
                        unsafe { cjgui_internal_renderer_owner_clock_ns() }) +
                    " projected=${viewport.projectedOffset()} clip=${node.bounds.y}:${node.bounds.height}" +
                    " focus=${focusedNodeId}:${focusedResourceId}:${focusedNodeKind} focus_y=${focused.bounds.y}" +
                    " focus_h=${focused.bounds.height} focus_w=${focused.bounds.width}" +
                    " target=${target.nodeId} target_y=${visualY} target_h=${target.bounds.height}" +
                    " target_clip=${target.clip.y}:${target.clip.height}")
                return
            }
        }
    }

    func traceFocusScrollScene(stage: String, scene: CjguiComposableUiScene, root: CjguiComposableUiNode,
        windowSessionIdentity: String, sessionToken: UInt64, turnIdentity: Int64, refreshRequestEpoch: Int64,
        focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): Unit {
        if (!focusScrollTraceEnabled || focusScrollTraceRaw == 0u64 || focusScrollTraceRows >= 128) { return }
        let focus = scene.nodeForId(focusedNodeId)
        let scroll = scene.nodeForId(focusScrollTraceNode)
        if (scroll.nodeId == focusScrollTraceNode) {
            if (let Some(viewport) <- scroll.scrollViewport) {
                let now = unsafe { cjgui_internal_renderer_owner_clock_ns() }
                this.traceFocusScrollLine(stage, cjguiFocusScrollViewportTargetFacts(viewport, scene.version, now),
                    windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
            }
        }
        var descendant = false
        for (clip in focus.clipConstraints()) {
            if (scroll.nodeId == focusScrollTraceNode && clip.ownerIdentity == scroll.identityKey) {
                descendant = true
            }
        }
        this.traceFocusScrollLine(stage, "scene=${scene.version} focus=${focusedNodeId}:${focusedResourceId}:${focusedNodeKind} " +
            "node=${focus.nodeId}:${focus.resourceId}:${focus.nodeKind} semantic=${focus.semanticId} " +
            "incarnation=${focus.semanticIncarnation} descendant=${descendant} " +
            "bounds=${focus.bounds.x}:${focus.bounds.y}:${focus.bounds.width}:${focus.bounds.height} " +
            "clip=${focus.clip.x}:${focus.clip.y}:${focus.clip.width}:${focus.clip.height}",
            windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
        let diagnosticGeometry = scene.visualGeometryForId(focusedNodeId)
        if (let Some(geometry) <- diagnosticGeometry) {
            let visual = geometry.visualBounds(focus.bounds)
            this.traceFocusScrollLine(stage, "visual_bounds=${visual.x}:${visual.y}:${visual.width}:${visual.height} " +
                "translation=${geometry.translateX}:${geometry.translateY}",
                windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
        }
        var clipIndex: Int64 = 0
        for (constraint in focus.clipConstraints()) {
            if (focusScrollTraceRows >= 128) { break }
            this.traceFocusScrollLine(stage, "clip_index=${clipIndex} owner=${constraint.ownerIdentity} " +
                "rect=${constraint.rect.x}:${constraint.rect.y}:${constraint.rect.width}:${constraint.rect.height}",
                windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
            if (let Some(geometry) <- diagnosticGeometry) {
                if (clipIndex < geometry.clipCount() && focusScrollTraceRows < 128) {
                    this.traceFocusScrollLine(stage, "clip_index=${clipIndex} " +
                        "clip_translation=${geometry.clipTranslateX(clipIndex)}:${geometry.clipTranslateY(clipIndex)}",
                        windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
                }
            }
            clipIndex += 1
        }
        if (let Some(declaration) <- cjguiWindowDeclaredNodeForId(root, focusScrollTraceNode)) {
            if (let Some(state) <- declaration.virtualListState()) {
                this.traceFocusScrollLine(stage, "virtual_node=${focusScrollTraceNode} " +
                    "virtual_current=${state.scrollOffset()} virtual_accepted=unknown " +
                    "materialized=${state.materializedStart()}:${state.materializedEnd()}",
                    windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
            }
        }
        for (viewportNode in cjguiWindowViewportAncestorsInScene(scene, focus)) {
            if (let Some(viewport) <- viewportNode.scrollViewport) {
                this.traceFocusScrollLine(stage, "ancestor=${viewportNode.nodeId} identity=${viewportNode.identityKey} " +
                    "requested=${viewport.offset()} accepted=${viewport.acceptedOffset()} " +
                    "generation=${viewport.requestGeneration()}",
                    windowSessionIdentity, sessionToken, turnIdentity, refreshRequestEpoch)
            }
        }
    }
}

// A trace line correlates with the owner turn active at the accepted boundary.
// The budget is window state, so the window reads it and passes the scalar.
func cjguiFocusScrollTurnIdentity(budget: ?CjguiOwnerTurnBudget): Int64 {
    return if (let Some(value) <- budget) { value.turnIdentity() } else { 0 }
}

/// Resolve the innermost active page in the accepted component ancestry.
/// Flat paint order and coincident bounds cannot establish ownership.
func cjguiPageContextInAcceptedTree(root: CjguiComposableUiNode, nodeId: Int64,
    parentContext: ?(Int64, String)): ?(Int64, String) {
    var context = parentContext
    if (root.isTabPage() && root.tabsPageActive) {
        if (let Some(state) <- root.tabsState) {
            context = Some((state.viewStateIdentity(), root.tabsPageKey))
        }
    }
    if (root.nodeId == nodeId) {
        return context
    }
    for (child in root.children()) {
        let found = cjguiPageContextInAcceptedTree(child, nodeId, context)
        if (found.isSome()) {
            return found
        }
    }
    return None
}

/// A node that the accepted scene no longer contains has no page context, even
/// when a declaration with the same id still exists.
func cjguiPageContextForNode(nativeInputScene: CjguiComposableUiScene, renderedRoot: CjguiComposableUiNode,
    node: CjguiComposableUiLayoutNode): ?(Int64, String) {
    if (nativeInputScene.nodeForId(node.nodeId).nodeId != node.nodeId) {
        return None
    }
    return cjguiPageContextInAcceptedTree(renderedRoot, node.nodeId, None)
}

/// The bookmark for one text identity records WHERE the person was, never a
/// business value: only a short ordinary editor keeps its body for a failed
/// modal return.
func cjguiBuildTextFocusBookmark(node: CjguiComposableUiLayoutNode, selectionStart: Int64, selectionEnd: Int64,
    windowSessionIdentity: String): ?CjguiComposableUiPageFocusBookmark {
    return Some(CjguiComposableUiPageFocusBookmark(0, "", node.nodeId, node.resourceId,
        node.nodeKind, selectionStart, selectionEnd, cjguiSelectionUtf16Length(node.value),
        windowSession: windowSessionIdentity, semanticId: node.semanticId,
        semanticIncarnation: node.semanticIncarnation, fieldId: node.fieldId,
        operationResourceId: node.operationResourceId, operationActionName: node.operationActionName,
        modalBody: if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT) { node.value } else { "" }))
}

/// The position is bounded by the value the owner has NOW; the value itself is
/// never replayed from the bookmark.
func cjguiBoundedBookmarkSelection(bookmark: CjguiComposableUiPageFocusBookmark,
    currentValue: String): (Int64, Int64) {
    let currentLength = cjguiSelectionUtf16Length(currentValue)
    let bound = if (currentLength < bookmark.valueLength) {
        currentLength
    } else {
        bookmark.valueLength
    }
    var start = if (bookmark.selectionStart > bound) {
        bound
    } else {
        bookmark.selectionStart
    }
    var end = if (bookmark.selectionEnd > bound) {
        bound
    } else {
        bookmark.selectionEnd
    }
    if (end < start) {
        end = start
    }
    return (start, end)
}

/// A disabled or removed focus target is never allowed to survive as a Cangjie
/// identity. Prefer the next focusable node in its prior scope, wrapping once,
/// so an unrelated newly visible layer cannot receive an edit merely because an
/// earlier sibling disappeared. Only the first match is returned: its reveal or
/// projected focus is the single continuation the caller may attempt.
func cjguiFindFocusFallbackCandidate(previousScene: CjguiComposableUiScene, nextScene: CjguiComposableUiScene,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64): ?CjguiComposableUiLayoutNode {
    let previous = previousScene.nodeForId(focusedNodeId)
    if (previous.nodeId != focusedNodeId || previous.resourceId != focusedResourceId || previous.nodeKind !=
        focusedNodeKind) {
        return None
    }
    let previousNodes = previousScene.nodes()
    var previousIndex: Int64 = 0
    while (previousIndex < previousNodes.size && previousNodes[previousIndex].nodeId != focusedNodeId) {
        previousIndex += 1
    }
    let nextNodes = nextScene.nodes()
    if (nextNodes.size == 0) {
        return None
    }
    var candidateIndex = if (previousIndex < nextNodes.size) {
        previousIndex
    } else {
        0
    }
    var checked: Int64 = 0
    while (checked < nextNodes.size) {
        let candidate = nextNodes[candidateIndex]
        if (candidate.inputScopeId == previous.inputScopeId && candidate.canReceiveFocus()) {
            return Some(candidate)
        }
        candidateIndex += 1
        if (candidateIndex >= nextNodes.size) {
            candidateIndex = 0
        }
        checked += 1
    }
    return None
}