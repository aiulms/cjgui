package cjgui

import std.collection.*

/// Retains accepted focus requests across one or more scene commits.
class CjguiWindowFocusRequests {
    private var deferredPairRevealNode: Int64 = -1
    private var pendingScopedFocusScope: ?CjguiComposableUiIdentityScope = None
    private var pendingScopedFocusKey: String = ""
    private var pendingSemanticFocusNode: ?CjguiComposableUiLayoutNode = None
    private var pendingSemanticFocusAttempts: Int64 = 0
    private var pendingSemanticFocusBindingEpoch: UInt64 = 0u64
    // A bounded package-local seam lets production focus transitions observe
    // controlled native outcomes in tests. Empty by default, so release paths
    // always call the real renderer bridge.
    private var focusNativeTestStatuses: ArrayList<Int32> = ArrayList<Int32>()
    private var focusNativeTestIndex: Int64 = 0
    private var focusNativeTestCalls: Int64 = 0

    func pairedRevealNode(): Int64 { return deferredPairRevealNode }
    func deferPairedReveal(nodeId: Int64): Unit { deferredPairRevealNode = nodeId }
    func clearPairedReveal(): Unit { deferredPairRevealNode = -1 }

    func takeScopedFocus(): ?(CjguiComposableUiIdentityScope, String) {
        if (let Some(scope) <- pendingScopedFocusScope) {
            let key = pendingScopedFocusKey
            clearScopedFocus()
            return Some((scope, key))
        }
        return None
    }

    func flushPendingSemanticFocus(nativeInputScene: CjguiComposableUiScene,
        bindings: CjguiWindowSemanticBindings, navigation: CjguiWindowFocusNavigation,
        nativeOutcome: CjguiWindowNativeOutcome, projectionRefresh: CjguiWindowProjectionRefresh): Unit {
        if (let Some(prior) <- pendingSemanticFocusNode) {
            let current = nativeInputScene.nodeForId(prior.nodeId)
            if (current.nodeId == prior.nodeId && current.semanticId == prior.semanticId &&
                current.layerId == prior.layerId &&
                current.semanticIncarnation == prior.semanticIncarnation && current.actionName == prior.actionName &&
                current.fieldId == prior.fieldId && current.resourceId == prior.resourceId &&
                current.operationActionName == prior.operationActionName &&
                current.operationResourceId == prior.operationResourceId &&
                cjguiFocusBindingEpochMatches(pendingSemanticFocusBindingEpoch,
                    bindings.currentEpoch(current)) &&
                current.canReceiveFocus()) {
                if (navigation.revealAcceptedNodeIfNeeded(current.nodeId)) {
                    pendingSemanticFocusAttempts = cjguiFocusNextAttemptCount(pendingSemanticFocusAttempts, false)
                    if (cjguiFocusRetryAllowed(pendingSemanticFocusAttempts, false)) {
                        pendingSemanticFocusNode = Some(current)
                        pendingSemanticFocusBindingEpoch = bindings.currentEpoch(current)
                        projectionRefresh.request()
                    } else {
                        pendingSemanticFocusNode = None
                        pendingSemanticFocusAttempts = 0
                        nativeOutcome.recordFailure("focus_reveal_retry_exhausted")
                    }
                    return
                }
                if (navigation.focusProjectedNode(current.nodeId)) {
                    pendingSemanticFocusNode = None
                    pendingSemanticFocusAttempts = cjguiFocusNextAttemptCount(pendingSemanticFocusAttempts, true)
                    return
                }
                pendingSemanticFocusAttempts = cjguiFocusNextAttemptCount(pendingSemanticFocusAttempts, false)
                if (nativeOutcome.failure == "focus_native_unavailable" &&
                    cjguiFocusRetryAllowed(pendingSemanticFocusAttempts, false)) {
                    pendingSemanticFocusNode = Some(current)
                    pendingSemanticFocusBindingEpoch = bindings.currentEpoch(current)
                    projectionRefresh.request()
                } else {
                    pendingSemanticFocusNode = None
                    pendingSemanticFocusAttempts = 0
                    if (nativeOutcome.failure == "focus_target_fully_clipped") {
                        nativeOutcome.recordFailure("focus_reveal_did_not_expose_target")
                    } else if (nativeOutcome.failure == "focus_native_unavailable") {
                        nativeOutcome.recordFailure("focus_native_retry_exhausted")
                    }
                }
            } else {
                pendingSemanticFocusNode = None
                pendingSemanticFocusAttempts = 0
                nativeOutcome.recordFailure("focus_binding_replaced")
            }
        }
    }

    func nextNativeTestStatus(): ?Int32 {
        focusNativeTestCalls += 1
        if (focusNativeTestIndex < focusNativeTestStatuses.size) {
            let status = focusNativeTestStatuses[focusNativeTestIndex]
            focusNativeTestIndex += 1
            return Some(status)
        }
        return None
    }

    func setNativeTestStatuses(statuses: ArrayList<Int32>): Unit {
        focusNativeTestStatuses.clear()
        for (status in statuses) {
            focusNativeTestStatuses.add(status)
        }
        focusNativeTestIndex = 0
        focusNativeTestCalls = 0
    }

    func rememberScopedFocus(scope: CjguiComposableUiIdentityScope, localKey: String): Unit {
        pendingScopedFocusScope = Some(scope)
        pendingScopedFocusKey = localKey
    }

    func clearScopedFocus(): Unit {
        pendingScopedFocusScope = None
        pendingScopedFocusKey = ""
    }

    func rememberSemanticFocus(node: CjguiComposableUiLayoutNode, bindingEpoch: UInt64,
        fresh!: Bool = false): Unit {
        pendingSemanticFocusNode = Some(node)
        pendingSemanticFocusAttempts = cjguiFocusNextAttemptCount(if (fresh) { 0 } else { pendingSemanticFocusAttempts }, false)
        pendingSemanticFocusBindingEpoch = bindingEpoch
    }

    func clearSemanticTarget(): Unit { pendingSemanticFocusNode = None }

    func resetSemanticFocus(): Unit {
        pendingSemanticFocusNode = None
        pendingSemanticFocusAttempts = 0
        pendingSemanticFocusBindingEpoch = 0u64
    }

    func hasPendingScopedFocus(): Bool { return pendingScopedFocusScope.isSome() }
    func hasPendingSemanticFocus(): Bool { return pendingSemanticFocusNode.isSome() }
    func semanticRetryAllowed(): Bool { return cjguiFocusRetryAllowed(pendingSemanticFocusAttempts, false) }
    func nativeTestCalls(): Int64 { return focusNativeTestCalls }
}

/// Each accepted tab page can retain its bounded focus bookmark.
class CjguiWindowPageFocus {
    // B2: the last VALID focus/selection of a page, per (tab container instance,
    // page key). Hiding a page keeps its identity, so switching away and back must
    // present the person's own place again instead of an empty editor. The record
    // is a bounded VIEW bookmark: it stores no business value, and it is applied
    // only by an explicit tab switch, never by a background write.
    private var pageFocusBookmarks: ArrayList<CjguiComposableUiPageFocusBookmark> = ArrayList<CjguiComposableUiPageFocusBookmark>()
    // The ACTIVE page of each accepted tab container, keyed by the container's
    // view-state identity. A commit that changes one of these is a page SWITCH,
    // and only such a switch may move focus back into a page.
    private var acceptedActivePageKeys: HashMap<Int64, String> = HashMap<Int64, String>()

    // Modal/text return keeps its independently guarded window identity.
    private var lastTextFocus: ?CjguiComposableUiPageFocusBookmark = None

    func lastTextBookmark(): ?CjguiComposableUiPageFocusBookmark { return lastTextFocus }

    func rememberTextFocus(node: CjguiComposableUiLayoutNode, selectionStart: Int64, selectionEnd: Int64,
        windowSessionIdentity: String): Unit {
        lastTextFocus = Some(CjguiComposableUiPageFocusBookmark(0, "", node.nodeId, node.resourceId,
            node.nodeKind, selectionStart, selectionEnd, cjguiSelectionUtf16Length(node.value),
            windowSession: windowSessionIdentity, semanticId: node.semanticId,
            semanticIncarnation: node.semanticIncarnation, fieldId: node.fieldId,
            operationResourceId: node.operationResourceId, operationActionName: node.operationActionName,
            modalBody: if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT) { node.value } else { "" }))
    }

    func rememberFocusedPage(node: CjguiComposableUiLayoutNode, input: CjguiComposableUiScene,
        root: CjguiComposableUiNode, focus: CjguiWindowFocusState): Unit {
        let context = cjguiPageContextForNode(input, root, node)
        if (context.isNone()) { return }
        let (group, key) = context.getOrThrow()
        rememberBookmark(CjguiComposableUiPageFocusBookmark(group, key, node.nodeId, node.resourceId,
            node.nodeKind, focus.selectionStart, focus.selectionEnd, cjguiSelectionUtf16Length(node.value)))
    }

    private func rememberBookmark(bookmark: CjguiComposableUiPageFocusBookmark): Unit {
        var index = 0
        while (index < pageFocusBookmarks.size) {
            let existing = pageFocusBookmarks[index]
            if (existing.groupIdentity == bookmark.groupIdentity && existing.pageKey == bookmark.pageKey) {
                pageFocusBookmarks[index] = bookmark
                return
            }
            index += 1
        }
        // Bounded: the oldest bookmark is dropped, so a long-lived window with
        // many tab containers keeps a fixed amount of view state.
        while (pageFocusBookmarks.size >= 8) {
            pageFocusBookmarks.remove(at: 0)
        }
        pageFocusBookmarks.add(bookmark)
    }

    func publishActivePages(nativeInputScene: CjguiComposableUiScene): ArrayList<(Int64, String)> {
        let nextActive = HashMap<Int64, String>()
        let switched = ArrayList<(Int64, String)>()
        for (node in nativeInputScene.nodes()) {
            if (!node.isTabPage() || !node.tabsPageActive) {
                continue
            }
            let state = match (node.tabsState) {
                case Some(value) => value
                case None => continue
            }
            let group = state.viewStateIdentity()
            nextActive.add(group, node.tabsPageKey)
            let previous = acceptedActivePageKeys.get(group)
            let changed = match (previous) {
                case Some(value) => value != node.tabsPageKey
                case None => false
            }
            if (changed) {
                switched.add((group, node.tabsPageKey))
            }
        }
        acceptedActivePageKeys = nextActive
        return switched
    }

    func bookmarkFor(groupIdentity: Int64, pageKey: String): ?CjguiComposableUiPageFocusBookmark {
        var record: ?CjguiComposableUiPageFocusBookmark = None
        for (candidate in pageFocusBookmarks) {
            if (candidate.groupIdentity == groupIdentity && candidate.pageKey == pageKey) {
                record = Some(candidate)
            }
        }
        return record
    }

    func bookmarkCount(): Int64 { return pageFocusBookmarks.size }
    func bookmarkAt(index: Int64): CjguiComposableUiPageFocusBookmark { return pageFocusBookmarks[index] }

    func clearPages(): Unit {
        pageFocusBookmarks = ArrayList<CjguiComposableUiPageFocusBookmark>()
        acceptedActivePageKeys = HashMap<Int64, String>()
    }
}
