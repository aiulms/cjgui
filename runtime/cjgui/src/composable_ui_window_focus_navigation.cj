package cjgui

import std.collection.*

// Split/tabs keyboard navigation, virtual-list item reveal, multiline
// selection locate/install and native focus / installed-range registration
// helpers (extracted from composable_ui_window.cj). Every declaration here is
// package-private and stateless: the window gathers its own private facts and
// applies the returned value, so no helper allocates a closure.

/// Accepted window facts for locating or restoring one multiline selection.
/// `available` merges open/close, `busy` merges the outstanding scene, input
/// and prefix gates that were ORed at the call site.
struct CjguiMultilineLocateFacts {
    let available: Bool
    let busy: Bool
    let scene: CjguiComposableUiScene
    let session: UInt64
    let ownedNodeId: Int64
    let ownedResourceId: Int64
    let ownedActive: Bool
    let focusedNodeId: Int64
    let focusedResourceId: Int64
    let focusedNodeKind: Int64
    let modalLayerId: String

    init(available: Bool, busy: Bool, scene: CjguiComposableUiScene, session: UInt64,
        ownedNodeId: Int64, ownedResourceId: Int64, ownedActive: Bool, focusedNodeId: Int64,
        focusedResourceId: Int64, focusedNodeKind: Int64, modalLayerId: String) {
        this.available = available
        this.busy = busy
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
    let installed: Bool
    let start16: Int64
    let end16: Int64

    init(status: String, installed: Bool, start16: Int64, end16: Int64) {
        this.status = status
        this.installed = installed
        this.start16 = start16
        this.end16 = end16
    }
}

func cjguiMultilineLocateFailure(status: String): CjguiMultilineLocateOutcome {
    return CjguiMultilineLocateOutcome(status, false, -1, -1)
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
    if (!facts.available) { return cjguiMultilineLocateFailure("window_unavailable") }
    if (sceneVersion <= 0 || sceneVersion != facts.scene.version) {
        return cjguiMultilineLocateFailure("stale_scene")
    }
    if (facts.busy) { return cjguiMultilineLocateFailure("selection_busy") }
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
    return CjguiMultilineLocateOutcome(status, installed, start16, end16)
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

/// ONE tab view intent, shared by pointer activation and the keyboard: a title
/// whose container bound shared tab view state is owned by the framework, so
/// switching a page never invents a business write and never depends on which
/// author built the container. `owned` means the intent is consumed by the
/// framework; `bookmarkFocused` means the page being LEFT still owns the
/// focused node, so the caller refreshes its bookmark before the selection.
struct CjguiTabsActivationPlan {
    let owned: Bool
    let bookmarkFocused: Bool

    init(owned: Bool, bookmarkFocused: Bool) {
        this.owned = owned
        this.bookmarkFocused = bookmarkFocused
    }
}

func cjguiTabsActivationPlan(node: CjguiComposableUiLayoutNode, focusedNodeId: Int64,
    scene: CjguiComposableUiScene): CjguiTabsActivationPlan {
    if (!node.isTabTitle() || !node.isEnabled || node.tabsState.isNone()) {
        return CjguiTabsActivationPlan(false, false)
    }
    if (focusedNodeId >= 0) {
        let focused = scene.nodeForId(focusedNodeId)
        if (focused.nodeId == focusedNodeId) {
            return CjguiTabsActivationPlan(true, true)
        }
    }
    return CjguiTabsActivationPlan(true, false)
}

/// The single page-selection step of the tab intent. The active page moves
/// inside the shared view state; an already active page is simply consumed.
func cjguiApplyTabsActivationSelection(node: CjguiComposableUiLayoutNode): Unit {
    if (let Some(state) <- node.tabsState) {
        let _ = state.select(node.tabsPageKey)
    }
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

/// Accepted window/binding facts for the joint installed-range query.
struct CjguiJointSourceRegistrationFacts {
    let session: UInt64
    let instance: UInt64
    let bindingEpoch: UInt64
    let installedGeneration: UInt64
    let sceneVersion: Int64
    let transfer: ?CjguiSelectionTransferProofContext
    let completed: ?CjguiInstalledSelectionCompletion

    init(session: UInt64, instance: UInt64, bindingEpoch: UInt64, installedGeneration: UInt64,
        sceneVersion: Int64, transfer: ?CjguiSelectionTransferProofContext,
        completed: ?CjguiInstalledSelectionCompletion) {
        this.session = session
        this.instance = instance
        this.bindingEpoch = bindingEpoch
        this.installedGeneration = installedGeneration
        this.sceneVersion = sceneVersion
        this.transfer = transfer
        this.completed = completed
    }
}

// A committed common installation owns its native adapter. Legacy chain
// absence cannot authorize replacing it. A stale common proof waits for
// the common recovery path; it never falls through to first-focus arm.
func cjguiJointSourceRegistrationStatus(node: CjguiComposableUiLayoutNode,
    facts: CjguiJointSourceRegistrationFacts): ?Int32 {
    if (!internalRendererInstalledRangeSupported()) { return None }
    let context = match (facts.transfer) {
        case Some(value) => value; case None => return None
    }
    let completed = match (facts.completed) {
        case Some(value) => value; case None => return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
    }
    if (!context.active || completed.transferId != context.candidate.transferId ||
        context.receipt.transferId != completed.transferId ||
        completed.windowSession != facts.session || completed.windowInstanceToken != facts.instance ||
        completed.rendererSessionGeneration != facts.installedGeneration ||
        completed.targetBindingEpoch != facts.bindingEpoch ||
        completed.targetNodeId != node.nodeId || completed.targetResourceId != node.resourceId ||
        completed.targetNodeKind != node.nodeKind || completed.targetBody != node.value ||
        completed.targetSceneVersion != facts.sceneVersion ||
        completed.targetProxyGeneration != context.receipt.proxyGeneration ||
        completed.targetSelectionRevision != context.receipt.selectionRevision) {
        return Some(CJGUI_INTERNAL_RENDERER_SCENE_STALE)
    }
    let actual = match (internalRendererActiveInstalledRangeReceipt(facts.session, completed.transferId)) {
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

/// True when this node is the accepted source-owned multiline editor, so the
/// native focus must carry an installed range instead of a plain focus.
func cjguiNativeFocusSourceOwned(node: CjguiComposableUiLayoutNode, nodeId: Int64, ownedNodeId: Int64,
    ownedResourceId: Int64, deltaDelivery: Bool): Bool {
    return internalRendererSourceRangeSupported() && deltaDelivery &&
        nodeId == ownedNodeId && node.resourceId == ownedResourceId &&
        node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
}

/// One armed first-focus basis: `status` is OK exactly when `basis` is present.
struct CjguiNativeFocusArmedBasis {
    let status: Int32
    let basis: ?CjguiInstalledRangeBasis

    init(status: Int32, basis: ?CjguiInstalledRangeBasis) {
        this.status = status
        this.basis = basis
    }
}

func cjguiNativeFocusArmBasis(session: CjguiTextSession, node: CjguiComposableUiLayoutNode, nodeId: Int64,
    windowSession: UInt64, sceneVersion: Int64, instance: UInt64, bindingEpoch: UInt64,
    nonce: UInt64): CjguiNativeFocusArmedBasis {
    let basis = match (session.freezeInstalledRangeBasis(nonce, instance, bindingEpoch)) {
        case Some(value) => value
        case None => return CjguiNativeFocusArmedBasis(CJGUI_INTERNAL_RENDERER_SCENE_STALE, None)
    }
    if (basis.text != node.value || internalRendererArmInstalledRange(windowSession, basis,
        UInt64(sceneVersion), UInt64(nodeId), node.resourceId) != CJGUI_INTERNAL_RENDERER_OK) {
        return CjguiNativeFocusArmedBasis(CJGUI_INTERNAL_RENDERER_SCENE_STALE, None)
    }
    return CjguiNativeFocusArmedBasis(CJGUI_INTERNAL_RENDERER_OK, Some(basis))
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