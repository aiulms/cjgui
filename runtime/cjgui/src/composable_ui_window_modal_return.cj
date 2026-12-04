package cjgui

import std.collection.*
import std.env.*

/// Owns the closing layer's focus and selection return, including the exact
/// carrier across candidate retries and its native modal-exit acknowledgement.
class CjguiWindowModalReturn {
    private var modalReturnCarrier: ?CjguiCandidateModalReturn = None
    private var modalReturnRestoreId: Int64 = -1
    private var modalReturnNodeId: Int64 = -1
    private var modalReturnResult: String = "none"
    private var pendingModalExitInteraction: UInt64 = 0u64
    private var pendingModalDismissalInteraction: UInt64 = 0u64
    private var ownedMultilineModalRestore: ?(Int64, UInt64, UInt64) = None
    private var inlineDismissalReturn: ?CjguiInlineDismissalReturn = None
    private var contextMenuSelection: ?CjguiContextMenuSelectionAction = None
    private let modalReturnTraceEnabled: Bool = getVariable("CJGUI_MODAL_RETURN_TRACE").isSome()
    private var modalReturnTraceSequence: UInt64 = 0u64
    private var modalTextFocusBookmark: ?CjguiComposableUiPageFocusBookmark = None
    private var modalSelectionCoordinates: ?CjguiInstalledSelectionCompletion = None

    func carrier(): ?CjguiCandidateModalReturn { return modalReturnCarrier }
    func restoreId(): Int64 { return modalReturnRestoreId }
    func targetNodeId(): Int64 { return modalReturnNodeId }
    func outcome(): String { return modalReturnResult }
    func pendingExit(): UInt64 { return pendingModalExitInteraction }
    func inlineRestore(): ?CjguiInlineDismissalReturn { return inlineDismissalReturn }
    func traceEnabled(): Bool { return modalReturnTraceEnabled }
    func textBookmark(): ?CjguiComposableUiPageFocusBookmark { return modalTextFocusBookmark }
    func traceSequence(): UInt64 { return modalReturnTraceSequence }
    func nextTraceSequence(): UInt64 { modalReturnTraceSequence += 1u64; return modalReturnTraceSequence }
    func beginExit(interaction: UInt64): Unit { pendingModalExitInteraction = interaction }
    func markDismissal(interaction: UInt64): Unit { pendingModalDismissalInteraction = interaction }
    func rememberTextBookmark(bookmark: ?CjguiComposableUiPageFocusBookmark): Unit { modalTextFocusBookmark = bookmark }
    func clearSelectionCoordinates(): Unit { modalSelectionCoordinates = None }
    func clearBookmarks(): Unit { modalTextFocusBookmark = None; modalSelectionCoordinates = None }
    func resetCarrier(): Unit { modalReturnCarrier = None; modalReturnRestoreId = -1 }
    func completeWithContextMenuSelection(nodeId: Int64): Unit {
        this.resetCarrier()
        modalReturnNodeId = nodeId
        modalReturnResult = "installed"
    }
    func seedTestOutcome(nodeId: Int64, result: String): Unit { modalReturnNodeId = nodeId; modalReturnResult = result }
    func updateTestOutcome(result: String): Unit { modalReturnResult = result }

    func bindClosedInlineRestore(ticket: CjguiAcceptedSelectionTicket, anchor: Int64, focus: Int64,
        facts: CjguiInstalledSourceFacts, id: Int64): Unit {
        if (let Some(returning) <- matchingInlineRestore(ticket, anchor, focus, facts)) {
            if (ticket.sceneVersion == returning.closedScene) { returning.restore = id }
        }
    }

    func bindContextMenuSelection(action: CjguiContextMenuSelectionAction, sessionToken: UInt64): Bool {
        if (action.interaction == 0u64) { return true }
        if (pendingModalExitInteraction != action.interaction || contextMenuSelection.isSome()) { return false }
        let status = internalRendererSettleModalExit(sessionToken, action.interaction, 1u32,
            UInt64(action.restoreId), "context_menu_selection_request")
        pendingModalExitInteraction = 0u64
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            internalRendererCancelContextMenuReturn(sessionToken, action.interaction,
                UInt64(action.request.requestId), "context_menu_selection_request_refused")
            return false
        }
        contextMenuSelection = Some(action)
        return true
    }

    func finishContextMenuSelection(action: CjguiContextMenuSelectionAction, sessionToken: UInt64): Unit {
        let waiting = match (contextMenuSelection) { case Some(value) => value; case None => return }
        if (waiting.interaction != action.interaction || waiting.restoreId != action.restoreId || !action.accepted) { return }
        let actual = match (action.installed) { case Some(value) => value; case None => return }
        let status = internalRendererFinishContextMenuSelection(sessionToken, action.interaction,
            UInt64(action.request.requestId), actual.transferId)
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            contextMenuSelection = None
        } else {
            this.cancelContextMenuSelection(action, sessionToken, "context_menu_selection_installation_refused")
        }
    }

    func cancelContextMenuSelection(action: CjguiContextMenuSelectionAction, sessionToken: UInt64, reason: String): Unit {
        if (let Some(waiting) <- contextMenuSelection) {
            if (waiting.interaction == action.interaction && waiting.restoreId == action.restoreId) {
                contextMenuSelection = None
            }
        }
        if (action.interaction != 0u64) {
            if (pendingModalExitInteraction == action.interaction) { pendingModalExitInteraction = 0u64 }
            internalRendererCancelContextMenuReturn(sessionToken, action.interaction,
                UInt64(action.request.requestId), reason)
        }
    }

    func selectionRestoreSettled(id: Int64, reason: String, sessionToken: UInt64,
        selectionRestore: CjguiWindowSelectionRestoreState): Unit {
        if (let Some(waiting) <- contextMenuSelection) {
            if (waiting.restoreId == id) {
                if (reason == "installed" && waiting.installed.isSome()) {
                    this.finishContextMenuSelection(waiting, sessionToken)
                } else {
                    this.cancelContextMenuSelection(waiting, sessionToken, "context_menu_selection_${reason}")
                }
            }
        }
        if (let Some(returning) <- inlineDismissalReturn) {
            if (returning.restore == id) {
                retireInline(returning,
                    if (reason == "installed") { "inline_owned_restore_receipt_missing" } else { reason }, sessionToken)
            }
        }
        if (let Some((request, interaction, modalRequest)) <- ownedMultilineModalRestore) {
            if (request == id) {
                ownedMultilineModalRestore = None
                if (interaction != 0u64) {
                    let status = internalRendererSettleModalExit(sessionToken, interaction,
                        if (reason == "installed") { 4u32 } else { 2u32 }, modalRequest, reason)
                    if (reason == "installed" && status != CJGUI_INTERNAL_RENDERER_OK) {
                        selectionRestore.amendTerminalReason("modal_owned_install_receipt_refused")
                    }
                }
                if (modalReturnRestoreId == id) { modalReturnResult = selectionRestore.terminalReason() }
            }
        }
    }

    func terminateExit(reason: String, sessionToken: UInt64): Unit {
        if (pendingModalExitInteraction == 0u64) { return }
        if (let Some(returning) <- inlineDismissalReturn) {
            if (returning.interaction == pendingModalExitInteraction) { inlineDismissalReturn = None }
        }
        let _ = internalRendererSettleModalExit(sessionToken, pendingModalExitInteraction, 2u32, 0u64, reason)
        pendingModalExitInteraction = 0u64
    }

    func retainInlineDismissal(facts: CjguiInstalledSourceFacts, layerFocus: CjguiWindowLayerFocus,
        renderedRoot: CjguiComposableUiNode, focusedNodeId: Int64, restoration: CjguiWindowSelectionRestoreLifecycle): Bool {
        let interaction = pendingModalExitInteraction
        if (!internalRendererAtomicModalReturnSupported() || interaction == 0u64 ||
            interaction != pendingModalDismissalInteraction || layerFocus.modalLayerId().size != 0 ||
            inlineDismissalReturn.isSome()) { return false }
        let query = facts.scene.nodeForId(focusedNodeId)
        if (query.nodeId < 0 || query.nodeId != focusedNodeId) { return false }
        let layers = ArrayList<CjguiComposableUiNode>()
        cjguiCollectFocusLayers(renderedRoot, layers)
        var scope = ""
        for (layer in layers) {
            if (layerFocus.isInlineLayer(layer.layerId()) && cjguiFocusTreeContainsNode(layer, query.nodeId)) {
                scope = layer.layerId()
            }
        }
        if (scope.isEmpty()) { return false }
        let session = match (facts.source) { case Some(value) => value; case None => return false }
        let selected = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value; case None => return false
        }
        if (selected.documentId.size == 0 || selected.anchorByte < 0 || selected.focusByte < 0) { return false }
        inlineDismissalReturn = Some(CjguiInlineDismissalReturn(interaction, facts.bindingEpoch,
            scope, query, selected, session.contextEpochValue()))
        if (modalReturnTraceEnabled) {
            restoration.traceModalReturn("inline_close_armed",
                "interaction=${interaction} layer=${scope} scope=${query.inputScopeId}")
        }
        return true
    }

    func inlineSourceCurrent(returning: CjguiInlineDismissalReturn, facts: CjguiInstalledSourceFacts): Bool {
        if (facts.bindingEpoch != returning.binding) { return false }
        return match (facts.source) {
            case Some(session) =>
                session.contextEpochValue() == returning.context &&
                    (match (session.sourceSelectionSnapshot()) {
                        case Some(selected) => returning.sameSource(selected, true)
                        case None => false
                    })
            case None => false
        }
    }

    func matchingInlineRestore(ticket: CjguiAcceptedSelectionTicket, anchor: Int64, focus: Int64,
        facts: CjguiInstalledSourceFacts): ?CjguiInlineDismissalReturn {
        let returning = match (inlineDismissalReturn) { case Some(value) => value; case None => return None }
        if (returning.restore >= 0 || ticket.bindingEpoch != returning.binding ||
            ticket.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !inlineSourceCurrent(returning, facts) ||
            ticket.semantic.contextEpoch != returning.context ||
            ticket.semantic.contentVersion != returning.selected.version ||
            ticket.semantic.selectionRevision != returning.selected.revision ||
            anchor != returning.selected.anchorByte || focus != returning.selected.focusByte) { return None }
        return Some(returning)
    }

    func inlineAwaitingClose(returning: CjguiInlineDismissalReturn, facts: CjguiInstalledSourceFacts,
        layerFocus: CjguiWindowLayerFocus, focusedNodeId: Int64): Bool {
        if (returning.closedScene >= 0 || returning.interaction != pendingModalExitInteraction ||
            returning.interaction != pendingModalDismissalInteraction ||
            !layerFocus.isInlineLayer(returning.scope)) { return false }
        let query = facts.scene.nodeForId(returning.query.nodeId)
        return focusedNodeId == returning.query.nodeId && query.nodeId == returning.query.nodeId &&
            query.resourceId == returning.query.resourceId && query.nodeKind == returning.query.nodeKind &&
            query.inputScopeId == returning.query.inputScopeId
    }

    func retireInline(returning: CjguiInlineDismissalReturn, reason: String, sessionToken: UInt64): Unit {
        inlineDismissalReturn = None
        if (pendingModalExitInteraction == returning.interaction) { pendingModalExitInteraction = 0u64 }
        let _ = internalRendererSettleModalExit(sessionToken, returning.interaction, 2u32, 0u64, reason)
    }

    func settleExitFromRoot(root: CjguiComposableUiNode, layerFocus: CjguiWindowLayerFocus, sessionToken: UInt64): Unit {
        if (pendingModalExitInteraction == 0u64) { return }
        let layers = ArrayList<CjguiComposableUiNode>()
        cjguiCollectFocusLayers(root, layers)
        if (layerFocus.matchesAcceptedLayers(layers)) {
            // No modal lifecycle exit: preserve the original scope's normal
            // FIFO route, including a declined Escape command.
            let _ = internalRendererSettleModalExit(sessionToken, pendingModalExitInteraction,
                0u32, 0u64, "modal_exit_scope_continues")
            if (let Some(returning) <- inlineDismissalReturn) {
                if (returning.interaction == pendingModalExitInteraction) { inlineDismissalReturn = None }
            }
            pendingModalExitInteraction = 0u64
        } else {
            let status = internalRendererSettleModalExit(sessionToken, pendingModalExitInteraction,
                1u32, 0u64, "modal_exit_accepted")
            if (status != CJGUI_INTERNAL_RENDERER_OK) { pendingModalExitInteraction = 0u64 }
        }
    }

    func abandonCandidate(reason: String, sessionToken: UInt64,
        restoration: CjguiWindowSelectionRestoreLifecycle): Unit {
        terminateExit(reason, sessionToken)
        var request: Int64 = -1
        if (let Some(intent) <- modalReturnCarrier) {
            request = intent.request
            restoration.terminateModalCandidate(intent, reason)
        }
        modalReturnCarrier = None
        modalReturnRestoreId = -1
        modalReturnResult = reason
        if (modalReturnTraceEnabled) {
            restoration.traceModalReturn("abandon", "request=${request} reason=${reason}")
        }
    }

    private func targetHasTextSelection(target: CjguiComposableUiLayoutNode, facts: CjguiInstalledSourceFacts): Bool {
        return target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT ||
            target.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            (target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
             pendingModalExitInteraction != 0u64 && pendingModalDismissalInteraction == pendingModalExitInteraction &&
             target.nodeId == facts.sourceNode && target.resourceId == facts.sourceResource &&
             target.nodeKind == facts.sourceKind)
    }

    private func normalizeOwnedSelection(session: CjguiTextSession,
        target: CjguiComposableUiLayoutNode): (Int64, Int64, ?CjguiTextSelectionTicket, String) {
        if (!session.isBound()) { return (0, 0, None, "binding_missing") }
        if (session.hasComposition()) { return (0, 0, None, "composition_active") }
        if (session.awaitingCalibration()) { return (0, 0, None, "owned_calibration_pending") }
        let mirror = session.mirrorSnapshot()
        if (!mirror.prepared || mirror.text != target.value) {
            return (0, 0, None, "owner_text_ahead")
        }
        if (mirror.contentVersion != mirror.sourceVersion) {
            // The source moved past the closing candidate. Do not sign this
            // older body; the next candidate carries the newer owner version.
            return (0, 0, None, "owner_version_ahead")
        }
        if (!session.selectionCoordinatesMatchMirror()) {
            return (0, 0, None, "owned_selection_unavailable")
        }
        let range = session.selection16()
        return (range[0], range[1], Some(session.freezeSelectionTicket()), "")
    }

    func prepareCandidate(root: CjguiComposableUiNode, scene: CjguiComposableUiScene, preparation: UInt64,
        facts: CjguiInstalledSourceFacts, layerFocus: CjguiWindowLayerFocus, selectionRestore: CjguiWindowSelectionRestoreState,
        lastTextFocusBookmark: ?CjguiComposableUiPageFocusBookmark,
        focusPublication: CjguiWindowFocusPublication,
        restoration: CjguiWindowSelectionRestoreLifecycle): ?CjguiCandidateModalReturn {
        if (let Some(returning) <- inlineDismissalReturn) {
            if (returning.closedScene < 0) {
                let layers = ArrayList<CjguiComposableUiNode>()
                cjguiCollectFocusLayers(root, layers)
                var exactClose = returning.interaction == pendingModalExitInteraction &&
                    inlineSourceCurrent(returning, facts) &&
                    !cjguiFocusLayersContain(layers, returning.scope) && layers.size + 1 == layerFocus.acceptedLayerCount()
                for (layer in layers) {
                    if (!layerFocus.hasAcceptedLayer(layer.layerId())) { exactClose = false }
                }
                if (exactClose) {
                    if (returning.carrier < 0) {
                        returning.carrier = selectionRestore.allocateRequestId()
                    }
                    let ticket = facts.source.getOrThrow().freezeSelectionTicket()
                    let intent = CjguiCandidateModalReturn(returning.carrier, preparation, returning.scope,
                        scene.version, facts.scene.version, returning.binding, returning.query,
                        -1, -1, Some(ticket), "", focusMode: 4u64)
                    modalReturnCarrier = Some(intent)
                    modalReturnRestoreId = intent.request
                    modalReturnResult = "pending"
                    if (internalRendererSettleModalExit(facts.session, returning.interaction,
                        1u32, UInt64(intent.request), "inline_owned_close_associated") == CJGUI_INTERNAL_RENDERER_OK) {
                        return Some(intent)
                    }
                    restoration.terminateModalCandidate(intent, "inline_owned_close_association_refused")
                } else {
                    retireInline(returning, "inline_owned_close_scope_or_source_changed", facts.session)
                }
            } else if (cjguiTopModalFocusLayer(root).isSome()) {
                retireInline(returning, "inline_owned_close_new_scope", facts.session)
            }
        }
        if (internalRendererAtomicModalReturnSupported()) {
            let layers = ArrayList<CjguiComposableUiNode>()
            cjguiCollectFocusLayers(root, layers)
            var targetId: Int64 = -1
            var openingInlineLayer: ?CjguiComposableUiNode = None
            for (i in 0..layerFocus.acceptedLayerCount()) {
                if (!cjguiFocusLayersContain(layers, layerFocus.acceptedLayerId(i)) && targetId < 0 &&
                    cjguiFocusTreeContainsNode(root, layerFocus.acceptedLayerRestoreNodeId(i))) {
                    var returnToAnchor = true
                    // A non-modal menu/popup anchored at a non-text control gives the
                    // keyboard back to the text editor it displaced. That return, with
                    // its selection, is decided after the scene is accepted (see
                    // updateModalFocus), so the anchor is not made the scene's focus
                    // target here. A closing dialog keeps its anchor.
                    if (layerFocus.acceptedLayerId(i) != layerFocus.modalLayerId()) {
                        let anchor = facts.scene.nodeForId(layerFocus.acceptedLayerRestoreNodeId(i))
                        if (!cjguiEditableTextFocusKind(anchor.nodeKind)) {
                            if (let Some(_) <- focusPublication.returnTextBookmark(root, scene, layerFocus.acceptedLayerId(i))) {
                                returnToAnchor = false
                            }
                        }
                    }
                    if (returnToAnchor) { targetId = layerFocus.acceptedLayerRestoreNodeId(i) }
                }
            }
            for (layer in layers) {
                if (!layerFocus.hasAcceptedLayer(layer.layerId())) {
                    openingInlineLayer = if (layer.layerKind() == "inline") { Some(layer) } else { None }
                    // Save the editor this layer is about to displace BEFORE any
                    // focus moves into the layer.
                    if (let Some(bookmark) <- lastTextFocusBookmark) {
                        layerFocus.rememberDisplacedEditor(layer.layerId(), bookmark)
                    }
                    targetId = layer.layerInitialFocusNodeId()
                    if (targetId < 0) {
                        for (node in scene.nodes()) {
                            if (targetId < 0 && node.inputScopeId == layer.layerId() && node.canReceiveFocus()) {
                                targetId = node.nodeId
                            }
                        }
                    }
                }
            }
            if (targetId >= 0) {
                let target = scene.nodeForId(targetId)
                // A final close to a text bookmark keeps the existing atomic
                // selection return. Other transitions install real focus only.
                let finalTextReturn = layerFocus.modalLayerId().size > 0 && !cjguiFocusLayersContain(layers, layerFocus.modalLayerId()) &&
                    targetId == layerFocus.restoreNodeId() && targetHasTextSelection(target, facts)
                if (!finalTextReturn) {
                    let opensInlineLayer = match (openingInlineLayer) {
                        case Some(layer) => target.nodeId == targetId && cjguiFocusTreeContainsNode(layer, targetId) &&
                            target.canReceiveFocus() && !target.isReadOnly && cjguiEditableTextFocusKind(target.nodeKind)
                        case None => false
                    }
                    return prepareLayerFocus(target, scene, preparation, facts, layerFocus, selectionRestore, restoration, opensInlineLayer)
                }
            }
        }
        let nextModal = cjguiTopModalFocusLayer(root)
        if (!internalRendererAtomicModalReturnSupported() || layerFocus.modalLayerId().size == 0 ||
            (match (nextModal) { case Some(layer) => layer.layerId() == layerFocus.modalLayerId(); case None => false }) ||
            layerFocus.restoreNodeId() < 0) { return None }
        var old = facts.scene.nodeForId(layerFocus.restoreNodeId())
        if (old.nodeId != layerFocus.restoreNodeId()) {
            if (let Some(original) <- modalReturnCarrier) { old = original.target }
        }
        if (!targetHasTextSelection(old, facts)) {
            return prepareLayerFocus(scene.nodeForId(old.nodeId), scene, preparation, facts, layerFocus, selectionRestore, restoration, false)
        }
        let next = scene.nodeForId(old.nodeId)
        var target = old
        var refusal = ""
        var start: Int64 = 0; var end: Int64 = 0
        var semantic: ?CjguiTextSelectionTicket = None
        if (next.nodeId != old.nodeId || next.resourceId != old.resourceId || next.nodeKind != old.nodeKind ||
            next.semanticId != old.semanticId || next.semanticIncarnation != old.semanticIncarnation ||
            next.fieldId != old.fieldId || next.operationResourceId != old.operationResourceId ||
            next.operationActionName != old.operationActionName || next.isReadOnly || !next.canReceiveFocus() ||
            next.resourceId < -1 || next.semanticIncarnation < 0) {
            refusal = "target_changed"
        } else { target = next }
        if (old.nodeId == facts.sourceNode && old.resourceId == facts.sourceResource &&
            old.nodeKind == facts.sourceKind) {
            var ownedFailure = ""
            if (let Some(session) <- facts.source) {
                let normalized = normalizeOwnedSelection(session, target)
                start = normalized[0]; end = normalized[1]; semantic = normalized[2]
                ownedFailure = normalized[3]
            } else { ownedFailure = "binding_missing" }
            if (ownedFailure.size > 0) {
                // A calibration-held single-line/integer control still has
                // its independent ordinary writer, as in focusNativeStatus.
                // Other owner/version/selection refusals remain terminal.
                // The existing focus-only carrier waits for the closing receipt
                // without installing any owned ticket or old range.
                if (refusal.isEmpty() && ownedFailure == "owned_calibration_pending" &&
                    target.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
                    return prepareLayerFocus(target, scene, preparation, facts, layerFocus, selectionRestore, restoration, false)
                }
                abandonCandidate(ownedFailure, facts.session, restoration)
                return None
            }
        } else if (let Some(bookmark) <- modalTextFocusBookmark) {
            if (focusPublication.modalBookmarkMatches(bookmark, target)) {
                let length = cjguiSelectionUtf16Length(target.value)
                start = if (bookmark.selectionStart < length) { bookmark.selectionStart } else { length }
                end = if (bookmark.selectionEnd < length) { bookmark.selectionEnd } else { length }
            } else { refusal = "bookmark_changed" }
        } else if (refusal.size == 0) {
            // No selection exists to restore. The existing focus-only carrier
            // keeps confirmation pending until this closing scene and its real
            // focus receipt are accepted; cancellation remains terminal.
            return prepareLayerFocus(target, scene, preparation, facts, layerFocus, selectionRestore, restoration, false)
        }
        if (selectionRestore.pending().isSome()) { refusal = "selection_restore_busy" }
        if (start < 0 || end < start || end > 4294967295) { refusal = "selection_invalid"; start = 0; end = 0 }
        var request = modalReturnRestoreId
        if (let Some(original) <- modalReturnCarrier) {
            // Carrier scene/preparation may change; the logical request's
            // binding, target, bookmark and semantic selection may not.
            request = original.request
            if (modalReturnResult != "pending") { refusal = modalReturnResult }
            else if (original.layer != layerFocus.modalLayerId() || original.target.nodeId != layerFocus.restoreNodeId()) {
                refusal = "target_changed"
            } else if (original.binding != facts.bindingEpoch) { refusal = "binding_changed" }
            else if (original.target.nodeId != target.nodeId || original.target.resourceId != target.resourceId ||
                original.target.nodeKind != target.nodeKind || original.target.semanticId != target.semanticId ||
                original.target.semanticIncarnation != target.semanticIncarnation ||
                original.target.fieldId != target.fieldId ||
                original.target.operationResourceId != target.operationResourceId ||
                original.target.operationActionName != target.operationActionName ||
                original.target.value != target.value) { refusal = "bookmark_changed" }
            if (let Some(ticket) <- original.semantic) {
                let current = match (facts.source) {
                    case Some(session) => session.selectionTicketMatches(ticket)
                    case None => false
                }
                if (!current) { refusal = "owned_selection_unavailable" }
            }
            start = original.start; end = original.end; semantic = original.semantic
        } else {
            request = selectionRestore.allocateRequestId()
            modalReturnRestoreId = request
            modalReturnNodeId = target.nodeId; modalReturnResult = "pending"
        }
        // An owned input never blocks the closing layer on a return it cannot
        // install. The ordinary restore path publishes this terminal reason.
        if (refusal.size > 0 && target.nodeId == facts.sourceNode &&
            target.resourceId == facts.sourceResource && target.nodeKind == facts.sourceKind) {
            abandonCandidate(refusal, facts.session, restoration)
            return None
        }
        let intent = CjguiCandidateModalReturn(request, preparation, layerFocus.modalLayerId(), scene.version,
            facts.scene.version, facts.bindingEpoch, target, start, end, semantic, refusal)
        modalReturnCarrier = Some(intent)
        if (pendingModalExitInteraction != 0u64) {
            let status = internalRendererSettleModalExit(facts.session, pendingModalExitInteraction,
                1u32, UInt64(request), "modal_return_associated")
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                restoration.terminateModalCandidate(intent, "modal_exit_association_refused")
                return None
            }
        }
        if (modalReturnTraceEnabled) {
            restoration.traceModalReturn("return_candidate", "request=${request} preparation=${preparation} candidate=${scene.version} target=${target.nodeId} range=${start}:${end} refusal=[${refusal}]")
        }
        return Some(intent)
    }

    func prepareLayerFocus(target: CjguiComposableUiLayoutNode, scene: CjguiComposableUiScene, preparation: UInt64,
        facts: CjguiInstalledSourceFacts, layerFocus: CjguiWindowLayerFocus, selectionRestore: CjguiWindowSelectionRestoreState,
        restoration: CjguiWindowSelectionRestoreLifecycle, opensInlineLayer: Bool): ?CjguiCandidateModalReturn {
        if (!target.canReceiveFocus() || target.isReadOnly || target.nodeId < 0) { return None }
        let mode = if (cjguiEditableTextFocusKind(target.nodeKind)) { 3u64 } else { 2u64 }
        var request: Int64 = -1
        if (let Some(original) <- modalReturnCarrier) {
            if (original.focusMode != mode || original.layer != layerFocus.modalLayerId() ||
                original.binding != facts.bindingEpoch || original.target.nodeId != target.nodeId ||
                original.target.resourceId != target.resourceId || original.target.nodeKind != target.nodeKind ||
                original.target.semanticId != target.semanticId ||
                original.target.semanticIncarnation != target.semanticIncarnation ||
                original.target.inputScopeId != target.inputScopeId || original.target.fieldId != target.fieldId ||
                original.target.operationResourceId != target.operationResourceId ||
                original.target.operationActionName != target.operationActionName || original.target.value != target.value ||
                modalReturnResult != "pending") {
                restoration.terminateModalCandidate(original, "layer_focus_target_changed")
                return None
            }
            request = original.request
        } else {
            request = selectionRestore.allocateRequestId()
            modalReturnRestoreId = request; modalReturnNodeId = target.nodeId; modalReturnResult = "pending"
        }
        let intent = CjguiCandidateModalReturn(request, preparation, layerFocus.modalLayerId(), scene.version,
            facts.scene.version, facts.bindingEpoch, target, -1, -1, None, "",
            focusMode: mode, opensInlineLayer: opensInlineLayer)
        modalReturnCarrier = Some(intent)
        if (pendingModalExitInteraction != 0u64 && internalRendererSettleModalExit(facts.session,
            pendingModalExitInteraction, 1u32, UInt64(request), "layer_focus_associated") != CJGUI_INTERNAL_RENDERER_OK) {
            restoration.terminateModalCandidate(intent, "layer_focus_association_refused")
            return None
        }
        return Some(intent)
    }

    func carrierMatches(intent: CjguiCandidateModalReturn): Bool {
        return modalReturnResult == "pending" && modalReturnRestoreId == intent.request &&
            (match (modalReturnCarrier) {
                case Some(current) => current.request == intent.request && current.preparation == intent.preparation &&
                    current.scene == intent.scene && current.baseScene == intent.baseScene && current.binding == intent.binding
                case None => false
            })
    }

    func candidateIsCurrent(intent: CjguiCandidateModalReturn, facts: CjguiInstalledSourceFacts,
        layerFocus: CjguiWindowLayerFocus): Bool {
        if (!carrierMatches(intent) ||
            (if (intent.focusMode == 4u64) { !layerFocus.isInlineLayer(intent.layer) }
                else { layerFocus.modalLayerId() != intent.layer }) ||
            (intent.focusMode < 2u64 && layerFocus.restoreNodeId() != intent.target.nodeId) ||
            facts.scene.version != intent.baseScene || facts.bindingEpoch != intent.binding) { return false }
        if (let Some(ticket) <- intent.semantic) {
            return match (facts.source) {
                case Some(session) => session.selectionTicketMatches(ticket)
                case None => false
            }
        }
        return true
    }

    func retireTerminalCarrier(intent: CjguiCandidateModalReturn, selectionRestore: CjguiWindowSelectionRestoreState): Unit {
        let current = match (modalReturnCarrier) { case Some(value) => value; case None => return }
        if (current.request != intent.request || current.preparation != intent.preparation ||
            current.scene != intent.scene || current.baseScene != intent.baseScene || current.binding != intent.binding ||
            modalReturnRestoreId != intent.request || modalReturnResult == "pending" ||
            pendingModalExitInteraction != 0u64) { return }
        if (intent.focusMode < 2u64) {
            if (selectionRestore.terminalId() != intent.request) { return }
            if (let Some(pending) <- selectionRestore.pending()) {
                if (pending.id == intent.request) { return }
            }
        }
        modalReturnCarrier = None
        modalReturnRestoreId = -1
    }

    func terminateCandidate(intent: CjguiCandidateModalReturn, reason: String, sessionToken: UInt64,
        selectionRestore: CjguiWindowSelectionRestoreState, restoration: CjguiWindowSelectionRestoreLifecycle,
        outcome: CjguiWindowNativeOutcome): Unit {
        if (!carrierMatches(intent)) { return }
        terminateExit(reason, sessionToken)
        if (intent.focusMode < 2u64) { restoration.finish(intent.request, reason) }
        if (modalReturnRestoreId == intent.request) {
            modalReturnResult = reason
            outcome.recordFailure(reason)
        }
        retireTerminalCarrier(intent, selectionRestore)
        if (modalReturnTraceEnabled) {
            restoration.traceModalReturn("terminal", "request=${intent.request} reason=${reason}")
        }
    }

    func finishCandidate(intent: CjguiCandidateModalReturn, status: Int32, receipt: Array<UInt64>,
        facts: CjguiInstalledSourceFacts, selectionRestore: CjguiWindowSelectionRestoreState,
        focusPublication: CjguiWindowFocusPublication, restoration: CjguiWindowSelectionRestoreLifecycle,
        currentScenes: CjguiWindowScenePublication, outcome: CjguiWindowNativeOutcome): Bool {
        if (!carrierMatches(intent)) { return false }
        var reason = "native_receipt_unavailable_${status}"
        var installed = false
        if (status == CJGUI_INTERNAL_RENDERER_OK) {
            let expected = intent.wire(intent.preparation)
            var matches = receipt.size >= 18 && facts.scene.version == intent.scene &&
                facts.bindingEpoch == intent.binding
            if (matches) { for (i in 0..16) { if (expected[i] != receipt[i]) { matches = false } } }
            if (!matches) { reason = "native_receipt_mismatch" }
            else if (receipt[16] != 0u64 || receipt[17] != 1u64) { reason = "native_refused_${receipt[16]}" }
            else {
                installed = true
                if (let Some(ticket) <- intent.semantic) {
                    installed = match (facts.source) {
                        case Some(session) => session.selectionTicketMatches(ticket) &&
                            (intent.focusMode == 4u64 || !session.needsNativeSelectionRestore() ||
                             session.confirmNativeSelectionRestored(ticket.contentVersion, intent.start, intent.end))
                        case None => false
                    }
                }
                reason = if (installed) { "installed" } else { "owner_confirmation_refused" }
            }
        }
        if (intent.focusMode == 4u64) {
            if (let Some(returning) <- inlineDismissalReturn) {
                if (installed && returning.carrier == intent.request &&
                    pendingModalExitInteraction == returning.interaction && inlineSourceCurrent(returning, facts)) {
                    returning.closedScene = intent.scene
                    pendingModalExitInteraction = 0u64
                    modalReturnCarrier = None
                    modalReturnRestoreId = -1
                    modalReturnResult = "inline_close_accepted"
                    if (modalReturnTraceEnabled) {
                        restoration.traceModalReturn("inline_close_accepted",
                            "interaction=${returning.interaction} request=${intent.request} closed=${intent.scene}")
                    }
                    return true
                }
                retireInline(returning, "inline_owned_close_receipt_refused", facts.session)
            }
            modalReturnCarrier = None
            modalReturnRestoreId = -1
            modalReturnResult = "inline_close_receipt_refused"
            return false
        }
        if (installed && intent.semantic.isSome() &&
            intent.target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            focusPublication.recordProjectedFocus(currentScenes.input.nodeForId(intent.target.nodeId),
                    installedRange: Some((intent.start, intent.end)))
            // The closing frame verified position and focus. The existing
            // source restore additionally installs the writable range proof.
            // Retain the physical Escape successors until that commit.
            let sourceRequest = restoration.enqueueOwned(false, traceOrigin: "modal_owned_return")
            if (sourceRequest >= 0) {
                ownedMultilineModalRestore = Some((sourceRequest, pendingModalExitInteraction, UInt64(intent.request)))
                pendingModalExitInteraction = 0u64
                modalReturnRestoreId = sourceRequest
                modalReturnCarrier = None
                modalReturnResult = "pending"
                return true
            }
            installed = false; reason = "modal_owned_restore_unavailable"
        }
        if (pendingModalExitInteraction != 0u64) {
            let status = internalRendererSettleModalExit(facts.session, pendingModalExitInteraction,
                if (installed) { 3u32 } else { 2u32 }, UInt64(intent.request), reason)
            pendingModalExitInteraction = 0u64
            if (installed && status != CJGUI_INTERNAL_RENDERER_OK) {
                installed = false; reason = "modal_exit_install_confirmation_refused"
            }
        }
        if (installed) {
            // Consume the actual commit fact only. No focus/selection setter:
            // the first native edit may already be queued against this scene.
            if (intent.focusMode >= 2u64) {
                focusPublication.recordProjectedFocus(currentScenes.input.nodeForId(intent.target.nodeId),
                    installedRange: None)
            } else {
                focusPublication.recordProjectedFocus(currentScenes.input.nodeForId(intent.target.nodeId),
                    installedRange: Some((intent.start, intent.end)))
            }
        }
        if (intent.focusMode >= 2u64) {
            if (installed) { reason = "focused" }
            modalReturnCarrier = None; modalReturnRestoreId = -1
        } else { restoration.finish(intent.request, reason) }
        modalReturnResult = reason
        if (!installed) { outcome.recordFailure(reason) }
        retireTerminalCarrier(intent, selectionRestore)
        if (modalReturnTraceEnabled) { restoration.traceModalReturn("receipt_finished", "request=${intent.request} installed=${installed} reason=${reason}") }
        return installed
    }

    func rememberReturnPosition(root: CjguiComposableUiNode, facts: CjguiInstalledSourceFacts,
        layerFocus: CjguiWindowLayerFocus, lastTextFocusBookmark: ?CjguiComposableUiPageFocusBookmark,
        selectionCompletionPublication: CjguiSelectionCompletionPublication,
        focusPublication: CjguiWindowFocusPublication, restoration: CjguiWindowSelectionRestoreLifecycle): Unit {
        let layer = match (cjguiTopModalFocusLayer(root)) { case Some(value) => value; case None => return }
        if (modalReturnTraceEnabled) { restoration.traceModalReturn("capture_enter",
            "modal=[${layer.layerId()}] candidate_anchor=${layer.layerAnchorNodeId()} " +
            "last_bookmark=${match (lastTextFocusBookmark) { case Some(value) => value.nodeId; case None => -1 }}") }
        if (layer.layerId() == layerFocus.modalLayerId() && modalReturnRestoreId < 0) { return }
        if (let Some(intent) <- modalReturnCarrier) {
            if (intent.focusMode >= 2u64 && modalReturnResult == "pending") { return }
            restoration.terminateModalCandidate(intent,
                if (layer.layerId() == intent.layer) { "modal_reopened" } else { "modal_replaced" })
        }
        let anchor = layer.layerAnchorNodeId()
        let retained = modalTextFocusBookmark
        let target = facts.scene.nodeForId(anchor)
        modalTextFocusBookmark = None; modalSelectionCoordinates = None
        modalReturnRestoreId = -1; modalReturnNodeId = anchor; modalReturnResult = "pending"
        modalReturnCarrier = None
        if (let Some(bookmark) <- lastTextFocusBookmark) {
            if (focusPublication.modalBookmarkMatches(bookmark, target)) { modalTextFocusBookmark = Some(bookmark) }
        }
        var source = "current"
        if (modalTextFocusBookmark.isNone()) {
            source = "none"
            if (let Some(bookmark) <- retained) {
                if (focusPublication.modalBookmarkMatches(bookmark, target) && bookmark.modalBody == target.value) {
                    modalTextFocusBookmark = Some(bookmark); source = "retained_position"
                }
            }
        }
        if (modalReturnTraceEnabled) {
            restoration.traceModalReturn("capture_saved", "target=${anchor} saved=${modalTextFocusBookmark.isSome()} source=${source}")
        }
        let session = match (facts.source) { case Some(value) => value; case None => return }
        let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return }
        // Keep coordinates from the last real publication while the modal is
        // prepared. They are a view bookmark, never a reusable install permit.
        if (let Some(value) <- selectionCompletionPublication.current(selected, session.freezeSelectionTicket(),
            facts.bindingEpoch, facts.session)) {
            if (value.targetNodeId == anchor) { modalSelectionCoordinates = Some(value) }
        }
    }

    func returnPositionState(targetId: Int64, facts: CjguiInstalledSourceFacts, layerFocus: CjguiWindowLayerFocus,
        selectionRestore: CjguiWindowSelectionRestoreState): String {
        if (targetId != modalReturnNodeId) {
            // An accepted modal's initial-focus receipt names its query/control,
            // not its return anchor. Before a closing candidate is prepared,
            // this is still a pending return, not evidence of a changed target.
            if (layerFocus.modalLayerId().size > 0 && targetId == layerFocus.restoreNodeId() &&
                modalReturnResult == "focused") {
                let initial = facts.scene.nodeForId(modalReturnNodeId)
                if (initial.nodeId == modalReturnNodeId && initial.inputScopeId == layerFocus.modalLayerId()) {
                    return "pending"
                }
            }
            return "target_changed"
        }
        if (modalReturnResult == "pending") { return "pending" }
        if (let Some(intent) <- modalReturnCarrier) {
            if (intent.request == modalReturnRestoreId) { return modalReturnResult }
        }
        if (modalReturnRestoreId >= 0) { return selectionRestore.state(modalReturnRestoreId) }
        return modalReturnResult
    }

    func restorePosition(nodeId: Int64, facts: CjguiInstalledSourceFacts, currentScenes: CjguiWindowScenePublication,
        restoration: CjguiWindowSelectionRestoreLifecycle, navigation: CjguiWindowFocusNavigation,
        projectedFocus: CjguiWindowFocusState, outcome: CjguiWindowNativeOutcome): Bool {
        if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_begin", "target=${nodeId}") }
        try {
        modalReturnNodeId = nodeId; modalReturnRestoreId = -1; modalReturnResult = "restore_refused"
        let target = facts.scene.nodeForId(nodeId)
        var ownedRestoreRefused = false
        if (nodeId == facts.sourceNode && target.resourceId == facts.sourceResource &&
            target.nodeKind == facts.sourceKind && cjguiEditableTextFocusKind(target.nodeKind)) {
            // Generated single-line fields also bind this existing range
            // session. Its current selection must replace the old bookmark.
            let admitted = restoration.enqueueOwned(false) >= 0
            if (admitted) { modalReturnRestoreId = restoration.pendingId() }
            if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_owned", "admitted=${admitted}") }
            if (admitted) { return true }
            // Match focusNativeStatus's source-surface admission: this
            // multiline protocol needs its owned proof, even if an old plain
            // bookmark exists. A focus receipt cannot replace that proof.
            if (internalRendererSourceRangeSupported() && facts.deliversDelta &&
                target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) { return false }
            // Ordinary whole-value controls have an independent native writer.
            // Return only their focus; an owned refusal must never fall through
            // to the old bookmark's selection setter or claim "installed".
            ownedRestoreRefused = true
            if (modalReturnTraceEnabled) {
                restoration.traceModalReturn("restore_owned_refused_focus_fallthrough", "target=${nodeId}")
            }
        } else if (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && nodeId == facts.previewNode) {
            let saved = match (modalSelectionCoordinates) { case Some(value) => value; case None => return false }
            let session = match (facts.source) { case Some(value) => value; case None => return false }
            let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return false }
            if (target.resourceId != saved.targetResourceId || target.value != saved.targetBody ||
                !saved.matches(selected, session.freezeSelectionTicket(), facts.bindingEpoch, facts.session)) { return false }
            let ticket = match (restoration.freezeAcceptedSelection(nodeId)) { case Some(value) => value; case None => return false }
            modalReturnRestoreId = restoration.requestMapped(ticket, selected.anchorByte, selected.focusByte,
                saved.targetSelectionStart16, saved.targetSelectionEnd16, { => }, sourceCoordinatesAreBytes: true)
            return modalReturnRestoreId >= 0
        }
        if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_focus_begin", "target=${nodeId}") }
        let focused = navigation.focusProjectedNode(nodeId)
        if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_focus_end", "target=${nodeId} focused=${focused}") }
        if (!focused) { modalReturnResult = "focus_refused"; return false }
        if (ownedRestoreRefused) {
            modalReturnResult = "focused"
            if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_focus_only", "reason=owned_refused") }
            return true
        }
        if (let Some(bookmark) <- modalTextFocusBookmark) {
            if (bookmark.nodeId == nodeId && bookmark.resourceId == target.resourceId && bookmark.nodeKind == target.nodeKind) {
                let length = cjguiSelectionUtf16Length(target.value)
                let start = if (bookmark.selectionStart < length) { bookmark.selectionStart } else { length }
                let end = if (bookmark.selectionEnd < length) { bookmark.selectionEnd } else { length }
                let restored = internalRendererRestoreComposableSelection(facts.session, nodeId, target.resourceId,
                    target.nodeKind, currentScenes.input.version, target.value, start, end)
                if (restored[0] != CJGUI_INTERNAL_RENDERER_OK) {
                    modalReturnResult = "native_refused_${restored[0]}"; outcome.recordFailure(modalReturnResult)
                    return false
                }
                projectedFocus.recordSelection(restored[1], restored[2])
                modalReturnResult = "installed"
                return true
            }
        }
        if (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT_INPUT || target.nodeKind == CJGUI_COMPOSABLE_UI_INTEGER_INPUT ||
            target.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
            // A whole-value editor's meaningful restore IS the restored focus:
            // its writes continue through the ordinary writer. Refusing here
            // (the old bookmark_unavailable) left keyboard focus nowhere after
            // a modal exit and the first keystroke was lost.
            modalReturnResult = "focused"
            if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_focus_only", "reason=whole_value_no_bookmark") }
            return true
        }
        modalReturnResult = "focused"
        return true
        } finally {
            if (modalReturnTraceEnabled) { restoration.traceModalReturn("restore_end", "target=${nodeId}") }
        }
    }

    func finishInlineRestore(value: CjguiInstalledSelectionCompletion, commandDeclarationsReady: Bool,
        sessionToken: UInt64, isCurrent: (CjguiInstalledSelectionCompletion) -> Bool, trace: (String, String) -> Unit): Unit {
        if (let Some(returning) <- inlineDismissalReturn) {
            if (returning.restore != value.requestId) { return }
            if (!commandDeclarationsReady) {
                retireInline(returning, "inline_owned_return_commands_unpublished", sessionToken)
                return
            }
            if (returning.transfer == 0u64 || returning.transfer != value.transferId ||
                value.windowSession != sessionToken || value.sourceContextEpoch != returning.context ||
                value.targetSceneVersion != returning.closedScene ||
                value.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
                !returning.sameSource(value.sourceSelection, false) || !isCurrent(value)) {
                retireInline(returning, "inline_owned_return_receipt_mismatch", sessionToken)
                return
            }
            inlineDismissalReturn = None
            let result = internalRendererSettleModalExit(sessionToken, returning.interaction, 4u32,
                UInt64(returning.carrier), "inline_owned_return_receipt")
            if (modalReturnTraceEnabled) {
                trace("inline_owned_return_receipt",
                    "interaction=${returning.interaction} request=${value.requestId} transfer=${value.transferId} status=${result}")
            }
        }
    }

    func associateInlineRestore(request: Int64, transfer: UInt64, sessionToken: UInt64): Bool {
        if (let Some(waiting) <- contextMenuSelection) {
            if (waiting.restoreId == request) {
                return transfer != 0u64 && internalRendererSettleModalExit(sessionToken, waiting.interaction,
                    5u32, transfer, "context_menu_selection_transfer") == CJGUI_INTERNAL_RENDERER_OK
            }
        }
        if (let Some(returning) <- inlineDismissalReturn) {
            if (returning.restore == request) {
                if (transfer == 0u64 || (returning.transfer != 0u64 && returning.transfer != transfer) ||
                    internalRendererSettleModalExit(sessionToken, returning.interaction, 5u32, transfer,
                        "inline_owned_restore_prepared") != CJGUI_INTERNAL_RENDERER_OK) { return false }
                returning.transfer = transfer
            }
        }
        return true
    }
}
