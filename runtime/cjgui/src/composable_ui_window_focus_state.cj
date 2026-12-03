package cjgui

/// The accepted focus target and its native proxy selection, in UTF-16.
class CjguiWindowFocusState {
    private var target: (Int64, Int64, Int64) = (-1, -1, -1)
    private var selection: (Int64, Int64) = (0, 0)

    prop nodeId: Int64 { get() { return target[0] } }
    prop resourceId: Int64 { get() { return target[1] } }
    prop nodeKind: Int64 { get() { return target[2] } }
    prop selectionStart: Int64 { get() { return selection[0] } }
    prop selectionEnd: Int64 { get() { return selection[1] } }

    func hasIdentity(): Bool { return nodeId >= 0 || resourceId >= 0 || nodeKind >= 0 }

    func project(node: CjguiComposableUiLayoutNode, installedRange: ?(Int64, Int64)): Bool {
        let changed = nodeId != node.nodeId || resourceId != node.resourceId || nodeKind != node.nodeKind
        target = (node.nodeId, node.resourceId, node.nodeKind)
        if (!changed) { return false }
        let caret = if (cjguiEditableTextFocusKind(node.nodeKind)) {
            cjguiSelectionUtf16Length(node.value)
        } else { 0 }
        selection = installedRange ?? (caret, caret)
        return true
    }

    func rememberInteraction(node: CjguiComposableUiLayoutNode, eventKind: Int64, start: Int64, end: Int64): Unit {
        if (eventKind == 27 || eventKind == 28 || eventKind == 29 || eventKind == 31 || eventKind == 33) {
            target = (node.nodeId, node.resourceId, node.nodeKind)
        }
        if (eventKind == 28 || eventKind == 31 || eventKind == 33) {
            let clampedStart = if (start < 0) { 0 } else { start }
            let clampedEnd = if (end < clampedStart) { clampedStart } else { end }
            selection = (clampedStart, clampedEnd)
        }
    }

    func recordSelection(start: Int64, end: Int64): Unit { selection = (start, end) }

    func clear(): Unit {
        target = (-1, -1, -1)
        selection = (0, 0)
    }

    // The existing bookmark fixtures set only a node id before their own query.
    func setFixtureNodeId(id: Int64): Unit { target = (id, target[1], target[2]) }
}

/// Publishes focus, input revisions, and page bookmarks at application callback boundaries.
class CjguiWindowFocusPublication {
    private let controller: CjguiComposableUiController
    private let displayEffects: CjguiWindowDisplayProgressState
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let layerFocus: CjguiWindowLayerFocus
    private let modalReturns: CjguiWindowModalReturn
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let pageFocus: CjguiWindowPageFocus
    private let projectedFocus: CjguiWindowFocusState
    private let scenes: CjguiWindowScenePublication
    private let textBinding: CjguiWindowTextBinding

    private var interactionRevision: Int64 = 0

    prop revision: Int64 { get() { return interactionRevision } }
    func recordInteraction(): Unit { interactionRevision += 1 }
    func resetInteraction(): Unit { interactionRevision = 0 }

    init(controller: CjguiComposableUiController, displayEffects: CjguiWindowDisplayProgressState,
        identityRegistry: CjguiComposableUiIdentityRegistry, layerFocus: CjguiWindowLayerFocus,
        modalReturns: CjguiWindowModalReturn, nativeLifetime: CjguiWindowNativeLifetime,
        pageFocus: CjguiWindowPageFocus, projectedFocus: CjguiWindowFocusState,
        scenes: CjguiWindowScenePublication, textBinding: CjguiWindowTextBinding) {
        this.controller = controller
        this.displayEffects = displayEffects
        this.identityRegistry = identityRegistry
        this.layerFocus = layerFocus
        this.modalReturns = modalReturns
        this.nativeLifetime = nativeLifetime
        this.pageFocus = pageFocus
        this.projectedFocus = projectedFocus
        this.scenes = scenes
        this.textBinding = textBinding
    }

    /// The text editor a closing non-modal layer should hand the keyboard to:
    /// the field the person focused while the layer was open when it still exists
    /// in the scene, otherwise the editor the layer displaced when it opened.
    /// A menu that focuses its own text field would otherwise replace the page
    /// bookmark with a node that disappears together with the layer.
    func returnTextBookmark(root: CjguiComposableUiNode, scene: CjguiComposableUiScene,
        layerId: String): ?CjguiComposableUiPageFocusBookmark {
        return cjguiReturnTextBookmark(root, scene, layerId, pageFocus.lastTextBookmark(), layerFocus,
            nativeLifetime.windowIdentity)
    }

    func liveTextBookmark(bookmark: CjguiComposableUiPageFocusBookmark, root: CjguiComposableUiNode): Bool {
        return cjguiLiveTextBookmark(bookmark, root, scenes.input, nativeLifetime.windowIdentity)
    }

    func modalBookmarkMatches(bookmark: CjguiComposableUiPageFocusBookmark,
        node: CjguiComposableUiLayoutNode): Bool {
        return cjguiModalBookmarkMatches(nativeLifetime.windowIdentity, bookmark, node)
    }

    func recordExplicitSelection(nodeId: Int64, start16: Int64, end16: Int64): Unit {
        this.recordProjectedFocus(scenes.input.nodeForId(nodeId),
            rememberBookmark: false, installedRange: Some((start16, end16)))
        projectedFocus.recordSelection(start16, end16)
        this.refreshPageFocusBookmark(scenes.input.nodeForId(nodeId))
        this.recordInteraction()
    }

    func recordCandidateInstalledSelection(node: CjguiComposableUiLayoutNode, start16: Int64, end16: Int64): Unit {
        this.recordProjectedFocus(node, rememberBookmark: false, installedRange: Some((start16, end16)))
        projectedFocus.recordSelection(start16, end16)
    }

    func recordRestoredSelection(node: CjguiComposableUiLayoutNode, start16: Int64, end16: Int64): Unit {
        projectedFocus.recordSelection(start16, end16)
        this.refreshPageFocusBookmark(node)
        this.recordInteraction()
    }

    func recordProjectedFocus(node: CjguiComposableUiLayoutNode, rememberBookmark!: Bool = true,
        installedRange!: ?(Int64, Int64) = None): Unit {
        if (layerFocus.modalLayerId().size == 0 && node.inputScopeId.isEmpty()) {
            if (let Some(bookmark) <- modalReturns.textBookmark()) {
                if (!this.modalBookmarkMatches(bookmark, node)) { modalReturns.rememberTextBookmark(None) }
            }
        }
        if (projectedFocus.project(node, installedRange)) {
            recordInteraction()
            // R3（h-source-preview-followup 2026-10-02）：程序化聚焦（语义定位/
            // 层初始焦点/Tab 导航）不回发原生 FOCUS 事件，控制器因此看不到
            // 「编辑器已挂载」这一事实——生成字段的范围会话绑定正是靠它触发。
            // 聚焦成功点补发一条合成 FOCUS 通知（只进 controller.applyUiEvent，
            // 不入 native FIFO，无事件环）；触摸路径的原生 FOCUS 事件不受影响
            //（本函数只在程序化路径被调用）。
            if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind ==
                CJGUI_COMPOSABLE_UI_INTEGER_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                let _ = controller.applyUiEvent(CjguiComposableUiEvent(
                    node, CJGUI_COMPOSABLE_UI_EVENT_FOCUS, "",
                    projectedFocus.selectionStart, projectedFocus.selectionEnd, displayEffects.acceptedSceneVersion))
            }
        }
        if (rememberBookmark) {
            refreshPageFocusBookmark(node)
        }
    }

    /// Records where the person is INSIDE the page they are on. Only a valid,
    /// focused, page-owned identity is recorded, so a title or a foreign node can
    /// never seed a page bookmark.
    func refreshPageFocusBookmark(node: CjguiComposableUiLayoutNode): Unit {
        if (projectedFocus.nodeId != node.nodeId || !node.canReceiveFocus()) {
            return
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            node.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
            pageFocus.rememberTextFocus(node, projectedFocus.selectionStart, projectedFocus.selectionEnd,
                nativeLifetime.windowIdentity)
        }
        pageFocus.rememberFocusedPage(node, scenes.input, scenes.root, projectedFocus)
    }

    func clearProjectedFocus(): Unit {
        if (projectedFocus.hasIdentity()) {
            recordInteraction()
        }
        projectedFocus.clear()
    }

    func rememberInteraction(node: CjguiComposableUiLayoutNode, eventKind: Int64, selectionStart: Int64,
        selectionEnd: Int64) {
        projectedFocus.rememberInteraction(node, eventKind, selectionStart, selectionEnd)
        // A selection the person moved inside a page updates that page's bookmark,
        // so switching away and back presents the place they last had.
        refreshPageFocusBookmark(node)
        recordInteraction()
    }

    func applyBoundCommand(target: CjguiComposableUiLayoutNode, projectionVersion: Int64,
        commandId!: String = "",
        commandProof!: ?CjguiComposableUiCommandDispatchProof = None): CjguiComposableUiDispatchResult {
        // A command's business target is not a new keyboard focus target.
        // Physical pointer activation has its own actual focus event.
        recordInteraction()
        return controller.applyUiEvent(CjguiComposableUiEvent(target, 27, commandId, 0, 0, projectionVersion,
            commandProof: commandProof))
    }

    func editingFocusReference(): ?CjguiComposableUiNodeReference {
        let id = if (textBinding.presentation.nodeId >= 0) { textBinding.presentation.nodeId } else { textBinding.surface.nodeId }
        let node = scenes.input.nodeForId(id)
        if (textBinding.session.isSome()) {
            return if (node.nodeId == id && node.canReceiveFocus()) {
                identityRegistry.referenceForAcceptedNode(id)
            } else { None }
        }
        if (let Some(bookmark) <- pageFocus.lastTextBookmark()) {
            let field = scenes.input.nodeForId(bookmark.nodeId)
            if (modalBookmarkMatches(bookmark, field) && field.canReceiveFocus() &&
                (field.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
                 field.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
                 field.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)) {
                return identityRegistry.referenceForAcceptedNode(field.nodeId)
            }
        }
        return None
    }

    func focusedNodeReference(): ?CjguiComposableUiNodeReference {
        return if (projectedFocus.nodeId > 0) { identityRegistry.referenceForAcceptedNode(projectedFocus.nodeId) } else { None }
    }
}
