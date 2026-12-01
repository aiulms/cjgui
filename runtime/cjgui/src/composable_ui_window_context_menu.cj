package cjgui

import std.collection.*
import std.env.*

func cjguiContextMenuSceneHasLayer(scene: CjguiComposableUiScene, layerId: String): Bool {
    for (node in scene.nodes()) {
        if (node.layerId == layerId) { return true }
    }
    return false
}

/// Keeps one accepted menu request, its source-bound commands and one-shot
/// outside activation suppression. Native and document work is handed back
/// through the established guard and selection restoration entry points.
class CjguiWindowContextMenu {
    private var activeContextMenuRequest: ?CjguiComposableUiContextMenuRequest = None
    private var contextMenuRequestSequence: Int64 = 0
    private var contextMenuAcceptedSceneVersion: Int64 = -1
    private var contextMenuDismissReason: String = ""
    private var contextMenuOutsideSuppressNodeId: Int64 = -1
    private var contextMenuOutsideSuppressResourceId: Int64 = -1
    private var contextMenuOutsideSuppressNodeKind: Int64 = -1
    private var contextMenuOutsideSuppressProjection: Int64 = -1
    private var contextMenuOutsideSuppressPending: Bool = false
    private let contextMenuCommands = ArrayList<CjguiContextMenuDeclaredCommand>()
    // The list is a replaceable declaration set, not an append-only native
    // registration. Native only ever sees normalized key input; Cangjie owns
    // target, focus policy and lifecycle.

    func reconcile(nativeInputScene: CjguiComposableUiScene, handler: ?CjguiComposableUiContextMenuRequestHandler,
        matches: (CjguiComposableUiContextMenuRequest) -> Bool,
        withdraw: (CjguiComposableUiContextMenuRequest) -> Unit,
        install: (CjguiComposableUiContextMenuRequest) -> Bool,
        requestSelectionRestore: (CjguiComposableUiContextMenuRequest) -> Int64): Unit {
        let request = match (activeContextMenuRequest) { case Some(value) => value; case None => return }
        let consumer = match (handler) {
            case Some(value) => value
            case None => withdraw(request); retireRequest(); return
        }
        if (!matches(request)) {
            withdraw(request)
            retireRequest()
            consumer.contextMenuRequestEnded(request.requestId, "target_or_selection_changed")
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=target_or_selection_changed")
            getStdOut().flush()
            return
        }
        if (cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) {
            if (contextMenuAcceptedSceneVersion == nativeInputScene.version) { return }
            if (!install(request)) {
                withdraw(request)
                retireRequest()
                consumer.contextMenuRequestEnded(request.requestId, "native_guard_install_failed")
                getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=native_guard_install_failed")
                getStdOut().flush()
                return
            }
            contextMenuAcceptedSceneVersion = nativeInputScene.version
            var layer = CjguiComposableUiLayoutNode.missing()
            for (candidate in nativeInputScene.nodes()) {
                if (candidate.layerId == request.layerId) { layer = candidate; break }
            }
            let ticketFields = match (request.selectionTicket) {
                case Some(ticket) => "binding_epoch=${request.bindingEpoch} context_epoch=${ticket.contextEpoch} source_version=${ticket.sourceVersion} content_version=${ticket.contentVersion} mirror_revision=${ticket.mirrorRevision} selection_revision=${ticket.selectionRevision}"
                case None => "binding_epoch=${request.bindingEpoch} context_epoch=none source_version=none content_version=none mirror_revision=none selection_revision=none"
            }
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=installed request_id=${request.requestId} node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} identity=${request.identityKey} scene=${nativeInputScene.version} selection=${request.selectionAnchor16},${request.selectionFocus16} proxy_selection=${request.proxySelectionStart16},${request.proxySelectionEnd16} ${ticketFields} host=${request.hostLocalX},${request.hostLocalY} viewport=${nativeInputScene.viewport.x},${nativeInputScene.viewport.y},${nativeInputScene.viewport.width},${nativeInputScene.viewport.height} rect=${layer.bounds.x},${layer.bounds.y},${layer.bounds.width},${layer.bounds.height} layer_rect=${layer.bounds.x},${layer.bounds.y},${layer.bounds.width},${layer.bounds.height} layer=${request.layerId}")
            getStdOut().flush()
            return
        }
        if (contextMenuAcceptedSceneVersion >= 0) {
            withdraw(request)
            var restoreId: Int64 = -1
            // Only an unchanged frozen ticket may restore the prior selection;
            // requestTextSelectionRestore creates a fresh, identity-bound
            // installation request and is superseded by any later selection.
            if (request.selectionTicket.isSome() && request.proxySelectionStart16 >= 0 &&
                request.proxySelectionEnd16 >= request.proxySelectionStart16 &&
                matches(request)) {
                restoreId = requestSelectionRestore(request)
            }
            retireRequest()
            let reason = if (contextMenuDismissReason.size > 0) { contextMenuDismissReason } else { "dismissed" }
            consumer.contextMenuRequestEnded(request.requestId, reason)
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=${reason} restore_id=${restoreId}")
            getStdOut().flush()
            contextMenuDismissReason = ""
        }
    }

    func consumeOutsideActivation(event: InternalRendererPumpResult): Bool {
        if (!contextMenuOutsideSuppressPending || Int64(event.nodeId) != contextMenuOutsideSuppressNodeId ||
            event.resourceId != contextMenuOutsideSuppressResourceId ||
            Int64(event.nodeKind) != contextMenuOutsideSuppressNodeKind ||
            Int64(event.projectionVersion) != contextMenuOutsideSuppressProjection) { return false }
        contextMenuOutsideSuppressPending = false
        return true
    }

    func declareCommand(command: CjguiComposableUiCommand, source: CjguiContextMenuCommandSource): Bool {
        for (existing in contextMenuCommands) {
            if (existing.command.id == command.id) { return false }
        }
        contextMenuCommands.add(CjguiContextMenuDeclaredCommand(command, source))
        return true
    }

    func currentRequest(): ?CjguiComposableUiContextMenuRequest { return activeContextMenuRequest }
    func requestSequence(): Int64 { return contextMenuRequestSequence }
    func acceptedVersion(): Int64 { return contextMenuAcceptedSceneVersion }
    func commandCount(): Int64 { return contextMenuCommands.size }
    func commandAt(index: Int64): CjguiContextMenuDeclaredCommand { return contextMenuCommands[index] }

    func startRequest(): Unit {
        contextMenuRequestSequence += 1
        contextMenuCommands.clear()
    }

    func publishRequest(request: CjguiComposableUiContextMenuRequest): Unit {
        activeContextMenuRequest = Some(request)
        contextMenuAcceptedSceneVersion = -1
        contextMenuDismissReason = ""
    }

    func retireRequest(): Unit {
        activeContextMenuRequest = None
        contextMenuCommands.clear()
        contextMenuAcceptedSceneVersion = -1
    }

    func setDismissReason(reason: String): Unit { contextMenuDismissReason = reason }

    func suppressOutsideActivation(target: CjguiComposableUiLayoutNode, sceneVersion: Int64): Unit {
        contextMenuOutsideSuppressNodeId = target.nodeId
        contextMenuOutsideSuppressResourceId = target.resourceId
        contextMenuOutsideSuppressNodeKind = target.nodeKind
        contextMenuOutsideSuppressProjection = sceneVersion
        contextMenuOutsideSuppressPending = true
    }

    func clearOutsideActivation(): Unit { contextMenuOutsideSuppressPending = false }
}
