package cjgui

import std.collection.*

/// Stable collaborators for one window's gesture routing. The caller reads a
/// scene, binding or native session through it only at the point of use.
class CjguiWindowPointerContext {
    let window: Int64
    let controller: CjguiComposableUiController
    let capture: CjguiWindowPointerCapture
    let scroll: CjguiWindowScrollState
    let restore: CjguiWindowSelectionRestoreState
    let layerFocus: CjguiWindowLayerFocus

    private let lifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding
    private let present: CjguiWindowPresentSettlement
    private let failureTrace: CjguiWindowCandidateFailureTrace
    private let semanticBindings: CjguiWindowSemanticBindings
    private let selectionReceipts: CjguiWindowSelectionReceipts
    private let refresh: CjguiWindowProjectionRefresh
    private let focusPublication: CjguiWindowFocusPublication
    private let observer: CjguiWindowCandidateObserver

    init(window: Int64, controller: CjguiComposableUiController, capture: CjguiWindowPointerCapture,
        scroll: CjguiWindowScrollState, restore: CjguiWindowSelectionRestoreState, layerFocus: CjguiWindowLayerFocus,
        lifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding,
        present: CjguiWindowPresentSettlement, failureTrace: CjguiWindowCandidateFailureTrace,
        semanticBindings: CjguiWindowSemanticBindings, selectionReceipts: CjguiWindowSelectionReceipts,
        refresh: CjguiWindowProjectionRefresh, focusPublication: CjguiWindowFocusPublication,
        observer: CjguiWindowCandidateObserver) {
        this.window = window
        this.controller = controller
        this.capture = capture
        this.scroll = scroll
        this.restore = restore
        this.layerFocus = layerFocus
        this.lifetime = lifetime
        this.scenes = scenes
        this.textBinding = textBinding
        this.present = present
        this.failureTrace = failureTrace
        this.semanticBindings = semanticBindings
        this.selectionReceipts = selectionReceipts
        this.refresh = refresh
        this.focusPublication = focusPublication
        this.observer = observer
    }

    func session(): UInt64 { return lifetime.sessionToken }
    func windowOpen(): Bool { return lifetime.isOpen }
    func closeStopsNewOwnerWork(): Bool { return lifetime.closeStopsNewOwnerWork() }
    func scene(): CjguiComposableUiScene { return scenes.input }
    func previousScene(): CjguiComposableUiScene { return scenes.previousInput }
    func root(): CjguiComposableUiNode { return scenes.root }
    func textSession(): ?CjguiTextSession { return textBinding.session }
    func presentPending(): Bool { return present.hasPending() }
    func captureTraceEnabled(): Bool { return failureTrace.isEnabled() }
    func captureTraceLatched(): Bool { return failureTrace.isLatched() }
    func ownerVersion(node: CjguiComposableUiLayoutNode): Int64 { return cjguiPointerCaptureVersion(controller, node) }
    func bindingEpoch(node: CjguiComposableUiLayoutNode): UInt64 { return semanticBindings.currentEpoch(node) }
    func installedSelection(): ?CjguiInstalledSelectionCompletion { return selectionReceipts.currentInstallation() }
    func requestRefresh(): Unit { refresh.request() }

    func nodeRect(id: Int64): ?(Int64, Int64, Int64, Int64) {
        return cjguiWindowNodeRect(lifetime.sessionToken, id)
    }

    func rememberInteraction(node: CjguiComposableUiLayoutNode, kind: Int64, start: Int64, end: Int64): Unit {
        focusPublication.rememberInteraction(node, kind, start, end)
    }

    func recordLifecycle(stage: String, reason: String, failure!: Bool = false): Unit {
        observer.recordCandidateLifecycle(stage, reason, failure: failure)
    }
}

func cjguiWindowPointerCapturable(node: CjguiComposableUiLayoutNode): Bool {
    if (!node.isEnabled || (node.isReadOnly && node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT)) { return false }
    if ((node.nodeKind == 13 || node.nodeKind == 14) && node.canReceiveInput()) {
        return true
    }
    // A read-only presentation surface that opted into pointer delivery also
    // gets the begin/update/end phases. Without this the pointer never
    // reaches the controller for a TEXT node, so a click could not be
    // resolved to a display position even though the hit test is ready.
    return node.style.pointerInteractive
}

func cjguiWindowTextPointerKind(nodeKind: Int64): Bool {
    return nodeKind == CJGUI_COMPOSABLE_UI_TEXT ||
        nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT ||
        nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT
}

/// One real wheel step against a scroll area that shares a public viewport.
/// Returns true when the request moved, so the caller schedules a projection.
/// The shared split view state of a state-bound divider, or None when this
/// node is not a generated split handle. The framework only claims a divider
/// whose author bound shared view state; a handwritten split keeps its own
/// application owner.
func cjguiWindowSplitStateForDivider(node: CjguiComposableUiLayoutNode): ?CjguiComposableUiSplitState {
    if (node.nodeKind != CJGUI_COMPOSABLE_UI_SPLIT_HANDLE) {
        return None
    }
    return node.splitState
}

/// Owns the active gesture, coordinate basis and virtual row lease of one window.
class CjguiWindowPointerCapture {
    private var pointerCaptureNode: CjguiComposableUiLayoutNode = CjguiComposableUiLayoutNode.missing()
    private var pointerCaptureOwnerVersion: Int64 = -1
    // A modal-layer transition changes the valid input scope even when the
    // captured control remains in the next projection.  Preserve the modal
    // identity from pointer-down so a newly opened/closed dialog cannot let
    // that old sequence continue through the underlying control.
    private var pointerCaptureModalLayerId: String = ""
    private var pointerCaptureActive: Bool = false
    private var pointerCaptureGestureEpoch: UInt64 = 0
    private var pointerCaptureAppInstance: UInt64 = 0
    private var pointerCaptureComponentInstance: UInt64 = 0
    private var pointerCaptureSurfaceGeneration: UInt64 = 0
    private var pointerCapturePointerId: Int64 = -1
    private var pointerCaptureAcceptedBindingEpoch: UInt64 = 0
    private var pointerCaptureX: Int64 = 0
    private var pointerCaptureY: Int64 = 0
    private var pointerCaptureVisualX: Float64 = 0.0
    private var pointerCaptureVisualY: Float64 = 0.0
    private var pointerCaptureTranslateX: Float64 = 0.0
    private var pointerCaptureTranslateY: Float64 = 0.0
    private var pointerCapturePrecise: Bool = false
    private var pointerCaptureSplitGrabOffset: Float64 = 0.0
    private var pointerCaptureSplitStateIdentity: Int64 = 0
    private var pointerCaptureSplitTrack: Int64 = 0
    private var pointerCaptureSplitHandle: Int64 = 0
    private var pointerCaptureSplitFirstMinimum: Int64 = 0
    private var pointerCaptureSplitSecondMinimum: Int64 = 0
    // Main-axis track origin and cross-axis visual of the captured divider,
    // named by ROLE: for a vertical split the main axis is Y and the cross is X.
    private var pointerCaptureSplitTrackOriginMain: Float64 = 0.0
    private var pointerCaptureSplitCrossVisual: Float64 = 0.0
    private var pointerCaptureSplitTranslateX: Float64 = 0.0
    private var pointerCaptureSplitTranslateY: Float64 = 0.0
    private var pointerCaptureSplitStartVersion: Int64 = -1
    private var pointerCaptureSplitContinuousVersion: Int64 = -1
    // A visible scrollbar drag writes the SAME viewport request as the wheel
    // and reveal. Only the local grab offset lives here; position authority
    // stays in CjguiComposableUiScrollViewport.
    private var pointerCaptureScrollbarGrabOffset: Float64 = 0.0
    private var pointerCaptureScrollbarDrag: Bool = false
    // Same bounded-certified-interval shape as the split divider above, for a
    // text pointer surface: `[start, continuous]` are the accepted projections
    // this capture has been reconciled across without its surface or place
    // changing. Native stamps the input with the scene it was displaying, so a
    // move queued while the owner republishes the surface is legitimately one
    // boundary behind; without an interval to say so the lag gate cancels the
    // drag and the highlight only appears once the button is released.
    private var pointerCaptureTextStartVersion: Int64 = -1
    private var pointerCaptureTextContinuousVersion: Int64 = -1
    private var pointerCaptureSplitClips = ArrayList<CjguiComposableUiVisualRect>()
    private var pointerCaptureVariableState: ?CjguiComposableUiVirtualListState = None
    private var pointerCaptureVariableToken: Int64 = 0

    func resetForSession(): Unit {
        pointerCaptureNode = CjguiComposableUiLayoutNode.missing()
        pointerCaptureOwnerVersion = -1
        pointerCaptureModalLayerId = ""
        pointerCaptureActive = false
        pointerCaptureX = 0
        pointerCaptureY = 0
    }

    func clearCapture(): Unit {
        pointerCaptureNode = CjguiComposableUiLayoutNode.missing()
        pointerCaptureOwnerVersion = -1
        pointerCaptureModalLayerId = ""
        pointerCaptureActive = false
        pointerCaptureX = 0
        pointerCaptureY = 0
        pointerCaptureVisualX = 0.0
        pointerCaptureVisualY = 0.0
        pointerCaptureTranslateX = 0.0
        pointerCaptureTranslateY = 0.0
        pointerCapturePrecise = false
        pointerCaptureSplitGrabOffset = 0.0
        pointerCaptureSplitStateIdentity = 0
        pointerCaptureSplitTrack = 0
        pointerCaptureSplitHandle = 0
        pointerCaptureSplitFirstMinimum = 0
        pointerCaptureSplitSecondMinimum = 0
        pointerCaptureSplitTrackOriginMain = 0.0
        pointerCaptureSplitCrossVisual = 0.0
        pointerCaptureSplitTranslateX = 0.0
        pointerCaptureSplitTranslateY = 0.0
        pointerCaptureSplitStartVersion = -1
        pointerCaptureSplitContinuousVersion = -1
        pointerCaptureScrollbarGrabOffset = 0.0
        pointerCaptureScrollbarDrag = false
        pointerCaptureTextStartVersion = -1
        pointerCaptureTextContinuousVersion = -1
        pointerCaptureSplitClips = ArrayList<CjguiComposableUiVisualRect>()

        pointerCaptureGestureEpoch = 0
        pointerCaptureAppInstance = 0
        pointerCaptureComponentInstance = 0
        pointerCaptureSurfaceGeneration = 0
        pointerCapturePointerId = -1
        pointerCaptureAcceptedBindingEpoch = 0
    }

    static func pointerEventBindingMatches(event: InternalRendererPumpResult,
        bindingEpoch: UInt64, acceptedScene: Int64): Bool {
        if (event.gestureEpoch != 0u64) {
            return event.gestureAppInstance != 0u64 && event.gestureComponentInstance != 0u64 &&
                event.gestureSurfaceGeneration != 0u64 && event.gesturePointerId >= 0 &&
                event.acceptedBindingEpoch != 0u64 &&
                bindingEpoch == event.acceptedBindingEpoch
        }
        // Older macOS producer: no GestureKey, so keep its strict scene gate.
        return Int64(event.projectionVersion) == acceptedScene
    }

    private func declaredSubtreeContainsNode(root: CjguiComposableUiNode, nodeId: Int64): Bool {
        if (root.nodeId == nodeId) { return true }
        for (child in root.children()) {
            if (declaredSubtreeContainsNode(child, nodeId)) { return true }
        }
        return false
    }

    private func retainVirtualCaptureInAcceptedTree(root: CjguiComposableUiNode, nodeId: Int64): Bool {
        if (let Some(source) <- root.variableHeightListSource()) {
            if (let Some(state) <- root.virtualListState()) {
                for (content in root.children()) {
                    for (row in content.children()) {
                        if (row.variableRowKey().size > 0 && declaredSubtreeContainsNode(row, nodeId)) {
                            let token = state.retainVariableCapture(row.variableRowKey(), row.variableRowTitle(),
                                row.variableRowRevision(), source.measurementGeneration())
                            if (token > 0) {
                                pointerCaptureVariableState = Some(state); pointerCaptureVariableToken = token
                                return true
                            }
                            return false
                        }
                    }
                }
            }
        }
        for (child in root.children()) {
            if (retainVirtualCaptureInAcceptedTree(child, nodeId)) { return true }
        }
        return false
    }

    private func rememberPointerGesture(event: InternalRendererPumpResult): Unit {
        pointerCaptureAppInstance = event.gestureAppInstance
        pointerCaptureComponentInstance = event.gestureComponentInstance
        pointerCaptureSurfaceGeneration = event.gestureSurfaceGeneration
        pointerCapturePointerId = event.gesturePointerId
        pointerCaptureGestureEpoch = if (event.gestureEpoch != 0u64) {
            event.gestureEpoch
        } else { event.bindingEpoch }
        pointerCaptureAcceptedBindingEpoch = event.acceptedBindingEpoch
    }

    private func retainVirtualPointerCapture(renderedRoot: CjguiComposableUiNode, nodeId: Int64): Unit {
        if (pointerCaptureVariableState.isNone()) {
            let _ = retainVirtualCaptureInAcceptedTree(renderedRoot, nodeId)
        }
    }

    func releaseVirtualPointerCapture(): Bool {
        if (let Some(state) <- pointerCaptureVariableState) {
            let released = state.releaseVariableCapture(pointerCaptureVariableToken)
            pointerCaptureVariableState = None; pointerCaptureVariableToken = 0
            return released
        }
        return false
    }

    func pointerGestureMatches(event: InternalRendererPumpResult): Bool {
        if (pointerCaptureAppInstance != 0u64) {
            return event.gestureAppInstance == pointerCaptureAppInstance &&
                event.gestureComponentInstance == pointerCaptureComponentInstance &&
                event.gestureSurfaceGeneration == pointerCaptureSurfaceGeneration &&
                event.gesturePointerId == pointerCapturePointerId &&
                event.gestureEpoch == pointerCaptureGestureEpoch &&
                event.acceptedBindingEpoch == pointerCaptureAcceptedBindingEpoch
        }
        // A legacy macOS capture still has a per-gesture binding epoch. Scene
        // admission is checked separately: only a state-bound split may carry
        // its own queued update/end across a certified accepted redraw.
        return event.gestureEpoch == 0u64 && event.bindingEpoch != 0u64 &&
            event.bindingEpoch == pointerCaptureGestureEpoch
    }

    func legacySplitCaptureAllowsVersion(event: InternalRendererPumpResult): Bool {
        if (!pointerCaptureActive || event.gestureEpoch != 0u64 ||
            cjguiWindowSplitStateForDivider(pointerCaptureNode).isNone()) { return false }
        let version = Int64(event.projectionVersion)
        return version >= pointerCaptureSplitStartVersion &&
            version <= pointerCaptureSplitContinuousVersion
    }

    /// Same bounded-certified-interval rule for a text pointer surface (the
    /// preview body is one). Only versions that reconciliation explicitly
    /// carried this capture across are admitted, so a target that scrolled,
    /// resized or reflowed out of the interval still cancels.
    func legacyTextPointerCaptureAllowsVersion(event: InternalRendererPumpResult): Bool {
        if (!pointerCaptureActive || event.gestureEpoch != 0u64 ||
            !cjguiWindowTextPointerKind(pointerCaptureNode.nodeKind)) { return false }
        let version = Int64(event.projectionVersion)
        return version >= pointerCaptureTextStartVersion && version <= pointerCaptureTextContinuousVersion
    }

    private func pointerSurfaceUnchanged(before: CjguiComposableUiLayoutNode,
        after: CjguiComposableUiLayoutNode,
        previousNativeInputScene: CjguiComposableUiScene, nativeInputScene: CjguiComposableUiScene): Bool {
        if (before.nodeId < 0 || after.nodeId < 0 || before.nodeKind != after.nodeKind ||
            before.value != after.value) {
            return false
        }
        if (before.bounds.x != after.bounds.x || before.bounds.y != after.bounds.y ||
            before.bounds.width != after.bounds.width || before.bounds.height != after.bounds.height) {
            return false
        }
        let beforeGeometry = match (previousNativeInputScene.visualGeometryForId(before.nodeId)) {
            case Some(value) => value
            case None => return false
        }
        let afterGeometry = match (nativeInputScene.visualGeometryForId(after.nodeId)) {
            case Some(value) => value
            case None => return false
        }
        if (beforeGeometry.translateX != afterGeometry.translateX ||
            beforeGeometry.translateY != afterGeometry.translateY ||
            beforeGeometry.clipCount() != afterGeometry.clipCount()) {
            return false
        }
        var index: Int64 = 0
        while (index < beforeGeometry.clipCount()) {
            if (beforeGeometry.clipTranslateX(index) != afterGeometry.clipTranslateX(index) ||
                beforeGeometry.clipTranslateY(index) != afterGeometry.clipTranslateY(index)) { return false }
            index += 1
        }
        return true
    }

    /// A BEGIN names the projection native was displaying when the OS delivered
    /// it. If the owner accepted a newer projection before that BEGIN was
    /// drained, the strict gate reads the press as stale and drops it -- and
    /// with it the whole gesture, because UPDATE and END only resolve against an
    /// established capture. That is the shape of "the highlight appears only
    /// after I let go": the press never starts, so nothing can be published
    /// while the button is held. Established capture already migrates across
    /// exactly this boundary, so BEGIN was the only half without a continuation.
    /// Re-anchor onto the live instance only when it is provably the same
    /// surface in the same place, one accepted boundary back; a target that
    /// moved, changed text, changed kind or lost pointer eligibility still
    /// rejects. The capture then binds to the node that is actually accepted
    /// now -- no installation receipt is invented and no source gate is widened.
    func reanchorStalePointerBegin(event: InternalRendererPumpResult, previousNativeInputScene: CjguiComposableUiScene,
        nativeInputScene: CjguiComposableUiScene): CjguiComposableUiLayoutNode {
        let nodeKind = Int64(event.nodeKind)
        if (previousNativeInputScene.version != Int64(event.projectionVersion) || !cjguiWindowTextPointerKind(nodeKind)) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let before = previousNativeInputScene.nodeForId(Int64(event.nodeId))
        let live = nativeInputScene.nodeForId(Int64(event.nodeId))
        // The stamp must really belong to that retained boundary, otherwise any
        // old node id could be resurrected.
        if (before.resourceId != event.resourceId || live.nodeKind != nodeKind) {
            return CjguiComposableUiLayoutNode.missing()
        }
        if (!pointerSurfaceUnchanged(before, live, previousNativeInputScene, nativeInputScene) || !cjguiWindowPointerCapturable(live)) {
            return CjguiComposableUiLayoutNode.missing()
        }
        return live
    }

    func recordPosition(event: InternalRendererPumpResult): Unit {
        pointerCaptureX = event.pointerX
        pointerCaptureY = event.pointerY
        pointerCaptureVisualX = event.pointerVisualX
        pointerCaptureVisualY = event.pointerVisualY
        pointerCaptureTranslateX = event.pointerTranslateX
        pointerCaptureTranslateY = event.pointerTranslateY
        pointerCapturePrecise = event.pointerGeometryAccepted
    }

    /// A framework-owned divider keeps one narrow capture capability across
    /// its own accepted redraws. The moving divider x/first size are outputs;
    /// the track origin, mapping, constraints and binding are the frozen inputs.
    func rememberSplitCaptureBinding(node: CjguiComposableUiLayoutNode,
        nativeInputScene: CjguiComposableUiScene, instanceToken: Int64): Bool {
        let state = match (cjguiWindowSplitStateForDivider(node)) {
            case Some(value) => value
            case None => return false
        }
        if (state.ownerWindowToken() != instanceToken || state.acceptedTrack() <= 0) { return false }
        let geometry = match (nativeInputScene.visualGeometryForId(node.nodeId)) {
            case Some(value) => value
            case None => return false
        }
        let clips = node.clipConstraints()
        if (clips.size != geometry.clipCount()) { return false }
        pointerCaptureSplitStateIdentity = state.viewStateIdentity()
        pointerCaptureSplitTrack = state.acceptedTrack()
        pointerCaptureSplitHandle = state.acceptedHandleSize()
        pointerCaptureSplitFirstMinimum = state.firstMinimum()
        pointerCaptureSplitSecondMinimum = state.secondMinimum()
        pointerCaptureSplitTranslateX = geometry.translateX
        pointerCaptureSplitTranslateY = geometry.translateY
        // The track origin is the divider's accepted MAIN-axis position minus
        // the accepted first size; the cross visual pins the other axis. Which
        // coordinate plays which role follows the divider's declared axis.
        let splitVertical = node.pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL
        pointerCaptureSplitTrackOriginMain = if (splitVertical) {
            geometry.layoutToWindowY(Float64(node.bounds.y - state.acceptedFirstSize()))
        } else {
            geometry.layoutToWindowX(Float64(node.bounds.x - state.acceptedFirstSize()))
        }
        pointerCaptureSplitCrossVisual = if (splitVertical) {
            geometry.layoutToWindowX(Float64(node.bounds.x))
        } else {
            geometry.layoutToWindowY(Float64(node.bounds.y))
        }
        pointerCaptureSplitClips = ArrayList<CjguiComposableUiVisualRect>()
        var index: Int64 = 0
        while (index < clips.size) {
            pointerCaptureSplitClips.add(geometry.visualClipAt(clips, index))
            index += 1
        }
        pointerCaptureSplitStartVersion = nativeInputScene.version
        pointerCaptureSplitContinuousVersion = nativeInputScene.version
        return true
    }

    func splitCaptureBindingMatches(node: CjguiComposableUiLayoutNode,
        nativeInputScene: CjguiComposableUiScene, instanceToken: Int64): Bool {
        let original = pointerCaptureNode
        let state = match (cjguiWindowSplitStateForDivider(node)) {
            case Some(value) => value
            case None => return false
        }
        if (pointerCaptureSplitStateIdentity == 0 || state.viewStateIdentity() != pointerCaptureSplitStateIdentity ||
            state.ownerWindowToken() != instanceToken || !cjguiWindowPointerCapturable(node) ||
            node.nodeId != original.nodeId || node.nodeKind != original.nodeKind ||
            node.resourceId != original.resourceId || node.identityKey != original.identityKey ||
            node.semanticIncarnation != original.semanticIncarnation || node.actionName != original.actionName ||
            node.fieldId != original.fieldId || node.operationActionName != original.operationActionName ||
            node.operationResourceId != original.operationResourceId || node.pointerControlRole != original.pointerControlRole ||
            node.pointerControlAxis != original.pointerControlAxis || node.pointerControlMinimum != original.pointerControlMinimum ||
            node.pointerControlSecondMinimum != original.pointerControlSecondMinimum ||
            node.pointerControlHandleThickness != original.pointerControlHandleThickness ||
            node.inputScopeId != original.inputScopeId || node.layerId != original.layerId ||
            node.layerKind != original.layerKind || node.isEnabled != original.isEnabled ||
            node.isReadOnly != original.isReadOnly || state.acceptedTrack() != pointerCaptureSplitTrack ||
            state.acceptedHandleSize() != pointerCaptureSplitHandle ||
            state.firstMinimum() != pointerCaptureSplitFirstMinimum ||
            state.secondMinimum() != pointerCaptureSplitSecondMinimum ||
            // The cross-axis extent must not change: height for a horizontal
            // divider, width for a vertical one. The main-axis position is
            // EXPECTED to move while the drag itself is being applied.
            (if (node.pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL) {
                node.bounds.width != original.bounds.width
            } else {
                node.bounds.height != original.bounds.height
            })) { return false }
        let geometry = match (nativeInputScene.visualGeometryForId(node.nodeId)) {
            case Some(value) => value
            case None => return false
        }
        if (geometry.translateX != pointerCaptureSplitTranslateX ||
            geometry.translateY != pointerCaptureSplitTranslateY) { return false }
        let splitVertical = node.pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL
        let trackOriginMain = if (splitVertical) {
            geometry.layoutToWindowY(Float64(node.bounds.y - state.acceptedFirstSize()))
        } else {
            geometry.layoutToWindowX(Float64(node.bounds.x - state.acceptedFirstSize()))
        }
        let crossVisual = if (splitVertical) {
            geometry.layoutToWindowX(Float64(node.bounds.x))
        } else {
            geometry.layoutToWindowY(Float64(node.bounds.y))
        }
        if (trackOriginMain != pointerCaptureSplitTrackOriginMain ||
            crossVisual != pointerCaptureSplitCrossVisual) { return false }
        let clips = node.clipConstraints()
        let originalClips = original.clipConstraints()
        if (clips.size != originalClips.size || clips.size != pointerCaptureSplitClips.size ||
            clips.size != geometry.clipCount()) { return false }
        var index: Int64 = 0
        while (index < clips.size) {
            let originalClip = originalClips[index]
            let currentClip = clips[index]
            let expected = pointerCaptureSplitClips[index]
            let actual = geometry.visualClipAt(clips, index)
            if (originalClip.ownerIdentity != currentClip.ownerIdentity ||
                originalClip.cornerRadius != currentClip.cornerRadius || expected.x != actual.x ||
                expected.y != actual.y || expected.width != actual.width || expected.height != actual.height) {
                return false
            }
            index += 1
        }
        return true
    }

    func applySplitStatePointerDrag(node: CjguiComposableUiLayoutNode, windowX: Float64,
        windowY: Float64, nativeInputScene: CjguiComposableUiScene): ?Bool {
        if (let Some(state) <- cjguiWindowSplitStateForDivider(node)) {
            let track = state.acceptedTrack()
            if (track <= 0) {
                return None
            }
            let handleSize = if (state.acceptedHandleSize() > 0) {
                state.acceptedHandleSize()
            } else {
                node.pointerControlHandleThickness
            }
            // The origin comes from the ACCEPTED geometry: the divider's own
            // accepted main-axis position minus the size the accepted scene
            // really allocated. Deriving it from a possibly-unsolved request
            // shifted the whole mapping after the first oversized drag.
            let acceptedFirst = if (state.acceptedTrack() > 0) {
                state.acceptedFirstSize()
            } else {
                state.firstSize()
            }
            let geometry = match (nativeInputScene.visualGeometryForId(node.nodeId)) {
                case Some(value) => value
                case None => return None
            }
            // The declared axis picks the main coordinate and its mapping. A
            // vertical split drags along Y with the same accepted-track rule.
            let trackPoint = if (node.pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL) {
                geometry.windowToSplitTrackPointY(node.bounds, acceptedFirst, windowY, pointerCaptureSplitGrabOffset)
            } else {
                geometry.windowToSplitTrackPointX(node.bounds, acceptedFirst, windowX, pointerCaptureSplitGrabOffset)
            }
            let requested = CjguiComposableUiSplitGeometry.firstSizeForPointer(trackPoint, 0, track, handleSize,
                state.firstMinimum(), state.secondMinimum())
            let before = state.firstSize()
            if (let Some(revision) <- state.applyCapturedFirstSize(pointerCaptureOwnerVersion, requested, track, handleSize)) {
                pointerCaptureOwnerVersion = revision
                return Some(state.firstSize() != before)
            }
        }
        return None
    }

    func cancelNative(sessionToken: UInt64): Unit {
        if (pointerCaptureAppInstance != 0u64) {
            let _ = internalRendererCancelComposablePointerCaptureGestureKey(sessionToken,
                pointerCaptureAppInstance, pointerCaptureComponentInstance,
                pointerCaptureSurfaceGeneration, pointerCapturePointerId, pointerCaptureGestureEpoch)
        } else if (pointerCaptureGestureEpoch != 0u64) {
            let _ = internalRendererCancelComposablePointerCaptureEpoch(sessionToken, pointerCaptureGestureEpoch)
        } else {
            let _ = internalRendererCancelComposablePointerCapture(sessionToken)
        }
    }

    func target(): CjguiComposableUiLayoutNode { return pointerCaptureNode }

    func ownerRevision(): Int64 { return pointerCaptureOwnerVersion }

    func modalLayer(): String { return pointerCaptureModalLayerId }

    func isActive(): Bool { return pointerCaptureActive }

    func x(): Int64 { return pointerCaptureX }

    func y(): Int64 { return pointerCaptureY }

    func visualX(): Float64 { return pointerCaptureVisualX }

    func visualY(): Float64 { return pointerCaptureVisualY }

    func translateX(): Float64 { return pointerCaptureTranslateX }

    func translateY(): Float64 { return pointerCaptureTranslateY }

    func hasPreciseGeometry(): Bool { return pointerCapturePrecise }

    func isScrollbarDrag(): Bool { return pointerCaptureScrollbarDrag }

    func scrollbarGrabOffset(): Float64 { return pointerCaptureScrollbarGrabOffset }

    func gestureEpoch(): UInt64 { return pointerCaptureGestureEpoch }

    func appInstance(): UInt64 { return pointerCaptureAppInstance }

    func bindingEpoch(): UInt64 { return pointerCaptureAcceptedBindingEpoch }

    func splitStartVersion(): Int64 { return pointerCaptureSplitStartVersion }

    func splitContinuousVersion(): Int64 { return pointerCaptureSplitContinuousVersion }

    func stageTarget(node: CjguiComposableUiLayoutNode, renderedRoot: CjguiComposableUiNode): Unit {
        pointerCaptureNode = node
        retainVirtualPointerCapture(renderedRoot, node.nodeId)
    }

    func activate(ownerRevision: Int64, modalLayer: String, event: InternalRendererPumpResult): Unit {
        pointerCaptureOwnerVersion = ownerRevision
        pointerCaptureModalLayerId = modalLayer
        pointerCaptureActive = true
        rememberPointerGesture(event)
    }

    func recordSplitGrab(rawOffset: Float64, handleSize: Float64): Unit {
        pointerCaptureSplitGrabOffset = if (rawOffset < 0.0) { 0.0 } else if (rawOffset > handleSize) {
            handleSize
        } else { rawOffset }
    }

    func beginScrollbarDrag(grabOffset: Float64): Unit {
        pointerCaptureScrollbarGrabOffset = grabOffset
        pointerCaptureScrollbarDrag = true
    }

    func endScrollbarDrag(): Unit { pointerCaptureScrollbarDrag = false }

    func openTextInterval(startScene: Int64, continuousScene: Int64): Unit {
        pointerCaptureTextStartVersion = startScene
        pointerCaptureTextContinuousVersion = continuousScene
    }

    func adoptContinuation(node: CjguiComposableUiLayoutNode, ownerRevision: Int64, bindingEpoch: UInt64): Unit {
        pointerCaptureNode = node
        pointerCaptureOwnerVersion = ownerRevision
        pointerCaptureAcceptedBindingEpoch = bindingEpoch
    }

    func migrateText(node: CjguiComposableUiLayoutNode, ownerRevision: Int64, sceneVersion: Int64): Unit {
        pointerCaptureNode = node
        pointerCaptureOwnerVersion = ownerRevision
        pointerCaptureTextContinuousVersion = sceneVersion
    }

    func adoptOwnerRevision(ownerRevision: Int64): Unit { pointerCaptureOwnerVersion = ownerRevision }
    func certifySplit(sceneVersion: Int64): Unit { pointerCaptureSplitContinuousVersion = sceneVersion }
}

func cjguiPointerCaptureVersion(controller: CjguiComposableUiController, node: CjguiComposableUiLayoutNode): Int64 {
    if (let Some(state) <- cjguiWindowSplitStateForDivider(node)) { return state.captureRevision() }
    let provider = controller as CjguiComposableUiPointerCaptureVersionProvider
    if (let Some(value) <- provider) {
        return value.pointerCaptureVersion(node)
    }
    return controller.uiSceneVersion()
}
