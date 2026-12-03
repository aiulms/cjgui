package cjgui

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.math.*

/// Scoped participants for gesture routing. Scene/focus facts are read at the
/// existing phase boundaries, including after a synchronous owner callback.
struct CjguiWindowPointerContext {
    let session: () -> UInt64
    let window: Int64
    let controller: CjguiComposableUiController
    let capture: CjguiWindowPointerCapture
    let scroll: CjguiWindowScrollState
    let restore: CjguiWindowSelectionRestoreState
    let layerFocus: CjguiWindowLayerFocus
    let scene: () -> CjguiComposableUiScene
    let previousScene: () -> CjguiComposableUiScene
    let root: () -> CjguiComposableUiNode
    let windowOpen: () -> Bool
    let textSession: () -> ?CjguiTextSession
    let presentPending: () -> Bool
    let captureTraceEnabled: () -> Bool
    let captureTraceLatched: () -> Bool
    let ownerVersion: (CjguiComposableUiLayoutNode) -> Int64
    let bindingEpoch: (CjguiComposableUiLayoutNode) -> UInt64
    let installedSelection: () -> ?CjguiInstalledSelectionCompletion
    let requestRefresh: () -> Unit
    let nodeRect: (Int64) -> ?(Int64, Int64, Int64, Int64)
    let rememberInteraction: (CjguiComposableUiLayoutNode, Int64, Int64, Int64) -> Unit
    private let reportLifecycle: (String, String, Bool) -> Unit

    init(session: () -> UInt64, window: Int64, controller: CjguiComposableUiController,
        capture: CjguiWindowPointerCapture, scroll: CjguiWindowScrollState, restore: CjguiWindowSelectionRestoreState,
        layerFocus: CjguiWindowLayerFocus, scene: () -> CjguiComposableUiScene,
        previousScene: () -> CjguiComposableUiScene, root: () -> CjguiComposableUiNode, windowOpen: () -> Bool,
        textSession: () -> ?CjguiTextSession, presentPending: () -> Bool, captureTraceEnabled: () -> Bool,
        captureTraceLatched: () -> Bool, ownerVersion: (CjguiComposableUiLayoutNode) -> Int64,
        bindingEpoch: (CjguiComposableUiLayoutNode) -> UInt64, installedSelection: () -> ?CjguiInstalledSelectionCompletion,
        requestRefresh: () -> Unit, nodeRect: (Int64) -> ?(Int64, Int64, Int64, Int64),
        rememberInteraction: (CjguiComposableUiLayoutNode, Int64, Int64, Int64) -> Unit,
        reportLifecycle: (String, String, Bool) -> Unit) {
        this.session = session
        this.window = window
        this.controller = controller
        this.capture = capture
        this.scroll = scroll
        this.restore = restore
        this.layerFocus = layerFocus
        this.scene = scene
        this.previousScene = previousScene
        this.root = root
        this.windowOpen = windowOpen
        this.textSession = textSession
        this.presentPending = presentPending
        this.captureTraceEnabled = captureTraceEnabled
        this.captureTraceLatched = captureTraceLatched
        this.ownerVersion = ownerVersion
        this.bindingEpoch = bindingEpoch
        this.installedSelection = installedSelection
        this.requestRefresh = requestRefresh
        this.nodeRect = nodeRect
        this.rememberInteraction = rememberInteraction
        this.reportLifecycle = reportLifecycle
    }

    func recordLifecycle(stage: String, reason: String, failure!: Bool = false): Unit {
        reportLifecycle(stage, reason, failure)
    }
}

/// Captures one real gesture and keeps its accepted scene proof alive through
/// pointer update, selection transfer, cancellation and precise drag scrolling.
class CjguiWindowPointerInput {
    private var macTextCapture: ?CjguiMacTextCaptureFacts = None
    private var macDragEdgeAwaitedViewport: ?CjguiMacDragEdgeAwaitedViewport = None
    private var macTextCaptureSourceChoice: ?CjguiSourceSelectionSnapshot = None
    private var macTextPointerSelectionDispatch: ?CjguiMacTextPointerSelectionDispatch = None
    private var pointerUpdateSelectionPaintHandled = false
    private var macTextPointerDispatchSequence: UInt64 = 0u64
    private var macTextPointerCompletedDispatch: UInt64 = 0u64
    private var macTextPointerContinuation: ?CjguiMacTextPointerContinuation = None
    private var macSliderCapture: ?CjguiMacSliderCaptureFacts = None
    private var macSliderTestFifo: ?CjguiMacSliderPointerFifo = None
    private var macTextCaptureSerial: UInt64 = 0u64
    private let macTextPointerBeginFrames = ArrayList<CjguiMacTextPointerBeginFrame>()
    private let presentedText = CjguiWindowPresentedText()
    private var macTextPointerBeginPublication: UInt64 = 0u64
    private var macTextPointerBeginPublished: UInt64 = 0u64
    private var macTextPointerBeginRejection: String = ""
    private let macTextBeginLookupEnabled = getVariable("CJGUI_MAC_TEXT_BEGIN_LOOKUP") != Some("0")
    private var macTextTestCoordinateActive: Bool = false
    private var macTextTestGeneration: UInt64 = 0u64
    private var macTextTestCoordinate: UInt64 = 0u64

    func activeTextCapture(): ?CjguiMacTextCaptureFacts { return macTextCapture }
    func activeSliderCapture(): ?CjguiMacSliderCaptureFacts { return macSliderCapture }
    func dragViewport(): ?CjguiMacDragEdgeAwaitedViewport { return macDragEdgeAwaitedViewport }
    func sourceChoice(): ?CjguiSourceSelectionSnapshot { return macTextCaptureSourceChoice }
    func selectionDispatch(): ?CjguiMacTextPointerSelectionDispatch { return macTextPointerSelectionDispatch }
    func dispatchSequence(): UInt64 { return macTextPointerDispatchSequence }
    func completedDispatch(): UInt64 { return macTextPointerCompletedDispatch }
    func textContinuation(): ?CjguiMacTextPointerContinuation { return macTextPointerContinuation }
    func selectionPaintHandled(): Unit { pointerUpdateSelectionPaintHandled = true }
    func completeDispatch(identity: UInt64): Unit { macTextPointerCompletedDispatch = identity }

    func settleDragEdgeWheel(event: InternalRendererPumpResult, session: UInt64, scene: Int64,
        fractionConsumed: Bool): Unit {
        let facts = match (macTextCapture) { case Some(value) => value; case None => return }
        let scroll = match (facts.scroll) { case Some(value) => value; case None => return }
        if (facts.revokedReason.size != 0 || event.bindingEpoch != facts.gestureEpoch ||
            Int64(event.nodeId) != scroll.binding.nodeId || event.resourceId != scroll.binding.resourceId) { return }
        let awaited = CjguiMacDragEdgeAwaitedViewport(session, facts.gestureEpoch, scroll.binding, scene)
        let ackStatus = internalRendererAckDragEdgeViewport(session, facts.gestureEpoch,
            scroll.binding, scene, if (fractionConsumed) { 4u32 } else { 1u32 })
        if (ackStatus == CJGUI_INTERNAL_RENDERER_OK && !fractionConsumed && awaited.requested != awaited.accepted) {
            macDragEdgeAwaitedViewport = Some(awaited)
        }
    }

    func retireAcceptedDragViewport(): Unit {
        if (let Some(ticket) <- macDragEdgeAwaitedViewport) {
            if (ticket.record.viewport.acceptedRequestGeneration() == ticket.generation &&
                ticket.record.viewport.acceptedOffset() == ticket.requested) {
                macDragEdgeAwaitedViewport = None
            }
        }
    }

    func adoptAcceptedSuccessor(context: CjguiWindowPointerContext, prior: CjguiMacTextCaptureFacts,
        successor: CjguiMacTextCaptureFacts, target: CjguiComposableUiLayoutNode,
        dispatch: CjguiMacTextPointerSelectionDispatch, installed: CjguiInstalledSelectionCompletion,
        selection: CjguiSourceSelectionSnapshot): Unit {
        prior.revoke("candidate_selection_successor")
        macTextCapture = Some(successor)
        context.capture.adoptContinuation(target, successor.ownerRevision, successor.bindingEpoch)
        macTextCaptureSourceChoice = Some(selection)
        macTextPointerContinuation = Some(CjguiMacTextPointerContinuation(dispatch,
            installed, context.ownerVersion(target), acceptedCapture: Some(successor)))
    }

    func retireBeginFrames(): Unit {
        macTextPointerBeginFrames.clear()
        macTextPointerBeginPublished = 0u64
        presentedText.clear()
    }

    func presentedTextAt(x: Float64, y: Float64, acceptedScene: Int64): ?CjguiWindowPresentedTextEvent {
        return presentedText.forPoint(x, y, acceptedScene)
    }

    func nearestTextNode(scene: CjguiComposableUiScene, candidates: Array<Int64>, x: Float64, y: Float64): ?Int64 {
        return presentedText.nearestTextNode(scene, candidates, x, y)
    }

    func mapPresentedTextPoint(context: CjguiWindowPointerContext, presentation: CjguiWindowPresentedTextEvent,
        nodeId: Int64, clampToVisible: Bool): ?(Float64, Float64) {
        let prior = match (presentation.target(nodeId)) { case Some(value) => value; case None => return None }
        let scene = context.scene()
        let current = scene.nodeForId(nodeId)
        let geometry = match (scene.visualGeometryForId(nodeId)) { case Some(value) => value; case None => return None }
        if (!mayMapPresentedText(context, prior, current, geometry)) { return None }
        return presentation.mapPoint(prior, current, geometry, clampToVisible)
    }

    // A disclosed old frame supplies a hit point only. The current binding
    // is still the authority for the selection we will install. Reuse its
    // local TextKit positions only when the glyph layout and source agree.
    func mayMapPresentedText(context: CjguiWindowPointerContext, facts: CjguiMacTextCaptureFacts,
        current: CjguiComposableUiLayoutNode, geometry: CjguiComposableUiVisualGeometry): Bool {
        let old = facts.node
        if (current.nodeId < 0 || current.nodeId != old.nodeId || current.nodeKind != old.nodeKind ||
            current.resourceId != old.resourceId || current.identityKey != old.identityKey ||
            current.semanticId != old.semanticId || current.semanticIncarnation != old.semanticIncarnation ||
            current.inputScopeId != old.inputScopeId || current.layerId != old.layerId ||
            current.value != old.value || current.bounds.width != old.bounds.width ||
            current.bounds.height != old.bounds.height || (current.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) ||
            !cjguiWindowPointerCapturable(current) || geometry.scaleX != 1.0 || geometry.scaleY != 1.0 ||
            facts.geometry.scaleX != 1.0 || facts.geometry.scaleY != 1.0 ||
            !CjguiComposableUiProjectionComparison.sameStyle(current.style, facts.style) ||
            !CjguiComposableUiProjectionComparison.sameStyle(current.declaredStyle, facts.declaredStyle) ||
            !sameMacTextCaptureRuns(facts.runs, current.textStyleRuns)) { return false }
        let (generation, coordinate) = internalRendererCoordinateLifetime(context.session())
        return generation == facts.nativeGeneration && coordinate == facts.coordinateGeneration &&
            context.layerFocus.modalLayerId() == facts.modalLayer && context.bindingEpoch(current) == facts.bindingEpoch &&
            context.ownerVersion(current) == facts.ownerRevision
    }

    func dispatchTestCoordinate(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64): CjguiComposableUiDispatchResult {
        macTextTestCoordinateActive = true
        macTextTestGeneration = generation
        macTextTestCoordinate = coordinate
        try { return dispatchPointerEvent(context, event) }
        finally {
            macTextTestCoordinateActive = false
            macTextTestGeneration = 0u64
            macTextTestCoordinate = 0u64
        }
    }

    func dispatchTestSlider(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        generation: UInt64, coordinate: UInt64, first!: UInt64, last!: UInt64, previous!: UInt64): CjguiComposableUiDispatchResult {
        macSliderTestFifo = Some(CjguiMacSliderPointerFifo(generation, event.bindingEpoch,
            first, last, previous, event.eventKind))
        try { return dispatchTestCoordinate(context, event, generation, coordinate) }
        finally { macSliderTestFifo = None }
    }

    func scrollbarViewportFor(node: CjguiComposableUiLayoutNode): ?CjguiComposableUiScrollViewport {
        if (node.pointerControlRole != "scrollbar") { return None }
        return node.scrollViewport
    }

    /// Thumb top and length in the accepted node's local coordinate domain.
    /// The same extents drive paint, hit testing and the drag mapping.
    private func scrollbarThumbFacts(node: CjguiComposableUiLayoutNode,
        viewport: CjguiComposableUiScrollViewport): (Float64, Float64) {
        let bounds = node.bounds
        let content = viewport.contentExtent()
        let visible = viewport.viewportExtent()
        let total = node.pointerControlMaximum - node.pointerControlMinimum
        if (bounds.height <= 0 || content <= visible || total <= 0) {
            return (Float64(bounds.y), 0.0)
        }
        var thumb = Float64(bounds.height) * Float64(visible) / Float64(content)
        let minimumThumb = Float64(node.pointerControlHandleThickness)
        if (thumb < minimumThumb) { thumb = minimumThumb }
        if (thumb > Float64(bounds.height)) { thumb = Float64(bounds.height) }
        let travel = Float64(bounds.height) - thumb
        let value = Int64.tryParse(node.value) ?? node.pointerControlMinimum
        let clamped = if (value < node.pointerControlMinimum) {
            node.pointerControlMinimum
        } else if (value > node.pointerControlMaximum) {
            node.pointerControlMaximum
        } else {
            value
        }
        let fraction = Float64(clamped - node.pointerControlMinimum) / Float64(total)
        return (Float64(bounds.y) + travel * fraction, thumb)
    }

    private func scrollbarPointerY(scene: CjguiComposableUiScene, nativeEvent: InternalRendererPumpResult,
        node: CjguiComposableUiLayoutNode, fallback: Int64): Float64 {
        if (!nativeEvent.pointerGeometryAccepted) { return Float64(fallback) }
        let geometry = match (scene.visualGeometryForId(node.nodeId)) {
            case Some(value) => value
            case None => return Float64(fallback)
        }
        return nativeEvent.pointerVisualY - geometry.translateY
    }

    func clearPointerCapture(context: CjguiWindowPointerContext): Unit {
        if (context.capture.releaseVirtualPointerCapture() && context.windowOpen()) { context.requestRefresh() }
        if (let Some(slider) <- macSliderCapture) { slider.base.revoke("capture_ended") }
        macSliderCapture = None
        this.discardMacTextCaptureContinuation(context)
        macTextCapture = None
        macDragEdgeAwaitedViewport = None
        macTextCaptureSourceChoice = None
        macTextPointerSelectionDispatch = None
        macTextPointerContinuation = None
        context.capture.clearCapture()
    }
    private func traceMacTextCapture(context: CjguiWindowPointerContext, phase: String, facts: CjguiMacTextCaptureFacts,
        eventScene!: Int64 = -1): Unit {
        let enabled = match (getVariable("CJGUI_TRACE_IME_PUMP")) {
            case Some(value) => value == "1"
            case None => false
        }
        if (!enabled) { return }
        println("CJGUI_MAC_TEXT_CAPTURE phase=${phase} serial=${facts.serial} " +
            "node=${facts.node.nodeId} resource=${facts.node.resourceId} " +
            "gesture=${facts.gestureEpoch} binding=${facts.bindingEpoch} owner=${facts.ownerRevision} " +
            "session=${facts.nativeSession} generation=${facts.nativeGeneration} coordinate=${facts.coordinateGeneration} " +
            "event_scene=${eventScene} begin_scene=${facts.acceptedScenes[0]} " +
            "certified_scene=${facts.acceptedScenes[facts.acceptedScenes.size - 1]} " +
            "accepted_scene=${context.scene().version} reason=${facts.revokedReason}")
    }
    private func isMacTextCaptureTarget(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        node: CjguiComposableUiLayoutNode): Bool {
        return event.gestureEpoch == 0u64 && node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT &&
            node.style.pointerInteractive && (context.controller as CjguiComposableUiPointerCaptureVersionProvider).isSome()
    }
    // 只读同次 BEGIN 的首次拒绝字段；不改变资格、来源或退休决定。
    @When[os == "Windows"]
    private func traceSliderBeginRefusal(context: CjguiWindowPointerContext, node: CjguiComposableUiLayoutNode, reason: String, facts: String): Unit {
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER && (getVariable("CJGUI_TRACE_IME_PUMP") ?? "") == "1") {
            getStdOut().writeln(
                "CJGUI_WINDOWS_SLIDER_BEGIN_REFUSE node=${node.nodeId} " +
                    "resource=${node.resourceId} scene=${context.scene().version} " + "reason=${reason} ${facts}")
            getStdOut().flush()
        }
    }

    @When[os == "macOS"]
    private func traceSliderBeginRefusal(context: CjguiWindowPointerContext, node: CjguiComposableUiLayoutNode, reason: String, facts: String): Unit {
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            println("CJGUI_MAC_SLIDER_BEGIN_REFUSE node=${node.nodeId} resource=${node.resourceId} " +
                "scene=${context.scene().version} reason=${reason} ${facts}")
        }
    }

    @When[os != "Windows" && os != "macOS"]
    private func traceSliderBeginRefusal(context: CjguiWindowPointerContext, node: CjguiComposableUiLayoutNode, reason: String, facts: String): Unit {}
    private func freezeMacTextCapture(context: CjguiWindowPointerContext, event: InternalRendererPumpResult, node: CjguiComposableUiLayoutNode): ?CjguiMacTextCaptureFacts {
        if (!event.pointerGeometryAccepted) {
            traceSliderBeginRefusal(context, node, "event_geometry", "gesture=${event.bindingEpoch}")
            return None
        }
        let (generation, coordinate) = consumedMacTextPointerCoordinate(context)
        return freezeMacTextCaptureTarget(context, node, event.bindingEpoch, generation, coordinate)
    }
    private func currentMacTextBeginLookup(scene: CjguiComposableUiScene,
        lookup: ?CjguiMacTextBeginLookup): ?CjguiMacTextBeginLookup {
        if (let Some(value) <- lookup) {
            if (refEq(value.scene, scene)) { return lookup }
        }
        return None
    }

    private func macTextBeginNodeForId(scene: CjguiComposableUiScene, id: Int64,
        lookup: ?CjguiMacTextBeginLookup): CjguiComposableUiLayoutNode {
        return if (let Some(value) <- currentMacTextBeginLookup(scene, lookup)) { value.nodeForId(id) }
            else { scene.nodeForId(id) }
    }

    private func macTextBeginGeometryForId(scene: CjguiComposableUiScene, id: Int64,
        lookup: ?CjguiMacTextBeginLookup): ?CjguiComposableUiVisualGeometry {
        return if (let Some(value) <- currentMacTextBeginLookup(scene, lookup)) { value.geometryForId(id) }
            else { scene.visualGeometryForId(id) }
    }

    private func macTextBeginSingleViewportAncestor(scene: CjguiComposableUiScene, node: CjguiComposableUiLayoutNode,
        lookup: ?CjguiMacTextBeginLookup, clips!: ?ArrayList<CjguiComposableUiClipConstraint> = None
    ): ?CjguiComposableUiLayoutNode {
        if (let Some(value) <- currentMacTextBeginLookup(scene, lookup)) {
            return value.singleViewportAncestor(clips ?? node.clipConstraints())
        }
        let ancestors = cjguiWindowViewportAncestorsInScene(scene, node)
        return if (ancestors.size == 1) { Some(ancestors[0]) } else { None }
    }

    func freezeMacTextCaptureTarget(context: CjguiWindowPointerContext, node: CjguiComposableUiLayoutNode, gesture: UInt64,
        originGeneration: UInt64, originCoordinate: UInt64, publication!: Bool = false,
        publicationLookup!: ?CjguiMacTextBeginLookup = None): ?CjguiMacTextCaptureFacts {
        if (!context.windowOpen() || (!publication && gesture == 0u64) || node.value.size > 65536 || node.textStyleRuns.size >
            2048 || macTextCaptureSerial == UInt64.Max) {
            traceSliderBeginRefusal(context, node, "window_gesture_or_capacity",
                "open=${context.windowOpen()} publication=${publication} gesture=${gesture} " +
                    "bytes=${node.value.size} runs=${node.textStyleRuns.size} serial=${macTextCaptureSerial}")
            return None
        }
        let (generation, coordinate) = internalRendererCoordinateLifetime(context.session())
        let owner = context.ownerVersion(node)
        let binding = context.bindingEpoch(node)
        if (generation == 0u64 || coordinate == 0u64 || originGeneration != generation || originCoordinate != coordinate ||
            owner < 0 || binding == 0u64 || cjguiSelectionBackgroundRunsRejection(node.value, node.textStyleRuns)
            .isSome()) {
            let reason = if (generation == 0u64 || coordinate == 0u64) {
                "current_lifetime"
            } else if (originGeneration != generation || originCoordinate != coordinate) {
                "consumed_origin"
            } else if (owner < 0) {
                "owner_version"
            } else if (binding == 0u64) {
                "accepted_binding"
            } else {
                "selection_background_runs"
            }
            traceSliderBeginRefusal(context, node, reason,
                "origin=${originGeneration}:${originCoordinate} current=${generation}:${coordinate} " +
                    "owner=${owner} binding=${binding} gesture=${gesture} publication=${publication}")
            return None
        }
        let geometry = match (macTextBeginGeometryForId(context.scene(), node.nodeId, publicationLookup)) {
            case Some(value) => value
            case None =>
                traceSliderBeginRefusal(context, node, "visual_geometry_missing", "gesture=${gesture}")
                return None
        }
        let clips = node.clipConstraints()
        if (clips.size != geometry.clipCount() || clips.size > 4) {
            traceSliderBeginRefusal(context, node, "clip_count",
                "clips=${clips.size} geometry=${geometry.clipCount()} gesture=${gesture}")
            return None
        }
        let clipOwners = ArrayList<CjguiComposableUiLayoutNode>()
        let clipEpochs = ArrayList<UInt64>()
        var clipIndex: Int64 = 0
        for (clip in clips) {
            // The layout engine's first constraint is the window viewport;
            // it has no node owner. Other anonymous constraints are unknown.
            if (clip.ownerIdentity.size == 0) {
                if (clipIndex != 0 || clip.cornerRadius != 0 || !CjguiComposableUiProjectionComparison.sameRect(clip.rect, context.scene().viewport) ||
                    geometry.clipTranslateX(clipIndex) != 0.0 || geometry.clipTranslateY(clipIndex) != 0.0) {
                    traceSliderBeginRefusal(context, node, "anonymous_clip",
                        "index=${clipIndex} radius=${clip.cornerRadius} " +
                            "viewport=${CjguiComposableUiProjectionComparison.sameRect(clip.rect, context.scene().viewport)} " +
                            "translate=${geometry.clipTranslateX(clipIndex)}:${geometry.clipTranslateY(clipIndex)}")
                    return None
                }
                clipOwners.add(CjguiComposableUiLayoutNode.missing())
                clipEpochs.add(0u64)
                clipIndex += 1
                continue
            }
            let scene = context.scene()
            let ownerNode = if (let Some(lookup) <- currentMacTextBeginLookup(scene, publicationLookup)) {
                lookup.clipOwner(clip.ownerIdentity)
            } else {
                var found = CjguiComposableUiLayoutNode.missing()
                for (candidate in scene.nodes()) {
                    if (candidate.identityKey == clip.ownerIdentity) {
                        found = candidate
                        break
                    }
                }
                found
            }
            let ownerEpoch = context.bindingEpoch(ownerNode)
            if (ownerNode.nodeId < 0 || ownerEpoch == 0u64) {
                traceSliderBeginRefusal(context, node, "clip_owner",
                    "index=${clipIndex} owner_node=${ownerNode.nodeId} owner_epoch=${ownerEpoch}")
                return None
            }
            clipOwners.add(ownerNode)
            clipEpochs.add(ownerEpoch)
            clipIndex += 1
        }
        var scroll: ?CjguiMacTextCaptureScrollFacts = None
        if (let Some(container) <- macTextBeginSingleViewportAncestor(context.scene(), node, publicationLookup, clips: Some(clips))) {
            for (bindingIndex in 0..context.scroll.acceptedScrollBindingCount()) {
                let record = context.scroll.acceptedBindingAt(bindingIndex)
                if (record.nodeId == container.nodeId && record.resourceId == container.resourceId &&
                    record.acceptedBindingEpoch == context.bindingEpoch(container) &&
                    record.viewport.ownerWindowToken() > 0) {
                    scroll = Some(CjguiMacTextCaptureScrollFacts(record, container))
                    break
                }
            }
        }
        if (!publication) {
            if (let Some(value) <- scroll) {
                let _ = internalRendererAckDragEdgeViewport(context.session(), gesture, value.binding,
                    context.scene().version, 0u32)
            }
            macTextCaptureSerial += 1u64
        }
        return Some(
            CjguiMacTextCaptureFacts(if (publication) {
                0u64
            } else {
                macTextCaptureSerial
            }, node, geometry, context.scene().viewport, owner, binding, gesture, context.session(), generation, coordinate,
                context.layerFocus.modalLayerId(), clipOwners, clipEpochs, context.scene().version, scroll: scroll))
    }
    // Native acceptance and the participant's mapping commit precede this
    // publication. These old owner facts are never reconstructed at consume.
    func publishMacTextPointerBeginFrame(context: CjguiWindowPointerContext): Unit {
        if (!internalRendererSupportsPointerBeginOrigin() ||
            (context.controller as CjguiComposableUiPointerCaptureVersionProvider).isNone() ||
            macTextPointerBeginPublication == UInt64.Max) { return }
        // A synchronous owner callback may change the accepted scene. Every
        // lookup rechecks its identity and uses the original search otherwise.
        let lookup: ?CjguiMacTextBeginLookup = if (macTextBeginLookupEnabled) {
            Some(CjguiMacTextBeginLookup(context.scene()))
        } else { None }
        let kept = ArrayList<CjguiMacTextPointerBeginFrame>()
        for (frame in macTextPointerBeginFrames) {
            // A down event can still pin the current publication while
            // this pass freezes the replacement. Prune it on a later pass
            // once native admission has switched to the replacement.
            if (frame.publication == macTextPointerBeginPublished ||
                internalRendererPointerBeginFrameRetained(context.session(), frame.publication)) {
                // Certify at each accepted publication, before later consume.
                // Once replaced, even an identical later target cannot revive
                // the queued original origin or its intervening coordinates.
                for (basis in frame.targets) {
                    let reason = macTextPointerBeginBasisMismatch(context, basis, lookup: lookup)
                    if (reason.size > 0) { basis.revoke(reason) }
                    if (basis.revokedReason.size == 0) { let _ = basis.certify(context.scene().version) }
                }
                kept.add(frame)
            }
        }
        macTextPointerBeginFrames.clear()
        for (frame in kept) { macTextPointerBeginFrames.add(frame) }
        let (generation, coordinate) = internalRendererCoordinateLifetime(context.session())
        let targets = ArrayList<CjguiMacTextCaptureFacts>()
        for (node in context.scene().nodes()) {
            if (node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !node.style.pointerInteractive) { continue }
            if (let Some(facts) <- freezeMacTextCaptureTarget(context, node, 0u64, generation, coordinate, publication: true, publicationLookup: lookup)) {
                targets.add(facts)
            }
        }
        if (targets.size > 0 && macTextPointerBeginFrames.size < 67) {
            macTextPointerBeginPublication += 1u64
            let frame = CjguiMacTextPointerBeginFrame(macTextPointerBeginPublication, context.scene().version, targets)
            macTextPointerBeginFrames.add(frame)
            let status = internalRendererPublishPointerBeginSource(context.session(), generation,
                frame.publication, frame.scene)
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                macTextPointerBeginPublished = frame.publication
                presentedText.remember(frame)
            } else {
                for (basis in targets) { basis.revoke("begin_source_publication_failed") }
            }
        }
    }
    private func macTextPointerBeginBasisMismatch(context: CjguiWindowPointerContext, basis: CjguiMacTextCaptureFacts,
        lookup!: ?CjguiMacTextBeginLookup = None): String {
        let reason = macTextCaptureMismatch(context, basis, checkSourceChoice: false, publicationLookup: lookup)
        if (reason.size > 0) { return reason }
        let current = macTextBeginNodeForId(context.scene(), basis.node.nodeId, lookup)
        // No installed continuation exists before the first BEGIN. Every
        // accepted geometry in its retained history must match its origin.
        if (!CjguiComposableUiProjectionComparison.sameRect(current.bounds, basis.node.bounds) || !CjguiComposableUiProjectionComparison.sameRect(current.clip, basis.node.clip)) {
            return "begin_geometry_changed"
        }
        return ""
    }
    private func claimMacTextPointerBegin(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        origin: ?CjguiInternalRendererPointerBeginOrigin): ?CjguiMacTextCaptureFacts {
        macTextPointerBeginRejection = "missing_native_begin_receipt"
        let received = match (origin) { case Some(value) => value; case None => return None }
        macTextPointerBeginRejection = "native_begin_identity"
        if (received.gestureEpoch != event.bindingEpoch || received.nodeId != event.nodeId ||
            received.resourceId != event.resourceId || received.nodeKind != event.nodeKind ||
            received.sceneVersion != event.projectionVersion || !event.pointerGeometryAccepted) { return None }
        let (generation, coordinate) = consumedMacTextPointerCoordinate(context)
        if (generation != received.sessionGeneration || coordinate != received.coordinateEpoch) { return None }
        macTextPointerBeginRejection = "accepted_begin_frame_retired"
        for (frame in macTextPointerBeginFrames) {
            if (frame.publication != received.sourcePublication) { continue }
            for (basis in frame.targets) {
                if (basis.node.nodeId != Int64(received.nodeId)) { continue }
                macTextPointerBeginRejection = "original_binding_or_coordinate"
                if (basis.bindingEpoch != received.acceptedBindingEpoch ||
                    basis.nativeGeneration != generation || basis.coordinateGeneration != coordinate ||
                    event.pointerTranslateX != basis.geometry.translateX ||
                    event.pointerTranslateY != basis.geometry.translateY ||
                    !CjguiComposableUiEffectValidation.isFinite(event.pointerVisualX) ||
                    !CjguiComposableUiEffectValidation.isFinite(event.pointerVisualY)) {
                    macTextPointerBeginRejection = if (basis.bindingEpoch != received.acceptedBindingEpoch) {
                        "original_binding_epoch"
                    } else if (basis.nativeGeneration != generation) { "original_native_generation"
                    } else if (basis.coordinateGeneration != coordinate) { "original_coordinate_generation"
                    } else if (event.pointerTranslateX != basis.geometry.translateX) { "original_translate_x"
                    } else if (event.pointerTranslateY != basis.geometry.translateY) { "original_translate_y"
                    } else { "original_visual_point_nonfinite" }
                    context.recordLifecycle("pointer_begin_basis", macTextPointerBeginRejection, failure: true)
                    if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                        println("CJGUI_POINTER_BEGIN_BASIS_REFUSED reason=${macTextPointerBeginRejection} " +
                            "node=${basis.node.nodeId} gesture=${received.gestureEpoch} publication=${frame.publication} " +
                            "scene=${received.sceneVersion}:${context.scene().version} " +
                            "binding=${basis.bindingEpoch}:${received.acceptedBindingEpoch} " +
                            "generation=${basis.nativeGeneration}:${generation} coordinate=${basis.coordinateGeneration}:${coordinate} " +
                            "translate=${basis.geometry.translateX},${basis.geometry.translateY}:" +
                            "${event.pointerTranslateX},${event.pointerTranslateY}")
                    }
                    return None
                }
                let reason = macTextPointerBeginBasisMismatch(context, basis)
                macTextPointerBeginRejection = reason
                if (reason.size > 0) { return None }
                if (!basis.containsScene(Int64(received.sceneVersion)) || !basis.containsScene(context.scene().version)) {
                    macTextPointerBeginRejection = "accepted_begin_history_missing"; return None
                }
                if (macTextCaptureSerial == UInt64.Max) { return None }
                macTextCaptureSerial += 1u64
                let facts = CjguiMacTextCaptureFacts(macTextCaptureSerial, basis.node, basis.geometry,
                    basis.viewport, basis.ownerRevision, basis.bindingEpoch, received.gestureEpoch,
                    basis.nativeSession, basis.nativeGeneration, basis.coordinateGeneration,
                    basis.modalLayer, basis.clipOwners, basis.clipEpochs, frame.scene, scroll: basis.scroll)
                for (scene in basis.acceptedScenes) { if (!facts.certify(scene)) { return None } }
                if (let Some(value) <- basis.scroll) {
                    let _ = internalRendererAckDragEdgeViewport(context.session(), received.gestureEpoch,
                        value.binding, context.scene().version, 0u32)
                }
                macTextPointerBeginRejection = ""
                if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                    println("CJGUI_POINTER_BEGIN_ORIGIN phase=claimed node=${basis.node.nodeId} " +
                        "epoch=${received.gestureEpoch} original_scene=${frame.scene} accepted_scene=${context.scene().version} " +
                        "owner_revision=${basis.ownerRevision} binding=${basis.bindingEpoch} source_publication=${frame.publication}")
                }
                return Some(facts)
            }
        }
        return None
    }
    // Native admission precedes managed capture. Reject only its matching
    // epoch, so a delayed rejection cannot stop a successor gesture.
    private func rejectPointerBegin(context: CjguiWindowPointerContext, event: InternalRendererPumpResult): CjguiComposableUiDispatchResult {
        if (event.gestureEpoch != 0u64) {
            let _ = internalRendererCancelComposablePointerCaptureGestureKey(context.session(),
                event.gestureAppInstance, event.gestureComponentInstance, event.gestureSurfaceGeneration, event.gesturePointerId, event.gestureEpoch)
        } else if (event.bindingEpoch != 0u64) {
            let _ = internalRendererCancelComposablePointerCaptureEpoch(context.session(), event.bindingEpoch)
        }
        return context.controller.rejectUiEvent(Int64(event.eventKind), Int64(event.nodeId))
    }
    private func sameMacTextCaptureRuns(left: Array<CjguiComposableUiTextStyleRun>,
        right: Array<CjguiComposableUiTextStyleRun>): Bool {
        var leftIndex: Int64 = 0
        var rightIndex: Int64 = 0
        while (leftIndex < left.size || rightIndex < right.size) {
            while (leftIndex < left.size && left[leftIndex].isSelectionBackground()) { leftIndex += 1 }
            while (rightIndex < right.size && right[rightIndex].isSelectionBackground()) { rightIndex += 1 }
            if (leftIndex == left.size || rightIndex == right.size) {
                return leftIndex == left.size && rightIndex == right.size
            }
            let a = left[leftIndex]
            let b = right[rightIndex]
            // Exact accepted scalars, not rounded wire strings or a hash.
            if (a.start != b.start || a.end != b.end || a.fontSize != b.fontSize ||
                a.fontWeight != b.fontWeight || a.fontFamily != b.fontFamily ||
                a.red != b.red || a.green != b.green || a.blue != b.blue || a.alpha != b.alpha ||
                a.hasBackground != b.hasBackground || a.backgroundRed != b.backgroundRed ||
                a.backgroundGreen != b.backgroundGreen || a.backgroundBlue != b.backgroundBlue ||
                a.backgroundAlpha != b.backgroundAlpha || a.strikethrough != b.strikethrough) { return false }
            leftIndex += 1
            rightIndex += 1
        }
        return true
    }
    private func macTextCaptureRunMismatch(left: Array<CjguiComposableUiTextStyleRun>,
        right: Array<CjguiComposableUiTextStyleRun>): String {
        var leftIndex: Int64 = 0
        var rightIndex: Int64 = 0
        while (leftIndex < left.size || rightIndex < right.size) {
            while (leftIndex < left.size && left[leftIndex].isSelectionBackground()) { leftIndex += 1 }
            while (rightIndex < right.size && right[rightIndex].isSelectionBackground()) { rightIndex += 1 }
            if (leftIndex == left.size || rightIndex == right.size) {
                let leftRun = if (leftIndex < left.size) {
                    this.macTextCaptureRunScalars(left[leftIndex])
                } else {
                    "none"
                }
                let rightRun = if (rightIndex < right.size) {
                    this.macTextCaptureRunScalars(right[rightIndex])
                } else {
                    "none"
                }
                let leftSelectionBackground = leftIndex < left.size && left[leftIndex].isSelectionBackground()
                let rightSelectionBackground = rightIndex < right.size && right[rightIndex].isSelectionBackground()
                return "run_diff=length:left_index_${leftIndex}:right_index_${rightIndex}:" +
                    "left_selection_background_${leftSelectionBackground}:" +
                    "right_selection_background_${rightSelectionBackground}:" +
                    "counts_${left.size}_${right.size}:left_${leftRun}:right_${rightRun}"
            }
            let a = left[leftIndex]
            let b = right[rightIndex]
            var firstField = ""
            if (a.start != b.start) { firstField = "start:${a.start}:${b.start}" }
            else if (a.end != b.end) { firstField = "end:${a.end}:${b.end}" }
            else if (a.fontSize != b.fontSize) { firstField = "font_size:${a.fontSize}:${b.fontSize}" }
            else if (a.fontWeight != b.fontWeight) { firstField = "font_weight:${a.fontWeight}:${b.fontWeight}" }
            else if (a.fontFamily != b.fontFamily) { firstField = "font_family:${a.fontFamily}:${b.fontFamily}" }
            else if (a.red != b.red) { firstField = "red:${a.red}:${b.red}" }
            else if (a.green != b.green) { firstField = "green:${a.green}:${b.green}" }
            else if (a.blue != b.blue) { firstField = "blue:${a.blue}:${b.blue}" }
            else if (a.alpha != b.alpha) { firstField = "alpha:${a.alpha}:${b.alpha}" }
            else if (a.hasBackground != b.hasBackground) { firstField = "has_background:${a.hasBackground}:${b.hasBackground}" }
            else if (a.backgroundRed != b.backgroundRed) { firstField = "background_red:${a.backgroundRed}:${b.backgroundRed}" }
            else if (a.backgroundGreen != b.backgroundGreen) { firstField = "background_green:${a.backgroundGreen}:${b.backgroundGreen}" }
            else if (a.backgroundBlue != b.backgroundBlue) { firstField = "background_blue:${a.backgroundBlue}:${b.backgroundBlue}" }
            else if (a.backgroundAlpha != b.backgroundAlpha) { firstField = "background_alpha:${a.backgroundAlpha}:${b.backgroundAlpha}" }
            else if (a.strikethrough != b.strikethrough) { firstField = "strikethrough:${a.strikethrough}:${b.strikethrough}" }
            if (firstField != "") {
                return "run_diff=field_${firstField}:left_index_${leftIndex}:right_index_${rightIndex}:" +
                    "left_selection_background_${a.isSelectionBackground()}:" +
                    "right_selection_background_${b.isSelectionBackground()}:" +
                    "counts_${left.size}_${right.size}:left_${this.macTextCaptureRunScalars(a)}:" +
                    "right_${this.macTextCaptureRunScalars(b)}"
            }
            leftIndex += 1
            rightIndex += 1
        }
        return "run_diff=none_after_comparison"
    }
    private func macTextCaptureRunScalars(run: CjguiComposableUiTextStyleRun): String {
        return "start_${run.start}_end_${run.end}_font_${run.fontSize}_${run.fontWeight}_${run.fontFamily}" +
            "_foreground_${run.red}_${run.green}_${run.blue}_${run.alpha}_has_background_${run.hasBackground}" +
            "_background_${run.backgroundRed}_${run.backgroundGreen}_${run.backgroundBlue}_${run.backgroundAlpha}"
    }
    private func consumedMacTextPointerCoordinate(context: CjguiWindowPointerContext): (UInt64, UInt64) {
        return if (macTextTestCoordinateActive) { (macTextTestGeneration, macTextTestCoordinate) }
            else { internalRendererConsumedPointerCoordinateLifetime(context.session()) }
    }
    private func macTextCaptureAcceptedScrollY(context: CjguiWindowPointerContext, facts: CjguiMacTextCaptureFacts,
        current: CjguiComposableUiLayoutNode, lookup: ?CjguiMacTextBeginLookup): Bool {
        let frozen = match (facts.scroll) { case Some(value) => value; case None => return false }
        let container = match (macTextBeginSingleViewportAncestor(context.scene(), current, lookup)) {
            case Some(value) => value
            case None => return false
        }
        if (container.nodeId != frozen.binding.nodeId || container.resourceId != frozen.binding.resourceId ||
            !CjguiComposableUiProjectionComparison.sameRect(container.bounds, frozen.containerBounds)) { return false }
        for (bindingIndex in 0..context.scroll.acceptedScrollBindingCount()) {
            let record = context.scroll.acceptedBindingAt(bindingIndex)
            if (!record.sameBinding(frozen.binding) ||
                record.viewport.ownerWindowToken() != frozen.ownerWindow ||
                record.viewport.contentExtent() != frozen.contentExtent ||
                record.viewport.viewportExtent() != frozen.viewportExtent) { continue }
            let delta = record.viewport.acceptedOffset() - frozen.offset
            let old = facts.node.bounds
            let next = current.bounds
            var derivedClip = next.intersect(facts.viewport)
            for (clip in facts.node.clipConstraints()) { derivedClip = derivedClip.intersect(clip.rect) }
            return next.x == old.x && next.y == old.y - delta &&
                next.width == old.width && next.height == old.height &&
                CjguiComposableUiProjectionComparison.sameRect(current.clip, derivedClip)
        }
        return false
    }
    func macTextSourceChoiceIsCurrent(context: CjguiWindowPointerContext): Bool {
        let expected = match (macTextCaptureSourceChoice) { case Some(value) => value; case None => return true }
        let session = match (context.textSession()) { case Some(value) => value; case None => return false }
        let current = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
        return cjguiSameSourceChoice(expected, current)
    }
    private func applyCapturedTextPointerEvent(context: CjguiWindowPointerContext, event: CjguiComposableUiEvent,
        beginCapture!: ?CjguiMacTextCaptureFacts = None,
        nativeOrigin!: ?InternalRendererPumpResult = None,
        originFifo!: ?CjguiMacSliderPointerFifo = None, originCoordinate!: UInt64 = 0u64): CjguiComposableUiDispatchResult {
        let prior = macTextPointerSelectionDispatch
        macTextPointerSelectionDispatch = None
        var previousPresentation: ?CjguiWindowPresentedTextEvent = None
        var presentationSwapped = false
        var updateAccepted = false
        try {
        let capture = if (beginCapture.isSome()) { beginCapture } else { macTextCapture }
        let presentation: ?CjguiWindowPresentedTextEvent = if (capture.isSome()) {
            match (nativeOrigin) {
                case Some(original) => presentedText.read(context.session(), original)
                case None => None
            }
        } else { None }
        previousPresentation = presentedText.setDispatch(presentation)
        presentationSwapped = true
        if (let Some(facts) <- capture) {
            if (facts.revokedReason.size == 0 && macTextPointerDispatchSequence < UInt64.Max &&
                (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN || context.capture.isActive())) {
                if (let Some(session) <- context.textSession()) {
                    if (let Some(selected) <- session.sourceSelectionSnapshot()) {
                        macTextPointerDispatchSequence += 1u64
                        let fifo = originFifo ?? internalRendererConsumedPointerFifo(context.session())
                        let coordinate = if (originFifo.isSome()) { originCoordinate }
                            else { consumedMacTextPointerCoordinate(context)[1] }
                        var nativeIdentity: UInt64 = 0u64
                        if (let Some(original) <- nativeOrigin) {
                            nativeIdentity = internalRendererFreezePointerSelectionDispatch(context.session(),
                                fifo, coordinate, original, selected)
                        }
                        macTextPointerSelectionDispatch = Some(CjguiMacTextPointerSelectionDispatch(
                            facts, macTextPointerDispatchSequence, event.eventKind, selected,
                            originFifo: fifo, nativeIdentity: nativeIdentity))
                    }
                }
            }
        }
            let result = context.controller.applyUiEvent(event)
            updateAccepted = result.didApply
            if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) {
                this.finishOriginalPointerEndDispatch(context, macTextPointerSelectionDispatch, result.didApply)
            }
            return result
        } finally {
            try {
                if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) {
                    this.finishOriginalPointerUpdateDispatch(context, macTextPointerSelectionDispatch, updateAccepted)
                }
            } finally {
                if (presentationSwapped) { presentedText.setDispatch(previousPresentation) }
                macTextPointerSelectionDispatch = prior
            }
        }
    }
    private func finishOriginalPointerUpdateDispatch(context: CjguiWindowPointerContext,
        dispatch: ?CjguiMacTextPointerSelectionDispatch, accepted: Bool): Unit {
        let original = match (dispatch) { case Some(value) => value; case None => return }
        let identity = original.nativeIdentity
        if (identity == 0u64 || identity == macTextPointerCompletedDispatch) { return }
        if (accepted) {
            if (let Some(request) <- context.restore.pending()) {
                if (let Some(retained) <- request.pointerDispatch) {
                    if (retained.nativeIdentity == identity) { return }
                }
            }
        }
        let _ = internalRendererRefusePointerSelectionDispatch(context.session(), identity)
    }
    private func finishOriginalPointerEndDispatch(context: CjguiWindowPointerContext, dispatch: ?CjguiMacTextPointerSelectionDispatch,
        accepted: Bool): Unit {
        let original = match (dispatch) { case Some(value) => value; case None =>
            let _ = internalRendererRefusePointerSelectionDispatch(context.session(), 0u64); return }
        let identity = original.nativeIdentity
        if (identity != 0u64 && identity == macTextPointerCompletedDispatch) { return }
        if (accepted && identity != 0u64) {
            if (let Some(request) <- context.restore.pending()) {
                if (let Some(retained) <- request.pointerDispatch) {
                    if (retained.nativeIdentity == identity) { return }
                }
            }
            if (let Some(completed) <- context.installedSelection()) {
                let session = context.textSession().getOrThrow()
                if (let Some(selected) <- session.sourceSelectionSnapshot()) {
                    if (cjguiSameSourceChoice(selected, original.previousChoice) &&
                        cjguiSameSourceChoice(selected, completed.sourceSelection) &&
                        internalRendererCompletePointerSelectionDispatch(identity, completed, 2u8) ==
                            CJGUI_INTERNAL_RENDERER_OK) {
                        macTextPointerCompletedDispatch = identity
                        return
                    }
                }
            }
        }
        let _ = internalRendererRefusePointerSelectionDispatch(context.session(), identity)
    }
    func rememberMacTextPointerSelection(context: CjguiWindowPointerContext, basis: ?CjguiMacTextPointerSelectionDispatch,
        completed: CjguiInstalledSelectionCompletion): Unit {
        let origin = match (basis) { case Some(value) => value; case None =>
            this.traceMacTextContinuation(context, "remember_refused", "missing_dispatch", completed.transferId); return }
        let live = match (macTextCapture) { case Some(value) => value; case None =>
            this.traceMacTextContinuation(context, "remember_refused", "missing_capture", completed.transferId); return }
        let before = origin.previousChoice
        let chosen = completed.sourceSelection
        let installedCapture = origin.installedCapture ?? origin.capture
        if (live.serial != installedCapture.serial || live.gestureEpoch != origin.capture.gestureEpoch ||
            origin.sequence != macTextPointerDispatchSequence || !context.windowOpen() ||
            completed.windowSession != context.session() || completed.rendererSessionGeneration != live.nativeGeneration ||
            before.documentId != chosen.documentId || before.sessionEpoch != chosen.sessionEpoch ||
            before.viewGeneration != chosen.viewGeneration || before.version != chosen.version) {
            this.traceMacTextContinuation(context, "remember_refused", "dispatch_or_source_lifetime", completed.transferId); return
        }
        if (origin.eventKind != CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN || origin.reinstallationSource.isSome()) {
            let expected = match (macTextCaptureSourceChoice) { case Some(value) => value; case None =>
                this.traceMacTextContinuation(context, "remember_refused", "missing_previous_choice", completed.transferId); return }
            if (!context.capture.isActive() || !cjguiSameSourceChoice(before, expected) ||
                chosen.anchorByte != before.anchorByte) {
                this.traceMacTextContinuation(context, "remember_refused", "previous_choice_or_anchor", completed.transferId); return
            }
        }
        if (let Some(predecessor) <- origin.reinstallationSource) {
            let retained = match (macTextPointerContinuation) { case Some(value) => value; case None =>
                this.traceMacTextContinuation(context, "remember_refused", "reinstall_predecessor_retired", completed.transferId); return }
            if (retained.capture.serial != installedCapture.serial ||
                retained.completed.transferId != predecessor.transferId ||
                retained.completed.targetProxyGeneration != predecessor.targetProxyGeneration ||
                !cjguiSameSourceChoice(before, predecessor.sourceSelection) || chosen.focusByte != before.focusByte) {
                this.traceMacTextContinuation(context, "remember_refused", "reinstall_choice_or_receipt", completed.transferId); return
            }
        }
        macTextCaptureSourceChoice = Some(chosen)
        if (context.capture.isActive() || (origin.eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN &&
            origin.reinstallationSource.isNone())) {
            // Synchronous BEGIN completion precedes managed admission. Hold
            // this actual receipt provisionally; currentness still requires
            // the accepted BEGIN, and refusal clears the matching capture.
            let target = context.scene().nodeForId(completed.targetNodeId)
            macTextPointerContinuation = Some(CjguiMacTextPointerContinuation(origin, completed,
                context.ownerVersion(target)))
            this.traceMacTextContinuation(context, "remembered", "installed_receipt", completed.transferId)
        }
    }
    func traceMacTextContinuation(context: CjguiWindowPointerContext, phase: String, reason: String, transfer: UInt64): Unit {
        if (getVariable("CJGUI_TRACE_IME_PUMP") != Some("1")) { return }
        println("CJGUI_MAC_TEXT_CONTINUATION phase=${phase} reason=${reason} transfer=${transfer} " +
            "sequence=${macTextPointerDispatchSequence} scene=${context.scene().version}")
    }
    func macTextContinuationIsCurrent(context: CjguiWindowPointerContext, value: CjguiMacTextPointerContinuation): Bool {
        let live = match (macTextCapture) { case Some(result) => result; case None => return false }
        let expected = match (macTextCaptureSourceChoice) { case Some(result) => result; case None => return false }
        let (generation, coordinate) = internalRendererCoordinateLifetime(context.session())
        return context.capture.isActive() && context.windowOpen() && live.revokedReason.size == 0 &&
            live.serial == value.capture.serial && live.gestureEpoch == context.capture.gestureEpoch() &&
            value.dispatch.sequence == macTextPointerDispatchSequence && context.layerFocus.modalLayerId() == live.modalLayer &&
            generation == live.nativeGeneration && coordinate == live.coordinateGeneration &&
            cjguiSameSourceChoice(expected, value.completed.sourceSelection) && this.macTextSourceChoiceIsCurrent(context)
    }
    func freezeMacTextRestoreDispatch(context: CjguiWindowPointerContext, ticket: CjguiAcceptedSelectionTicket,
        selected: ?CjguiSourceSelectionSnapshot, anchor: Int64, focus: Int64,
        sourceCoordinatesAreBytes: Bool): ?CjguiMacTextPointerSelectionDispatch {
        if (macTextPointerSelectionDispatch.isSome()) { return macTextPointerSelectionDispatch }
        // Resolve this request's mirror coordinates at admission, under the
        // same current semantic ticket. Retain the actual predecessor receipt;
        // completion must never reconstruct its input origin from a later mirror.
        let endpoints = if (sourceCoordinatesAreBytes) { Some((anchor, focus)) } else {
            let session = match (context.textSession()) { case Some(result) => result; case None => return None }
            if (!session.selectionTicketMatches(ticket.semantic)) { return None }
            session.sourceBytesForSelection16(anchor, focus)
        }
        let (sourceAnchor, sourceFocus) = match (endpoints) {
            case Some(result) => result; case None => return None
        }
        let value = match (macTextPointerContinuation) { case Some(result) => result; case None => return None }
        let choice = match (selected) { case Some(result) => result; case None => return None }
        let predecessor = value.completed
        if (!this.macTextContinuationIsCurrent(context, value) ||
            !cjguiSameSourceChoice(choice, predecessor.sourceSelection) ||
            sourceAnchor != choice.anchorByte || sourceFocus != choice.focusByte ||
            ticket.semantic.selectionRevision != predecessor.semantic.selectionRevision ||
            ticket.semantic.contentVersion != predecessor.semantic.contentVersion ||
            ticket.semantic.sourceVersion != predecessor.semantic.sourceVersion) { return None }
        // The physical input sequence and capture stay unchanged. Only the
        // same directed choice can derive another actual installation.
        return Some(CjguiMacTextPointerSelectionDispatch(value.dispatch.capture, value.dispatch.sequence,
            value.dispatch.eventKind, choice, originFifo: value.dispatch.originFifo,
            nativeIdentity: value.dispatch.nativeIdentity, reinstallationSource: Some(predecessor),
            installedCapture: Some(value.capture)))
    }
    func macTextRestoreSourceReceiptMatches(context: CjguiWindowPointerContext, candidate: CjguiInternalSelectionTransferCandidate,
        sourceBody: String): Bool {
        let origin = match (macTextPointerSelectionDispatch) { case Some(value) => value; case None => return true }
        let predecessor = match (origin.reinstallationSource) { case Some(value) => value; case None => return true }
        let retained = match (macTextPointerContinuation) { case Some(value) => value; case None => return false }
        let current = this.macTextContinuationIsCurrent(context, retained)
        let matches = current && origin.sequence == retained.dispatch.sequence &&
            retained.completed.transferId == predecessor.transferId &&
            cjguiSameSourceChoice(origin.previousChoice, predecessor.sourceSelection) &&
            candidate.sourceRendererSessionGeneration == predecessor.rendererSessionGeneration &&
            candidate.sourceWindowInstanceToken == predecessor.windowInstanceToken &&
            // Native installs B with nonce=transferId. Actual A capture keeps
            // that nonce only when its installed basis still matches the
            // proxy, body and native lifetime. A same-source redraw may give
            // this node a new projection payload; it cannot mint this nonce.
            candidate.sourceInstalledNonce == predecessor.transferId &&
            candidate.sourceBindingEpoch == predecessor.targetBindingEpoch &&
            candidate.sourceOwnerVersion == predecessor.sourceSelection.version &&
            candidate.sourceProxyGeneration == predecessor.targetProxyGeneration &&
            candidate.sourceSelectionRevision == predecessor.targetSelectionRevision &&
            candidate.sourceNodeId == UInt64(predecessor.targetNodeId) &&
            candidate.sourceResourceId == predecessor.targetResourceId &&
            candidate.sourceNodeKind == UInt32(predecessor.targetNodeKind) &&
            candidate.sourceSelectionStart16 == UInt32(predecessor.targetSelectionStart16) &&
            candidate.sourceSelectionEnd16 == UInt32(predecessor.targetSelectionEnd16) &&
            sourceBody == predecessor.targetBody
        if (!matches && getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
            println("CJGUI_MAC_TEXT_RESTORE_SOURCE transfer=${predecessor.transferId} current=${current} " +
                "sequence=${origin.sequence}:${retained.dispatch.sequence} " +
                "generation=${candidate.sourceRendererSessionGeneration}:${predecessor.rendererSessionGeneration} " +
                "window=${candidate.sourceWindowInstanceToken}:${predecessor.windowInstanceToken} " +
                "nonce=${candidate.sourceInstalledNonce}:${predecessor.transferId} " +
                "binding=${candidate.sourceBindingEpoch}:${predecessor.targetBindingEpoch} " +
                "version=${candidate.sourceOwnerVersion}:${predecessor.sourceSelection.version} " +
                "proxy=${candidate.sourceProxyGeneration}:${predecessor.targetProxyGeneration} " +
                "selection=${candidate.sourceSelectionRevision}:${predecessor.targetSelectionRevision} " +
                "node=${candidate.sourceNodeId}:${predecessor.targetNodeId} " +
                "resource=${candidate.sourceResourceId}:${predecessor.targetResourceId} " +
                "kind=${candidate.sourceNodeKind}:${predecessor.targetNodeKind} " +
                "projection=${candidate.sourceProjectionVersion}:${predecessor.targetProjectionVersion} " +
                "range=${candidate.sourceSelectionStart16}:${candidate.sourceSelectionEnd16}:" +
                    "${predecessor.targetSelectionStart16}:${predecessor.targetSelectionEnd16} " +
                "body_equal=${sourceBody == predecessor.targetBody}")
        }
        return matches
    }
    func discardMacTextCaptureContinuation(context: CjguiWindowPointerContext): Unit {
        if (let Some(value) <- macTextPointerContinuation) {
            if (value.offeredScene >= 0 && context.windowOpen()) {
                internalRendererDiscardTextCaptureContinuation(context.session(),
                    value.capture.gestureEpoch, value.offeredScene)
            }
            value.offeredScene = -1
        }
    }
    func offerMacTextCaptureContinuation(context: CjguiWindowPointerContext, scene: CjguiComposableUiScene): Unit {
        let value = match (macTextPointerContinuation) { case Some(result) => result; case None => return }
        if (!this.macTextContinuationIsCurrent(context, value)) {
            this.traceMacTextContinuation(context, "offer_refused", "source_choice_or_lifetime", value.completed.transferId)
            this.discardMacTextCaptureContinuation(context); return
        }
        let capture = value.capture
        let selected = value.completed
        let oldTarget = context.scene().nodeForId(selected.targetNodeId)
        let nextTarget = scene.nodeForId(selected.targetNodeId)
        let scroll = match (capture.scroll) { case Some(result) => result; case None => return }
        var hasOriginHandoff = false
        for (bindingIndex in 0..context.scroll.acceptedScrollBindingCount()) {
            let record = context.scroll.acceptedBindingAt(bindingIndex)
            if (record.sameBinding(scroll.binding) && record.viewport.ownerWindowToken() == scroll.ownerWindow &&
                record.viewport.pendingOriginAnchor().isSome()) { hasOriginHandoff = true; break }
        }
        // Reusing a node id says nothing about its materialized coordinate
        // origin. An explicit same-source handoff follows the same receipt
        // path as an origin node which has actually left the local window.
        if (scene.nodeForId(capture.node.nodeId).nodeId >= 0 && !hasOriginHandoff) { return }
        let container = scene.nodeForId(scroll.binding.nodeId)
        // Keep the original short-circuit order, including the single owner
        // revision observation. A bounded first-failure record names the
        // actual rejected field without replacing any source/receipt gate.
        var focusMismatch = ""
        if (oldTarget.nodeId < 0) { focusMismatch = "old_focus_absent" }
        else if (nextTarget.nodeId < 0) { focusMismatch = "new_focus_absent" }
        else if (oldTarget.resourceId != selected.targetResourceId) { focusMismatch = "receipt_focus_resource" }
        else if (oldTarget.value != selected.targetBody) { focusMismatch = "receipt_focus_body" }
        else if (nextTarget.nodeKind != CJGUI_COMPOSABLE_UI_TEXT) { focusMismatch = "new_focus_kind" }
        else if (nextTarget.resourceId != oldTarget.resourceId) { focusMismatch = "focus_resource" }
        else if (nextTarget.identityKey != oldTarget.identityKey) { focusMismatch = "focus_identity_key" }
        else if (nextTarget.semanticIncarnation != oldTarget.semanticIncarnation) { focusMismatch = "focus_semantic_incarnation" }
        else if (nextTarget.semanticKey != oldTarget.semanticKey) { focusMismatch = "focus_semantic_key" }
        else if (nextTarget.fieldId != oldTarget.fieldId) { focusMismatch = "focus_field" }
        else if (nextTarget.value != oldTarget.value) { focusMismatch = "focus_body" }
        else if (!cjguiWindowPointerCapturable(nextTarget)) { focusMismatch = "focus_not_capturable" }
        else if (!CjguiComposableUiProjectionComparison.sameStyle(nextTarget.style, oldTarget.style)) { focusMismatch = "focus_style" }
        else if (!sameMacTextCaptureRuns(nextTarget.textStyleRuns, oldTarget.textStyleRuns)) { focusMismatch = "focus_text_runs" }
        else {
            let revision = context.ownerVersion(oldTarget)
            if (revision != value.targetRevision) {
                focusMismatch = "focus_owner_revision_${revision}_${value.targetRevision}"
            } else if (container.nodeId < 0) { focusMismatch = "viewport_absent" }
            else if (!CjguiComposableUiProjectionComparison.sameRect(container.bounds, scroll.containerBounds)) { focusMismatch = "viewport_bounds" }
            else if (!CjguiComposableUiProjectionComparison.sameRect(scene.viewport, capture.viewport)) { focusMismatch = "window_viewport" }
        }
        if (focusMismatch.size > 0) {
            this.traceMacTextContinuation(context, "offer_refused", focusMismatch, selected.transferId)
            var textRunMismatch = ""
            if (focusMismatch == "focus_text_runs" && context.captureTraceEnabled() &&
                !context.captureTraceLatched()) {
                textRunMismatch = ":${this.macTextCaptureRunMismatch(nextTarget.textStyleRuns, oldTarget.textStyleRuns)}"
            }
            context.recordLifecycle("capture_handoff", "${focusMismatch}${textRunMismatch}:transfer_${selected.transferId}:" +
                "target_${selected.targetNodeId}:scenes_${context.scene().version}_${scene.version}", failure: true)
            return
        }
        for (bindingIndex in 0..context.scroll.acceptedScrollBindingCount()) {
            let record = context.scroll.acceptedBindingAt(bindingIndex)
            if (!record.sameBinding(scroll.binding) || record.viewport.ownerWindowToken() != scroll.ownerWindow) { continue }
            this.discardMacTextCaptureContinuation(context)
            let offered = internalRendererOfferTextCaptureContinuation(context.session(), capture, selected, record, oldTarget,
                context.scene().version, scene.version)
            this.traceMacTextContinuation(context, "native_offer", "status_${offered}", selected.transferId)
            if (offered != CJGUI_INTERNAL_RENDERER_OK) {
                context.recordLifecycle("capture_native_offer",
                    "status_${offered}:transfer_${selected.transferId}:" +
                    "target_${selected.targetNodeId}:scenes_${context.scene().version}_${scene.version}", failure: true)
            }
            if (offered == CJGUI_INTERNAL_RENDERER_OK) {
                value.offeredScene = scene.version
                traceMacTextCapture(context, "continuation_offer", capture, eventScene: scene.version)
            }
            return
        }
    }
    private func completeMacTextCaptureContinuation(context: CjguiWindowPointerContext): Unit {
        let value = match (macTextPointerContinuation) { case Some(result) => result; case None => return }
        if (value.offeredScene != context.scene().version) { return }
        if (!this.macTextContinuationIsCurrent(context, value)) {
            this.traceMacTextContinuation(context, "complete_refused", "source_choice_or_lifetime", value.completed.transferId)
            context.recordLifecycle("capture_complete", "source_choice_or_lifetime", failure: true)
            this.discardMacTextCaptureContinuation(context); return
        }
        let original = value.capture
        let target = context.scene().nodeForId(value.completed.targetNodeId)
        if (target.nodeId < 0 || target.value != value.completed.targetBody ||
            context.ownerVersion(target) != value.targetRevision) {
            this.traceMacTextContinuation(context, "complete_refused", "accepted_target_basis", value.completed.transferId)
            context.recordLifecycle("capture_complete", "accepted_target_basis", failure: true)
            this.discardMacTextCaptureContinuation(context); return
        }
        let successor = match (freezeMacTextCaptureTarget(context, target, original.gestureEpoch,
            original.nativeGeneration, original.coordinateGeneration)) {
            case Some(result) => result; case None =>
                this.traceMacTextContinuation(context, "complete_refused", "successor_capture_freeze", value.completed.transferId)
                context.recordLifecycle("capture_complete", "successor_capture_freeze", failure: true)
                this.discardMacTextCaptureContinuation(context); return
        }
        let completedStatus = internalRendererCompleteTextCaptureContinuation(context.session(), value)
        if (completedStatus != CJGUI_INTERNAL_RENDERER_OK) {
            this.traceMacTextContinuation(context, "complete_refused", "native_status_${completedStatus}", value.completed.transferId)
            context.recordLifecycle("capture_complete", "native_status_${completedStatus}", failure: true)
            this.discardMacTextCaptureContinuation(context); return
        }
        // The new segment describes a real accepted node. The old segment and
        // its queued coordinates are immutable and cannot acquire this lease.
        original.revoke("continued_to_accepted_focus")
        macTextCapture = Some(successor)
        context.capture.adoptContinuation(target, successor.ownerRevision, successor.bindingEpoch)
        value.offeredScene = -1
        // Retain the immutable completion and physical dispatch, with only
        // the lease which native actually completed. A following same-choice
        // restore can freeze this predecessor before any new MOVE arrives.
        macTextPointerContinuation = Some(CjguiMacTextPointerContinuation(value.dispatch, value.completed,
            value.targetRevision, acceptedCapture: Some(successor)))
        traceMacTextCapture(context, "continuation_installed", successor, eventScene: context.scene().version)
    }
    func macTextCaptureMismatch(context: CjguiWindowPointerContext, facts: CjguiMacTextCaptureFacts, compareContent!: Bool = true,
        checkSourceChoice!: Bool = true, publicationLookup!: ?CjguiMacTextBeginLookup = None): String {
        if (facts.revokedReason.size > 0) { return facts.revokedReason }
        if (checkSourceChoice && !this.macTextSourceChoiceIsCurrent(context)) { return "source_selection_superseded" }
        if (!context.windowOpen() || context.session() != facts.nativeSession) { return "window_lifetime" }
        let (generation, coordinate) = internalRendererCoordinateLifetime(context.session())
        if (generation == 0u64 || generation != facts.nativeGeneration ||
            coordinate == 0u64 || coordinate != facts.coordinateGeneration) { return "coordinate_lifetime" }
        let current = macTextBeginNodeForId(context.scene(), facts.node.nodeId, publicationLookup)
        let old = facts.node
        if (context.ownerVersion(current) != facts.ownerRevision) { return "owner_or_source_binding" }
        if (context.layerFocus.modalLayerId() != facts.modalLayer) { return "modal_binding" }
        if (current.nodeId != old.nodeId || current.nodeKind != old.nodeKind ||
            current.resourceId != old.resourceId || current.identityKey != old.identityKey ||
            current.semanticId != old.semanticId || current.semanticIncarnation != old.semanticIncarnation ||
            current.actionName != old.actionName || current.fieldId != old.fieldId ||
            current.operationActionName != old.operationActionName || current.operationResourceId != old.operationResourceId ||
            current.semanticKey != old.semanticKey || current.semanticParentKey != old.semanticParentKey ||
            current.semanticRole != old.semanticRole || current.inputScopeId != old.inputScopeId ||
            current.layerId != old.layerId || current.layerKind != old.layerKind ||
            current.isEnabled != old.isEnabled ||
            (current.nodeKind != CJGUI_COMPOSABLE_UI_TEXT && current.isReadOnly != old.isReadOnly) ||
            !cjguiWindowPointerCapturable(current) || context.bindingEpoch(current) != facts.bindingEpoch) {
            return "target_binding"
        }
        if (cjguiSelectionBackgroundRunsRejection(current.value, current.textStyleRuns).isSome()) {
            return "selection_background_invalid"
        }
        if ((compareContent && current.value != old.value) || !CjguiComposableUiProjectionComparison.sameStyle(current.style, facts.style) ||
            !CjguiComposableUiProjectionComparison.sameStyle(current.declaredStyle, facts.declaredStyle) ||
            !sameMacTextCaptureRuns(facts.runs, current.textStyleRuns)) {
            if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                // "text_or_style" is a conjunction; the held drag needs to know which term
                // fired before any fix is attempted, so name it instead of guessing.
                println("CJGUI_MAC_TEXT_CONTENT_DIFF node=${current.nodeId} " +
                    "value_same=${current.value == old.value} style_same=${CjguiComposableUiProjectionComparison.sameStyle(current.style, facts.style)} " +
                    "declared_same=${CjguiComposableUiProjectionComparison.sameStyle(current.declaredStyle, facts.declaredStyle)} " +
                    "runs_same=${sameMacTextCaptureRuns(facts.runs, current.textStyleRuns)} " +
                    "run_sizes=${facts.runs.size}:${current.textStyleRuns.size} " +
                    "value_sizes=${old.value.size}:${current.value.size}")
            }
            return "text_or_style"
        }
        if (!CjguiComposableUiProjectionComparison.sameRect(context.scene().viewport, facts.viewport) ||
            (if (facts.scroll.isSome()) { !macTextCaptureAcceptedScrollY(context, facts, current, publicationLookup) }
             else { !CjguiComposableUiProjectionComparison.sameRect(current.bounds, old.bounds) || !CjguiComposableUiProjectionComparison.sameRect(current.clip, old.clip) })) {
            if (getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")) {
                let scrollIdentity = if (let Some(value) <- facts.scroll) { value.binding.viewportIdentity } else { -1 }
                let originalOffset = if (let Some(value) <- facts.scroll) { value.offset } else { -1 }
                let acceptedOffset = if (let Some(value) <- facts.scroll) { value.binding.viewport.acceptedOffset() } else { -1 }
                println("CJGUI_MAC_TEXT_SCROLL_REJECT node=${current.nodeId} scroll=${scrollIdentity} " +
                    "offset=${originalOffset}:${acceptedOffset} ancestors=${cjguiWindowViewportAncestorsInScene(context.scene(), current).size} " +
                    "old=${old.bounds.x}:${old.bounds.y}:${old.bounds.width}:${old.bounds.height} " +
                    "next=${current.bounds.x}:${current.bounds.y}:${current.bounds.width}:${current.bounds.height} " +
                    "old_clip=${old.clip.x}:${old.clip.y}:${old.clip.width}:${old.clip.height} " +
                    "next_clip=${current.clip.x}:${current.clip.y}:${current.clip.width}:${current.clip.height}")
            }
            return "layout_bounds"
        }
        let geometry = match (macTextBeginGeometryForId(context.scene(), current.nodeId, publicationLookup)) {
            case Some(value) => value
            case None => return "missing_geometry"
        }
        if (geometry.translateX != facts.geometry.translateX ||
            geometry.translateY != facts.geometry.translateY) { return "fractional_translation" }
        let clips = current.clipConstraints()
        let originalClips = old.clipConstraints()
        if (clips.size != originalClips.size || clips.size != facts.clipOwners.size ||
            clips.size != geometry.clipCount() || clips.size != facts.geometry.clipCount()) { return "clip_count" }
        var index: Int64 = 0
        while (index < clips.size) {
            let a = clips[index]
            let b = originalClips[index]
            if (a.ownerIdentity != b.ownerIdentity || a.cornerRadius != b.cornerRadius ||
                !CjguiComposableUiProjectionComparison.sameRect(a.rect, b.rect) || geometry.clipTranslateX(index) != facts.geometry.clipTranslateX(index) ||
                geometry.clipTranslateY(index) != facts.geometry.clipTranslateY(index)) {
                return "clip_binding_or_geometry"
            }
            if (a.ownerIdentity.size == 0) {
                if (index != 0 || a.cornerRadius != 0 || !CjguiComposableUiProjectionComparison.sameRect(a.rect, facts.viewport) ||
                    facts.clipOwners[index].nodeId >= 0 || facts.clipEpochs[index] != 0u64) {
                    return "anonymous_clip"
                }
                index += 1
                continue
            }
            let owner = macTextBeginNodeForId(context.scene(), facts.clipOwners[index].nodeId, publicationLookup)
            if (owner.identityKey != facts.clipOwners[index].identityKey ||
                owner.semanticIncarnation != facts.clipOwners[index].semanticIncarnation ||
                context.bindingEpoch(owner) != facts.clipEpochs[index]) { return "clip_binding_or_geometry" }
            index += 1
        }
        return ""
    }
    private func certifyMacTextCaptureAfterProjection(context: CjguiWindowPointerContext): Unit {
        if (let Some(facts) <- macTextCapture) {
            let reason = macTextCaptureMismatch(context, facts)
            if (reason.size > 0) { facts.revoke(reason) }
            if (facts.revokedReason.size == 0) { let _ = facts.certify(context.scene().version) }
            traceMacTextCapture(context, "accepted", facts)
            if (facts.revokedReason.size == 0) {
                if (let Some(scroll) <- facts.scroll) {
                    for (bindingIndex in 0..context.scroll.acceptedScrollBindingCount()) {
                        let record = context.scroll.acceptedBindingAt(bindingIndex)
                        if (record.sameBinding(scroll.binding)) {
                            let _ = internalRendererAckDragEdgeViewport(context.session(), facts.gestureEpoch,
                                record, context.scene().version, 2u32)
                            break
                        }
                    }
                }
            }
            if (facts.revokedReason.size > 0 && context.capture.isActive()) {
                let cancellation = cancelPointerCapture(context)
                if (cancellation.didApply && context.windowOpen()) { context.requestRefresh() }
            }
        }
    }
    private func legacyMacTextCaptureAllowsVersion(context: CjguiWindowPointerContext, event: InternalRendererPumpResult): Bool {
        if (!context.capture.isActive() || event.gestureEpoch != 0u64) { return false }
        if (let Some(facts) <- macTextCapture) {
            let reason = macTextCaptureMismatch(context, facts)
            if (reason.size > 0) { facts.revoke(reason) }
            let (originGeneration, originCoordinate) = consumedMacTextPointerCoordinate(context)
            if (originGeneration != facts.nativeGeneration || originCoordinate != facts.coordinateGeneration) {
                facts.revoke("queued_coordinate_lifetime")
            }
            let admitted = facts.revokedReason.size == 0 && event.bindingEpoch == facts.gestureEpoch &&
                event.bindingEpoch == context.capture.gestureEpoch() && event.nodeId == UInt64(facts.node.nodeId) &&
                event.resourceId == facts.node.resourceId && Int64(event.nodeKind) == facts.node.nodeKind &&
                event.pointerGeometryAccepted && event.pointerTranslateX == facts.geometry.translateX &&
                event.pointerTranslateY == facts.geometry.translateY &&
                CjguiComposableUiEffectValidation.isFinite(event.pointerVisualX) &&
                CjguiComposableUiEffectValidation.isFinite(event.pointerVisualY) &&
                facts.containsScene(Int64(event.projectionVersion)) &&
                facts.containsScene(context.scene().version)
            traceMacTextCapture(context, if (admitted) { "admit" } else { "refuse" }, facts,
                eventScene: Int64(event.projectionVersion))
            return admitted
        }
        return false
    }
    private func consumedMacSliderFifo(context: CjguiWindowPointerContext): CjguiMacSliderPointerFifo {
        return match (macSliderTestFifo) {
            case Some(value) => value
            case None => internalRendererConsumedPointerFifo(context.session())
        }
    }
    private func currentSliderMapping(context: CjguiWindowPointerContext, node: CjguiComposableUiLayoutNode): ?CjguiComposableUiSliderCaptureMapping {
        if (let Some(provider) <- (context.controller as CjguiComposableUiSliderCaptureProvider)) {
            return provider.sliderCaptureMapping(node)
        }
        return None
    }
    private func isMacSliderCaptureTarget(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        node: CjguiComposableUiLayoutNode): Bool {
        return (event.gestureEpoch == 0u64 || internalRendererSupportsSliderPointerCapture()) &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_SLIDER &&
            (context.controller as CjguiComposableUiPointerCaptureVersionProvider).isSome() &&
            (context.controller as CjguiComposableUiSliderCaptureProvider).isSome()
    }
    private func freezeMacSliderCapture(context: CjguiWindowPointerContext, event: InternalRendererPumpResult, node: CjguiComposableUiLayoutNode): ?CjguiMacSliderCaptureFacts {
        let base = match (freezeMacTextCapture(context, event, node)) {
            case Some(value) => value
            case None => return None
        }
        let fifo = consumedMacSliderFifo(context)
        if (!fifo.follows(0u64, base.nativeGeneration, event.bindingEpoch, event.eventKind) || fifo.last != 1u64) {
            traceSliderBeginRefusal(context, node, "consumed_fifo",
                "generation=${base.nativeGeneration} gesture=${event.bindingEpoch} phase=${event.eventKind} " +
                    "follows=${fifo.follows(0u64, base.nativeGeneration, event.bindingEpoch, event.eventKind)} last=${fifo.last}")
            return None
        }
        let mapping = match (currentSliderMapping(context, node)) {
            case Some(value) => value
            case None =>
                traceSliderBeginRefusal(context, node, "provider_mapping_missing", "gesture=${event.bindingEpoch}")
                return None
        }
        if (!mapping.valid(node) || node.value != mapping.value.toString()) {
            traceSliderBeginRefusal(context, node, if (!mapping.valid(node)) {
                "mapping_invalid"
            } else {
                "mapping_value"
            }, "revision=${mapping.revision} value=${mapping.value} bytes=${node.value.size} node_value=${node.value}")
            return None
        }
        let position = if (mapping.isVertical) {
            event.pointerVisualY - base.geometry.translateY
        } else {
            event.pointerVisualX - base.geometry.translateX
        }
        return Some(CjguiMacSliderCaptureFacts(base, mapping, position))
    }
    private func macSliderCaptureMismatch(context: CjguiWindowPointerContext, facts: CjguiMacSliderCaptureFacts): String {
        let reason = macTextCaptureMismatch(context, facts.base, compareContent: false)
        if (reason.size > 0) { return reason }
        let node = context.scene().nodeForId(facts.base.node.nodeId)
        if (node.pointerControlMinimum != facts.minimum || node.pointerControlMaximum != facts.maximum ||
            node.pointerControlStep != facts.step || node.pointerControlAxis != facts.axis ||
            node.pointerControlHandleThickness != facts.handle || node.pointerControlRole != facts.role) {
            return "slider_transfer_declaration"
        }
        let mapping = match (currentSliderMapping(context, node)) {
            case Some(value) => value
            case None => return "slider_mapping_missing"
        }
        if (!mapping.valid(node) || !facts.mapping.sameTransfer(mapping)) { return "slider_mapping_changed" }
        return ""
    }
    private func traceMacSliderCapture(context: CjguiWindowPointerContext, phase: String, facts: CjguiMacSliderCaptureFacts,
        eventScene!: Int64 = -1): Unit {
        if ((getVariable("CJGUI_TRACE_IME_PUMP") ?? "") != "1") { return }
        println("CJGUI_MAC_SLIDER_CAPTURE phase=${phase} serial=${facts.base.serial} " +
            "node=${facts.base.node.nodeId} resource=${facts.base.node.resourceId} " +
            "gesture=${facts.base.gestureEpoch} owner=${facts.base.ownerRevision} mapping=${facts.mapping.revision} " +
            "event_scene=${eventScene} origin_scene=${facts.base.acceptedScenes[0]} " +
            "certified_scene=${facts.base.acceptedScenes[facts.base.acceptedScenes.size - 1]} " +
            "accepted_scene=${context.scene().version} fifo=${facts.fifoCursor} output=${facts.outputGeneration} " +
            "reason=${facts.base.revokedReason}")
    }
    func certifyMacSliderCaptureAfterProjection(context: CjguiWindowPointerContext): Unit {
        if (let Some(facts) <- macSliderCapture) {
            var reason = macSliderCaptureMismatch(context, facts)
            if (reason.size == 0) {
                let node = context.scene().nodeForId(facts.base.node.nodeId)
                let mapping = currentSliderMapping(context, node).getOrThrow()
                if (node.value != mapping.value.toString() ||
                    !facts.latestReceiptMatches(mapping.outputReceipt, mapping.value)) {
                    reason = "slider_output_provenance"
                }
            }
            if (reason.size > 0) { facts.base.revoke(reason) }
            if (facts.base.revokedReason.size == 0) { let _ = facts.base.certify(context.scene().version) }
            traceMacSliderCapture(context, "accepted", facts)
            if (facts.base.revokedReason.size > 0 && context.capture.isActive()) {
                let cancellation = cancelPointerCapture(context)
                if (cancellation.didApply && context.windowOpen()) { context.requestRefresh() }
            }
        }
    }
    private func legacyMacSliderCaptureAllowsVersion(context: CjguiWindowPointerContext, event: InternalRendererPumpResult): Bool {
        if (!context.capture.isActive() || event.gestureEpoch != 0u64) { return false }
        if (let Some(facts) <- macSliderCapture) {
            let reason = macSliderCaptureMismatch(context, facts)
            if (reason.size > 0) { facts.base.revoke(reason) }
            let (generation, coordinate) = consumedMacTextPointerCoordinate(context)
            let fifo = consumedMacSliderFifo(context)
            if (generation != facts.base.nativeGeneration || coordinate != facts.base.coordinateGeneration ||
                !fifo.follows(facts.fifoCursor, facts.base.nativeGeneration, facts.base.gestureEpoch, event.eventKind)) {
                facts.base.revoke("slider_input_origin_or_fifo")
            }
            let admitted = facts.base.revokedReason.size == 0 && event.bindingEpoch == facts.base.gestureEpoch &&
                event.nodeId == UInt64(facts.base.node.nodeId) && event.resourceId == facts.base.node.resourceId &&
                Int64(event.nodeKind) == facts.base.node.nodeKind && event.pointerGeometryAccepted &&
                event.pointerTranslateX == facts.base.geometry.translateX &&
                event.pointerTranslateY == facts.base.geometry.translateY &&
                CjguiComposableUiEffectValidation.isFinite(event.pointerVisualX) &&
                CjguiComposableUiEffectValidation.isFinite(event.pointerVisualY) &&
                facts.base.containsScene(Int64(event.projectionVersion)) &&
                facts.base.containsScene(context.scene().version)
            traceMacSliderCapture(context, if (admitted) { "admit" } else { "refuse" }, facts,
                eventScene: Int64(event.projectionVersion))
            return admitted
        }
        return false
    }
    private func sliderIntentFor(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        facts: CjguiMacSliderCaptureFacts): ?CjguiComposableUiSliderCaptureIntent {
        if (facts.operationSerial == UInt64.Max || facts.base.revokedReason.size > 0) { return None }
        facts.operationSerial += 1u64
        let position = if (facts.mapping.isVertical) {
            event.pointerVisualY - facts.base.geometry.translateY
        } else { event.pointerVisualX - facts.base.geometry.translateX }
        return Some(CjguiComposableUiSliderCaptureIntent(position, facts, facts.operationSerial,
            { =>
                let currentSerial = match (macSliderCapture) { case Some(value) => value.base.serial case None => 0u64 }
                return currentSerial == facts.base.serial && context.windowOpen() && macSliderCaptureMismatch(context, facts).size == 0
            },
            { =>
                let node = context.scene().nodeForId(facts.base.node.nodeId)
                return match (currentSliderMapping(context, node)) {
                    case Some(mapping) => if (mapping.valid(node)) { mapping.readOutputValue() } else { None }
                    case None => None
                }
            }))
    }
    private func cancelPointerCapture(context: CjguiWindowPointerContext, notifyNative!: Bool = true): CjguiComposableUiDispatchResult {
        if (!context.capture.isActive() || context.capture.target().nodeId < 0) {
            clearPointerCapture(context)
            return CjguiComposableUiDispatchResult(false)
        }
        let target = context.capture.target()
        let notifyOwner = match (macSliderCapture) {
            case Some(facts) => context.ownerVersion(context.scene().nodeForId(target.nodeId)) == facts.base.ownerRevision
            case None => this.macTextSourceChoiceIsCurrent(context)
        }
        let x = context.capture.x()
        let y = context.capture.y()
        let visualX = context.capture.visualX()
        let visualY = context.capture.visualY()
        let translateX = context.capture.translateX()
        let translateY = context.capture.translateY()
        let precise = context.capture.hasPreciseGeometry()
        // Clear first: a context.controller callback may request a refresh, close the
        // window, or reject the phase. None of those paths may leave the old
        // target able to receive a later move/up.
        if (notifyNative) {
            context.capture.cancelNative(context.session())
        }
        clearPointerCapture(context)
        if (!notifyOwner) { return CjguiComposableUiDispatchResult(false) }
        return context.controller.applyUiEvent(
            CjguiComposableUiEvent(
                target,
                CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL,
                "",
                0,
                0,
                context.scene().version,
                pointerX: x,
                pointerY: y,
                pointerVisualX: visualX,
                pointerVisualY: visualY,
                pointerTranslateX: translateX,
                pointerTranslateY: translateY,
                pointerGeometryAccepted: precise
            )
        )
    }
    func dispatchPumpPointerEvent(context: CjguiWindowPointerContext, event: InternalRendererPumpResult,
        businessRevision: () -> Int64): (CjguiComposableUiDispatchResult, Bool) {
        let originFifo = internalRendererConsumedPointerFifo(context.session())
        let (coordinateGeneration, consumedCoordinate) = consumedMacTextPointerCoordinate(context)
        let originCoordinate = if (coordinateGeneration == originFifo.generation) { consumedCoordinate } else { 0u64 }
        try {
        let declarationBefore = context.controller.uiSceneVersion()
        let ownerBefore = businessRevision()
        pointerUpdateSelectionPaintHandled = false
        let dispatch = dispatchPointerEvent(context, event, originFifo: Some(originFifo), originCoordinate: originCoordinate)
        let paintedOnAcceptedLayout = event.eventKind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) &&
            dispatch.didApply && pointerUpdateSelectionPaintHandled &&
            context.controller.uiSceneVersion() == declarationBefore && businessRevision() == ownerBefore
        pointerUpdateSelectionPaintHandled = false
        return (dispatch, paintedOnAcceptedLayout)
        } finally {
            if (event.eventKind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE)) {
                let _ = internalRendererRefusePointerSelectionUpdateOrigin(context.session(), originFifo, originCoordinate, event)
            }
        }
    }

    func dispatchPointerEvent(context: CjguiWindowPointerContext, nativeEvent: InternalRendererPumpResult,
        originFifo!: ?CjguiMacSliderPointerFifo = None, originCoordinate!: UInt64 = 0u64): CjguiComposableUiDispatchResult {
        let fifo = originFifo ?? internalRendererConsumedPointerFifo(context.session())
        let (coordinateGeneration, consumedCoordinate) = if (originFifo.isSome()) { (fifo.generation, originCoordinate) }
            else { consumedMacTextPointerCoordinate(context) }
        let coordinate = if (coordinateGeneration == fifo.generation) { consumedCoordinate } else { 0u64 }
        let result = try { this.dispatchPointerEventWithCapture(context, nativeEvent, fifo, coordinate) }
            finally {
                if (nativeEvent.eventKind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE)) {
                    let _ = internalRendererRefusePointerSelectionUpdateOrigin(context.session(), fifo, coordinate, nativeEvent)
                }
            }
        if (nativeEvent.eventKind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) && !result.didApply) {
            let _ = internalRendererRefusePointerSelectionDispatch(context.session(), 0u64)
        }
        return result
    }
    private func dispatchPointerEventWithCapture(context: CjguiWindowPointerContext, nativeEvent: InternalRendererPumpResult,
        originFifo: CjguiMacSliderPointerFifo, originCoordinate: UInt64): CjguiComposableUiDispatchResult {
        let eventKind = Int64(nativeEvent.eventKind)
        let nodeId = Int64(nativeEvent.nodeId)
        let x = nativeEvent.pointerX
        let y = nativeEvent.pointerY
        if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN) {
            // H2：合法 raw touch BEGIN 在点击/滚动仲裁**之前**终结它包含的
            // viewport 的滚动活动——人一碰就直接接管，不等仲裁结果。事件身份
            // 先验证（下面 pointerEventBindingMatches），所以陈旧 BEGIN 不会
            // 停掉当前活动。
            // B4(2026-09-26, Sol consult): POINTER_BEGIN must resolve through the POINTER
            // target contract, not `resolveInput`. A pointer-interactive TEXT node (the
            // visual body) can never receive editable input, so `resolveInput` resolved it
            // missing and every real click was rejected before reaching the context.controller --
            // the surviving half of the original "click does not place the caret" defect.
            // Identity, resourceId, nodeKind and projectionVersion checks are identical in
            // `resolvePointerTarget`; it additionally admits pointerInteractive nodes,
            // which `isPointerCapturable` below already expects.
            let requiresBeginOrigin = internalRendererSupportsPointerBeginOrigin() &&
                nativeEvent.gestureEpoch == 0u64 && !macTextTestCoordinateActive &&
                Int64(nativeEvent.nodeKind) == CJGUI_COMPOSABLE_UI_TEXT &&
                (context.controller as CjguiComposableUiPointerCaptureVersionProvider).isSome()
            let nativeBeginOrigin: ?CjguiInternalRendererPointerBeginOrigin = if (nativeEvent.gestureEpoch == 0u64 && !macTextTestCoordinateActive) {
                internalRendererConsumePointerBeginOrigin(context.session(), nativeEvent.bindingEpoch)
            } else { None }
            let admittedBegin: ?CjguiMacTextCaptureFacts = if (requiresBeginOrigin) {
                claimMacTextPointerBegin(context, nativeEvent, nativeBeginOrigin)
            } else { None }
            let strictBegin = if (nativeEvent.nodeId == 0u64) {
                CjguiComposableUiLayoutNode.missing()
            } else {
                context.scene().resolvePointerTarget(nodeId, nativeEvent.resourceId, Int64(nativeEvent.nodeKind),
                    Int64(nativeEvent.projectionVersion))
            }
            let reanchoredBegin = if (requiresBeginOrigin || strictBegin.nodeId >= 0 ||
                nativeEvent.gestureEpoch != 0u64) {
                CjguiComposableUiLayoutNode.missing()
            } else { context.capture.reanchorStalePointerBegin(nativeEvent, context.previousScene(), context.scene()) }
            let beginReanchored = reanchoredBegin.nodeId >= 0
            let beginSceneVersion = if (beginReanchored) { context.scene().version }
                else { Int64(nativeEvent.projectionVersion) }
            let resolved = if (let Some(facts) <- admittedBegin) { facts.node }
                else if (beginReanchored) { reanchoredBegin } else { strictBegin }
            let beginBindingMatches = if (requiresBeginOrigin) { admittedBegin.isSome() }
                else if (beginReanchored) { true } else { CjguiWindowPointerCapture.pointerEventBindingMatches(nativeEvent, context.bindingEpoch(resolved), context.scene().version) }
            if (!cjguiWindowPointerCapturable(resolved) || !beginBindingMatches) {
                // Discriminating record: a pointer BEGIN that never reaches the
                // context.controller is invisible in the product's own logs, which is
                // exactly how "caret appears but a drag selects nothing" looked.
                getStdOut().writeln(
                    "CJGUI_POINTER_BEGIN_REJECT native_node=${nodeId} native_kind=${Int64(nativeEvent.nodeKind)} " +
                        "resolved_node=${resolved.nodeId} resolved_kind=${resolved.nodeKind} " +
                        "pointer_interactive=${resolved.style.pointerInteractive} " +
                        "capturable=${cjguiWindowPointerCapturable(resolved)} " +
                        "binding=${CjguiWindowPointerCapture.pointerEventBindingMatches(nativeEvent, context.bindingEpoch(resolved), context.scene().version)} " +
                        "gesture=${nativeEvent.gestureEpoch} binding_epoch=${nativeEvent.bindingEpoch} " +
                        "projection=${Int64(nativeEvent.projectionVersion)} " +
                        "accepted_scene=${context.scene().version} prior_scene=${context.previousScene().version} " +
                        "live_node=${context.scene().nodeForId(nodeId).nodeId} " +
                        "live_interactive=${context.scene().nodeForId(nodeId).style.pointerInteractive} " +
                        "origin_reason=${macTextPointerBeginRejection}")
                getStdOut().flush()
                return rejectPointerBegin(context, nativeEvent)
            }
            // 身份已验证：这次 BEGIN 是当前绑定上的真实触摸，接管它覆盖的滚动活动。
            context.scroll.stopActivityForNode(resolved)
            if (context.capture.isActive()) {
                if (context.capture.pointerGestureMatches(nativeEvent)) { return CjguiComposableUiDispatchResult(false) }
                let _ = cancelPointerCapture(context)
            }
            // A state-bound divider is framework-owned: the drag is applied to the
            // shared split view state and the ordinary capture path keeps the
            // update/end phases flowing without an application split owner.
            if (cjguiWindowSplitStateForDivider(resolved).isSome()) {
                context.capture.stageTarget(resolved, context.root())
                let bindingReady = context.capture.rememberSplitCaptureBinding(resolved, context.scene(), context.window)
                if ((nativeEvent.gestureEpoch == 0u64 && nativeEvent.bindingEpoch == 0u64) || !bindingReady) {
                    clearPointerCapture(context)
                    return rejectPointerBegin(context, nativeEvent)
                }
                let geometry = match (context.scene().visualGeometryForId(resolved.nodeId)) {
                    case Some(value) => value
                    case None => return rejectPointerBegin(context, nativeEvent)
                }
                // The grab offset is measured on the divider's declared MAIN
                // axis: X for a horizontal split, Y for a vertical one.
                let splitVertical = resolved.pointerControlAxis == CjguiComposableUiSplitAxis.VERTICAL
                let visualMain = if (splitVertical) {
                    if (nativeEvent.pointerGeometryAccepted) {
                        nativeEvent.pointerVisualY
                    } else {
                        Float64(y)
                    }
                } else {
                    if (nativeEvent.pointerGeometryAccepted) {
                        nativeEvent.pointerVisualX
                    } else {
                        Float64(x)
                    }
                }
                let handleStart = if (splitVertical) {
                    geometry.layoutToWindowY(Float64(resolved.bounds.y))
                } else {
                    geometry.layoutToWindowX(Float64(resolved.bounds.x))
                }
                let handleSize = if (resolved.pointerControlHandleThickness > 0) {
                    Float64(resolved.pointerControlHandleThickness)
                } else { 1.0 }
                let rawGrab = visualMain - handleStart
                context.capture.recordSplitGrab(rawGrab, handleSize)
                context.capture.activate(context.ownerVersion(resolved), context.layerFocus.modalLayerId(), nativeEvent)
                context.capture.recordPosition(nativeEvent)
                return CjguiComposableUiDispatchResult(true)
            }
            if (let Some(viewport) <- scrollbarViewportFor(resolved)) {
                if (viewport.maximumOffset() > viewport.minimumOffset()) {
                    let pointerY = scrollbarPointerY(context.scene(), nativeEvent, resolved, y)
                    let (thumbY, thumbLength) = scrollbarThumbFacts(resolved, viewport)
                    if (thumbLength > 0.0 && pointerY >= thumbY && pointerY < thumbY + thumbLength) {
                        let geometry = match (context.scene().visualGeometryForId(resolved.nodeId)) {
                            case Some(value) => value
                            case None => return rejectPointerBegin(context, nativeEvent)
                        }
                        _ = geometry
                        context.capture.beginScrollbarDrag(pointerY - thumbY)
                        context.capture.stageTarget(resolved, context.root())
                        context.capture.activate(context.ownerVersion(resolved), context.layerFocus.modalLayerId(), nativeEvent)
                        context.capture.recordPosition(nativeEvent)
                        return CjguiComposableUiDispatchResult(true)
                    }
                    // A press on the track pages toward the press, using the
                    // same viewport extent the wheel and keyboard reveal use.
                    let page = if (viewport.viewportExtent() > 0) { viewport.viewportExtent() } else { 40 }
                    let did = viewport.scrollBy(if (pointerY < thumbY) { -page } else { page })
                    return CjguiComposableUiDispatchResult(did)
                }
                return CjguiComposableUiDispatchResult(false)
            }
            let sliderTarget = isMacSliderCaptureTarget(context, nativeEvent, resolved)
            let frozenSlider: ?CjguiMacSliderCaptureFacts = if (sliderTarget) {
                freezeMacSliderCapture(context, nativeEvent, resolved)
            } else { None }
            if (sliderTarget && frozenSlider.isNone()) { return rejectPointerBegin(context, nativeEvent) }
            if (sliderTarget) { macSliderCapture = frozenSlider }
            let beginSliderIntent: ?CjguiComposableUiSliderCaptureIntent = match (frozenSlider) {
                case Some(facts) => sliderIntentFor(context, nativeEvent, facts)
                case None => None
            }
            let macTarget = isMacTextCaptureTarget(context, nativeEvent, resolved)
            let frozenMac: ?CjguiMacTextCaptureFacts = if (requiresBeginOrigin) { admittedBegin }
                else if (macTarget) { freezeMacTextCapture(context, nativeEvent, resolved) } else { None }
            if (macTarget && frozenMac.isNone()) {
                return rejectPointerBegin(context, nativeEvent)
            }
            if (macTarget) { macTextCapture = frozenMac }
            let dispatch = this.applyCapturedTextPointerEvent(context,
                CjguiComposableUiEvent(
                    resolved,
                    eventKind,
                    "",
                    0,
                    0,
                    beginSceneVersion,
                    pointerX: x,
                    pointerY: y,
                    pointerVisualX: nativeEvent.pointerVisualX,
                    pointerVisualY: nativeEvent.pointerVisualY,
                    pointerTranslateX: nativeEvent.pointerTranslateX,
                    pointerTranslateY: nativeEvent.pointerTranslateY,
                    pointerGeometryAccepted: nativeEvent.pointerGeometryAccepted,
                    modifierFlags: Int64(nativeEvent.modifierFlags),
                    sliderCaptureIntent: beginSliderIntent
                ), beginCapture: frozenMac, nativeOrigin: Some(nativeEvent),
                originFifo: Some(originFifo), originCoordinate: originCoordinate
            )
            if (macTarget) {
                if (let Some(facts) <- frozenMac) {
                    let currentSerial = match (macTextCapture) { case Some(value) => value.serial case None => 0u64 }
                    if (facts.serial != currentSerial || !context.windowOpen()) { return dispatch }
                    let reason = macTextCaptureMismatch(context, facts)
                    if (reason.size > 0) { facts.revoke(reason) }
                    if (!dispatch.didApply || facts.revokedReason.size > 0) {
                        traceMacTextCapture(context, "begin_refused", facts, eventScene: Int64(nativeEvent.projectionVersion))
                        macTextCapture = None
                        macTextCaptureSourceChoice = None
                        macTextPointerContinuation = None
                        let _ = internalRendererCancelComposablePointerCaptureEpoch(context.session(), facts.gestureEpoch)
                        if (dispatch.didApply) {
                            let _ = context.controller.applyUiEvent(CjguiComposableUiEvent(resolved,
                                CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL, "", 0, 0, context.scene().version,
                                pointerX: x, pointerY: y, pointerVisualX: nativeEvent.pointerVisualX,
                                pointerVisualY: nativeEvent.pointerVisualY,
                                pointerTranslateX: nativeEvent.pointerTranslateX,
                                pointerTranslateY: nativeEvent.pointerTranslateY,
                                pointerGeometryAccepted: nativeEvent.pointerGeometryAccepted))
                        }
                        return dispatch
                    }
                    traceMacTextCapture(context, "begin", facts, eventScene: Int64(nativeEvent.projectionVersion))
                }
            }
            if (let Some(facts) <- frozenSlider) {
                let currentSerial = match (macSliderCapture) { case Some(value) => value.base.serial case None => 0u64 }
                if (currentSerial != facts.base.serial || !context.windowOpen()) { return dispatch }
                let reason = macSliderCaptureMismatch(context, facts)
                if (reason.size > 0) { facts.base.revoke(reason) }
                if (!dispatch.didApply || facts.outputs.size != 1 || facts.base.revokedReason.size > 0) {
                    facts.base.revoke("slider_begin_uncommitted")
                    traceMacSliderCapture(context, "begin_refused", facts, eventScene: Int64(nativeEvent.projectionVersion))
                    let _ = internalRendererCancelComposablePointerCaptureEpoch(context.session(), facts.base.gestureEpoch)
                    macSliderCapture = None
                    return CjguiComposableUiDispatchResult(false)
                }
                facts.fifoCursor = consumedMacSliderFifo(context).last
                traceMacSliderCapture(context, "begin", facts, eventScene: Int64(nativeEvent.projectionVersion))
            }
            if (dispatch.didApply) {
                context.capture.stageTarget(resolved, context.root())
                context.capture.activate(context.ownerVersion(resolved), context.layerFocus.modalLayerId(), nativeEvent)
                // The certified interval opens on the projection the press was
                // admitted against, so a move queued under the same surface
                // stays legal until reconciliation says otherwise. Non-text
                // captures never consult these.
                context.capture.openTextInterval(beginSceneVersion, context.scene().version)
                if (macTextCapture.isSome()) {
                    if (let Some(value) <- context.installedSelection()) {
                        if (value.targetNodeId == resolved.nodeId && value.targetBody == resolved.value) {
                            macTextCaptureSourceChoice = Some(value.sourceSelection)
                        }
                    }
                }
                context.capture.recordPosition(nativeEvent)
                context.rememberInteraction(resolved, eventKind, 0, 0)
            }
            return dispatch
        }
        if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_CANCEL) {
            // B（第三次复核，astra Q4）：平台通知取消只终结 **GestureKey 匹配**
            // 的核心捕获。gestureEpoch 由 bridge BEGIN 分配贯穿全链，不同手势
            // 必有不同 epoch。不匹配视为过期终结忽略，不反调 native。
            if (context.capture.isActive() && context.capture.pointerGestureMatches(nativeEvent) &&
                (nativeEvent.gestureEpoch != 0u64 || Int64(nativeEvent.projectionVersion) == context.scene().version ||
                    context.capture.legacySplitCaptureAllowsVersion(nativeEvent) || legacyMacTextCaptureAllowsVersion(context, nativeEvent) ||
                    legacyMacSliderCaptureAllowsVersion(context, nativeEvent) ||
                    context.capture.legacyTextPointerCaptureAllowsVersion(nativeEvent))) {
                return cancelPointerCapture(context, notifyNative: false)
            }
            // 不匹配：过期终结，忽略；B 的捕获不变。
            return CjguiComposableUiDispatchResult(false)
        }
        if (!context.capture.isActive()) {
            // POINTER_END is the terminal of an admitted capture. Without a
            // live capture there is no gesture result to reject: a BEGIN that
            // never applied is not a claim, and a refused BEGIN already reports
            // itself through rejectPointerBegin. Recycling such an END as a
            // business rejection mislabels an ordinary click; active-capture,
            // generation and cancel handling below are unchanged.
            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) {
                return CjguiComposableUiDispatchResult(false)
            }
            return context.controller.rejectUiEvent(eventKind, nodeId)
        }
        // A terminal/update queued by an older gesture must not cancel a newer
        // capture, even when both reuse the same numeric node identity.
        if (!context.capture.pointerGestureMatches(nativeEvent)) {
            return CjguiComposableUiDispatchResult(false)
        }
        if (let Some(facts) <- macTextCapture) {
            if (Int64(nativeEvent.projectionVersion) < facts.acceptedScenes[0]) {
                // A continuation does not retag already queued coordinates.
                // A real old UP still retires this lease without a stale re-hit.
                if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) { clearPointerCapture(context) }
                return CjguiComposableUiDispatchResult(false)
            }
        }
        if (let Some(originalCapture) <- macTextCapture) {
            let allowed = legacyMacTextCaptureAllowsVersion(context, nativeEvent)
            let sameCapture = match (macTextCapture) {
                case Some(current) => current.serial == originalCapture.serial &&
                    context.capture.pointerGestureMatches(nativeEvent)
                case None => false
            }
            // The version provider may reenter and admit a later capture.
            // The old UPDATE cannot cancel or dispatch into that new lease.
            if (!sameCapture) { return CjguiComposableUiDispatchResult(false) }
            if (!allowed) { return cancelPointerCapture(context) }
        }
        // 手势键捕获（gestureEpoch != 0）不用 legacy 版本规则：该规则按"无手势代次"定义，
        // 恒假会把鸿蒙触摸捕获的首个 UPDATE 直接取消；手势流的准入由 pointerGestureMatches、
        // 已消费事实与 certified 区间继续约束。
        if (macSliderCapture.isSome() && nativeEvent.gestureEpoch == 0u64 &&
            !legacyMacSliderCaptureAllowsVersion(context, nativeEvent)) {
            return cancelPointerCapture(context)
        }
        if (nativeEvent.gestureEpoch == 0u64 && Int64(nativeEvent.projectionVersion) != context.scene().version) {
            // A split move can be queued under the prior ACCEPTED projection
            // while this same drag's size is being redrawn. Reconciliation has
            // certified every accepted scene in this bounded interval; native
            // stamps the input snapshot, never a candidate under preparation.
            if (!context.capture.legacySplitCaptureAllowsVersion(nativeEvent) && !legacyMacTextCaptureAllowsVersion(context, nativeEvent) &&
                !legacyMacSliderCaptureAllowsVersion(context, nativeEvent) &&
                !context.capture.legacyTextPointerCaptureAllowsVersion(nativeEvent)) {
                return cancelPointerCapture(context)
            }
        }
        if (context.capture.target().nodeId != nodeId || context.capture.target().resourceId != nativeEvent.resourceId ||
            context.capture.target().nodeKind != Int64(nativeEvent.nodeKind)) {
            return cancelPointerCapture(context)
        }
        // A Cangjie callback records the target owner revision it just
        // accepted. Any independently accepted write that changes this
        // target cancels rather than letting stale capture overwrite it;
        // controllers without a target-scoped provider remain conservative.
        if (context.ownerVersion(context.capture.target()) != context.capture.ownerRevision() || context.layerFocus.modalLayerId() !=
            context.capture.modalLayer()) {
            return cancelPointerCapture(context)
        }
        let current = context.scene().nodeForId(context.capture.target().nodeId)
        if (!CjguiWindowPointerCapture.pointerEventBindingMatches(nativeEvent, context.bindingEpoch(current), context.scene().version) &&
            !context.capture.legacySplitCaptureAllowsVersion(nativeEvent) && !legacyMacTextCaptureAllowsVersion(context, nativeEvent) &&
                !legacyMacSliderCaptureAllowsVersion(context, nativeEvent) &&
                !context.capture.legacyTextPointerCaptureAllowsVersion(nativeEvent)) {
            return cancelPointerCapture(context)
        }
        if (!cjguiWindowPointerCapturable(current) || current.resourceId != context.capture.target().resourceId || current.nodeKind != context.capture.target()
            .nodeKind || current.identityKey != context.capture.target().identityKey) {
            return cancelPointerCapture(context)
        }
        if (context.capture.isScrollbarDrag() || current.pointerControlRole == "scrollbar") {
            let viewport = match (current.scrollViewport) {
                case Some(value) => value
                case None => return cancelPointerCapture(context)
            }
            var applied = false
            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE && context.capture.isScrollbarDrag()) {
                let pointerY = scrollbarPointerY(context.scene(), nativeEvent, current, y)
                let (_, thumbLength) = scrollbarThumbFacts(current, viewport)
                let requested = cjguiScrollbarOffsetForPointer(pointerY, context.capture.scrollbarGrabOffset(),
                    current.bounds, current.pointerControlMinimum, current.pointerControlMaximum,
                    Int64(thumbLength))
                applied = viewport.requestOffset(requested)
                context.capture.recordPosition(nativeEvent)
            }
            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) {
                context.capture.endScrollbarDrag()
                clearPointerCapture(context)
            }
            return CjguiComposableUiDispatchResult(applied)
        }
        if (cjguiWindowSplitStateForDivider(context.capture.target()).isSome() && !context.capture.splitCaptureBindingMatches(current, context.scene(), context.window)) {
            return cancelPointerCapture(context)
        }
        // The framework owns a state-bound divider for the whole gesture. The
        // pointer may leave its thin hit region, but native capture still stamps
        // its accepted identity. Read the CURRENT accepted track after every
        // successful resize; never mix a BEGIN-era bounds with a later size.
        if (cjguiWindowSplitStateForDivider(current).isSome() && (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE ||
            eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END)) {
            let visualX = if (nativeEvent.pointerGeometryAccepted) {
                nativeEvent.pointerVisualX
            } else { Float64(x) }
            let visualY = if (nativeEvent.pointerGeometryAccepted) {
                nativeEvent.pointerVisualY
            } else { Float64(y) }
            let splitDragChanged = match (context.capture.applySplitStatePointerDrag(current, visualX, visualY, context.scene())) {
                case Some(changed) => changed
                case None => return cancelPointerCapture(context)
            }
            context.capture.recordPosition(nativeEvent)
            if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) { clearPointerCapture(context) }
            return CjguiComposableUiDispatchResult(splitDragChanged)
        }
        let macSerial = match (macTextCapture) { case Some(value) => value.serial case None => 0u64 }
        let sliderFacts = macSliderCapture
        let sliderIntent: ?CjguiComposableUiSliderCaptureIntent = match (sliderFacts) {
            case Some(facts) => sliderIntentFor(context, nativeEvent, facts)
            case None => None
        }
        if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE) {
            retireReversedDragEdgeRequest(context, nativeEvent)
        }
        let dispatch = this.applyCapturedTextPointerEvent(context,
            CjguiComposableUiEvent(
                current,
                eventKind,
                "",
                0,
                0,
                Int64(nativeEvent.projectionVersion),
                pointerX: x,
                pointerY: y,
                pointerVisualX: nativeEvent.pointerVisualX,
                pointerVisualY: nativeEvent.pointerVisualY,
                pointerTranslateX: nativeEvent.pointerTranslateX,
                pointerTranslateY: nativeEvent.pointerTranslateY,
                pointerGeometryAccepted: nativeEvent.pointerGeometryAccepted,
                modifierFlags: Int64(nativeEvent.modifierFlags),
                sliderCaptureIntent: sliderIntent
            ), nativeOrigin: Some(nativeEvent), originFifo: Some(originFifo), originCoordinate: originCoordinate
        )
        if (let Some(facts) <- sliderFacts) {
            let liveSerial = match (macSliderCapture) { case Some(value) => value.base.serial case None => 0u64 }
            if (liveSerial != facts.base.serial || !context.capture.isActive() || !context.windowOpen()) { return dispatch }
            if (!dispatch.didApply || facts.outputGeneration != facts.operationSerial ||
                macSliderCaptureMismatch(context, facts).size > 0) { return cancelPointerCapture(context) }
            facts.fifoCursor = consumedMacSliderFifo(context).last
        }
        if (macSerial != 0u64) {
            let liveSerial = match (macTextCapture) { case Some(value) => value.serial case None => 0u64 }
            if (macSerial != liveSerial || !context.capture.isActive() || !context.windowOpen()) { return dispatch }
        }
        context.capture.recordPosition(nativeEvent)
        if (eventKind == CJGUI_COMPOSABLE_UI_EVENT_POINTER_END) {
            clearPointerCapture(context)
        } else if (dispatch.didApply) {
            // A mac text certificate keeps the original authoritative revision.
            // A callback cannot renew a stale owner by adopting a new version.
            if (macSerial == 0u64 && sliderFacts.isNone()) { context.capture.adoptOwnerRevision(context.ownerVersion(current)) }
            context.rememberInteraction(current, eventKind, 0, 0)
        }
        return dispatch
    }

    func reconcilePointerCaptureAfterProjection(context: CjguiWindowPointerContext): Unit {
        if (macSliderCapture.isSome()) {
            certifyMacSliderCaptureAfterProjection(context)
            return
        }
        if (macTextCapture.isSome()) {
            this.completeMacTextCaptureContinuation(context)
            certifyMacTextCaptureAfterProjection(context)
            return
        }
        if (!context.capture.isActive()) {
            return
        }
        let current = context.scene().nodeForId(context.capture.target().nodeId)
        let versionChanged = context.ownerVersion(context.capture.target()) != context.capture.ownerRevision()
        // Ownership, kind and live geometry are structural: a projection that
        // changes them really did replace the captured surface.
        let structuralMismatch = context.layerFocus.modalLayerId() != context.capture.modalLayer() ||
            !cjguiWindowPointerCapturable(current) || current.nodeKind != context.capture.target().nodeKind ||
            (context.capture.appInstance() != 0u64 &&
            context.bindingEpoch(current) != context.capture.bindingEpoch()) ||
            (cjguiWindowSplitStateForDivider(context.capture.target()).isSome() && !context.capture.splitCaptureBindingMatches(current, context.scene(), context.window))
        // A capture-version provider exists to say which instance fields still
        // denote the same capturable surface. Re-testing the instance ids here
        // would cancel exactly the repaints the provider certifies as
        // continuous, so only an app that declares no provider falls back on
        // raw identity churn.
        let providerOwnsIdentity = (context.controller as CjguiComposableUiPointerCaptureVersionProvider).isSome()
        let instanceMismatch = current.resourceId != context.capture.target().resourceId ||
            current.identityKey != context.capture.target().identityKey
        let hardMismatch = structuralMismatch || (!providerOwnsIdentity && instanceMismatch)
        if (versionChanged || hardMismatch) {
            // 拖选跟手：选区只是文字表面的装饰，重绘会推进 uiSceneVersion 并重建
            // 节点实例（resourceId/identityKey 必变）。正文值与 accepted 几何未变
            // 时，捕获必须迁移到新实例；只有内容、几何、种类或归属真变才取消。
            if (cjguiWindowTextPointerKind(current.nodeKind) && !structuralMismatch) {
                let sameSurface = current.value == context.capture.target().value
                var rectsEqual = false
                if (sameSurface) {
                    let rectNow = context.nodeRect(current.nodeId)
                    let rectBefore = context.nodeRect(context.capture.target().nodeId)
                    match (rectNow) {
                        case Some(now) =>
                            match (rectBefore) {
                                case Some(before) =>
                                    rectsEqual = now[0] == before[0] && now[1] == before[1] &&
                                        now[2] == before[2] && now[3] == before[3]
                                case None => ()
                            }
                        case None => ()
                    }
                }
                if (getVariable("CJGUI_CAPTURE_RECONCILE_TRACE").isSome()) {
                    let decision = if (rectsEqual) { "migrate" } else { "cancel" }
                    println("CJGUI_CAPTURE_RECONCILE scene=${context.scene().version} node=${current.nodeId} " +
                        "decision=${decision} " +
                        "version_changed=${versionChanged} structural=${structuralMismatch} " +
                        "resource_changed=${current.resourceId != context.capture.target().resourceId} " +
                        "identity_changed=${current.identityKey != context.capture.target().identityKey} " +
                        "value_changed=${!sameSurface} provider=${providerOwnsIdentity}")
                }
                if (rectsEqual) {
                    context.capture.migrateText(current, context.ownerVersion(current), context.scene().version)
                } else {
                    let cancellation = cancelPointerCapture(context)
                    if (cancellation.didApply && context.windowOpen()) {
                        context.requestRefresh()
                    }
                }
            } else {
                if (getVariable("CJGUI_CAPTURE_RECONCILE_TRACE").isSome()) {
                    println("CJGUI_CAPTURE_RECONCILE scene=${context.scene().version} " +
                        "node=${context.capture.target().nodeId} decision=cancel " +
                        "version_changed=${versionChanged} structural=${structuralMismatch} " +
                        "hard_mismatch=${hardMismatch} kind=${current.nodeKind}")
                }
                let cancellation = cancelPointerCapture(context)
                if (cancellation.didApply && context.windowOpen()) {
                    context.requestRefresh()
                }
            }
        } else if (cjguiWindowSplitStateForDivider(context.capture.target()).isSome()) {
            context.capture.certifySplit(context.scene().version)
        }
    }

    private func retireReversedDragEdgeRequest(context: CjguiWindowPointerContext, event: InternalRendererPumpResult): Unit {
        let ticket = match (macDragEdgeAwaitedViewport) { case Some(value) => value; case None => return }
        let viewport = ticket.record.viewport
        let trace = getVariable("CJGUI_TRACE_IME_PUMP") == Some("1")
        if (trace) {
            println("CJGUI_DRAG_EDGE_REVERSE_OBSERVED window=${context.windowOpen()} pending=${context.presentPending()} " +
                "geometry=${event.pointerGeometryAccepted} session=${ticket.session}:${context.session()} " +
                "gesture=${ticket.gesture}:${event.gestureEpoch} scene=${ticket.scene}:${event.projectionVersion}:${context.scene().version} " +
                "window_owner=${viewport.ownerWindowToken()}:${context.window} generation=${ticket.generation}:${viewport.requestGeneration()} " +
                "requested=${ticket.requested}:${viewport.offset()} accepted=${ticket.accepted}:${viewport.acceptedOffset()}")
        }
        if (!context.windowOpen() || context.presentPending() || !event.pointerGeometryAccepted ||
            ticket.session != context.session() || ticket.gesture != context.capture.gestureEpoch() ||
            ticket.scene != Int64(event.projectionVersion) || ticket.scene != context.scene().version ||
            viewport.ownerWindowToken() != context.window || viewport.requestGeneration() != ticket.generation ||
            viewport.offset() != ticket.requested || viewport.acceptedOffset() != ticket.accepted) { return }
        let fifo = internalRendererConsumedPointerFifo(context.session())
        if (fifo.binding != ticket.gesture || fifo.phase != event.eventKind) { return }
        let status = internalRendererRetireReversedDragEdgeRequest(ticket, fifo, event)
        if (trace) { println("CJGUI_DRAG_EDGE_REVERSE_RESULT status=${status} fifo=${fifo.generation}:${fifo.binding}:${fifo.first}:${fifo.last}:${fifo.phase} point=${event.pointerVisualX}:${event.pointerVisualY}") }
        if (status != CJGUI_INTERNAL_RENDERER_OK) { return }
        // Accepted pixels remain untouched. Supersede only the unpresented
        // request using the same viewport's existing generation mechanism.
        viewport.requestOffset(ticket.accepted)
        macDragEdgeAwaitedViewport = None
    }

    func terminateFailedDragEdgeRequest(context: CjguiWindowPointerContext): Unit {
        let ticket = match (macDragEdgeAwaitedViewport) { case Some(value) => value; case None => return }
        if (ticket.session != context.session() || ticket.record.viewport.ownerWindowToken() != context.window ||
            ticket.record.viewport.requestGeneration() != ticket.generation ||
            ticket.record.viewport.offset() != ticket.requested ||
            ticket.record.viewport.acceptedOffset() != ticket.accepted) { return }
        let status = internalRendererTerminateDragEdgeRequest(ticket)
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            macDragEdgeAwaitedViewport = None
            println("CJGUI_DRAG_EDGE_REQUEST_TERMINAL reason=candidate_rejected gesture=${ticket.gesture} " +
                "viewport=${ticket.record.viewportIdentity} generation=${ticket.generation} " +
                "requested=${ticket.requested} accepted=${ticket.accepted} scene=${ticket.scene}")
        }
    }

    func withSelectionRestorePointer<T>(dispatch: ?CjguiMacTextPointerSelectionDispatch, action: () -> T): T {
        let previous = macTextPointerSelectionDispatch
        macTextPointerSelectionDispatch = dispatch
        try { return action() }
        finally { macTextPointerSelectionDispatch = previous }
    }


}
