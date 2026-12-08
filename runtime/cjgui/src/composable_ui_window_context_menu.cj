package cjgui

import std.collection.*
import std.env.*

func cjguiContextMenuSceneHasLayer(scene: CjguiComposableUiScene, layerId: String): Bool {
    for (node in scene.nodes()) {
        if (node.layerId == layerId) { return true }
    }
    return false
}

// Linux 的文本代理在指针右键请求发出期间就地安装命中（焦点与选区落进代理），共同层的
// 绑定纪元因此恰好前进一。只有这样的平台可以把“前进一”读作请求自身的安装。macOS 在
// 这一步不安装（命中在发布时由 installed-range 回执采纳），同样的签名是一次重绑定，
// 待处理的请求必须照旧失效；Windows 不报代理选区，同样保持原规则。
@When[os == "Linux"]
func internalRendererContextMenuRequestInstallsPointerHit(): Bool { true }

@When[os != "Linux"]
func internalRendererContextMenuRequestInstallsPointerHit(): Bool { false }

/// One accepted menu invocation resolved to the live target the window must
/// dispatch. Package-visible glue value; it holds no authority of its own.
struct CjguiContextMenuResolvedCommand {
    let target: CjguiComposableUiLayoutNode
    let source: CjguiContextMenuCommandSource
    let returnRowId: Int64

    init(target: CjguiComposableUiLayoutNode, source: CjguiContextMenuCommandSource, returnRowId: Int64) {
        this.target = target
        this.source = source
        this.returnRowId = returnRowId
    }
}

class CjguiRestoredContextMenuCommand {
    let request: CjguiComposableUiContextMenuRequest
    let commandId: String
    let interaction: UInt64
    let before: CjguiSourceSelectionSnapshot
    // Effective ticket at registration: the request's own frozen ticket, or
    // the guarded ticket adopted for an accepted off-caret text hit.
    let ticket: CjguiTextSelectionTicket
    let intent: CjguiContextRestoreIntent
    let apply: () -> Bool
    var restoreId: Int64 = -1

    init(request: CjguiComposableUiContextMenuRequest, commandId: String, interaction: UInt64,
        before: CjguiSourceSelectionSnapshot, ticket: CjguiTextSelectionTicket,
        intent: CjguiContextRestoreIntent, apply: () -> Bool) {
        this.request = request
        this.commandId = commandId
        this.interaction = interaction
        this.before = before
        this.ticket = ticket
        this.intent = intent
        this.apply = apply
    }

    /// Record the proxy restore queued by the accepted menu dismissal. The
    /// handoff, not the mutable field, owns the terminal state.
    func noteRestoreId(value: Int64): Unit {
        this.restoreId = value
        this.intent.dismiss(value)
    }

    func sameDocument(value: CjguiSourceSelectionSnapshot): Bool {
        return before.documentId == value.documentId && before.sessionEpoch == value.sessionEpoch &&
            before.viewGeneration == value.viewGeneration
    }

    func matchesRestoredSource(value: CjguiSourceSelectionSnapshot): Bool {
        return sameDocument(value) && before.version == value.version &&
            before.anchorByte == value.anchorByte && before.focusByte == value.focusByte
    }
}

/// A selection submitted by one accepted menu command. The publication
/// callback attaches that operation's actual installation, not a pending id.
class CjguiContextMenuSelectionAction {
    let request: CjguiComposableUiContextMenuRequest
    let scene: Int64
    let before: CjguiSourceSelectionSnapshot
    let interaction: UInt64
    var restoreId: Int64 = -1
    var accepted: Bool = false
    var installed: ?CjguiInstalledSelectionCompletion = None

    init(request: CjguiComposableUiContextMenuRequest, scene: Int64, before: CjguiSourceSelectionSnapshot,
        interaction: UInt64) {
        this.request = request; this.scene = scene; this.before = before; this.interaction = interaction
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
    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState
    private let textBinding: CjguiWindowTextBinding
    private let commandState: CjguiWindowCommandState
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let nativeOutcome: CjguiWindowNativeOutcome

    init(controller: CjguiComposableUiController,
        nativeLifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication,
        projectedFocus: CjguiWindowFocusState,
        textBinding: CjguiWindowTextBinding,
        commandState: CjguiWindowCommandState,
        identityRegistry: CjguiComposableUiIdentityRegistry,
        nativeOutcome: CjguiWindowNativeOutcome) {
        this.controller = controller
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.projectedFocus = projectedFocus
        this.textBinding = textBinding
        this.commandState = commandState
        this.identityRegistry = identityRegistry
        this.nativeOutcome = nativeOutcome
    }

    private var activeContextMenuRequest: ?CjguiComposableUiContextMenuRequest = None
    private var contextMenuRequestSequence: Int64 = 0
    private var contextMenuAcceptedSceneVersion: Int64 = -1
    private var contextMenuDismissReason: String = ""
    // Origin/session facts frozen with the request. A pointer request may
    // adopt the ticket of an accepted off-caret text hit; a keyboard request
    // never does, and a rebind or context change refuses the adoption.
    private var contextMenuRequestOriginValue: String = ""
    private var contextMenuRequestSession: ?CjguiTextSession = None
    private var contextMenuRequestContextEpoch: Int64 = -1
    private var contextMenuSourceAtPointer: ?CjguiTextSelectionTicket = None
    private var preservedTextReturn: ?(CjguiComposableUiLayoutNode, Int64, Int64) = None
    private var collectingTextHit: Int64 = -1
    private var adoptedTextHit: ?CjguiContextTextHitTicket = None
    private var contextMenuOutsideSuppressNodeId: Int64 = -1
    private var contextMenuOutsideSuppressResourceId: Int64 = -1
    private var contextMenuOutsideSuppressNodeKind: Int64 = -1
    private var contextMenuOutsideSuppressProjection: Int64 = -1
    private var contextMenuOutsideSuppressPending: Bool = false
    private let contextMenuCommands = ArrayList<CjguiContextMenuDeclaredCommand>()
    private var restoredCommand: ?CjguiRestoredContextMenuCommand = None
    private var selecting: ?CjguiContextMenuSelectionAction = None
    private var selectionToReturn: ?CjguiContextMenuSelectionAction = None
    // The list is a replaceable declaration set, not an append-only native
    // registration. Native only ever sees normalized key input; Cangjie owns
    // target, focus policy and lifecycle.

    func reconcile(restoration: CjguiWindowSelectionRestoreLifecycle,
        installedCompletion!: () -> ?CjguiInstalledSelectionCompletion = {=> None}): Unit {
        if (activeContextMenuRequest.isNone()) { return }
        let nativeInputScene = scenes.input
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let request = match (activeContextMenuRequest) { case Some(value) => value; case None => return }
        let consumer = match (handler) {
            case Some(value) => value
            case None => this.withdrawGuard(request, nativeLifetime.sessionToken); retireRequest(); return
        }
        // Late hit adoption: on a retained submission the install can finish
        // after this request was published, so the publication-time adoption
        // saw no completion. When that exact install is now visible with the
        // request's next binding epoch, adopt it before deciding staleness.
        if (this.adoptedTicketFor(request).isNone()) {
            if (let Some(installed) <- installedCompletion()) {
                if (installed.windowSession == nativeLifetime.sessionToken &&
                    installed.targetNodeId == request.nodeId &&
                    installed.targetResourceId == request.resourceId &&
                    installed.targetNodeKind == request.nodeKind &&
                    installed.targetBody == request.value &&
                    installed.targetBindingEpoch == request.bindingEpoch + 1u64) {
                    let _ = this.adoptOffCaretTextTicket(request, parked: Some(installed))
                }
            }
        }
        if (!this.contextMenuRequestMatches(request)) {
            this.withdrawGuard(request, nativeLifetime.sessionToken)
            this.cancelRestoredCommand("target_or_selection_changed")
            retireRequest()
            consumer.contextMenuRequestEnded(request.requestId, "target_or_selection_changed")
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=target_or_selection_changed")
            getStdOut().flush()
            return
        }
        if (cjguiContextMenuSceneHasLayer(nativeInputScene, request.layerId)) {
            if (contextMenuAcceptedSceneVersion == nativeInputScene.version) { return }
            if (!this.installContextMenuGuard(request)) {
                this.withdrawGuard(request, nativeLifetime.sessionToken)
                this.cancelRestoredCommand("native_guard_install_failed")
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
            let ticketFields = match (this.effectiveSelectionTicket(request)) {
                case Some(ticket) => "binding_epoch=${request.bindingEpoch} context_epoch=${ticket.contextEpoch} source_version=${ticket.sourceVersion} content_version=${ticket.contentVersion} mirror_revision=${ticket.mirrorRevision} selection_revision=${ticket.selectionRevision}"
                case None => "binding_epoch=${request.bindingEpoch} context_epoch=none source_version=none content_version=none mirror_revision=none selection_revision=none"
            }
            let effectiveSelection = this.effectiveSelection16(request)
            let effectiveProxy = this.effectiveProxySelection16(request)
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=installed request_id=${request.requestId} node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} identity=${request.identityKey} scene=${nativeInputScene.version} selection=${effectiveSelection[0]},${effectiveSelection[1]} proxy_selection=${effectiveProxy[0]},${effectiveProxy[1]} ${ticketFields} host=${request.hostLocalX},${request.hostLocalY} viewport=${nativeInputScene.viewport.x},${nativeInputScene.viewport.y},${nativeInputScene.viewport.width},${nativeInputScene.viewport.height} rect=${layer.bounds.x},${layer.bounds.y},${layer.bounds.width},${layer.bounds.height} layer_rect=${layer.bounds.x},${layer.bounds.y},${layer.bounds.width},${layer.bounds.height} layer=${request.layerId}")
            getStdOut().flush()
            return
        }
        if (contextMenuAcceptedSceneVersion >= 0) {
            this.withdrawGuard(request, nativeLifetime.sessionToken)
            var restoreId: Int64 = -1
            // Only an unchanged frozen ticket may restore the prior selection;
            // requestTextSelectionRestore creates a fresh, identity-bound
            // installation request and is superseded by any later selection.
            // An off-caret hit uses the ticket adopted after the consumer
            // installed the hit selection, including its native proxy range.
            let effectiveTicket = this.effectiveSelectionTicket(request)
            let effectiveProxy = this.effectiveProxySelection16(request)
            if (effectiveTicket.isSome() && this.contextMenuRequestMatches(request)) {
                if (let Some((original, start, end)) <- preservedTextReturn) {
                    let current = scenes.input.nodeForId(original.nodeId)
                    if (current.nodeId == original.nodeId && current.resourceId == original.resourceId &&
                        current.nodeKind == original.nodeKind && current.identityKey == original.identityKey &&
                        current.value == original.value && current.isEnabled) {
                        restoreId = restoration.requestProxy(original.nodeId, original.resourceId,
                            original.nodeKind, original.value, start, end, preserveInitialIntent: false)
                    }
                } else if (effectiveProxy[0] >= 0 && effectiveProxy[1] >= effectiveProxy[0]) {
                    restoreId = restoration.requestProxy(request.nodeId, request.resourceId, request.nodeKind,
                        request.value, effectiveProxy[0], effectiveProxy[1], preserveInitialIntent: false)
                }
            }
            if (let Some(command) <- restoredCommand) {
                if (command.request.requestId == request.requestId) {
                    if (restoreId < 0) { this.cancelRestoredCommand("menu_restore_unavailable") }
                    else { command.noteRestoreId(restoreId) }
                }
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

    func declareCommand(command: CjguiComposableUiCommand, source: CjguiContextMenuCommandSource,
        returnRowId!: Int64 = -1): Bool {
        for (existing in contextMenuCommands) {
            if (existing.command.id == command.id ||
                (returnRowId >= 0 && existing.returnRowId == returnRowId)) { return false }
        }
        contextMenuCommands.add(CjguiContextMenuDeclaredCommand(command, source, returnRowId: returnRowId))
        return true
    }

    func currentRequest(): ?CjguiComposableUiContextMenuRequest { return activeContextMenuRequest }
    func requestSequence(): Int64 { return contextMenuRequestSequence }
    func acceptedVersion(): Int64 { return contextMenuAcceptedSceneVersion }
    func commandCount(): Int64 { return contextMenuCommands.size }
    func commandAt(index: Int64): CjguiContextMenuDeclaredCommand { return contextMenuCommands[index] }

    private func adoptedTicketFor(request: CjguiComposableUiContextMenuRequest):
        ?CjguiContextTextHitTicket {
        let adopted = match (adoptedTextHit) {
            case Some(value) => value
            case None => return None
        }
        if (adopted.requestId != request.requestId) { return None }
        return Some(adopted)
    }

    /// The ticket a request may act on: its own frozen ticket, or the guarded
    /// ticket adopted for an accepted off-caret text hit. Never both.
    private func effectiveSelectionTicket(request: CjguiComposableUiContextMenuRequest):
        ?CjguiTextSelectionTicket {
        if (let Some(ticket) <- request.selectionTicket) { return Some(ticket) }
        return match (this.adoptedTicketFor(request)) {
            case Some(value) => Some(value.ticket)
            case None => None
        }
    }

    private func effectiveSelection16(request: CjguiComposableUiContextMenuRequest): (Int64, Int64) {
        return match (this.adoptedTicketFor(request)) {
            case Some(value) => (value.anchor16, value.focus16)
            case None => (request.selectionAnchor16, request.selectionFocus16)
        }
    }

    private func effectiveProxySelection16(request: CjguiComposableUiContextMenuRequest): (Int64, Int64) {
        return match (this.adoptedTicketFor(request)) {
            case Some(value) => (value.proxyStart16, value.proxyEnd16)
            case None => (request.proxySelectionStart16, request.proxySelectionEnd16)
        }
    }

    func startRequest(): Unit {
        contextMenuRequestSequence += 1
        contextMenuCommands.clear()
        selectionToReturn = None
        adoptedTextHit = None
        contextMenuRequestOriginValue = ""
        contextMenuRequestSession = None
        contextMenuRequestContextEpoch = -1
        contextMenuSourceAtPointer = None
        preservedTextReturn = None
    }

    /// Freeze the origin and owner session with the request. Adoption compares
    /// these against the live binding; it never reads them back into the
    /// immutable public request value.
    func recordRequestOrigin(origin: String, session: ?CjguiTextSession): Unit {
        contextMenuRequestOriginValue = origin
        contextMenuRequestSession = session
        contextMenuRequestContextEpoch = match (session) {
            case Some(value) => value.contextEpochValue()
            case None => -1
        }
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
        adoptedTextHit = None
        contextMenuSourceAtPointer = None
        preservedTextReturn = None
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
        commandState: CjguiWindowCommandState,
        identityRegistry: CjguiComposableUiIdentityRegistry): ?CjguiContextMenuResolvedCommand {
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
            if (targetOwnsRequest(target, request, focusScopeId,
                this.effectiveSelectionTicket(request).isSome())) {
                return Some(CjguiContextMenuResolvedCommand(target, declared.source, declared.returnRowId))
            }
        }
        let _ = commandRefused(requestId, commandId, nativeInputScene.version, "command_not_declared")
        return None
    }

    func declareBoundCommand(request: CjguiComposableUiContextMenuRequest, command: CjguiComposableUiCommand,
        source: CjguiContextMenuCommandSource, nativeInputScene: CjguiComposableUiScene,
        commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
        returnRowId!: Int64 = -1): Bool {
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
        if (!targetOwnsRequest(target, request, focusScopeId,
            this.effectiveSelectionTicket(request).isSome())) { return false }
        return declareCommand(command, source, returnRowId: returnRowId)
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
        request: CjguiComposableUiContextMenuRequest, focusScopeId: String,
        hasTextTicket: Bool): Bool {
        let ticketOwnsText = hasTextTicket && target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        return target.nodeId == request.nodeId && target.resourceId == request.resourceId &&
            target.nodeKind == request.nodeKind && target.identityKey == request.identityKey &&
            target.value == request.value && target.isEnabled && target.inputScopeId == focusScopeId &&
            (target.canReceiveInput() || ticketOwnsText)
    }

    func commandRefused(requestId: Int64, commandId: String, sceneVersion: Int64, reason: String): Bool {
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=command_refused request_id=${requestId} command_id=${commandId} scene=${sceneVersion} reason=${reason}")
        getStdOut().flush()
        return false
    }

    func requestMatches(request: CjguiComposableUiContextMenuRequest,
        scene: CjguiComposableUiScene, textSessionBindingEpoch: UInt64,
        ownedTextSession: ?CjguiTextSession, adoptedBinding!: ?UInt64 = None): Bool {
        if (textSessionBindingEpoch != (adoptedBinding ?? request.bindingEpoch)) { return false }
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

    // A request owns its ticket until supersession, refusal or dismissal.
    func routeContextMenuRequest(event: InternalRendererPumpResult): Bool {
        let target = scenes.input.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0) { return false }
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let consumer = match (handler) { case Some(value) => value; case None => return false }
        return this.beginContextMenuRequest(consumer, target, Int64(event.projectionVersion),
            Int64(event.pointerX) - scenes.input.viewport.x,
            Int64(event.pointerY) - scenes.input.viewport.y, "pointer")
    }

    private func beginContextMenuRequest(consumer: CjguiComposableUiContextMenuRequestHandler,
        target: CjguiComposableUiLayoutNode, projectionVersion: Int64, hostLocalX: Int64, hostLocalY: Int64,
        origin: String): Bool {
        this.cancelRestoredCommand("menu_superseded")
        if (let Some(previous) <- this.currentRequest()) {
            this.withdrawGuard(previous, nativeLifetime.sessionToken)
            consumer.contextMenuRequestEnded(previous.requestId, "superseded")
            getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${previous.requestId} reason=superseded")
            getStdOut().flush()
        }
        this.startRequest()
        this.recordRequestOrigin(origin, textBinding.session)
        let binding = textBinding.nativeEpoch
        var ticket: ?CjguiTextSelectionTicket = None
        var contextEpoch: Int64 = -1
        var sourceVersion: Int64 = -1
        var selectionRevision: Int64 = -1
        var anchor: Int64 = 0
        var focus: Int64 = 0
        var proxyStart: Int64 = -1
        var proxyEnd: Int64 = -1
        if (let Some(session) <- textBinding.session) {
            let ownsTarget = target.nodeId == textBinding.surface.nodeId ||
                (target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && target.nodeId == textBinding.presentation.nodeId)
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
                if (target.nodeId == textBinding.surface.nodeId && target.value == session.mirrorText()) {
                    proxyStart = range[0]
                    proxyEnd = range[1]
                }
            } else if (origin == "pointer" && target.nodeKind == CJGUI_COMPOSABLE_UI_TEXT && session.isBound()) {
                contextMenuSourceAtPointer = Some(session.freezeSelectionTicket())
            }
        }
        let nativeSelection = internalRendererReadComposableSelection(nativeLifetime.sessionToken, target.nodeId,
            target.resourceId, target.nodeKind, scenes.input.version, target.value)
        if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK) {
            proxyStart = nativeSelection[1]
            proxyEnd = nativeSelection[2]
        }
        if (ticket.isNone() && projectedFocus.nodeId == target.nodeId && projectedFocus.resourceId == target.resourceId &&
            projectedFocus.nodeKind == target.nodeKind) {
            anchor = projectedFocus.selectionStart
            focus = projectedFocus.selectionEnd
        }
        let request = CjguiComposableUiContextMenuRequest(this.requestSequence(), target,
            projectionVersion, hostLocalX, hostLocalY, binding, ticket, contextEpoch,
            sourceVersion, selectionRevision, anchor, focus, proxyStart, proxyEnd)
        this.publishRequest(request)
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=request request_id=${request.requestId} origin=${origin} " +
            "node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} " +
            "identity=${request.identityKey} host=${request.hostLocalX},${request.hostLocalY} " +
            "scene=${scenes.input.version}")
        getStdOut().flush()
        let previous = collectingTextHit
        collectingTextHit = request.requestId
        let accepted = try { consumer.requestContextMenu(request) } finally { collectingTextHit = previous }
        if (accepted) { return true }
        this.withdrawGuard(request, nativeLifetime.sessionToken)
        this.retireRequest()
        consumer.contextMenuRequestEnded(request.requestId, "request_refused")
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=ended request_id=${request.requestId} reason=request_refused")
        getStdOut().flush()
        return false
    }

    private func checkedInvocation(requestId: Int64, commandId: String,
        restoration: CjguiWindowSelectionRestoreLifecycle):
        ?(CjguiComposableUiContextMenuRequest, CjguiContextMenuResolvedCommand) {
        let request = match (this.admitInvocation(requestId, commandId, scenes.input.version)) {
            case Some(value) => value
            case None => return None
        }
        if (this.acceptedVersion() != scenes.input.version) {
            this.reconcile(restoration)
        }
        if (this.acceptedVersion() < 0 || this.acceptedVersion() != scenes.input.version ||
            !this.contextMenuRequestMatches(request) ||
            !cjguiContextMenuSceneHasLayer(scenes.input, request.layerId)) {
            let _ = this.commandRefused(requestId, commandId, scenes.input.version, "accepted_target_stale")
            return None
        }
        return match (this.resolveCommandInvocationTarget(request, requestId, commandId,
            scenes.input, commandState, identityRegistry)) {
            case Some(value) => Some((request, value))
            case None => None
        }
    }

    func dispatchInvocation(requestId: Int64, commandId: String, restoration: CjguiWindowSelectionRestoreLifecycle,
        focusPublication: CjguiWindowFocusPublication, modalReturns: CjguiWindowModalReturn): ?CjguiComposableUiDispatchResult {
        let (request, resolved) = match (this.checkedInvocation(requestId, commandId, restoration)) {
            case Some(value) => value
            case None => return None
        }
        let mappedSelection = resolved.returnRowId >= 0 && request.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
        if (resolved.returnRowId >= 0 && !mappedSelection) {
            let _ = commandRefused(requestId, commandId, scenes.input.version, "text_return_required")
            return None
        }
        if (mappedSelection) {
            if (let Some(session) <- textBinding.session) {
                if (let Some(choice) <- session.sourceSelectionSnapshot()) {
                    let interaction = internalRendererModalExitInteraction(nativeLifetime.sessionToken)
                    selecting = Some(CjguiContextMenuSelectionAction(request, scenes.input.version, choice, interaction))
                }
            }
        }
        let executing = selecting
        var applied = false
        let dispatch = try {
            let result = focusPublication.applyBoundCommand(resolved.target, scenes.input.version, commandId: commandId)
            applied = result.didApply
            result
        } finally {
            selecting = None
            if (let Some(action) <- executing) {
                if (applied && action.restoreId >= 0 && action.request.requestId == contextMenuRequestSequence) {
                    action.accepted = true
                    modalReturns.finishContextMenuSelection(action, nativeLifetime.sessionToken)
                } else {
                    modalReturns.cancelContextMenuSelection(action, nativeLifetime.sessionToken, "context_menu_selection_refused")
                    if (let Some(returning) <- selectionToReturn) {
                        if (returning.request.requestId == action.request.requestId) { selectionToReturn = None }
                    }
                }
            }
        }
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=${if (dispatch.didApply) { "command_accepted" } else { "command_refused" }} request_id=${requestId} command_id=${commandId} scene=${scenes.input.version} source=${cjguiContextMenuCommandSourceCode(resolved.source)} reason=${if (dispatch.didApply) { "none" } else { "controller_refused" }}")
        getStdOut().flush()
        return Some(dispatch)
    }

    func selectionPublication(ticket: CjguiAcceptedSelectionTicket, anchor: Int64, focus: Int64,
        installedSelection: () -> ?CjguiInstalledSelectionCompletion, publish: () -> Unit,
        modalReturns: CjguiWindowModalReturn): () -> Unit {
        let action = match (selecting) { case Some(value) => value; case None => return publish }
        if (ticket.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || ticket.sceneVersion != action.scene ||
            ticket.bindingEpoch != action.request.bindingEpoch || ticket.semantic.contentVersion != action.before.version) {
            return publish
        }
        selectionToReturn = Some(action)
        let previous = installedSelection().map({ value => value.transferId }) ?? 0u64
        return { =>
            if (action.request.requestId == contextMenuRequestSequence) {
                if (let Some(actual) <- installedSelection()) {
                    let choice = actual.sourceSelection
                    if (action.restoreId >= 0 && actual.requestId == action.restoreId && actual.transferId != previous &&
                        actual.windowSession == nativeLifetime.sessionToken && actual.targetNodeKind == ticket.nodeKind &&
                        actual.sourceContextEpoch == ticket.semantic.contextEpoch &&
                        actual.targetNodeId == ticket.nodeId && actual.targetResourceId == ticket.resourceId &&
                        choice.documentId == action.before.documentId && choice.sessionEpoch == action.before.sessionEpoch &&
                        choice.viewGeneration == action.before.viewGeneration && choice.version == action.before.version &&
                        choice.anchorByte == anchor && choice.focusByte == focus) {
                        action.installed = Some(actual)
                    }
                }
            }
            publish()
            modalReturns.finishContextMenuSelection(action, nativeLifetime.sessionToken)
        }
    }

    func isSelecting(): Bool { return selecting.isSome() }

    func bindSelectionRestore(restoreId: Int64, modalReturns: CjguiWindowModalReturn): Bool {
        let action = match (selecting) { case Some(value) => value; case None => return true }
        if (let Some(submitted) <- selectionToReturn) {
            if (submitted.request.requestId == action.request.requestId && action.restoreId < 0) {
                action.restoreId = restoreId
                return modalReturns.bindContextMenuSelection(action, nativeLifetime.sessionToken)
            }
        }
        return true
    }

    func selectionClosingTransfer(candidate: CjguiComposableUiPreparedCandidate): UInt64 {
        let action = match (selectionToReturn) { case Some(value) => value; case None => return 0u64 }
        let a = match (action.installed) { case Some(value) => value; case None => return 0u64 }
        let b = match (candidate.selectionTransfer) { case Some(value) => value; case None => return 0u64 }
        let source = match (b.projection.sourceCompletion) { case Some(value) => value; case None => return 0u64 }
        if (action.request.requestId != contextMenuRequestSequence ||
            !cjguiContextMenuSceneHasLayer(candidate.previousScene, action.request.layerId) ||
            cjguiContextMenuSceneHasLayer(candidate.paintScene, action.request.layerId) ||
            b.ownerHandoffIdentity != 0u64 || b.projection.targetNodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            source.transferId != a.transferId || source.windowInstanceToken != a.windowInstanceToken ||
            source.rendererSessionGeneration != a.rendererSessionGeneration ||
            !a.matches(b.projection.selection, b.projection.semantic, candidate.bindingEpoch, candidate.session)) {
            return 0u64
        }
        return b.context.candidate.transferId
    }

    func retireSelectionReturn(accepted: CjguiComposableUiScene): Unit {
        if (let Some(action) <- selectionToReturn) {
            if (!cjguiContextMenuSceneHasLayer(accepted, action.request.layerId)) { selectionToReturn = None }
        }
    }

    func registerRestoredInvocation(requestId: Int64, commandId: String,
        restoration: CjguiWindowSelectionRestoreLifecycle, dismiss: () -> Unit,
        apply: () -> Bool): ?CjguiComposableUiDispatchResult {
        let (request, resolved) = match (this.checkedInvocation(requestId, commandId, restoration)) {
            case Some(value) => value
            case None => return None
        }
        if (resolved.returnRowId < 0 ||
            (request.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT)) {
            let _ = commandRefused(requestId, commandId, scenes.input.version, "text_return_not_admitted")
            return None
        }
        // Duplicate activation of the same request is an explicit refusal; the
        // one-shot handoff is never stacked or replaced.
        if (restoredCommand.isSome()) {
            let _ = commandRefused(requestId, commandId, scenes.input.version,
                "restored_command_already_registered")
            return None
        }
        let ticket = match (this.effectiveSelectionTicket(request)) {
            case Some(value) => value
            case None =>
                let _ = commandRefused(requestId, commandId, scenes.input.version,
                    "text_selection_ticket_unavailable")
                return None
        }
        let session = match (textBinding.session) {
            case Some(value) => value
            case None =>
                let _ = commandRefused(requestId, commandId, scenes.input.version, "document_binding_missing")
                return None
        }
        let before = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None =>
                let _ = commandRefused(requestId, commandId, scenes.input.version, "document_selection_missing")
                return None
        }
        let intent = CjguiContextRestoreIntent(requestId, commandId, scenes.input.version,
            textBinding.nativeEpoch, ticket, before)
        let refusal = intent.start(session)
        if (refusal.size > 0) {
            let _ = commandRefused(requestId, commandId, scenes.input.version, refusal)
            return None
        }
        let interaction = internalRendererModalExitInteraction(nativeLifetime.sessionToken)
        this.trackRestoredCommand(CjguiRestoredContextMenuCommand(request, commandId, interaction, before,
            ticket, intent, apply))
        this.setDismissReason("command_return")
        dismiss()
        println("CJGUI_CONTEXT_MENU phase=command_registered request_id=${requestId} " +
            "command_id=${commandId} interaction=${interaction} intent=${cjguiContextRestoreIntentStateCode(intent.state())} " +
            "context_epoch=${ticket.contextEpoch} source_version=${before.version} " +
            "anchor=${before.anchorByte} focus=${before.focusByte}")
        return Some(CjguiComposableUiDispatchResult(true))
    }

    func cancelRestoredCommand(reason: String): Unit {
        if (let Some(command) <- restoredCommand) {
            restoredCommand = None
            command.intent.cancel(reason)
            this.retireRestoredInvocation(command, reason)
        }
    }

    func trackRestoredCommand(command: CjguiRestoredContextMenuCommand): Unit {
        restoredCommand = Some(command)
    }

    func hasRestoredCommand(): Bool { return restoredCommand.isSome() }

    private func retireRestoredInvocation(command: CjguiRestoredContextMenuCommand, reason: String): Unit {
        if (command.interaction != 0u64) {
            internalRendererCancelContextMenuReturn(nativeLifetime.sessionToken, command.interaction,
                UInt64(command.request.requestId), reason)
        }
        let _ = commandRefused(command.request.requestId, command.commandId, scenes.input.version, reason)
    }

    // The caller is between owner turns and outside selection installation.
    // The original author action is detached before it can reenter the window.
    func dispatchRestoredCommand(restoration: CjguiWindowSelectionRestoreLifecycle,
        completion: ?CjguiInstalledSelectionCompletion, ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        let command = match (restoredCommand) { case Some(value) => value; case None => return false }
        if (nativeLifetime.closeStopsNewOwnerWork()) {
            this.cancelRestoredCommand("window_closing")
            return false
        }
        if (let Some((key, _, active)) <- cjguiWindowActivationState(nativeLifetime.sessionToken)) {
            if (!key || !active) {
                this.cancelRestoredCommand("window_inactive")
                return false
            }
        }
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => this.cancelRestoredCommand("document_binding_missing"); return false
        }
        let before = match (session.sourceSelectionSnapshot()) {
            case Some(value) => value
            case None => this.cancelRestoredCommand("document_selection_missing"); return false
        }
        // The effective ticket names the request's own frozen selection or the
        // guarded ticket adopted for an accepted off-caret text hit.
        if (session.contextEpochValue() != command.ticket.contextEpoch ||
            !command.matchesRestoredSource(before)) {
            this.cancelRestoredCommand("document_or_selection_changed")
            return false
        }
        if (command.restoreId < 0) {
            if (command.intent.awaitRestore()) {
                getStdOut().writeln("CJGUI_CONTEXT_MENU phase=restored_wait " +
                    "request_id=${command.request.requestId} command_id=${command.commandId} " +
                    "reason=menu_restore_pending")
                getStdOut().flush()
            }
            return false
        }
        let state = restoration.stateForRequest(command.restoreId)
        command.intent.observeRestoreState(state)
        if (state == "pending" || state == "need_prepare_installation") { return false }
        if (state != "installed") {
            this.cancelRestoredCommand("text_return_${state}")
            return false
        }
        let receipt = match (restoration.ordinaryInstallationFor(command.restoreId)) {
            case Some(value) => Some(value)
            case None => completion.map({ value => CjguiContextMenuReturnReceipt.fromTransfer(value) })
        }
        let returned = match (receipt) {
            case Some(value) => value
            case None => this.cancelRestoredCommand("text_return_receipt_unavailable"); return false
        }
        return this.dispatchInstalledCommand(command, session, before, returned, ownerHandoff)
    }

    func dispatchInstalledCommand(command: CjguiRestoredContextMenuCommand, session: CjguiTextSession,
        before: CjguiSourceSelectionSnapshot, returned: CjguiContextMenuReturnReceipt,
        ownerHandoff: CjguiWindowOwnerHandoff): Bool {
        let request = command.request
        let target = scenes.input.nodeForId(request.nodeId)
        if (returned.requestId != command.restoreId || returned.windowSession != nativeLifetime.sessionToken ||
            returned.bindingEpoch != textBinding.nativeEpoch ||
            returned.sourceContextEpoch != command.ticket.contextEpoch ||
            !cjguiSameSourceChoice(returned.sourceSelection, before) ||
            returned.targetNodeId != request.nodeId || returned.targetResourceId != request.resourceId ||
            returned.targetNodeKind != request.nodeKind || target.identityKey != request.identityKey ||
            returned.targetBody != request.value || target.value != request.value) {
            this.cancelRestoredCommand("text_return_receipt_mismatch")
            return false
        }
        // Installation can finish on the current input scene while the
        // successor that retires the menu is still pending presentation.
        if (cjguiContextMenuSceneHasLayer(scenes.input, request.layerId)) { return false }
        // The versioned handoff admits exactly one canonical invocation. A
        // duplicate observation, a changed version/binding/selection or an
        // unavailable restore is named and cancelled; it never dispatches.
        let admission = command.intent.admit(session, textBinding.nativeEpoch, scenes.input.version,
            command.restoreId, returned.requestId, returned.sourceContextEpoch, returned.sourceSelection)
        if (admission == "restored_command_not_ready") { return false }
        if (admission.size > 0) {
            this.cancelRestoredCommand(admission)
            return false
        }
        let previous = ownerHandoff.current()
        restoredCommand = None
        var heldKeysTransferred = false
        try {
            if (!command.apply()) {
                command.intent.settle(false, "restored_command_apply_refused")
                let _ = commandRefused(request.requestId, command.commandId, scenes.input.version,
                    "restored_command_apply_refused")
                return false
            }
            command.intent.settle(true, "")
            if (command.interaction != 0u64 && returned.transferId != 0u64) {
                if (let Some(change) <- ownerHandoff.current()) {
                    let old = previous.map({ value => value.identity }) ?? 0u64
                    let sameReturn = change.sourceCompletion.map({ value => value.transferId == returned.transferId }) ?? false
                    let changed = change.target.map({ value =>
                        command.sameDocument(value) && value.version == before.version + 1
                    }) ?? false
                    let bodyMutation = match (change.purpose) {
                        case CjguiOwnerHandoffPurpose.BodyMutation => true
                        case _ => false
                    }
                    if (change.identity != old && bodyMutation &&
                        change.context == command.ticket.contextEpoch && sameReturn && changed &&
                        cjguiSameSourceChoice(change.before, before)) {
                        heldKeysTransferred = internalRendererBindContextMenuReturnHandoff(nativeLifetime.sessionToken,
                            command.interaction, UInt64(request.requestId), change.identity) == CJGUI_INTERNAL_RENDERER_OK
                    }
                }
            }
            println("CJGUI_CONTEXT_MENU phase=command_accepted request_id=${request.requestId} " +
                "command_id=${command.commandId} restore_id=${returned.requestId} transfer=${returned.transferId} " +
                "successors_transferred=${heldKeysTransferred} " +
                "intent=${cjguiContextRestoreIntentStateCode(command.intent.state())} " +
                "admissions=${command.intent.admissionCount()} applications=${command.intent.applicationCount()}")
            return true
        } finally {
            // An exception or an uncovered early return must not leave the
            // intent observable as dispatchable without a settlement.
            match (command.intent.state()) {
                case CjguiContextRestoreIntentState.Dispatching => command.intent.settle(false, "restored_command_dispatch_incomplete")
                case _ => ()
            }
            if (!heldKeysTransferred && command.interaction != 0u64) {
                internalRendererCancelContextMenuReturn(nativeLifetime.sessionToken, command.interaction,
                    UInt64(request.requestId), "menu_action_history_handoff_unavailable")
            }
        }
    }

    func dispatchAnchoredMenuOutside(event: InternalRendererPumpResult,
        focusPublication: CjguiWindowFocusPublication): ?CjguiComposableUiDispatchResult {
        if (event.nodeKind != UInt32(CJGUI_COMPOSABLE_UI_LAYER_BACKDROP) || !event.pointerGeometryAccepted ||
            Int64(event.projectionVersion) != scenes.input.version) { return None }
        let target = scenes.input.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        let layer = cjguiAcceptedAnchoredMenuForSurface(scenes.input, target)
        if (layer.nodeId < 0) { return None }
        let x = Int64(event.pointerX)
        let y = Int64(event.pointerY)
        if (layer.bounds.contains(x, y) && layer.containsResolvedClip(x, y)) { return None }
        focusPublication.rememberInteraction(layer, 36, 0, 0)
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(layer, 36, "outside", 0, 0,
            scenes.input.version, pointerX: x, pointerY: y))
        if (event.eventKind == 31u32 && dispatch.didApply) {
            this.suppressOutsideActivation(target, scenes.input.version)
        }
        return Some(dispatch)
    }

    func dispatchOutsideFocus(event: InternalRendererPumpResult,
        focusPublication: CjguiWindowFocusPublication): ?CjguiComposableUiDispatchResult {
        let request = match (this.currentRequest()) { case Some(value) => value; case None => return None }
        if (this.acceptedVersion() < 0 || this.acceptedVersion() != scenes.input.version ||
            Int64(event.projectionVersion) != scenes.input.version ||
            !this.contextMenuRequestMatches(request) ||
            !cjguiContextMenuSceneHasLayer(scenes.input, request.layerId)) { return None }
        let target = scenes.input.resolvePointerTarget(Int64(event.nodeId), event.resourceId,
            Int64(event.nodeKind), Int64(event.projectionVersion))
        if (target.nodeId < 0 || target.inputScopeId == request.layerId || !event.pointerGeometryAccepted) { return None }
        var layerNode = CjguiComposableUiLayoutNode.missing()
        for (candidate in scenes.input.nodes()) {
            if (candidate.layerId == request.layerId) { layerNode = candidate; break }
        }
        if (layerNode.nodeId < 0) { return None }
        if (layerNode.bounds.contains(Int64(event.pointerX), Int64(event.pointerY))) { return None }
        focusPublication.rememberInteraction(layerNode, 36, 0, 0)
        this.setDismissReason("outside")
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(layerNode, 36,
            "outside:${request.requestId}", 0, 0, scenes.input.version))
        if (!dispatch.didApply && !dispatch.shouldClose) { return None }
        this.suppressOutsideActivation(target, scenes.input.version)
        return Some(dispatch)
    }

    func dispatchDismiss(event: InternalRendererPumpResult,
        focusPublication: CjguiWindowFocusPublication): ?CjguiComposableUiDispatchResult {
        let request = match (this.currentRequest()) { case Some(value) => value; case None => return None }
        let eventText = internalRendererFormEventText(nativeLifetime.sessionToken)
        let outside = eventText == "outside:${request.requestId}"
        let escape = eventText == "escape:${request.requestId}"
        if ((!outside && !escape) ||
            this.acceptedVersion() < 0 || this.acceptedVersion() != scenes.input.version ||
            Int64(event.projectionVersion) != scenes.input.version ||
            !this.contextMenuRequestMatches(request) ||
            (outside && !event.pointerGeometryAccepted)) { return None }
        var layer = CjguiComposableUiLayoutNode.missing()
        for (candidate in scenes.input.nodes()) {
            if (candidate.layerId == request.layerId) { layer = candidate; break }
        }
        if (layer.nodeId < 0 || Int64(event.nodeId) != layer.nodeId || event.resourceId != layer.resourceId ||
            Int64(event.nodeKind) != layer.nodeKind ||
            (outside && layer.bounds.contains(Int64(event.pointerX), Int64(event.pointerY)))) { return None }
        focusPublication.rememberInteraction(layer, 36, 0, 0)
        this.setDismissReason(if (escape) { "escape" } else { "outside" })
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(layer, 36, eventText, 0, 0,
            scenes.input.version, pointerX: Int64(event.pointerX), pointerY: Int64(event.pointerY)))
        return Some(dispatch)
    }

    func requestContextMenuForFocusedNode(): Bool {
        if (!nativeLifetime.isOpen || projectedFocus.nodeId < 0) {
            nativeOutcome.recordFailure("context_menu_focus_unavailable")
            return false
        }
        let target = scenes.input.nodeForId(projectedFocus.nodeId)
        if (target.nodeId != projectedFocus.nodeId || target.resourceId != projectedFocus.resourceId ||
            target.nodeKind != projectedFocus.nodeKind || !target.canReceiveInput()) {
            nativeOutcome.recordFailure("context_menu_focus_unavailable")
            return false
        }
        let geometry = match (scenes.input.visualGeometryForId(target.nodeId)) {
            case Some(value) => value
            case None =>
                nativeOutcome.recordFailure("context_menu_focus_geometry_unavailable")
                return false
        }
        let handler = controller as CjguiComposableUiContextMenuRequestHandler
        let consumer = match (handler) { case Some(value) => value; case None => return false }
        let bounds = geometry.visualBounds(target.bounds)
        return this.beginContextMenuRequest(consumer, target, Int64(scenes.input.version),
            Int64(bounds.x), Int64(bounds.y + bounds.height), "keyboard")
    }

    func contextMenuRequestMatches(request: CjguiComposableUiContextMenuRequest): Bool {
        let textHit = this.adoptedTicketFor(request)
        let adoptedBinding = textHit.map({ value => value.bindingEpoch })
        if (!this.requestMatches(request, scenes.input, textBinding.nativeEpoch, textBinding.session,
            adoptedBinding: adoptedBinding)) {
            // The request's own pointer hit can install while the request is
            // being declared; that install advances the binding by exactly one
            // epoch before any completion is published. A ticketless pointer
            // request whose target identity and value still match the accepted
            // scene stays valid across that single, request-caused advance.
            // Only the platform whose text proxy makes that install may read one
            // binding advance as the request's own; elsewhere it is a rebind.
            if (internalRendererContextMenuRequestInstallsPointerHit() &&
                textHit.isNone() && request.selectionTicket.isNone() &&
                this.contextMenuRequestOriginValue == "pointer" &&
                textBinding.nativeEpoch == request.bindingEpoch + 1u64 &&
                this.requestMatches(request, scenes.input, textBinding.nativeEpoch, textBinding.session,
                    adoptedBinding: Some(textBinding.nativeEpoch))) {
                return true
            }
            return false
        }
        // An adopted hit ticket is request-owned state, not a field of the
        // immutable public request. Revalidate it at every boundary exactly
        // like a frozen request ticket: same binding, document and selection.
        let adopted = match (textHit) {
            case Some(value) => value
            case None => return true
        }
        let session = match (textBinding.session) {
            case Some(value) => value
            case None => return false
        }
        return textBinding.nativeEpoch == adopted.bindingEpoch && session.isBound() &&
            session.contextEpochValue() == adopted.contextEpoch &&
            session.selectionTicketMatches(adopted.ticket)
    }

    /// Admit an accepted off-caret pointer text hit into the active request.
    /// The consumer calls this implicitly by declaring a restored row after it
    /// mapped the captured point and installed the hit selection. Adoption is
    /// one-shot per request and names every refusal instead of silently
    /// downgrading the request. The native proxy read is optional evidence for
    /// the later dismissal restore; it never authorizes selection authority.
    func parkedTextHitPublication(ticket: CjguiAcceptedSelectionTicket,
        completion: () -> ?CjguiInstalledSelectionCompletion, publish: () -> Unit): () -> Unit {
        let request = match (this.currentRequest()) { case Some(value) => value; case None => return publish }
        if (collectingTextHit != request.requestId || contextMenuRequestOriginValue != "pointer" ||
            request.selectionTicket.isSome() || request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
            request.bindingEpoch != ticket.bindingEpoch || textBinding.nativeEpoch != ticket.bindingEpoch ||
            request.projectionVersion != ticket.sceneVersion || request.nodeId != ticket.nodeId ||
            request.resourceId != ticket.resourceId || request.nodeKind != ticket.nodeKind ||
            request.value != ticket.value) { return publish }
        return { =>
            if (this.currentRequest().map({ value => value.requestId }) == Some(request.requestId)) {
                if (let Some(installed) <- completion()) {
                    this.adoptParkedTextHit(request, ticket, installed)
                }
            }
            publish()
        }
    }

    // Only the publication closure of the selection submitted while handling
    // this pointer request can advance its expected binding. A later native
    // target change or a new source choice cannot sign that earlier request.
    private func adoptParkedTextHit(request: CjguiComposableUiContextMenuRequest,
        ticket: CjguiAcceptedSelectionTicket, installed: CjguiInstalledSelectionCompletion): Unit {
        if (installed.windowSession != nativeLifetime.sessionToken ||
            installed.targetBindingEpoch != textBinding.nativeEpoch ||
            installed.targetBindingEpoch != request.bindingEpoch + 1u64 ||
            installed.targetNodeId != ticket.nodeId || installed.targetResourceId != ticket.resourceId ||
            installed.targetNodeKind != ticket.nodeKind || installed.targetBody != ticket.value ||
            installed.targetSceneVersion != scenes.input.version ||
            !installed.matchesOriginalTicket(ticket.semantic)) { return }
        let session = match (textBinding.session) { case Some(value) => value; case None => return }
        let selected = match (session.sourceSelectionSnapshot()) { case Some(value) => value; case None => return }
        if (!installed.matches(selected, session.freezeSelectionTicket(), textBinding.nativeEpoch,
            nativeLifetime.sessionToken)) { return }
        let _ = this.adoptOffCaretTextTicket(request, parked: Some(installed))
    }

    func preserveContextMenuTextSelection(requestId: Int64): ?Int64 {
        // The consumer must resolve the pointer hit to the current source selection
        // during this request's callback. Later declarations cannot adopt it.
        if (collectingTextHit != requestId) { return None }
        let request = match (this.currentRequest()) { case Some(value) => value; case None => return None }
        if (request.requestId != requestId || this.adoptedTicketFor(request).isSome()) { return None }
        if (request.selectionTicket.isSome()) {
            return if (request.selectionAnchor16 != request.selectionFocus16 &&
                this.contextMenuRequestMatches(request)) { Some(request.nodeId) } else { None }
        }
        let source = match (contextMenuSourceAtPointer) { case Some(value) => value; case None => return None }
        let presentation = textBinding.presentation
        let original = scenes.input.nodeForId(presentation.nodeId)
        if (original.nodeId < 0 || original.resourceId != presentation.resourceId ||
            original.nodeKind != CJGUI_COMPOSABLE_UI_TEXT || !original.canReceiveFocus() ||
            !original.isEnabled) { return None }
        let range = internalRendererReadComposableSelection(nativeLifetime.sessionToken, original.nodeId,
            original.resourceId, original.nodeKind, scenes.input.version, original.value)
        if (range[0] != CJGUI_INTERNAL_RENDERER_OK ||
            !this.adoptOffCaretTextTicket(request, expectedSelection: Some(source))) { return None }
        preservedTextReturn = Some((original, range[1], range[2]))
        return Some(original.nodeId)
    }

    private func adoptOffCaretTextTicket(request: CjguiComposableUiContextMenuRequest,
        parked!: ?CjguiInstalledSelectionCompletion = None, expectedBinding!: ?UInt64 = None,
        expectedSelection!: ?CjguiTextSelectionTicket = None): Bool {
        if (request.selectionTicket.isSome()) { return true }
        if (this.adoptedTicketFor(request).isSome()) { return true }
        let node = scenes.input.nodeForId(request.nodeId)
        var proxyStart: Int64 = -1
        var proxyEnd: Int64 = -1
        // The preserved selection's proxy stays on its existing presentation.
        // Only an installed hit on this node can supply dismissal-restore geometry.
        if (expectedSelection.isNone()) {
            let nativeSelection = internalRendererReadComposableSelection(nativeLifetime.sessionToken,
                request.nodeId, request.resourceId, request.nodeKind, scenes.input.version, request.value)
            if (nativeSelection[0] == CJGUI_INTERNAL_RENDERER_OK) {
                proxyStart = nativeSelection[1]
                proxyEnd = nativeSelection[2]
            }
        }
        let bindingForTicket = match (parked) {
            case Some(value) =>
                proxyStart = value.targetSelectionStart16
                proxyEnd = value.targetSelectionEnd16
                value.targetBindingEpoch
            case None => expectedBinding ?? request.bindingEpoch
        }
        let adoption = cjguiAdoptContextTextHitTicket(this.contextMenuRequestOriginValue, request.requestId,
            request.projectionVersion, scenes.input.version, bindingForTicket,
            this.contextMenuRequestContextEpoch, request.nodeId, request.resourceId, request.nodeKind,
            request.identityKey, request.value, node, this.contextMenuRequestSession, textBinding.session,
            textBinding.nativeEpoch, proxyStart, proxyEnd, expectedSelection: expectedSelection)
        let ticket = match (adoption.ticket) {
            case Some(value) => value
            case None =>
                getStdOut().writeln("CJGUI_CONTEXT_MENU phase=text_hit_refused request_id=${request.requestId} " +
                    "node=${request.nodeId} resource=${request.resourceId} kind=${request.nodeKind} " +
                    "origin=${this.contextMenuRequestOriginValue} scene=${scenes.input.version} " +
                    "reason=${adoption.reasonCode()}")
                getStdOut().flush()
                return false
        }
        adoptedTextHit = Some(ticket)
        getStdOut().writeln("CJGUI_CONTEXT_MENU phase=text_hit_adopted request_id=${request.requestId} " +
            "node=${ticket.nodeId} resource=${ticket.resourceId} kind=${ticket.nodeKind} " +
            "scene=${ticket.sceneVersion} binding=${ticket.bindingEpoch} context=${ticket.contextEpoch} " +
            "source_version=${ticket.ticket.sourceVersion} content_version=${ticket.ticket.contentVersion} " +
            "selection_revision=${ticket.ticket.selectionRevision} anchor16=${ticket.anchor16} " +
            "focus16=${ticket.focus16} proxy_selection=${ticket.proxyStart16},${ticket.proxyEnd16}")
        getStdOut().flush()
        return true
    }

    func installContextMenuGuard(request: CjguiComposableUiContextMenuRequest): Bool {
        var layer = CjguiComposableUiLayoutNode.missing()
        for (node in scenes.input.nodes()) {
            if (node.layerId == request.layerId) { layer = node; break }
        }
        if (layer.nodeId < 0 || layer.inputScopeId != request.layerId) { return false }
        let scope = cjguiNativeInputScopesFor(scenes.input).codeFor(request.layerId)
        if (scope == 0u64) { return false }
        nativeOutcome.recordStatus(internalRendererSetComposableContextMenuGuard(nativeLifetime.sessionToken,
            UInt64(scenes.input.version), scope, UInt64(request.requestId), UInt64(layer.nodeId),
            layer.resourceId, UInt32(layer.nodeKind), layer.bounds.x, layer.bounds.y,
            layer.bounds.width, layer.bounds.height, true))
        if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_OK) { return false }
        let rows = ArrayList<UInt64>()
        for (declared in contextMenuCommands) {
            if (declared.returnRowId < 0) { continue }
            let row = scenes.input.nodeForId(declared.returnRowId)
            if (row.nodeId != declared.returnRowId || row.inputScopeId != request.layerId ||
                !row.isEnabled || !row.canReceiveInput()) { return false }
            rows.add(UInt64(row.nodeId))
        }
        if (rows.size == 0 && !internalRendererAtomicModalReturnSupported()) { return true }
        nativeOutcome.recordStatus(internalRendererSetContextMenuReturnRows(nativeLifetime.sessionToken,
            UInt64(scenes.input.version), UInt64(request.requestId), rows.toArray()))
        return nativeOutcome.status == CJGUI_INTERNAL_RENDERER_OK
    }

    func declareContextMenuCommand(requestId: Int64, command: CjguiComposableUiCommand,
        source!: CjguiContextMenuCommandSource = CjguiContextMenuCommandSource.RequestLocal,
        returnRowId!: Int64 = -1): Bool {
        let request = match (this.currentRequest()) { case Some(value) => value; case None => return false }
        if (request.requestId != requestId || !command.isValid() || command.id.size == 0 ||
            !command.isEnabled) { return false }
        // The restored-row declaration is the consumer's signal that it has
        // mapped the captured off-caret point and installed the hit selection.
        // Adopt the now-current ticket before validating the request, then
        // revalidate the adopted ticket below.
        if (request.selectionTicket.isNone() && this.adoptedTicketFor(request).isNone() &&
            this.contextMenuRequestOriginValue == "pointer" &&
            (returnRowId >= 0 || (internalRendererContextMenuRequestInstallsPointerHit() &&
                textBinding.nativeEpoch == request.bindingEpoch + 1u64))) {
            // The pointer request's own hit installed under the next binding
            // epoch (Linux only); adopt that installed selection as the
            // request's ticket so a read-only TEXT target can own the declared row.
            let expected: ?UInt64 = if (returnRowId >= 0) { None } else { Some(textBinding.nativeEpoch) }
            if (!this.adoptOffCaretTextTicket(request, expectedBinding: expected)) {
                getStdOut().writeln("CJGUI_CTX_DECL request_id=${requestId} stage=adopt_failed origin=${this.contextMenuRequestOriginValue} epoch=${textBinding.nativeEpoch}/${request.bindingEpoch}")
                getStdOut().flush()
                return false
            }
        }
        if (!contextMenuRequestMatches(request)) {
            getStdOut().writeln("CJGUI_CTX_DECL request_id=${requestId} stage=request_mismatch origin=${this.contextMenuRequestOriginValue} epoch=${textBinding.nativeEpoch}/${request.bindingEpoch} scene=${scenes.input.version}/${request.projectionVersion}")
            getStdOut().flush()
            return false
        }
        if (returnRowId >= 0 && (!internalRendererAtomicModalReturnSupported() ||
            this.effectiveSelectionTicket(request).isNone() ||
            (request.nodeKind != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT &&
                request.nodeKind != CJGUI_COMPOSABLE_UI_TEXT))) {
            getStdOut().writeln("CJGUI_CTX_DECL request_id=${requestId} stage=return_unsupported atomic=${internalRendererAtomicModalReturnSupported()} ticket=${this.effectiveSelectionTicket(request).isSome()} kind=${request.nodeKind}")
            getStdOut().flush()
            return false
        }
        let declared = this.declareBoundCommand(request, command, source, scenes.input, commandState,
            identityRegistry, returnRowId: returnRowId)
        if (!declared) {
            getStdOut().writeln("CJGUI_CTX_DECL request_id=${requestId} stage=bound_refused command=${command.id} source=${cjguiContextMenuCommandSourceCode(source)} scene=${scenes.input.version}")
            getStdOut().flush()
        }
        return declared
    }
}
