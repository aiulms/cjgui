package cjgui

import std.collection.*
import std.env.*

func cjguiContextMenuSceneHasLayer(scene: CjguiComposableUiScene, layerId: String): Bool {
    for (node in scene.nodes()) {
        if (node.layerId == layerId) { return true }
    }
    return false
}

/// One accepted menu invocation resolved to the live target the window must
/// dispatch. Package-visible glue value; it holds no authority of its own.
struct CjguiContextMenuResolvedCommand {
    let target: CjguiComposableUiLayoutNode
    let source: CjguiContextMenuCommandSource

    init(target: CjguiComposableUiLayoutNode, source: CjguiContextMenuCommandSource) {
        this.target = target
        this.source = source
    }
}

/// Outside-focus activation that passed every accepted-scene check before the
/// window remembered the interaction and applied the event. `rememberInteraction`
/// must stay ahead of the controller, so the caller performs that pair itself.
struct CjguiContextMenuOutsidePrepared {
    let layer: CjguiComposableUiLayoutNode
    let target: CjguiComposableUiLayoutNode
    let requestId: Int64

    init(layer: CjguiComposableUiLayoutNode, target: CjguiComposableUiLayoutNode, requestId: Int64) {
        this.layer = layer
        this.target = target
        this.requestId = requestId
    }
}

/// Dismiss activation that already matched the accepted menu layer.
struct CjguiContextMenuDismissPrepared {
    let layer: CjguiComposableUiLayoutNode
    let eventText: String
    let reason: String

    init(layer: CjguiComposableUiLayoutNode, eventText: String, reason: String) {
        this.layer = layer
        this.eventText = eventText
        this.reason = reason
    }
}

/// Guard installation outcome. `nativeStatus` is None when the pre-check
/// refused before any native call, so the window never rewrites its recorded
/// native status for a call that did not happen.
struct CjguiContextMenuGuardInstallResult {
    let installed: Bool
    let nativeStatus: ?Int32

    init(installed: Bool, nativeStatus: ?Int32) {
        this.installed = installed
        this.nativeStatus = nativeStatus
    }
}

func cjguiCommandTargetReferenceKey(command: CjguiComposableUiCommand): String {
    if (let Some(identity) <- command.targetReference.scopedIdentity()) {
        return "scoped:${identity.canonicalKey()}"
    }
    return "manual:${command.targetReference.manualNodeId()}"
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

    // ---- Accepted request lifecycle, guard installation and invocation ----

    /// Shared by pointer and keyboard entry. Both callers pass an accepted
    /// target and placement anchor; this function alone freezes the selection
    /// ticket, allocates the request id and hands the declarative projection to
    /// the consumer. A keyboard anchor is derived from accepted bounds for
    /// placement only, never from a synthetic pointer event.
    func beginRequest(consumer: CjguiComposableUiContextMenuRequestHandler,
        target: CjguiComposableUiLayoutNode, projectionVersion: Int64, hostLocalX: Int64, hostLocalY: Int64,
        origin: String, nativeInputScene: CjguiComposableUiScene, sessionToken: UInt64,
        textSessionBindingEpoch: UInt64, ownedTextSession: ?CjguiTextSession,
        ownedTextSessionNodeId: Int64, presentationTextSessionNodeId: Int64,
        focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
        focusedSelectionStart: Int64, focusedSelectionEnd: Int64): Bool {
        if (let Some(previous) <- currentRequest()) {
            withdrawGuard(previous, sessionToken)
            consumer.contextMenuRequestEnded(previous.requestId, "superseded")
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${previous.requestId} reason=superseded")
            getStdOut().flush()
        }
        startRequest()
        let binding = textSessionBindingEpoch
        var ticket: ?CjguiTextSelectionTicket = None
        var contextEpoch: Int64 = -1
        var sourceVersion: Int64 = -1
        var selectionRevision: Int64 = -1
        var anchor: Int64 = 0
        var focus: Int64 = 0
        var proxyStart: Int64 = -1
        var proxyEnd: Int64 = -1
        if (let Some(session) <- ownedTextSession) {
            let ownsTarget = target.nodeId == ownedTextSessionNodeId ||
                (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && target.nodeId == presentationTextSessionNodeId)
            if (ownsTarget && session.isBound()) {
                let semantic = session.freezeSelectionTicket()
                let range = session.selection16()
                ticket = Some(semantic)
                contextEpoch = semantic.contextEpoch
                sourceVersion = semantic.sourceVersion
                selectionRevision = semantic.selectionRevision
                anchor = range[0]
                focus = range[1]
                // An owned INPUT uses exactly the source mirror's coordinates.
                // A presentation TEXT range must be read in its own value.
                if (target.nodeId == ownedTextSessionNodeId && target.value == session.mirrorText()) {
                    proxyStart = range[0]
                    proxyEnd = range[1]
                }
            }
        }
        let nativeSelection = internalRendererReadComposableSelection(sessionToken, target.nodeId,
            target.resourceId, target.nodeKind, nativeInputScene.version, target.value)
        if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK) {
            proxyStart = nativeSelection[1]
            proxyEnd = nativeSelection[2]
        }
        if (ticket.isNone() && focusedNodeId == target.nodeId && focusedResourceId == target.resourceId &&
            focusedNodeKind == target.nodeKind) {
            anchor = focusedSelectionStart
            focus = focusedSelectionEnd
        }
        let request = CjguiComposableUiContextMenuRequest(requestSequence(), target,
            projectionVersion, hostLocalX, hostLocalY, binding, ticket, contextEpoch,
            sourceVersion, selectionRevision, anchor, focus, proxyStart, proxyEnd)
        publishRequest(request)
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=request request_id=${request.requestId} origin=${origin} " +
            "node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} " +
            "identity=${request.identityKey} host=${request.hostLocalX},${request.hostLocalY} " +
            "scene=${nativeInputScene.version}")
        getStdOut().flush()
        if (consumer.requestContextMenu(request)) { return true }
        withdrawGuard(request, sessionToken)
        retireRequest()
        consumer.contextMenuRequestEnded(request.requestId, "request_refused")
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=request_refused")
        getStdOut().flush()
        return false
    }

    func routeRequest(event: InternalRendererPumpResult, nativeInputScene: CjguiComposableUiScene,
        controller: CjguiComposableUiController, sessionToken: UInt64,
        textSessionBindingEpoch: UInt64, ownedTextSession: ?CjguiTextSession,
        ownedTextSessionNodeId: Int64, presentationTextSessionNodeId: Int64,
        focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
        focusedSelectionStart: Int64, focusedSelectionEnd: Int64): Bool {
        let target = nativeInputScene.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0) { return false }
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let consumer = match (handler) { case Some(value) => value; case None => return false }
        return beginRequest(consumer, target, Int64(event.projectionVersion),
            Int64(event.pointerX) - nativeInputScene.viewport.x,
            Int64(event.pointerY) - nativeInputScene.viewport.y, "pointer", nativeInputScene, sessionToken,
            textSessionBindingEpoch, ownedTextSession, ownedTextSessionNodeId,
            presentationTextSessionNodeId, focusedNodeId, focusedResourceId, focusedNodeKind,
            focusedSelectionStart, focusedSelectionEnd)
    }

    /// The request-identity admission that must precede a reconcile. Refusals
    /// and their logs stay here; the window reconciles the accepted scene only
    /// after this admission, exactly as the surrounding entry always did.
    func admitInvocation(requestId: Int64, commandId: String, sceneVersion: Int64):
        ?CjguiComposableUiContextMenuRequest {
        let request = match (currentRequest()) {
            case Some(value) => value
            case None =>
                let _ = commandRefused(requestId, commandId, sceneVersion, "no_active_request")
                return None
        }
        if (request.requestId != requestId) {
            let _ = commandRefused(requestId, commandId, sceneVersion, "request_identity_mismatch")
            return None
        }
        return Some(request)
    }

    func resolveCommandInvocationTarget(request: CjguiComposableUiContextMenuRequest, requestId: Int64,
        commandId: String, nativeInputScene: CjguiComposableUiScene,
        commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
        textSessionBindingEpoch: UInt64, ownedTextSession: ?CjguiTextSession): ?CjguiContextMenuResolvedCommand {
        if (acceptedVersion() < 0 || acceptedVersion() != nativeInputScene.version ||
            !requestMatches(request, nativeInputScene, textSessionBindingEpoch, ownedTextSession) ||
            !cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) {
            let _ = commandRefused(requestId, commandId, nativeInputScene.version, "accepted_target_stale")
            return None
        }
        for (commandIndex in 0..commandCount()) {
            let declared = commandAt(commandIndex)
            let declaration = declared.command
            if (declaration.id != commandId || !declaration.isEnabled) { continue }
            var target = CjguiComposableUiLayoutNode.missing()
            var focusScopeId = declaration.focusScopeId
            match (declared.source) {
                case CjguiContextMenuCommandSource.WindowCommand =>
                    // A menu declaration authorizes only the command the
                    // application still declares for the same target. Re-read
                    // the live command source here so an old row or an old
                    // invocation cannot execute a command that was disabled,
                    // removed or re-targeted while the menu stayed open. The
                    // frozen declaration alone is not proof.
                    let live = match (commandState.declaredCommandForId(commandId)) {
                        case Some(value) => value
                        case None =>
                            let _ = commandRefused(requestId, commandId, nativeInputScene.version, "command_revoked")
                            return None
                    }
                    if (!live.isEnabled) {
                        let _ = commandRefused(requestId, commandId, nativeInputScene.version, "command_disabled")
                        return None
                    }
                    if (!commandDeclarationMatches(declaration, live)) {
                        let _ = commandRefused(requestId, commandId, nativeInputScene.version, "command_declaration_changed")
                        return None
                    }
                    target = acceptedCommandTarget(nativeInputScene, live, identityRegistry)
                    focusScopeId = live.focusScopeId
                case CjguiContextMenuCommandSource.RequestLocal =>
                    target = acceptedCommandTarget(nativeInputScene, declaration, identityRegistry)
            }
            if (targetOwnsRequest(target, request, focusScopeId)) {
                return Some(CjguiContextMenuResolvedCommand(target, declared.source))
            }
        }
        let _ = commandRefused(requestId, commandId, nativeInputScene.version, "command_not_declared")
        return None
    }

    func declareBoundCommand(requestId: Int64, command: CjguiComposableUiCommand,
        source: CjguiContextMenuCommandSource, nativeInputScene: CjguiComposableUiScene,
        commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
        textSessionBindingEpoch: UInt64, ownedTextSession: ?CjguiTextSession): Bool {
        let request = match (currentRequest()) { case Some(value) => value; case None => return false }
        if (request.requestId != requestId || !command.isValid() || command.id.size == 0 ||
            !command.isEnabled || !requestMatches(request, nativeInputScene, textSessionBindingEpoch, ownedTextSession)) { return false }
        var target = CjguiComposableUiLayoutNode.missing()
        var focusScopeId = command.focusScopeId
        match (source) {
            case CjguiContextMenuCommandSource.WindowCommand =>
                // The menu declaration must name a command that is still in the
                // window's current command source, with the same target
                // reference and scope. A caller cannot authorize a command the
                // application already disabled, removed, or re-targeted, even
                // if its id still looks valid. A missing binding is a refusal,
                // not a reason to treat the command as request-local.
                let live = match (commandState.declaredCommandForId(command.id)) {
                    case Some(value) => value
                    case None => return false
                }
                if (!live.isEnabled || !commandDeclarationMatches(command, live)) { return false }
                target = acceptedCommandTarget(nativeInputScene, live, identityRegistry)
                focusScopeId = live.focusScopeId
            case CjguiContextMenuCommandSource.RequestLocal =>
                target = acceptedCommandTarget(nativeInputScene, command, identityRegistry)
        }
        if (!targetOwnsRequest(target, request, focusScopeId)) { return false }
        return declareCommand(command, source)
    }

    func prepareOutsideFocus(event: InternalRendererPumpResult, nativeInputScene: CjguiComposableUiScene,
        textSessionBindingEpoch: UInt64, ownedTextSession: ?CjguiTextSession): ?CjguiContextMenuOutsidePrepared {
        let request = match (currentRequest()) { case Some(value) => value; case None => return None }
        if (acceptedVersion() < 0 || acceptedVersion() != nativeInputScene.version ||
            Int64(event.projectionVersion) != nativeInputScene.version ||
            !requestMatches(request, nativeInputScene, textSessionBindingEpoch, ownedTextSession) ||
            !cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) { return None }
        let target = nativeInputScene.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0 || target.inputScopeId == request.layerId || !event.pointerGeometryAccepted) { return None }
        var layerNode = CjguiComposableUiLayoutNode.missing()
        for (candidate in nativeInputScene.nodes()) {
            if (candidate.layerId == request.layerId) { layerNode = candidate; break }
        }
        if (layerNode.nodeId < 0) { return None }
        if (layerNode.bounds.contains(Int64(event.pointerX), Int64(event.pointerY))) { return None }
        return Some(CjguiContextMenuOutsidePrepared(layerNode, target, request.requestId))
    }

    func prepareDismiss(event: InternalRendererPumpResult, nativeInputScene: CjguiComposableUiScene,
        sessionToken: UInt64, textSessionBindingEpoch: UInt64,
        ownedTextSession: ?CjguiTextSession): ?CjguiContextMenuDismissPrepared {
        let request = match (currentRequest()) { case Some(value) => value; case None => return None }
        let eventText = internalRendererFormEventText(sessionToken)
        let outside = eventText == "outside:${request.requestId}"
        let escape = eventText == "escape:${request.requestId}"
        if ((!outside && !escape) ||
            acceptedVersion() < 0 || acceptedVersion() != nativeInputScene.version ||
            Int64(event.projectionVersion) != nativeInputScene.version ||
            !requestMatches(request, nativeInputScene, textSessionBindingEpoch, ownedTextSession) ||
            (outside && !event.pointerGeometryAccepted)) { return None }
        var layer = CjguiComposableUiLayoutNode.missing()
        for (candidate in nativeInputScene.nodes()) {
            if (candidate.layerId == request.layerId) { layer = candidate; break }
        }
        if (layer.nodeId < 0 || Int64(event.nodeId) != layer.nodeId || event.resourceId != layer.resourceId ||
            Int64(event.nodeKind) != layer.nodeKind ||
            (outside && layer.bounds.contains(Int64(event.pointerX), Int64(event.pointerY)))) { return None }
        return Some(CjguiContextMenuDismissPrepared(layer, eventText, if (escape) { "escape" } else { "outside" }))
    }

    func installGuard(request: CjguiComposableUiContextMenuRequest, nativeInputScene: CjguiComposableUiScene,
        sessionToken: UInt64, scopes: CjguiComposableUiNativeInputScopeTable): CjguiContextMenuGuardInstallResult {
        var layer = CjguiComposableUiLayoutNode.missing()
        for (node in nativeInputScene.nodes()) {
            if (node.layerId == request.layerId) { layer = node; break }
        }
        if (layer.nodeId < 0 || layer.inputScopeId != request.layerId) {
            return CjguiContextMenuGuardInstallResult(false, None)
        }
        let scope = scopes.codeFor(request.layerId)
        if (scope == 0u64) { return CjguiContextMenuGuardInstallResult(false, None) }
        let status = internalRendererSetComposableContextMenuGuard(sessionToken,
            UInt64(nativeInputScene.version), scope, UInt64(request.requestId), UInt64(layer.nodeId),
            layer.resourceId, UInt32(layer.nodeKind), layer.bounds.x, layer.bounds.y,
            layer.bounds.width, layer.bounds.height, true)
        return CjguiContextMenuGuardInstallResult(status == CJGUI_INTERNAL_RENDERER_OK, Some(status))
    }

    func withdrawGuard(request: CjguiComposableUiContextMenuRequest, sessionToken: UInt64): Unit {
        let _ = internalRendererSetComposableContextMenuGuard(sessionToken, 0u64, 0u64,
            UInt64(request.requestId), 0u64, -1, 0u32, 0, 0, 0, 0, false)
    }

    private func acceptedCommandTarget(scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand,
        identityRegistry: CjguiComposableUiIdentityRegistry): CjguiComposableUiLayoutNode {
        return scene.nodeForId(identityRegistry.acceptedNodeIdForReference(declaration.targetReference))
    }

    private func commandDeclarationMatches(staged: CjguiComposableUiCommand,
        live: CjguiComposableUiCommand): Bool {
        return staged.id == live.id && cjguiCommandTargetReferenceKey(staged) == cjguiCommandTargetReferenceKey(live) &&
            staged.focusScopeId == live.focusScopeId &&
            cjguiCommandCompletionPolicyCode(staged.completionPolicy) ==
            cjguiCommandCompletionPolicyCode(live.completionPolicy)
    }

    private func targetOwnsRequest(target: CjguiComposableUiLayoutNode,
        request: CjguiComposableUiContextMenuRequest, focusScopeId: String): Bool {
        let ticketOwnsText = request.selectionTicket.isSome() && target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        return target.nodeId == request.nodeId && target.resourceId == request.resourceId &&
            target.nodeKind == request.nodeKind && target.identityKey == request.identityKey &&
            target.value == request.value && target.isEnabled && target.inputScopeId == focusScopeId &&
            (target.canReceiveInput() || ticketOwnsText)
    }

    private func commandRefused(requestId: Int64, commandId: String, sceneVersion: Int64, reason: String): Bool {
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${sceneVersion} reason=${reason}")
        getStdOut().flush()
        return false
    }

    func requestMatches(request: CjguiComposableUiContextMenuRequest,
        scene: CjguiComposableUiScene, textSessionBindingEpoch: UInt64,
        ownedTextSession: ?CjguiTextSession): Bool {
        if (textSessionBindingEpoch != request.bindingEpoch) { return false }
        let node = scene.nodeForId(request.nodeId)
        if (node.nodeId != request.nodeId || node.resourceId != request.resourceId ||
            node.nodeKind != request.nodeKind || node.identityKey != request.identityKey || node.value != request.value) {
            return false
        }
        if (let Some(ticket) <- request.selectionTicket) {
            let session = match (ownedTextSession) { case Some(value) => value; case None => return false }
            return session.isBound() && session.selectionTicketMatches(ticket) &&
                ticket.contextEpoch == request.contextEpoch && ticket.sourceVersion == request.sourceVersion &&
                ticket.selectionRevision == request.selectionRevision
        }
        return true
    }
}
