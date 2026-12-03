package cjgui

import std.collection.*

// Accepted focus navigation uses the current scene, geometry and scope before
// asking the native renderer to focus a target. Supporting keyboard and text
// position rules also operate on accepted evidence.

/// Accepted window facts for locating or restoring one multiline selection.
struct CjguiMultilineLocateFacts {
    let scene: CjguiComposableUiScene
    let session: UInt64
    let ownedNodeId: Int64
    let ownedResourceId: Int64
    let ownedActive: Bool
    let focusedNodeId: Int64
    let focusedResourceId: Int64
    let focusedNodeKind: Int64
    let modalLayerId: String

    init(scene: CjguiComposableUiScene, session: UInt64,
        ownedNodeId: Int64, ownedResourceId: Int64, ownedActive: Bool, focusedNodeId: Int64,
        focusedResourceId: Int64, focusedNodeKind: Int64, modalLayerId: String) {
        this.scene = scene
        this.session = session
        this.ownedNodeId = ownedNodeId
        this.ownedResourceId = ownedResourceId
        this.ownedActive = ownedActive
        this.focusedNodeId = focusedNodeId
        this.focusedResourceId = focusedResourceId
        this.focusedNodeKind = focusedNodeKind
        this.modalLayerId = modalLayerId
    }
}

/// One located selection attempt: the owner-facing status string plus the
/// UTF-16 range the window records after "installed".
struct CjguiMultilineLocateOutcome {
    let status: String
    let node: ?CjguiComposableUiLayoutNode
    let start16: Int64
    let end16: Int64

    init(status: String, node: ?CjguiComposableUiLayoutNode, start16: Int64, end16: Int64) {
        this.status = status
        this.node = node
        this.start16 = start16
        this.end16 = end16
    }
}

func cjguiMultilineLocateFailure(status: String): CjguiMultilineLocateOutcome {
    return CjguiMultilineLocateOutcome(status, None, -1, -1)
}

@When[os == "macOS"]
func cjguiMultilineLocateBoundary(value: String, offset: Int64): Bool {
    if (offset == 0) { return true }
    if (let Some(cluster) <- cjguiGraphemeClusterRangeUtf8(value, offset)) {
        return cluster[0] == offset
    }
    return false
}

@When[os != "macOS"]
func cjguiMultilineLocateBoundary(value: String, offset: Int64): Bool { return true }

/// Experimental. Focus and reveal a UTF-8 byte range of one accepted ordinary
/// multiline editor. The owner validates its content version before calling
/// and records the selection after "installed". The window checks the accepted
/// scene, node, resource and exact body. No document edit is dispatched here.
/// Window interaction readback uses UTF-16. A caller must revalidate the
/// original target to try later.
func cjguiInstallAcceptedMultilineSelection(facts: CjguiMultilineLocateFacts, nodeId: Int64,
    resourceId: Int64, sceneVersion: Int64, value: String, start: Int64, end: Int64,
    preserveViewport: Bool): CjguiMultilineLocateOutcome {
    let node = facts.scene.nodeForId(nodeId)
    if (node.nodeId != nodeId || node.resourceId != resourceId || node.value != value ||
        node.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || !node.canReceiveFocus() || node.isReadOnly ||
        (facts.modalLayerId.size > 0 && node.inputScopeId != facts.modalLayerId)) {
        return cjguiMultilineLocateFailure("stale_text_target")
    }
    if (facts.ownedActive && nodeId == facts.ownedNodeId &&
        resourceId == facts.ownedResourceId) { return cjguiMultilineLocateFailure("owned_text_target") }
    if (preserveViewport && facts.focusedNodeId >= 0 && facts.focusedNodeId != nodeId) {
        let focused = facts.scene.nodeForId(facts.focusedNodeId)
        if (focused.nodeId == facts.focusedNodeId && focused.resourceId == facts.focusedResourceId &&
            focused.nodeKind == facts.focusedNodeKind && focused.canReceiveFocus() &&
            (cjguiEditableTextFocusKind(focused.nodeKind) || focused.nodeKind == CJGUI_COMPOSABLE_UI_TEXT)) {
            return cjguiMultilineLocateFailure("text_focus_retained")
        }
    }
    if (start < 0 || end < start) { return cjguiMultilineLocateFailure("invalid_text_boundary") }
    let (start16, end16) = if (preserveViewport) { (start, end) } else {
        let first = match (cjguiUtf8OffsetToUtf16(value, start)) {
            case Some(units) => units
            case None => return cjguiMultilineLocateFailure("invalid_text_boundary")
        }
        let last = match (cjguiUtf8OffsetToUtf16(value, end)) {
            case Some(units) => units
            case None => return cjguiMultilineLocateFailure("invalid_text_boundary")
        }
        if ((start < value.size && !cjguiMultilineLocateBoundary(value, start)) ||
            (end != start && end < value.size && !cjguiMultilineLocateBoundary(value, end))) {
            return cjguiMultilineLocateFailure("invalid_text_boundary")
        }
        (first, last)
    }
    let result = internalRendererLocateComposableMultiline(facts.session, nodeId, resourceId, sceneVersion,
        value, start16, end16, preserveViewport)
    let installed = result == CJGUI_INTERNAL_RENDERER_OK
    let status = if (installed) {
        "installed"
    } else if (result == CJGUI_INTERNAL_RENDERER_TEXT_RANGE_INVALID) {
        "invalid_text_boundary"
    } else if (result == CJGUI_INTERNAL_RENDERER_SCENE_STALE ||
        result == CJGUI_INTERNAL_RENDERER_NODE_NOT_FOUND) {
        "stale_text_target"
    } else if (result == CJGUI_INTERNAL_RENDERER_SCENE_INPUT_PENDING) {
        "selection_busy"
    } else if (result == CJGUI_INTERNAL_RENDERER_TEXT_SERVICE_UNSUPPORTED) {
        "unsupported_backend"
    } else if (result == CJGUI_INTERNAL_RENDERER_GEOMETRY_EMPTY) {
        "text_target_clipped"
    } else {
        "selection_native_refused"
    }
    return CjguiMultilineLocateOutcome(status, if (installed) { Some(node) } else { None }, start16, end16)
}

func cjguiIsSplitSizeNavigation(text: String): Bool {
    return text == "left" || text == "right" || text == "up" || text == "down"
}

/// The keyboard size rule for a state-bound divider: the same ±8 nudge the
/// handwritten split uses, bounded by the framework's ONE rule against the
/// track the ACCEPTED scene really solved. Returns true when the size moved.
func cjguiApplySplitStateKeyboardStep(node: CjguiComposableUiLayoutNode, text: String): Bool {
    if (let Some(state) <- cjguiWindowSplitStateForDivider(node)) {
        let direction = if (text == "left" || text == "up") {
            -1
        } else if (text == "right" || text == "down") {
            1
        } else {
            0
        }
        if (direction == 0) {
            return false
        }
        // The nudge starts from the size the ACCEPTED scene really shows when
        // one exists, so a not-yet-solved request cannot compound.
        let before = if (state.acceptedTrack() > 0) {
            state.acceptedFirstSize()
        } else {
            state.firstSize()
        }
        // A bounded ±8 nudge: the ONE rule below still clamps it to the
        // accepted track and to both declared minimums.
        let requested = if (direction < 0) {
            if (before < 8) {
                0
            } else {
                before - 8
            }
        } else if (before > Int64.Max - 8) {
            Int64.Max
        } else {
            before + 8
        }
        let _ = state.applyAcceptedFirstSize(requested)
        return state.firstSize() != before
    }
    return false
}

func cjguiNativeSceneBatchDeadlineNs(budget: ?CjguiOwnerTurnBudget): UInt64 {
    if (let Some(value) <- budget) {
        let remaining = value.remainingMicroseconds()
        if (remaining <= 0) { return 1u64 }
        if (remaining > 1_000_000) { return 0u64 }
        let now = Int64(unsafe { cjgui_internal_renderer_owner_clock_ns() })
        return UInt64(now + remaining * 1000)
    }
    return 0u64
}

func cjguiStageNativeSemanticMetadata(writer: CjguiWindowSceneNodeWriter, session: UInt64, index: Int64,
    node: CjguiComposableUiLayoutNode): Int32 {
    return writer.stageSemanticMetadata(session, index, node)
}

/// Moves the TITLE focus inside ONE accepted tab group. Left/Right only move
/// the title focus; selecting a page stays the ordinary ACTIVATE interaction,
/// so an arrow can never switch a page by itself. Disabled titles are skipped
/// and both ends clamp, which keeps the rule deterministic for a person and
/// for a program (a press at the end is simply consumed). Returns the next
/// focusable title id, or -1 when the press moves nothing.
func cjguiTabsTitleNavigationTarget(scene: CjguiComposableUiScene, node: CjguiComposableUiLayoutNode,
    direction: String): Int64 {
    let state = match (node.tabsState) {
        case Some(value) => value
        case None => return -1
    }
    // The GROUP is the accepted tab container instance, identified by the
    // shared view-state object itself rather than by title text or a
    // controller-owned state machine.
    let groupIdentity = state.viewStateIdentity()
    let titles = ArrayList<CjguiComposableUiLayoutNode>()
    for (candidate in scene.nodes()) {
        if (!candidate.isTabTitle()) {
            continue
        }
        if (let Some(candidateState) <- candidate.tabsState) {
            if (candidateState.viewStateIdentity() == groupIdentity) {
                titles.add(candidate)
            }
        }
    }
    var current = -1
    var index = 0
    while (index < titles.size) {
        if (titles[index].nodeId == node.nodeId) {
            current = index
        }
        index += 1
    }
    if (current < 0) {
        return -1
    }
    let step = if (direction == "left") {
        -1
    } else {
        1
    }
    var next = current + step
    while (next >= 0 && next < titles.size && !titles[next].isEnabled) {
        next += step
    }
    if (next < 0 || next >= titles.size) {
        return -1
    }
    return titles[next].nodeId
}

/// Preflight of one stable-key reveal for an accepted virtual list. `failure`
/// is empty exactly when `declaration` and `state` are present; the caller
/// cancels a prepared candidate before the commit below re-resolves the source.
struct CjguiVirtualRevealPlan {
    let failure: String
    let declaration: ?CjguiComposableUiNode
    let state: ?CjguiComposableUiVirtualListState

    init(failure: String, declaration: ?CjguiComposableUiNode, state: ?CjguiComposableUiVirtualListState) {
        this.failure = failure
        this.declaration = declaration
        this.state = state
    }
}

func cjguiVirtualRevealPlan(scene: CjguiComposableUiScene, root: CjguiComposableUiNode, open: Bool,
    semanticId: String, itemKey: String, viewport: CjguiComposableUiScrollViewport): CjguiVirtualRevealPlan {
    if (!open || semanticId.isEmpty() || itemKey.isEmpty()) {
        return CjguiVirtualRevealPlan("virtual_reveal_invalid", None, None)
    }
    var targetId: Int64 = -1
    for (node in scene.nodes()) {
        if (node.semanticId == semanticId && node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA &&
            node.canReceiveFocus()) {
            targetId = node.nodeId
            break
        }
    }
    let declaration = match (cjguiWindowDeclaredNodeForId(root, targetId)) {
        case Some(value) => value
        case None => return CjguiVirtualRevealPlan("virtual_reveal_target_missing", None, None)
    }
    let declaredViewport = match (declaration.scrollViewport) {
        case Some(value) => value
        case None => return CjguiVirtualRevealPlan("virtual_reveal_viewport_missing", None, None)
    }
    if (!refEq(declaredViewport, viewport)) {
        return CjguiVirtualRevealPlan("virtual_reveal_viewport_mismatch", None, None)
    }
    let state = match (declaration.virtualListState()) {
        case Some(value) => value
        case None => return CjguiVirtualRevealPlan("virtual_reveal_source_missing", None, None)
    }
    let keyIsLive = if (let Some(source) <- declaration.variableHeightListSource()) {
        state.hasRevealKey(source, itemKey)
    } else if (let Some(source) <- declaration.virtualListSource()) {
        state.hasRevealKey(source, itemKey)
    } else { false }
    if (!keyIsLive) {
        return CjguiVirtualRevealPlan("virtual_reveal_key_missing", None, None)
    }
    return CjguiVirtualRevealPlan("", declaration, state)
}

/// The commit half of the reveal. A rollback may change the source, so it is
/// resolved again here; no stale index from the preflight is used to mutate the
/// view state. True means the view request was accepted.
func cjguiVirtualRevealCommit(declaration: CjguiComposableUiNode,
    state: CjguiComposableUiVirtualListState, itemKey: String,
    viewport: CjguiComposableUiScrollViewport): Bool {
    let found = if (let Some(source) <- declaration.variableHeightListSource()) {
        state.revealKey(source, itemKey)
    } else if (let Some(source) <- declaration.virtualListSource()) {
        state.revealKey(source, itemKey)
    } else { false }
    if (!found) {
        return false
    }
    viewport.stopInertialScroll()
    let _ = viewport.requestOffset(state.scrollOffset())
    state.completeRevealViewportRequest(viewport)
    return true
}

func cjguiInstalledRangeRegistrationApplies(node: CjguiComposableUiLayoutNode, ownedNodeId: Int64,
    ownedResourceId: Int64, deltaDelivery: Bool): Bool {
    return internalRendererSourceRangeSupported() && deltaDelivery &&
        node.nodeId == ownedNodeId && node.resourceId == ownedResourceId &&
        node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
}

func cjguiInstallRegisterTraceLine(origin: String, pendingRestoreId: Int64, transferId: UInt64,
    proxyGeneration: UInt64, legacyVersion: Int64, bindingEpoch: UInt64, nodeId: Int64): String {
    return "CJGUI_INSTALL_REGISTER caller=${origin} pending=${pendingRestoreId} transfer=${transferId} proxy=${proxyGeneration} legacy_version=${legacyVersion} binding=${bindingEpoch} node=${nodeId}"
}

/// Installs logical focus into the live native scene and restores an accepted page selection.
class CjguiWindowFocusNavigation {
    private let focusPublication: CjguiWindowFocusPublication
    private let focusRegistration: CjguiWindowFocusRegistration
    private let focusRequests: CjguiWindowFocusRequests
    private let scrollState: CjguiWindowScrollState
    private let acceptedSemanticBindings: CjguiWindowSemanticBindings
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let nativeOutcome: CjguiWindowNativeOutcome
    private let pageFocus: CjguiWindowPageFocus
    private let projectedFocus: CjguiWindowFocusState
    private let scenes: CjguiWindowScenePublication

    init(focusPublication: CjguiWindowFocusPublication, focusRegistration: CjguiWindowFocusRegistration,
        nativeLifetime: CjguiWindowNativeLifetime, nativeOutcome: CjguiWindowNativeOutcome,
        pageFocus: CjguiWindowPageFocus, projectedFocus: CjguiWindowFocusState,
        scenes: CjguiWindowScenePublication, focusRequests: CjguiWindowFocusRequests,
        scrollState: CjguiWindowScrollState, acceptedSemanticBindings: CjguiWindowSemanticBindings,
        identityRegistry: CjguiComposableUiIdentityRegistry) {
        this.focusPublication = focusPublication
        this.focusRegistration = focusRegistration
        this.focusRequests = focusRequests
        this.scrollState = scrollState
        this.acceptedSemanticBindings = acceptedSemanticBindings
        this.identityRegistry = identityRegistry
        this.nativeLifetime = nativeLifetime
        this.nativeOutcome = nativeOutcome
        this.pageFocus = pageFocus
        this.projectedFocus = projectedFocus
        this.scenes = scenes
    }

    func focusProjectedNode(nodeId: Int64, rememberBookmark!: Bool = true): Bool {
        let node = scenes.input.nodeForId(nodeId)
        if (node.nodeId != nodeId || !node.canReceiveFocus()) {
            nativeOutcome.recordFailure("focus_target_unavailable")
            return false
        }
        nativeOutcome.recordFailure("focus_target_geometry_unavailable")
        let geometryFailure = cjguiProjectedFocusGeometryFailure(scenes.input, node)
        if (!geometryFailure.isEmpty()) {
            nativeOutcome.recordFailure(geometryFailure)
            return false
        }
        let status = focusRegistration.focusNativeStatus(nodeId)
        nativeOutcome.recordStatus(status)
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            nativeOutcome.recordFailure(cjguiFocusNativeFailureName(status))
            return false
        }
        nativeOutcome.recordFailure("none")
        focusPublication.recordProjectedFocus(node, rememberBookmark: rememberBookmark)
        return true
    }

    /// Runs on every accepted scene. A tab container whose ACTIVE page changed in
    /// THIS scene is a real page switch (pointer, keyboard, AX or a public
    /// `select`), and only then does that page restore its bookmark. A background
    /// business write cannot change the active page, so it can never steal focus.
    func restorePageFocusAfterAcceptedScene(allowRestore!: Bool = true): Unit {
        let switched = pageFocus.publishActivePages(scenes.input)
        if (!allowRestore) { return }
        for (entry in switched) {
            restorePageFocusFor(entry[0], entry[1])
        }
    }

    /// Applies the bookmark of the page a person just switched TO. It validates the
    /// recorded identity against the ACCEPTED scene and bounds the stale selection
    /// against the value the OWNER has now. An identity that was rebound, disabled
    /// or removed keeps the title focus instead, which is the legal fallback.
    private func restorePageFocusFor(groupIdentity: Int64, pageKey: String): Unit {
        let record = pageFocus.bookmarkFor(groupIdentity, pageKey)
        if (record.isNone()) {
            return
        }
        let bookmark = record.getOrThrow()
        let current = scenes.input.nodeForId(bookmark.nodeId)
        if (current.nodeId != bookmark.nodeId || current.resourceId != bookmark.resourceId || current.nodeKind != bookmark
            .nodeKind || !current.canReceiveFocus()) {
            return
        }
        let context = cjguiPageContextForNode(scenes.input, scenes.root, current)
        if (context.isNone()) {
            return
        }
        let resolved = context.getOrThrow()
        if (resolved[0] != groupIdentity || resolved[1] != pageKey) {
            return
        }
        if (!focusProjectedNode(current.nodeId, rememberBookmark: false)) {
            return
        }
        // The position is bounded by the value the owner has NOW; the value itself
        // is never replayed from the bookmark.
        let bounded = cjguiBoundedBookmarkSelection(bookmark, current.value)
        let start = bounded[0]
        let end = bounded[1]
        let nativeSelection = internalRendererRestoreComposableSelection(nativeLifetime.sessionToken, current.nodeId,
            current.resourceId, current.nodeKind, scenes.input.version, current.value, start, end,
            preserveViewport: current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        nativeOutcome.recordStatus(nativeSelection[0])
        if (nativeSelection[0] != CJGUI_INTERNAL_RENDERER_OK) {
            return
        }
        projectedFocus.recordSelection(nativeSelection[1], nativeSelection[2])
        // Publish only the selection actually accepted by the native input proxy.
        focusPublication.refreshPageFocusBookmark(current)
        focusPublication.recordInteraction()
    }

    func finishInputFocus(projectionPending: Bool, prefix: CjguiMacActivationPrefixGate,
        contextMenu: CjguiWindowContextMenu): Bool {
        var requiresProjection = projectionPending
        // The native focus/activation pair is emitted adjacently for one
        // pointer-down. An unmatched suppression expires with this FIFO turn.
        if (!prefix.pending()) {
            contextMenu.clearOutsideActivation()
            if (focusRequests.pairedRevealNode() >= 0) {
                if (projectedFocus.nodeId == focusRequests.pairedRevealNode()) {
                    requiresProjection = this.revealAcceptedNodeIfNeeded(focusRequests.pairedRevealNode()) || requiresProjection
                }
                focusRequests.clearPairedReveal()
            }
        }
        cjguiOwnerTraceBoundary(nativeLifetime.sessionToken, 0u64, 307u32, 0u32, 0u32, 0u64, UInt64.Max)
        focusRegistration.finishPendingSourceHandoffIfAllowed(prefix.pending())
        cjguiOwnerTraceBoundary(nativeLifetime.sessionToken, 0u64, 308u32, 0u32, 0u32, 0u64, UInt64.Max)
        return requiresProjection
    }

    func revealAcceptedNodeIfNeeded(nodeId: Int64): Bool {
        return scrollState.revealAcceptedNodeIfNeeded(scenes.input, nodeId)
    }

    func focusAcceptedNodeById(nodeId: Int64, ownerTurns: CjguiWindowOwnerTurns,
        candidateCancellation: CjguiWindowCandidateCancellation, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let phaseStarted = ownerTurns.ownerPhaseStarted()
        try {
        focusRequests.clearSemanticTarget()
        if (!nativeLifetime.isOpen || nodeId < 0) {
            nativeOutcome.recordFailure("focus_request_invalid")
            return false
        }
        let target = cjguiFocusTargetPlan(scenes.input, nodeId, missingFailure: "focus_target_missing")
        if (target.failure.size > 0) {
            nativeOutcome.recordFailure(target.failure)
            return false
        }
        candidateCancellation.cancel("accepted_focus")
        if (this.revealAcceptedNodeIfNeeded(target.node.nodeId)) {
            cjguiRememberDeferredFocus(projectionRefresh, focusRequests, target.node,
                acceptedSemanticBindings.currentEpoch(target.node))
            return true
        }
        return this.focusProjectedNode(target.node.nodeId)
        } finally {
            ownerTurns.traceOwnerPhase("focus_accepted", phaseStarted)
        }
    }

    func installAcceptedMultilineSelection(schedule: CjguiWindowEventSchedule,
        selectionRestore: CjguiWindowSelectionRestoreState, transfer: CjguiWindowSelectionTransfer,
        textBinding: CjguiWindowTextBinding, layerFocus: CjguiWindowLayerFocus, nodeId: Int64, resourceId: Int64,
        sceneVersion: Int64,
        value: String, start: Int64, end: Int64, preserveViewport!: Bool): String {
        if (!nativeLifetime.isOpen || nativeLifetime.closeStopsNewOwnerWork()) { return "window_unavailable" }
        if (sceneVersion <= 0 || sceneVersion != scenes.input.version) { return "stale_scene" }
        if (schedule.blocksMultilineSelection(selectionRestore, transfer)) { return "selection_busy" }
        let outcome = cjguiInstallAcceptedMultilineSelection(CjguiMultilineLocateFacts(
            scenes.input, nativeLifetime.sessionToken, textBinding.surface.nodeId, textBinding.surface.resourceId,
            textBinding.session.isSome(), projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind,
            layerFocus.modalLayerId()), nodeId, resourceId, sceneVersion, value, start, end,
            preserveViewport)
        if (let Some(node) <- outcome.node) {
            focusPublication.rememberInteraction(node, CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED,
                outcome.start16, outcome.end16)
        }
        return outcome.status
    }

    func focusScopedNode(scope: CjguiComposableUiIdentityScope, localKey: String, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        focusRequests.clearSemanticTarget()
        let nodeId = cjguiScopedFocusNodeId(identityRegistry, scope, localKey)
        if (nodeId >= 0 && this.revealAcceptedNodeIfNeeded(nodeId)) {
            // The reveal commit satisfies this SAME request; keyboard navigation
            // must reach an editor below the fold instead of silently doing nothing.
            cjguiRememberScopedFocus(projectionRefresh, focusRequests, scope, localKey, refresh: true)
            return false
        }
        if (nodeId < 0) {
            // The row may only exist once the scene that materializes it has
            // been accepted, so retry right after the next commit.
            cjguiRememberScopedFocus(projectionRefresh, focusRequests, scope, localKey)
            return false
        }
        focusRequests.clearScopedFocus()
        return this.focusProjectedNode(nodeId)
    }

    func focusAcceptedSemanticNode(semanticId: String, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        focusRequests.resetSemanticFocus()
        if (!nativeLifetime.isOpen || semanticId.size == 0) {
            nativeOutcome.recordFailure("focus_request_invalid")
            return false
        }
        let found = cjguiSemanticFocusTarget(scenes.input, semanticId)
        if (found.isNone()) {
            nativeOutcome.recordFailure("focus_semantic_target_missing")
            return false
        }
        let target = found.getOrThrow()
        focusRequests.clearScopedFocus()
        if (this.revealAcceptedNodeIfNeeded(target.nodeId)) {
            focusRequests.rememberSemanticFocus(target, acceptedSemanticBindings.currentEpoch(target))
            projectionRefresh.request()
            return true
        }
        if (this.focusProjectedNode(target.nodeId)) {
            return true
        }
        if (nativeOutcome.failure == "focus_native_unavailable" &&
            focusRequests.semanticRetryAllowed()) {
            focusRequests.rememberSemanticFocus(target, acceptedSemanticBindings.currentEpoch(target))
            projectionRefresh.request()
        }
        return false
    }

    func focusLayerInitialNode(nodeId: Int64, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let target = cjguiFocusTargetPlan(scenes.input, nodeId, missingFailure: "focus_target_unavailable")
        if (target.failure.size > 0) {
            nativeOutcome.recordFailure(target.failure)
            return false
        }
        if (this.revealAcceptedNodeIfNeeded(nodeId)) {
            cjguiRememberDeferredFocus(projectionRefresh, focusRequests, target.node,
                acceptedSemanticBindings.currentEpoch(target.node), fresh: true)
            return true
        }
        return this.focusProjectedNode(nodeId)
    }

    /// Satisfy a scoped focus request whose row was not in the accepted scene yet.
    func finishCandidateFocus(authorFocusSuperseded: Bool, projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        if (authorFocusSuperseded) {
            focusRequests.clearScopedFocus()
            focusRequests.resetSemanticFocus()
        } else {
            this.flushPendingScopedFocus(projectionRefresh)
            this.flushPendingSemanticFocus(projectionRefresh)
        }
    }

    func flushPendingScopedFocus(projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        if (let Some((scope, key)) <- focusRequests.takeScopedFocus()) {
            let _ = this.focusScopedNode(scope, key, projectionRefresh)
        }
    }

    func flushPendingSemanticFocus(projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        if (!focusRequests.hasPendingSemanticFocus()) { return }
        focusRequests.flushPendingSemanticFocus(scenes.input, acceptedSemanticBindings, this, nativeOutcome, projectionRefresh)
    }

    func restoreFocusAfterProjectionChange(previousScene: CjguiComposableUiScene,
        scrollOffsets: ?ArrayList<(CjguiComposableUiScrollViewport, Int64)>, readingLayout: Bool,
        caretInput: CjguiWindowCaretInput, ownerHandoff: CjguiWindowOwnerHandoff,
        projectionRefresh: CjguiWindowProjectionRefresh, refreshState: CjguiWindowRefreshState,
        focusScrollTrace: CjguiWindowFocusScrollTracer, ownerTurns: CjguiWindowOwnerTurns): Unit {
        if (projectedFocus.nodeId < 0) {
            return
        }
        let current = scenes.input.nodeForId(projectedFocus.nodeId)
        if (current.nodeId == projectedFocus.nodeId && current.resourceId == projectedFocus.resourceId && current.nodeKind ==
            projectedFocus.nodeKind && current.canReceiveFocus()) {
            let prior = previousScene.nodeForId(projectedFocus.nodeId)
            // A surviving identity can move beyond the accepted viewport after
            // an owner reorder or a preceding paragraph's size change. Finish
            // the existing reveal/focus protocol before that target is used.
            if (!focusRequests.hasPendingSemanticFocus() && prior.nodeId == current.nodeId &&
                prior.semanticId == current.semanticId && prior.semanticIncarnation == current.semanticIncarnation &&
                prior.fieldId == current.fieldId && prior.resourceId == current.resourceId &&
                (prior.bounds.x != current.bounds.x || prior.bounds.y != current.bounds.y)) {
                let explained = scrollState.focusMovedOnlyByAcceptedScroll(prior, current, scrollOffsets)
                if (focusScrollTrace.isFocusScrollActive()) {
                    focusScrollTrace.traceFocusScrollLine("restore_decision", "focus=${current.nodeId}:${current.resourceId} " +
                        "accepted_scroll_explains=${explained} pending_focus=false",
                        nativeLifetime.windowIdentity, nativeLifetime.sessionToken, cjguiFocusScrollTurnIdentity(ownerTurns.budget),
                        refreshState.epoch)
                }
                if (!explained && !readingLayout) {
                    let epochBefore = refreshState.epoch
                    let revealed = this.revealAcceptedNodeIfNeeded(current.nodeId)
                    if (revealed) {
                        focusRequests.rememberSemanticFocus(current, acceptedSemanticBindings.currentEpoch(current), fresh: true)
                        projectionRefresh.request()
                    }
                    if (focusScrollTrace.isFocusScrollActive()) {
                        focusScrollTrace.traceFocusScrollLine("restore_reveal", "focus=${current.nodeId}:${current.resourceId} " +
                            "revealed=${revealed} epoch_before=${epochBefore} epoch_after=${refreshState.epoch}",
                            nativeLifetime.windowIdentity, nativeLifetime.sessionToken, cjguiFocusScrollTurnIdentity(ownerTurns.budget),
                            refreshState.epoch)
                    }
                }
            }
            return
        }
        // Reusing a raw node id for a different resource/kind is an identity
        // rebind, not a disabled/deleted continuation. Do not carry focus,
        // selection or a pending platform text target into that new object.
        if (current.nodeId == projectedFocus.nodeId && (current.resourceId != projectedFocus.resourceId || current.nodeKind !=
            projectedFocus.nodeKind)) {
            focusPublication.clearProjectedFocus()
            return
        }
        // A completed owner edit can temporarily omit the old presentation
        // while its real installed A still owns the responder and FIFO. This
        // is parked input responsibility, not focus on an accepted paint node.
        if (current.nodeId != projectedFocus.nodeId && caretInput.hasParkedOwnerTextFocus(ownerHandoff)) { return }
        let candidate = cjguiFindFocusFallbackCandidate(previousScene, scenes.input, projectedFocus.nodeId,
            projectedFocus.resourceId, projectedFocus.nodeKind)
        if (candidate.isSome()) {
            let selected = candidate.getOrThrow()
            if (this.revealAcceptedNodeIfNeeded(selected.nodeId)) {
                // Reuse the bounded accepted-focus continuation. A valid
                // fallback in overscan still needs its existing reveal.
                focusRequests.rememberSemanticFocus(selected, acceptedSemanticBindings.currentEpoch(selected), fresh: true)
                focusRequests.clearScopedFocus()
                projectionRefresh.request()
                return
            }
            if (this.focusProjectedNode(selected.nodeId)) {
                return
            }
        }
        focusPublication.clearProjectedFocus()
    }

    func revealVirtualListItem(semanticId: String, itemKey: String, viewport: CjguiComposableUiScrollViewport,
        candidateCancellation: CjguiWindowCandidateCancellation, projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        let plan = cjguiVirtualRevealPlan(scenes.input, scenes.root, nativeLifetime.isOpen, semanticId, itemKey,
            viewport)
        if (plan.failure.size > 0) {
            nativeOutcome.recordFailure(plan.failure)
            return false
        }
        let declaration = match (plan.declaration) {
            case Some(value) => value; case None => return false
        }
        let state = match (plan.state) {
            case Some(value) => value; case None => return false
        }
        // A rollback may change the source. Resolve again after cancellation;
        // no stale index from the preflight is used to mutate the view state.
        candidateCancellation.cancel("virtual_list_key_reveal")
        if (!cjguiVirtualRevealCommit(declaration, state, itemKey, viewport)) {
            nativeOutcome.recordFailure("virtual_reveal_key_missing")
            return false
        }
        projectionRefresh.request()
        return true
    }
}
