package cjgui

import std.collection.*
import std.convert.*
import std.env.*

@When[os == "macOS"]
foreign func write(fd: Int32, bytes: CPointer<UInt8>, count: UIntNative): IntNative

@When[os == "macOS"]
func cjguiWriteAtomicTraceLine(line: String): Unit {
    // Keep each measurement in one write to the same descriptor as the runner's stdout.
    // A leading separator prevents a buffered neighbouring logger's prefix from hiding this row.
    let bytes = ("\n" + line + "\n").toArray()
    unsafe {
        let raw = acquireArrayRawData(bytes)
        let _ = write(1, raw.pointer, UIntNative(bytes.size))
        releaseArrayRawData(raw)
    }
}

@When[os != "macOS"]
func cjguiWriteAtomicTraceLine(line: String): Unit {
    println(line)
}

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
                cjguiWriteAtomicTraceLine("CJGUI_VIEWPORT_COMMIT_LIMIT session=${sessionToken} truncated=true limit=${limit}")
            }
            return
        }
        for (node in scene.nodes()) {
            if (node.semanticId != viewportCommitTraceId) { continue }
            if (let Some(viewport) <- node.scrollViewport) {
                viewportCommitTraceRows += 1
                if (viewportCommitTraceAcceptedOnly) {
                    cjguiWriteAtomicTraceLine("CJGUI_VIEWPORT_COMMIT phase=accepted basis=${basis} frame=${frame} " +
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
                cjguiWriteAtomicTraceLine("CJGUI_VIEWPORT_COMMIT phase=${phase} basis=${basis} " +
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

/// Registers a source or presentation surface before the native responder is changed.
class CjguiWindowFocusRegistration {
    private let activationPrefixGate: CjguiMacActivationPrefixGate
    private let focusRequests: CjguiWindowFocusRequests
    private let installedSource: CjguiWindowInstalledSource
    private let instanceToken: Int64
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let scenes: CjguiWindowScenePublication
    private let selectionCompletionPublication: CjguiSelectionCompletionPublication
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let textBinding: CjguiWindowTextBinding
    private let textSelectionTransfer: CjguiWindowSelectionTransfer

    init(activationPrefixGate: CjguiMacActivationPrefixGate, focusRequests: CjguiWindowFocusRequests,
        installedSource: CjguiWindowInstalledSource, instanceToken: Int64,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        scenes: CjguiWindowScenePublication,
        selectionCompletionPublication: CjguiSelectionCompletionPublication,
        selectionRestore: CjguiWindowSelectionRestoreState, textBinding: CjguiWindowTextBinding,
        textSelectionTransfer: CjguiWindowSelectionTransfer) {
        this.activationPrefixGate = activationPrefixGate
        this.focusRequests = focusRequests
        this.installedSource = installedSource
        this.instanceToken = instanceToken
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.scenes = scenes
        this.selectionCompletionPublication = selectionCompletionPublication
        this.selectionRestore = selectionRestore
        this.textBinding = textBinding
        this.textSelectionTransfer = textSelectionTransfer
    }

    // A committed common installation owns its native adapter. Legacy chain
    // absence cannot authorize replacing it. A stale common proof waits for
    // the common recovery path; it never falls through to first-focus arm.
    func jointSourceRegistrationStatus(node: CjguiComposableUiLayoutNode): ?Int32 {
        if (!internalRendererInstalledRangeSupported()) { return None }
        let context = match (textSelectionTransfer.active()) {
            case Some(value) => value; case None => return None
        }
        let completed = match (selectionCompletionPublication.installedSelectionCompletion(textBinding, nativeLifetime, textSelectionTransfer)) {
            case Some(value) => value; case None => return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        if (!context.active || completed.transferId != context.candidate.transferId ||
            context.receipt.transferId != completed.transferId ||
            completed.windowSession != nativeLifetime.sessionToken || completed.windowInstanceToken != UInt64(instanceToken) ||
            completed.rendererSessionGeneration != installedSource.generation() ||
            completed.targetBindingEpoch != textBinding.nativeEpoch ||
            completed.targetNodeId != node.nodeId || completed.targetResourceId != node.resourceId ||
            completed.targetNodeKind != node.nodeKind || completed.targetBody != node.value ||
            completed.targetSceneVersion != scenes.input.version ||
            completed.targetProxyGeneration != context.receipt.proxyGeneration ||
            completed.targetSelectionRevision != context.receipt.selectionRevision) {
            return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        let actual = match (internalRendererActiveInstalledRangeReceipt(nativeLifetime.sessionToken, completed.transferId)) {
            case Some(value) => value; case None => return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        // This existing query verifies the actual adapter, body, unconsumed
        // inputs and ACK boundary; it never arms, focuses or issues a receipt.
        if (actual.nonce != completed.transferId ||
            actual.rendererSessionGeneration != completed.rendererSessionGeneration ||
            actual.windowInstanceToken != completed.windowInstanceToken ||
            actual.bindingEpoch != completed.targetBindingEpoch ||
            actual.contextEpoch != UInt64(completed.semantic.contextEpoch) ||
            actual.ownerVersion != completed.sourceSelection.version ||
            actual.acceptedVersion != completed.sourceSelection.version ||
            actual.installedSceneVersion != UInt64(completed.targetSceneVersion) ||
            actual.nodeId != UInt64(completed.targetNodeId) || actual.resourceId != completed.targetResourceId ||
            actual.proxyGeneration != completed.targetProxyGeneration ||
            actual.selectionRevision != completed.targetSelectionRevision ||
            Int64(actual.actualSelectionStart16) != completed.targetSelectionStart16 ||
            Int64(actual.actualSelectionEnd16) != completed.targetSelectionEnd16) {
            return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
        }
        return Some(CJGUI_INTERNAL_RENDERER_OK)
    }

    func focusNativeStatus(nodeId: Int64): Int32 {
        if (let Some(status) <- focusRequests.nextNativeTestStatus()) { return status }
        let node = scenes.input.nodeForId(nodeId)
        let sourceOwned = internalRendererSourceRangeSupported() && textBinding.rangeDeltaDeliveryEnabled &&
            nodeId == textBinding.surface.nodeId && node.resourceId == textBinding.surface.resourceId &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
        if (!sourceOwned) { return internalRendererFocusComposableNode(nativeLifetime.sessionToken, nodeId) }
        let session = match (textBinding.session) { case Some(s) => s; case None => return CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND }
        // 跨选择 source-handoff 仍是 macOS-only 能力；Windows 走直接安装路径。
        if (textBinding.presentation.nodeId >= 0 && internalRendererInstalledRangeSupported()) {
            if (!installedSource.hasPendingHandoff() && !this.preparePendingSourceHandoff()) {
                return CJGUI_INTERNAL_RENDERER_SCENE_STALE
            }
            let status = internalRendererFocusComposableNode(nativeLifetime.sessionToken, nodeId)
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            this.finishPendingSourceHandoffIfAllowed(activationPrefixGate.pending())
            // The native focus itself succeeded; a paired action or missing
            // actual receipt keeps the source input gate closed for now.
            return status
        }
        if (let Some(status) <- this.jointSourceRegistrationStatus(node)) { return status }
        let basisNonce = installedSource.nextNonce()
        let basis = match (session.freezeInstalledRangeBasis(basisNonce,
                UInt64(instanceToken), textBinding.nativeEpoch)) {
            case Some(b) => b
            case None => return CJGUI_INTERNAL_RENDERER_SCENE_STALE
        }
        if (basis.text != node.value || internalRendererArmInstalledRange(nativeLifetime.sessionToken, basis,
            UInt64(scenes.input.version), UInt64(nodeId), node.resourceId) != CJGUI_INTERNAL_RENDERER_OK) {
            return CJGUI_INTERNAL_RENDERER_SCENE_STALE
        }
        let status = internalRendererFocusComposableNode(nativeLifetime.sessionToken, nodeId)
        if (status != CJGUI_INTERNAL_RENDERER_OK ||
            !this.finishInstalledRangeBasis(session, basis, scenes.input.version, nodeId, node.resourceId)) {
            internalRendererCancelInstalledRange(nativeLifetime.sessionToken, basis.nonce)
            return if (status != CJGUI_INTERNAL_RENDERER_OK) { status } else { CJGUI_INTERNAL_RENDERER_SCENE_STALE }
        }
        return status
    }

    func installedSourceFacts(): CjguiInstalledSourceFacts {
        return CjguiInstalledSourceFacts(nativeLifetime.sessionToken, instanceToken, scenes.input, textBinding.nativeEpoch,
            textBinding.session, textBinding.surface.nodeId, textBinding.surface.resourceId, textBinding.surface.nodeKind,
            textBinding.presentation.nodeId, textBinding.presentation.resourceId, nativeLifetime.isOpen,
            textBinding.rangeDeltaDeliveryEnabled)
    }

    func clearPendingSourceHandoff(): Unit {
        installedSource.clearPendingSourceHandoff(nativeLifetime.sessionToken, textBinding.session)
    }

    func preparePendingSourceHandoff(): Bool {
        return installedSource.preparePendingSourceHandoff(installedSourceFacts(), selectionRestore.pending().isSome())
    }

    // Called once after the FIFO drain and pair-prefix settlement. It never
    // manufactures a receipt: only the candidate captured by native at the
    // actual source proxy installation can cross this boundary.
    func finishPendingSourceHandoffIfAllowed(pairPrefixPending: Bool): Unit {
        installedSource.finishPendingSourceHandoff(pairPrefixPending, installedSourceFacts(),
            selectionRestore.pending().isSome(), textBinding, { => textBinding.declareNative(nativeLifetime, nativeOutcome) })
    }

    func finishInstalledRangeBasis(session: CjguiTextSession, basis: CjguiInstalledRangeBasis,
        scene: Int64, node: Int64, resource: Int64): Bool {
        return installedSource.finishInstallation(nativeLifetime.sessionToken, session, basis, scene, node, resource)
    }

    func prepareOrdinaryRestoreBasis(session: CjguiTextSession, request: CjguiPendingSelectionRestore,
        installScene: Int64): (?CjguiInstalledRangeBasis, String) {
        let basis = installedSource.basisForRestore(nativeLifetime.sessionToken, session, request.id, installScene,
            instanceToken, textBinding.nativeEpoch)
        return (basis, cjguiSelectionRestoreArmBasis(basis, nativeLifetime.sessionToken, request, installScene))
    }

    func finishOrdinaryRestoreBasis(session: CjguiTextSession, basis: CjguiInstalledRangeBasis,
        installScene: Int64, nodeId: Int64, resourceId: Int64): Bool {
        if (!this.finishInstalledRangeBasis(session, basis, installScene, nodeId, resourceId)) {
            internalRendererCancelInstalledRange(nativeLifetime.sessionToken, basis.nonce)
            installedSource.discardRestoreBasis()
            return false
        }
        installedSource.clearRestoreCandidate()
        return true
    }

    func releaseInstalledSourceBinding(): Unit {
        this.clearPendingSourceHandoff()
        internalRendererReleaseInstalledRange(nativeLifetime.sessionToken, UInt64(instanceToken), textBinding.nativeEpoch)
        installedSource.resetBinding()
    }

    func adoptSelectionBinding(bindingEpoch: UInt64, presentation: CjguiPresentationTextSurface,
        rendererGeneration: UInt64): Unit {
        textBinding.adoptSelectionReceipt(bindingEpoch, presentation)
        installedSource.adoptGeneration(rendererGeneration)
    }

    func adoptExplicitSelectionBinding(ticket: CjguiAcceptedSelectionTicket,
        receipt: CjguiInternalSelectionTransferReceipt, rendererGeneration: UInt64): Unit {
        // An installed source proxy stays on the owned MULTILINE surface.
        let presentation = if (ticket.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            CjguiPresentationTextSurface(ticket.nodeId, ticket.resourceId, ticket.sceneVersion)
        } else { CjguiPresentationTextSurface.absent() }
        this.adoptSelectionBinding(receipt.bindingEpoch, presentation, rendererGeneration)
    }

    private func pendingRestoreId(): Int64 {
        return match (selectionRestore.pending()) { case Some(request) => request.id; case None => -1 }
    }

    func registerInstalledRangeForNativeFocus(projectionRefresh: CjguiWindowProjectionRefresh,
        node: CjguiComposableUiLayoutNode,
        acceptedSourceSelection!: Bool = false, selectionStart16!: Int64 = -1,
        selectionEnd16!: Int64 = -1, traceOrigin!: String = "native_selection_or_focus"): Unit {
        if (!cjguiInstalledRangeRegistrationApplies(node, textBinding.surface.nodeId, textBinding.surface.resourceId,
            textBinding.rangeDeltaDeliveryEnabled)) { return }
        let session = match (textBinding.session) { case Some(s) => s; case None => return }
        if (getVariable("CJGUI_RESTORE_REQUEST_TRACE").isSome()) {
            let transfer = match (textSelectionTransfer.active()) {
                case Some(value) => value.candidate.transferId; case None => 0u64
            }
            let proxy = match (textSelectionTransfer.active()) {
                case Some(value) => value.receipt.proxyGeneration; case None => 0u64
            }
            println(cjguiInstallRegisterTraceLine(traceOrigin, this.pendingRestoreId(), transfer, proxy,
                session.installedRangeExpectedVersion(), textBinding.nativeEpoch, node.nodeId))
        }
        // 跨选择 source-handoff 仍是 macOS-only 能力；Windows 走直接安装路径。
        if (textBinding.presentation.nodeId >= 0 && internalRendererInstalledRangeSupported()) {
            // The candidate is normally armed when the presentation declaration
            // is published, before native can move the proxy to this source.
            // A late registration may prepare only; without its actual receipt
            // this path never certifies an already-installed adapter by equality.
            if (!installedSource.hasPendingHandoff()) { this.preparePendingSourceHandoff() }
            if (acceptedSourceSelection) {
                if (!installedSource.confirmSourceHandoffSelection(nativeLifetime.sessionToken, session,
                    selectionStart16, selectionEnd16)) {
                    this.clearPendingSourceHandoff()
                    return
                }
            }
            this.finishPendingSourceHandoffIfAllowed(activationPrefixGate.pending())
            return
        }
        if (let Some(status) <- this.jointSourceRegistrationStatus(node)) {
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                nativeOutcome.recordStatus(status)
                nativeOutcome.recordFailure("joint_source_registration_not_current")
                projectionRefresh.request()
            }
            return
        }
        // A live prefix belongs to its actual adapter and must not be reset by
        // selection callbacks. New source installation remains on the existing
        // restoration path; this only closes the first native-focus connection.
        if (installedSource.generation() != 0u64 && session.installedRangeExpectedVersion() >= 0) { return }
        let status = this.focusNativeStatus(node.nodeId)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            nativeOutcome.recordStatus(status)
            nativeOutcome.recordFailure("installed_range_native_focus_unconfirmed")
        }
    }
}
