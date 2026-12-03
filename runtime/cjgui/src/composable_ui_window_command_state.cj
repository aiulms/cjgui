package cjgui

import std.collection.*
import std.env.*
import std.time.*

func cjguiWindowNonnegativeUInt32(value: Int64): UInt32 {
    if (value <= 0) {
        return 0u32
    }
    if (value > 4294967295) {
        return 4294967295u32
    }
    return UInt32(value)
}

func cjguiCurrentBusinessOwnerRevision(controller: CjguiComposableUiController): Int64 {
    if (let Some(provider) <- (controller as CjguiComposableUiBusinessOwnerRevisionProvider)) {
        return provider.uiBusinessOwnerRevision()
    }
    return -1
}

struct CjguiPumpCommandOutcome {
    let dispatch: ?CjguiComposableUiDispatchResult
    let didApply: Bool
    let requiresProjection: Bool

    init(dispatch: ?CjguiComposableUiDispatchResult, didApply: Bool, requiresProjection: Bool) {
        this.dispatch = dispatch
        this.didApply = didApply
        this.requiresProjection = requiresProjection
    }
}

/// Owns command identities, staged menu rows, and accepted publication revision.
class CjguiWindowCommandState {
    private var activeTextCommandSerial: UInt64 = 0u64

    prop admittedTextCommandSerial: UInt64 { get() { return activeTextCommandSerial } }

    func beginTextCommandDispatch(serial: UInt64): Unit { activeTextCommandSerial = serial }
    func endTextCommandDispatch(): Unit { activeTextCommandSerial = 0u64 }

    private let controller: CjguiComposableUiController
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState
    private let projectionRevisions: CjguiWindowProjectionRevisions
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let textBinding: CjguiWindowTextBinding
    private let ownerHandoff: CjguiWindowOwnerHandoff
    private let nativeOutcome: CjguiWindowNativeOutcome

    init(controller: CjguiComposableUiController,
        nativeLifetime: CjguiWindowNativeLifetime,
        scenes: CjguiWindowScenePublication,
        projectedFocus: CjguiWindowFocusState,
        projectionRevisions: CjguiWindowProjectionRevisions,
        identityRegistry: CjguiComposableUiIdentityRegistry,
        textBinding: CjguiWindowTextBinding,
        ownerHandoff: CjguiWindowOwnerHandoff,
        nativeOutcome: CjguiWindowNativeOutcome) {
        this.controller = controller
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.projectedFocus = projectedFocus
        this.projectionRevisions = projectionRevisions
        this.identityRegistry = identityRegistry
        this.textBinding = textBinding
        this.ownerHandoff = ownerHandoff
        this.nativeOutcome = nativeOutcome
    }

    private let commandBindings = ArrayList<CjguiComposableUiWindowCommandBinding>()
    private let stagedCommandBindings = ArrayList<CjguiComposableUiWindowCommandBinding>()
    private var nextCommandOriginToken: UInt64 = 0u64
    // Accepted publication identity of the command set. replace/revoke and
    // candidate acceptance can all land without moving the accepted scene
    // version, so command diagnostics key their freshness on this revision.
    // It advances only when the accepted projection actually changes; a failed
    // candidate never reaches the funnel and keeps the old publication.
    private var commandPublicationRevisionValue: Int64 = 0
    private var commandPublicationFingerprint: String = ""

    func classifyConsumedInput(kind: UInt32, modalReturns: CjguiWindowModalReturn): (UInt32, Bool, Bool) {
        let (consumedCommandPolicy, commandRetirement) = if (kind == 34u32 ||
            kind == 41u32) {
            internalRendererConsumedCommandClassification(nativeLifetime.sessionToken)
        } else {
            (0u32, 0u32)
        }
        let retiredCommand = commandRetirement == CJGUI_INTERNAL_COMMAND_SOURCE_DOCUMENT_BINDING_CHANGED
        if (!retiredCommand && (kind == UInt32(CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) ||
            kind == 34u32 || kind == 36u32 || kind == 41u32)) {
            let exitInteraction = internalRendererModalExitInteraction(nativeLifetime.sessionToken)
            if (exitInteraction != 0u64) {
                modalReturns.beginExit(exitInteraction)
                if (kind == 36u32 || (kind == 34u32 &&
                    internalRendererFormEventText(nativeLifetime.sessionToken) == "shortcut:escape")) {
                    modalReturns.markDismissal(exitInteraction)
                }
                // A rejected/no-op command also owes its original keys a
                // decision, based on the actual next layer declaration.
                return (consumedCommandPolicy, retiredCommand, true)
            }
        }
        return (consumedCommandPolicy, retiredCommand, false)
    }

    func retireConsumedInput(kind: UInt32, version: UInt64, modalReturns: CjguiWindowModalReturn): Unit {
        // A system open can supersede a command while the old scene
        // is still accepted. Settle only this dequeued command's
        // original keys, and preserve the new document's candidate.
        let reason = "command_document_binding_changed"
        let interaction = internalRendererModalExitInteraction(nativeLifetime.sessionToken)
        if (interaction != 0u64) {
            if (modalReturns.pendingExit() == interaction) {
                modalReturns.terminateExit(reason, nativeLifetime.sessionToken)
            } else {
                let _ = internalRendererSettleModalExit(nativeLifetime.sessionToken, interaction, 2u32, 0u64, reason)
            }
        }
        if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome()) {
            println("CJGUI_COMMAND_ORIGIN_RETIRED reason=${reason} kind=${kind} " +
                "event_scene=${version} accepted_scene=${scenes.input.version} " +
                "binding=${textBinding.nativeEpoch} interaction=${interaction}")
        }
    }

    func reusableCommandOriginToken(identity: CjguiComposableUiCommandOriginIdentity): UInt64 {
        for (binding in commandBindings) {
            if (binding.originToken != 0u64) {
                if (let Some(previous) <- binding.identity) {
                    if (identity.sameAs(previous) || (identity.completionPolicy == 1u32 &&
                        previous.completionPolicy == 1u32 && identity.sameAs(previous, throughOwnerReceipt: true) &&
                        ownerCommandBusinessConversion(previous.businessOwnerRevision, identity.businessOwnerRevision))) {
                        return binding.originToken
                    }
                }
            }
        }
        if (nextCommandOriginToken >= 0xFFFFFFFFFFFFFFFEu64) { return 0u64 }
        nextCommandOriginToken += 1u64
        return nextCommandOriginToken
    }

    func replaceCommandBindings(commands: ArrayList<CjguiComposableUiCommand>) {
        commandBindings.clear()
        var index: Int64 = 0
        while (index < commands.size) {
            let command = commands[index]
            if (index < stagedCommandBindings.size && stagedCommandBindings[index].declaration.id == command.id) {
                let staged = stagedCommandBindings[index]
                commandBindings.add(CjguiComposableUiWindowCommandBinding(command, originToken: staged.originToken,
                    identity: staged.identity))
            } else {
                commandBindings.add(CjguiComposableUiWindowCommandBinding(command))
            }
            index += 1
        }
        stagedCommandBindings.clear()
        adoptCommandPublicationIdentity()
    }

    /// Publish the accepted declaration set's identity. One funnel for
    /// declare/replace/revoke/staged adoption; the revision moves only when the
    /// projected fact set actually changed, so a caller re-projecting the same
    /// commands on every scene build does not invalidate current diagnostics.
    private func adoptCommandPublicationIdentity(): Unit {
        let declarations = ArrayList<CjguiComposableUiCommand>()
        for (binding in commandBindings) { declarations.add(binding.declaration) }
        let fingerprint = cjguiCommandPublicationFingerprint(declarations)
        if (fingerprint != commandPublicationFingerprint) {
            commandPublicationFingerprint = fingerprint
            commandPublicationRevisionValue += 1
        }
    }

    func adoptStagedCommandBindingsForCurrentScene(): Unit {
        let declarations = ArrayList<CjguiComposableUiCommand>()
        for (binding in commandBindings) { declarations.add(binding.declaration) }
        replaceCommandBindings(declarations)
    }

    func declaredCommandForId(commandId: String): ?CjguiComposableUiCommand {
        for (binding in commandBindings) {
            if (binding.declaration.id == commandId) { return Some(binding.declaration) }
        }
        return None
    }

    private func stageNativeMenu(sessionToken: UInt64, commands: ArrayList<CjguiComposableUiCommand>,
        projectionVersion: UInt64, inputScopes: CjguiComposableUiNativeInputScopeTable,
        scene: CjguiComposableUiScene, candidateReferences: Bool, ownerRevision: Int64, bindingEpoch: UInt64): Int32 {
        stagedCommandBindings.clear()
        if (commands.size > 128) {
            return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
        }
        var status = internalRendererConfigureComposableCommandMenu(sessionToken, projectionVersion,
            UInt32(commands.size))
        if (status != CJGUI_INTERNAL_RENDERER_OK) {
            return status
        }
        var index: Int64 = 0
        let preparedBindings = ArrayList<CjguiComposableUiWindowCommandBinding>()
        while (index < commands.size) {
            let command = commands[index]
            let identity = if (let Some(value) <- commandOriginIdentityFor(command, scene, candidateReferences, ownerRevision, bindingEpoch)) { value } else {
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            }
            let originToken = reusableCommandOriginToken(identity)
            if (originToken == 0u64) { return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR }
            status = internalRendererSetComposableCommandMenuItem(
                sessionToken,
                UInt32(index),
                command.id,
                command.displayName,
                command.menuGroup,
                if (command.hasShortcut()) {
                    command.shortcut.encoded()
                } else {
                    ""
                },
                cjguiWindowNonnegativeUInt32(command.menuSection),
                inputScopes.codeFor(command.focusScopeId),
                command.isEnabled,
                command.isChecked,
                command.presentationOnly
            )
            if (status != CJGUI_INTERNAL_RENDERER_OK) {
                return status
            }
            status = internalRendererSetComposableCommandIdentity(sessionToken, UInt32(index), originToken,
                UInt64(identity.targetNodeId), identity.targetResourceId, UInt32(identity.targetNodeKind))
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            status = internalRendererSetComposableCommandCompletionPolicy(sessionToken, UInt32(index),
                cjguiCommandCompletionPolicyCode(command.completionPolicy))
            if (status != CJGUI_INTERNAL_RENDERER_OK) { return status }
            preparedBindings.add(CjguiComposableUiWindowCommandBinding(command, originToken: originToken,
                identity: Some(identity)))
            index += 1
        }
        for (binding in preparedBindings) { stagedCommandBindings.add(binding) }
        return CJGUI_INTERNAL_RENDERER_OK
    }

    func acceptedCount(): Int64 { return commandBindings.size }
    func acceptedAt(index: Int64): CjguiComposableUiWindowCommandBinding { return commandBindings[index] }
    func stagedCount(): Int64 { return stagedCommandBindings.size }
    func stagedAt(index: Int64): CjguiComposableUiWindowCommandBinding { return stagedCommandBindings[index] }
    func publicationRevision(): Int64 { return commandPublicationRevisionValue }

    func addUnpublished(command: CjguiComposableUiCommand): Unit {
        commandBindings.add(CjguiComposableUiWindowCommandBinding(command))
    }

    func removeUnpublished(index: Int64): Unit {
        let _ = commandBindings.remove(at: index)
    }

    func addStagedBinding(binding: CjguiComposableUiWindowCommandBinding): Unit {
        stagedCommandBindings.add(binding)
    }

    func stagePreparedBindings(bindings: ArrayList<CjguiComposableUiWindowCommandBinding>): Unit {
        stagedCommandBindings.clear()
        for (binding in bindings) { stagedCommandBindings.add(binding) }
    }

    // Commands resolve against the scene that is current at each application callback.
    func declareCommand(command: CjguiComposableUiCommand): Bool {
        if (!command.isValid()) {
            return false
        }
        for (commandIndex in 0..this.acceptedCount()) {
            let binding = this.acceptedAt(commandIndex)

            if (binding.declaration.id == command.id || (binding.declaration.hasShortcut() && command.hasShortcut() &&
                binding.declaration.shortcut.encoded() == command.shortcut.encoded() &&
                binding.declaration.focusScopeId == command.focusScopeId)) {
                return false
            }
        }
        if (nativeLifetime.isOpen) {
            let replacement = ArrayList<CjguiComposableUiCommand>()
            for (commandIndex in 0..this.acceptedCount()) {
                let binding = this.acceptedAt(commandIndex)

                replacement.add(binding.declaration)
            }
            replacement.add(command)
            if (!commandsValidForAcceptedScene(replacement) ||
                !replaceNativeCommandMenu(replacement, UInt64(scenes.input.version),
                cjguiNativeInputScopesFor(scenes.input), scenes.input, false,
                cjguiCurrentBusinessOwnerRevision(controller))) {
                return false
            }
            this.replaceCommandBindings(replacement)
            return true
        }
        this.addUnpublished(command)
        return true
    }

    func replaceCommands(commands: ArrayList<CjguiComposableUiCommand>): Bool {
        if (!nativeLifetime.isOpen || !commandsValidForAcceptedScene(commands)) {
            return false
        }
        if (!replaceNativeCommandMenu(commands, UInt64(scenes.input.version),
            cjguiNativeInputScopesFor(scenes.input), scenes.input, false, cjguiCurrentBusinessOwnerRevision(controller))) {
            return false
        }
        this.replaceCommandBindings(commands)
        return true
    }

    func revokeCommand(commandId: String): Bool {
        var index: Int64 = 0
        while (index < this.acceptedCount()) {
            if (this.acceptedAt(index).declaration.id == commandId) {
                if (nativeLifetime.isOpen) {
                    let replacement = ArrayList<CjguiComposableUiCommand>()
                    var replacementIndex: Int64 = 0
                    while (replacementIndex < this.acceptedCount()) {
                        if (replacementIndex != index) {
                            replacement.add(this.acceptedAt(replacementIndex).declaration)
                        }
                        replacementIndex += 1
                    }
                    if (!replaceNativeCommandMenu(replacement, UInt64(scenes.input.version),
                        cjguiNativeInputScopesFor(scenes.input), scenes.input, false,
                        cjguiCurrentBusinessOwnerRevision(controller))) {
                        return false
                    }
                    this.replaceCommandBindings(replacement)
                    return true
                }
                this.removeUnpublished(index)
                return true
            }
            index += 1
        }
        return false
    }

    func bindCommand(command: String, nodeId: Int64): Bool {
        let shortcut = if (command == "save") {
            CjguiComposableUiShortcut("s")
        } else if (command == "undo") {
            CjguiComposableUiShortcut("z")
        } else if (command == "redo") {
            CjguiComposableUiShortcut("z", usesShift: true)
        } else {
            CjguiComposableUiShortcut("")
        }
        return declareCommand(CjguiComposableUiCommand(command, nodeId, shortcut))
    }

    /// `matchesId` distinguishes a Cangjie menu invocation from a normalized
    /// native shortcut. Both paths still resolve current availability and
    /// scope against `scenes.input` before they can produce event 27.
    /// Resolve a declared keyboard command that asks the window to open the
    /// ordinary context-menu request. The declaration still owns the target,
    /// enabled state, scope and shortcut. A declared intent is refused when its
    /// target is stale, disabled, out of scope or is not the current focus; it
    /// never falls through to the target's business action.
    func contextMenuOpenIntent(command: String): CjguiContextMenuOpenIntent {
        return cjguiContextMenuOpenIntent(scenes.input, this, identityRegistry,
            projectedFocus.nodeId, projectedFocus.resourceId, projectedFocus.nodeKind, command)
    }

    func boundCommandTarget(
        command: String,
        matchesId: Bool,
        nativeProjectionVersion: Int64,
        currentOwnerAvailability!: Bool = false
    ): CjguiComposableUiLayoutNode {
        // A native key intent belongs to its captured scene. A visual refresh
        // may retain a similarly named declaration, but it must not turn that
        // old input into a command on an external Cangjie update. Direct menu
        // invocation (`matchesId`) has no native scene to validate.
        if (nativeProjectionVersion >= 0 && Int64(scenes.input.version) != nativeProjectionVersion) {
            return CjguiComposableUiLayoutNode.missing()
        }
        let focused = scenes.input.nodeForId(projectedFocus.nodeId)
        let focusedScope = if (focused.nodeId == projectedFocus.nodeId && focused.resourceId == projectedFocus.resourceId &&
            focused.nodeKind == projectedFocus.nodeKind) {
            focused.inputScopeId
        } else {
            ""
        }
        // Exact focused-scope declaration wins. This keeps a top layer or a
        // repeated editor from accidentally invoking a sibling's command.
        for (commandIndex in 0..this.acceptedCount()) {
            let binding = this.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size > 0 &&
                declaration.focusScopeId == focusedScope) {
                let node = commandTargetForAcceptedScene(scenes.input, declaration)
                if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                    return node
                }
            }
        }
        // A global declaration is a fallback only for base focus. It cannot
        // punch through an active component/layer focus scope, except for an
        // explicitly presentation-only declaration (appearance controls).
        if (focusedScope.size > 0) {
            for (commandIndex in 0..this.acceptedCount()) {
                let binding = this.acceptedAt(commandIndex)

                let declaration = binding.declaration
                if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0 &&
                    declaration.presentationOnly) {
                    let node = commandTargetForAcceptedScene(scenes.input, declaration)
                    if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                        return node
                    }
                }
            }
            return CjguiComposableUiLayoutNode.missing()
        }
        for (commandIndex in 0..this.acceptedCount()) {
            let binding = this.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0) {
                let node = commandTargetForAcceptedScene(scenes.input, declaration)
                if (commandTargetIsLive(node, declaration, focusedScope, currentOwnerAvailability: currentOwnerAvailability)) {
                    return node
                }
            }
        }
        return CjguiComposableUiLayoutNode.missing()
    }

    /// Programmatic commands use the accepted target, then apply against the
    /// input scene that is current after cancellation and its callbacks.
    func applyAcceptedCommand(command: String, matchesId: Bool, cancellation: CjguiWindowCandidateCancellation,
        focus: CjguiWindowFocusPublication): ?CjguiComposableUiDispatchResult {
        let target = boundCommandTarget(command, matchesId, -1)
        if (target.nodeId < 0) { return None }
        cancellation.cancel("accepted_command")
        return Some(focus.applyBoundCommand(target, scenes.input.version, commandId: if (matchesId) { "" } else { command }))
    }

    func nativeBoundCommandDispatch(command: String, matchesId: Bool,
        nativeEvent: InternalRendererPumpResult): ?CjguiResolvedNativeCommandDispatch {
        let traceOrigin = getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && nativeEvent.inputSequence <= 16u64
        let expectedOriginKind = nativeEvent.eventKind
        if (expectedOriginKind != 34u32 && expectedOriginKind != 41u32) { return None }
        let source = match (internalRendererOwnerConsumedCommandSource(nativeLifetime.sessionToken)) {
            case Some(value) => value
            case None =>
                if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_DISPATCH seq=${nativeEvent.inputSequence} prev=${nativeEvent.inputPreviousSequence} reason=source_getter_invalid") }
                return None
        }
        return this.resolveNativeCommandSource(command, matchesId, nativeEvent, source, traceOrigin)
    }

    /// Routes native menu-command (41) and shortcut (34) events against the
    /// live accepted command publication. The context-menu callback may
    /// publish another scene, so scene identity is deliberately read only
    /// after that callback returns.
    func dispatchPumpCommand(command: String, nativeEvent: InternalRendererPumpResult,
        deferOwnerDisplayRetirement: Bool, contextMenu: CjguiWindowContextMenu,
        focusPublication: CjguiWindowFocusPublication, caretInput: CjguiWindowCaretInput): CjguiPumpCommandOutcome {
        let isShortcut = nativeEvent.eventKind == 34u32
        let menuIntent = contextMenuOpenIntent(command)
        var didApply = false
        var requiresProjection = false
        if (menuIntent.declared && menuIntent.target.nodeId >= 0 && contextMenu.requestContextMenuForFocusedNode()) {
            didApply = true
            requiresProjection = true
        }

        let sameAcceptedScene = nativeEvent.projectionVersion == UInt64(scenes.input.version)
        let ownerPolicy = isShortcut && deferOwnerDisplayRetirement
        let useAcceptedBinding = sameAcceptedScene && !ownerPolicy
        let originDispatch: ?CjguiResolvedNativeCommandDispatch = if (useAcceptedBinding) { None } else {
            nativeBoundCommandDispatch(command, !isShortcut, nativeEvent)
        }
        let target = if (useAcceptedBinding) {
            boundCommandTarget(command, !isShortcut, Int64(nativeEvent.projectionVersion),
                currentOwnerAvailability: isShortcut)
        } else if (let Some(value) <- originDispatch) {
            value.target
        } else {
            CjguiComposableUiLayoutNode.missing()
        }
        if (isShortcut && getVariable("CJGUI_CARET_FINISH_TRACE").isSome()) {
            let focused = scenes.input.nodeForId(projectedFocus.nodeId)
            println("CJGUI_CARET_COMMAND seq=${nativeEvent.inputSequence} " +
                "command=[${command}] captured_scene=${nativeEvent.projectionVersion} " +
                "accepted_scene=${scenes.input.version} focus=${projectedFocus.nodeId} " +
                "scope=[${focused.inputScopeId}] bindings=${acceptedCount()} " +
                "target=${target.nodeId} action=[${target.actionName}]")
            for (commandIndex in 0..acceptedCount()) {
                let binding = acceptedAt(commandIndex)
                let declaration = binding.declaration
                if (cjguiCommandMatches(declaration, command, false)) {
                    let node = commandTargetForAcceptedScene(scenes.input, declaration)
                    println("CJGUI_CARET_COMMAND_CANDIDATE id=${declaration.id} " +
                        "node=${node.nodeId} enabled=${declaration.isEnabled} " +
                        "declared=${cjguiCommandTargetIsDeclared(node, declaration)} " +
                        "receives_input=${node.canReceiveInput()} scope=[${declaration.focusScopeId}]")
                }
            }
        }

        if (!menuIntent.declared && target.nodeId >= 0) {
            if (ownerPolicy) {
                for (commandIndex in 0..acceptedCount()) {
                    let binding = acceptedAt(commandIndex)
                    if (cjguiCommandMatches(binding.declaration, command, false) &&
                        cjguiCommandCompletionPolicyCode(binding.declaration.completionPolicy) == 1u32) {
                        if (let Some(identity) <- binding.identity) {
                            caretInput.requireOwnerCommandReceipt(identity.businessOwnerRevision)
                        }
                    }
                }
            }
            let proof: ?CjguiComposableUiCommandDispatchProof = if (let Some(value) <- originDispatch) {
                Some(value.proof)
            } else { None }
            let dispatch = focusPublication.applyBoundCommand(target, Int64(nativeEvent.projectionVersion),
                commandId: command, commandProof: proof)
            didApply = didApply || dispatch.didApply
            requiresProjection = true
            return CjguiPumpCommandOutcome(Some(dispatch), didApply, requiresProjection)
        }
        return CjguiPumpCommandOutcome(None, didApply, requiresProjection)
    }

    func resolveNativeCommandSource(command: String, matchesId: Bool, nativeEvent: InternalRendererPumpResult,
        source: CjguiInternalRendererCommandSource, traceOrigin: Bool): ?CjguiResolvedNativeCommandDispatch {
        let expectedOriginKind = nativeEvent.eventKind
        let focused = scenes.input.nodeForId(projectedFocus.nodeId)
        let focusIsCurrent = projectedFocus.nodeId >= 0 && focused.nodeId == projectedFocus.nodeId &&
            focused.resourceId == projectedFocus.resourceId &&
            focused.nodeKind == projectedFocus.nodeKind
        let focusedScope = if (focusIsCurrent) { focused.inputScopeId } else { "" }
        let sourceFocusNodeId = if (focusIsCurrent) { UInt64(projectedFocus.nodeId) } else { 0u64 }
        let sourceFocusResourceId = if (focusIsCurrent) { projectedFocus.resourceId } else { -1 }
        let sourceFocusNodeKind = if (focusIsCurrent) { UInt32(projectedFocus.nodeKind) } else { 0u32 }
        let currentOwnerRevision = cjguiCurrentBusinessOwnerRevision(controller)
        for (commandIndex in 0..this.acceptedCount()) {
            let binding = this.acceptedAt(commandIndex)

            let declaration = binding.declaration
            let matchesDeclaration = cjguiCommandMatches(declaration, command, matchesId)
            if (traceOrigin && matchesDeclaration) { println("CJGUI_COMMAND_ORIGIN_BINDING seq=${nativeEvent.inputSequence} token=${binding.originToken} source_token=${source.declarationToken} identity=${binding.identity.isSome()} scope_match=${declaration.focusScopeId == focusedScope}") }
            if (!matchesDeclaration || binding.originToken == 0u64) { continue }
            if ((declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope) ||
                (declaration.focusScopeId.size == 0 && focusedScope.size > 0)) { continue }
            if (let Some(identity) <- binding.identity) {
                let currentIdentity = commandOriginIdentityFor(declaration, scenes.input, false,
                    currentOwnerRevision, textBinding.nativeEpoch)
                if (let Some(value) <- currentIdentity) {
                    let receiptPolicy = identity.completionPolicy == 1u32 && source.completionPolicy == 1u32 &&
                        internalRendererOwnerCommandReceiptSupported()
                    if (receiptPolicy) {
                        let sameIdentity = identity.sameAs(value, throughOwnerReceipt: true)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_IDENTITY seq=${nativeEvent.inputSequence} same=${sameIdentity} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind} current_target=${value.targetNodeId}:${value.targetResourceId}:${value.targetNodeKind} binding=${identity.textSessionBindingEpoch}:${textBinding.nativeEpoch} policy=${identity.completionPolicy}:${value.completionPolicy} business=${identity.businessOwnerRevision}:${currentOwnerRevision}") }
                        if (!sameIdentity) { continue }
                        let business = this.ownerCommandBusinessConversion(identity.businessOwnerRevision, currentOwnerRevision)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_BUSINESS seq=${nativeEvent.inputSequence} pass=${business}") }
                        if (!business) { continue }
                        let continuity = cjguiCommandSourceContinuityMatches(source, expectedOriginKind,
                                nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion,
                                source.focusedNodeId, source.focusedResourceId, source.focusedNodeKind,
                                binding.originToken, UInt64(identity.targetNodeId), identity.targetResourceId,
                                UInt32(identity.targetNodeKind), identity.textSessionBindingEpoch,
                                textBinding.nativeEpoch, identity.businessOwnerRevision, identity.businessOwnerRevision)
                        if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_CONTINUITY seq=${nativeEvent.inputSequence} pass=${continuity} source_target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} token=${source.declarationToken}:${binding.originToken} event_scene=${nativeEvent.projectionVersion}:${source.capturedScene} generation=${nativeEvent.inputSessionGeneration}:${source.sessionGeneration}") }
                        if (!continuity) { continue }
                    } else if (!identity.sameAs(value) || !identity.matchesSource(source, expectedOriginKind,
                        nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion, sourceFocusNodeId,
                        sourceFocusResourceId, sourceFocusNodeKind, binding.originToken, currentOwnerRevision,
                        textBinding.nativeEpoch)) { continue }
                } else { continue }
                let target = commandTargetForAcceptedScene(scenes.input, declaration)
                let liveTarget = commandTargetIsLive(target, declaration, focusedScope)
                if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_TARGET seq=${nativeEvent.inputSequence} pass=${liveTarget} target=${target.nodeId}") }
                if (!liveTarget) { continue }
                return Some(CjguiResolvedNativeCommandDispatch(target,
                    CjguiComposableUiCommandDispatchProof(source, UInt64(scenes.input.version), declaration.id)))
            }
        }
        return None
    }

    func commandTargetIsLive(node: CjguiComposableUiLayoutNode, declaration: CjguiComposableUiCommand,
        focusedScope: String, currentOwnerAvailability!: Bool = false): Bool {
        if (!cjguiCommandTargetIsDeclared(node, declaration) ||
            (declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope)) { return false }
        if (currentOwnerAvailability && controller.uiSceneVersion() != projectionRevisions.acceptedUiVersion &&
            node.acceptsInput() && !node.isReadOnly) {
            if (let Some(provider) <- (controller as CjguiComposableUiCurrentCommandAvailabilityProvider)) {
                if (let Some(available) <- provider.currentCommandAvailability(declaration.id, node)) {
                    return available
                }
            }
        }
        return declaration.isEnabled && node.canReceiveInput()
    }

    private func commandsValidForAcceptedScene(commands: ArrayList<CjguiComposableUiCommand>): Bool {
        return cjguiCommandsValidForResolvedScene(identityRegistry, commands, scenes.input, false)
    }

    // Freeze the three real declaration sources at their original refresh boundary.
    func collectCandidateCommands(frozen: ?ArrayList<CjguiComposableUiCommand>,
        participant: ?CjguiComposableUiSceneRefreshParticipant, scene: CjguiComposableUiScene,
        diagnostics: CjguiWindowDiagnostics, startup: CjguiWindowStartupProgress): ?ArrayList<CjguiComposableUiCommand> {
        let started: ?MonoTime = if (diagnostics.timingEnabled()) { Some(MonoTime.now()) } else { None }
        startup.recordPhase("command_bindings")
        let candidateCommands = ArrayList<CjguiComposableUiCommand>()
        if (let Some(value) <- frozen) {
            for (command in value) { candidateCommands.add(command) }
            if (!this.commandsValidForCandidateScene(candidateCommands, scene)) { return None }
        } else if (let Some(value) <- participant) {
            for (command in value.candidateSceneCommands()) { candidateCommands.add(command) }
            if (!this.commandsValidForCandidateScene(candidateCommands, scene)) {
                diagnostics.recordCommandBindingNanoseconds(candidateCommandElapsed(started))
                return None
            }
        } else {
            for (index in 0..this.acceptedCount()) {
                let binding = this.acceptedAt(index)
                candidateCommands.add(binding.declaration)
            }
        }
        diagnostics.recordCommandBindingNanoseconds(candidateCommandElapsed(started))
        return Some(candidateCommands)
    }

    private func candidateCommandElapsed(started: ?MonoTime): Int64 {
        if (let Some(begin) <- started) {
            let elapsed = (MonoTime.now() - begin).toNanoseconds()
            return if (elapsed < 0) { 0 } else { elapsed }
        }
        return -1
    }

    func commandsValidForCandidateScene(commands: ArrayList<CjguiComposableUiCommand>,
        scene: CjguiComposableUiScene): Bool {
        return cjguiCommandsValidForResolvedScene(identityRegistry, commands, scene, true)
    }

    func commandTargetForAcceptedScene(scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand): CjguiComposableUiLayoutNode {
        return cjguiCommandTargetForAcceptedScene(identityRegistry, scene, declaration)
    }

    func commandOriginIdentityFor(command: CjguiComposableUiCommand,
        scene: CjguiComposableUiScene, candidateReferences: Bool, ownerRevision: Int64,
        bindingEpoch: UInt64): ?CjguiComposableUiCommandOriginIdentity {
        return cjguiCommandOriginIdentityFor(identityRegistry, command, scene, candidateReferences,
            ownerRevision, bindingEpoch)
    }

    func stageNativeCommandMenu(commands: ArrayList<CjguiComposableUiCommand>, projectionVersion: UInt64,
        inputScopes: CjguiComposableUiNativeInputScopeTable, scene: CjguiComposableUiScene,
        candidateReferences: Bool, ownerRevision: Int64, selectionBinding!: ?UInt64 = None): Int32 {
        // The scene transfer has already reserved its B binding from the frozen
        // candidate A. Stage commands for that same B; native publishes both
        // atomically, and rejected candidates never promote these bindings.
        let commandBinding = match (selectionBinding) { case Some(value) => value; case None => textBinding.nativeEpoch }
        return this.stageNativeMenu(nativeLifetime.sessionToken, commands, projectionVersion, inputScopes,
            scene, candidateReferences, ownerRevision, commandBinding)
    }

    func replaceNativeCommandMenu(commands: ArrayList<CjguiComposableUiCommand>, projectionVersion: UInt64,
        inputScopes: CjguiComposableUiNativeInputScopeTable, scene: CjguiComposableUiScene,
        candidateReferences: Bool, ownerRevision: Int64): Bool {
        nativeOutcome.recordStatus(stageNativeCommandMenu(commands, projectionVersion, inputScopes, scene,
            candidateReferences, ownerRevision))
        if (nativeOutcome.status != CJGUI_INTERNAL_RENDERER_OK) {
            return false
        }
        nativeOutcome.recordStatus(internalRendererCommitComposableCommandMenu(nativeLifetime.sessionToken))
        return nativeOutcome.status == CJGUI_INTERNAL_RENDERER_OK
    }

    private func ownerCommandBusinessConversion(declared: Int64, actual: Int64): Bool {
        return ownerHandoff.ownerCommandBusinessConversion(declared, actual, textBinding.session, textBinding.nativeEpoch)
    }

    // An explicit B install can advance the text binding without presenting
    // another scene. Publish new declarations for that actual completion;
    // never rewrite an old identity at command admission.
    @When[os == "macOS"]
    private func stageInstalledHistoryContinuity(value: CjguiInstalledSelectionCompletion): Unit {
        cjguiStageInstalledHistoryContinuity(nativeLifetime.sessionToken, value, this)
    }
    @When[os != "macOS"]
    private func stageInstalledHistoryContinuity(value: CjguiInstalledSelectionCompletion): Unit {}

    func republishInstalledSelectionCommands(value: CjguiInstalledSelectionCompletion,
        completion: CjguiSelectionCompletionPublication, transfer: CjguiWindowSelectionTransfer,
        projectionRefresh: CjguiWindowProjectionRefresh): Bool {
        if (!completion.isCurrentCompletion(value, textBinding, nativeLifetime, transfer)) { return false }
        let declarations = match (cjguiSelectionCommandsToRepublish(this, value.targetBindingEpoch)) {
            case Some(items) => items
            case None => return true
        }
        nativeOutcome.recordStatus(this.stageNativeCommandMenu(declarations, UInt64(scenes.input.version),
            cjguiNativeInputScopesFor(scenes.input), scenes.input, false, cjguiCurrentBusinessOwnerRevision(controller)))
        if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_OK) {
            this.stageInstalledHistoryContinuity(value)
            nativeOutcome.recordStatus(internalRendererCommitInstalledSelectionCommands(value))
        }
        if (nativeOutcome.status == CJGUI_INTERNAL_RENDERER_OK) {
            this.replaceCommandBindings(declarations)
        } else {
            // The selection already committed. Keep old declarations fail
            // closed and let the existing refresh obligation republish them.
            nativeOutcome.recordFailure("selection_command_publication:${nativeOutcome.status}")
            projectionRefresh.request()
            return false
        }
        return true
    }

    func admitActivatedTextCommand(nativeEvent: InternalRendererPumpResult,
        continuation: CjguiComposableUiLayoutNode, commandSequence: UInt64): UInt64 {
        // The caller is the ordinary generic ACTIVATE branch, after the real
        // physical lease or the actual AX FOCUS/ACTIVATE terminal has passed.
        // Neither source can borrow the other's scalar identity.
        let traceOrigin = getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome() && nativeEvent.inputSequence <= 64u64
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=entry seq=${nativeEvent.inputSequence} action=${commandSequence} target=${continuation.nodeId} binding=${textBinding.nativeEpoch}") }
        if (nativeEvent.eventKind != 27u32 || commandSequence == 0u64 ||
            continuation.nodeId < 0 || continuation.nodeKind < 0) { return 0u64 }
        let source = match (internalRendererOwnerConsumedCommandSource(nativeLifetime.sessionToken)) {
            case Some(value) => value
            case None =>
                if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=getter_invalid seq=${nativeEvent.inputSequence}") }
                return 0u64
        }
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=source seq=${nativeEvent.inputSequence} serial=${source.originSerial} token=${source.declarationToken} valid=${source.isValid} kind=${source.originEventKind} scene=${source.capturedScene}:${nativeEvent.projectionVersion} target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} expected_target=${continuation.nodeId}:${continuation.resourceId}:${continuation.nodeKind} binding=${source.bindingEpoch}:${textBinding.nativeEpoch} generation=${source.sessionGeneration}:${nativeEvent.inputSessionGeneration} focus=${source.focusedNodeId}:${source.focusedResourceId}:${source.focusedNodeKind} owner=${source.ownerVersion}") }
        if (source.isValid != 1u32 || source.originEventKind != 27u32 || source.originSerial == 0u64 ||
            source.declarationToken == 0u64 || source.capturedScene != nativeEvent.projectionVersion ||
            source.targetNodeId != UInt64(continuation.nodeId) ||
            source.targetResourceId != continuation.resourceId ||
            source.targetNodeKind != UInt32(continuation.nodeKind) ||
            source.bindingEpoch != textBinding.nativeEpoch ||
            (nativeEvent.bindingEpoch == 0u64 &&
                (nativeEvent.activationPrefix.nonce != commandSequence ||
                    nativeEvent.activationPrefix.sessionGeneration != source.sessionGeneration)) ||
            (nativeEvent.inputSessionGeneration != 0u64 &&
                nativeEvent.inputSessionGeneration != source.sessionGeneration)) { return 0u64 }

        // A scoped declaration must still be in the scope of the focus that
        // existed before DOWN. The button receiving focus on activation is an
        // expected platform effect and is not substituted for that origin.
        var focusedScope = ""
        if (source.focusedNodeId != 0u64) {
            if (source.focusedNodeId > UInt64(Int64.Max)) { return 0u64 }
            let originFocus = scenes.input.nodeForId(Int64(source.focusedNodeId))
            if (originFocus.nodeId != Int64(source.focusedNodeId) ||
                originFocus.resourceId != source.focusedResourceId ||
                originFocus.nodeKind != Int64(source.focusedNodeKind)) { return 0u64 }
            focusedScope = originFocus.inputScopeId
        }
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=focus seq=${nativeEvent.inputSequence} scope=[${focusedScope}] bindings=${this.acceptedCount()}") }
        for (commandIndex in 0..this.acceptedCount()) {
            let binding = this.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (traceOrigin && binding.originToken == source.declarationToken) {
                println("CJGUI_ACTIVATE_ADMISSION phase=declaration seq=${nativeEvent.inputSequence} token=${binding.originToken} identity=${binding.identity.isSome()} enabled=${declaration.isEnabled} scope=[${declaration.focusScopeId}]:[${focusedScope}]")
                if (let Some(identity) <- binding.identity) {
                    println("CJGUI_ACTIVATE_ADMISSION phase=identity seq=${nativeEvent.inputSequence} binding=${identity.textSessionBindingEpoch}:${textBinding.nativeEpoch}:${source.bindingEpoch} business=${identity.businessOwnerRevision}:${cjguiCurrentBusinessOwnerRevision(controller)} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind}")
                }
            }
            if (binding.originToken != source.declarationToken || binding.identity.isNone() ||
                !declaration.isEnabled || declaration.focusScopeId != focusedScope) { continue }
            let identity = binding.identity.getOrThrow()
            if (identity.textSessionBindingEpoch != textBinding.nativeEpoch) { continue }
            // Re-resolve the complete current target while pinning the owner
            // revision to the declaration. A real owner change is authorized
            // only by the separately validated selection handoff below.
            let currentIdentity = this.commandOriginIdentityFor(declaration, scenes.input, false,
                identity.businessOwnerRevision, textBinding.nativeEpoch)
            if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=current_identity seq=${nativeEvent.inputSequence} exists=${currentIdentity.isSome()} same=${currentIdentity.isSome() && identity.sameAs(currentIdentity.getOrThrow())}") }
            if (currentIdentity.isNone() || !identity.sameAs(currentIdentity.getOrThrow())) { continue }
            let target = this.commandTargetForAcceptedScene(scenes.input, declaration)
            if (target.nodeId != continuation.nodeId || target.resourceId != continuation.resourceId ||
                target.nodeKind != continuation.nodeKind ||
                !this.commandTargetIsLive(target, declaration, focusedScope)) { continue }

            let session = match (textBinding.session) { case Some(value) => value; case None => return 0u64 }
            var ownerHandoffId = 0u64
            var admittedOwnerVersion = source.ownerVersion
            if (ownerHandoff.current().isSome()) {
                ownerHandoff.validate()
                let handoff = match (ownerHandoff.current()) { case Some(value) => value; case None => return 0u64 }
                let targetSelection = match (handoff.target) { case Some(value) => value; case None => return 0u64 }
                let actualSelection = match (session.sourceSelectionSnapshot()) {
                    case Some(value) => value
                    case None => return 0u64
                }
                if (handoff.identity == 0u64 || handoff.before.version != source.ownerVersion ||
                    handoff.context != session.contextEpochValue() ||
                    targetSelection.documentId != handoff.before.documentId ||
                    targetSelection.sessionEpoch != handoff.before.sessionEpoch ||
                    actualSelection.documentId != targetSelection.documentId ||
                    actualSelection.sessionEpoch != targetSelection.sessionEpoch ||
                    actualSelection.version != targetSelection.version ||
                    actualSelection.revision != targetSelection.revision ||
                    actualSelection.anchorByte != targetSelection.anchorByte ||
                    actualSelection.focusByte != targetSelection.focusByte ||
                    session.contentVersion() != targetSelection.version) { return 0u64 }
                ownerHandoffId = handoff.identity
                admittedOwnerVersion = targetSelection.version
            } else if (identity.businessOwnerRevision != cjguiCurrentBusinessOwnerRevision(controller) ||
                session.contentVersion() != source.ownerVersion) {
                return 0u64
            }
            let status = internalRendererAdmitCommandTextContext(nativeLifetime.sessionToken, source.originSerial,
                source.declarationToken, commandSequence, source.targetNodeId,
                source.targetResourceId, source.targetNodeKind, textBinding.nativeEpoch,
                admittedOwnerVersion, ownerHandoffId)
            if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=native_admit seq=${nativeEvent.inputSequence} serial=${source.originSerial} status=${status} owner=${admittedOwnerVersion} handoff=${ownerHandoffId}") }
            if (status == CJGUI_INTERNAL_RENDERER_OK) {
                return source.originSerial
            }
            return 0u64
        }
        return 0u64
    }

}
