package cjgui

import std.collection.*
import std.env.*

/// The first admitted text-command binding for one ACTIVATE event. The window
/// finishes owner handoff and native admission outside this matcher so the
/// loop's first-match short-circuit stays observable in one place.
struct CjguiAdmittedTextCommandCandidate {
    let source: CjguiInternalRendererCommandSource
    let declarationBusinessOwnerRevision: Int64
    init(source: CjguiInternalRendererCommandSource, declarationBusinessOwnerRevision: Int64) {
        this.source = source
        this.declarationBusinessOwnerRevision = declarationBusinessOwnerRevision
    }
}

func cjguiCommandMatches(declaration: CjguiComposableUiCommand, command: String, matchesId: Bool): Bool {
    if (matchesId) {
        return declaration.id == command
    }
    return declaration.hasShortcut() && declaration.shortcut.encoded() == command
}

func cjguiCommandTargetForCandidateScene(identityRegistry: CjguiComposableUiIdentityRegistry,
    scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand): CjguiComposableUiLayoutNode {
    return scene.nodeForId(identityRegistry.candidateNodeIdForReference(declaration.targetReference))
}

func cjguiCommandTargetForAcceptedScene(identityRegistry: CjguiComposableUiIdentityRegistry,
    scene: CjguiComposableUiScene, declaration: CjguiComposableUiCommand): CjguiComposableUiLayoutNode {
    return scene.nodeForId(identityRegistry.acceptedNodeIdForReference(declaration.targetReference))
}

func cjguiCommandTargetIsDeclared(node: CjguiComposableUiLayoutNode,
    declaration: CjguiComposableUiCommand): Bool {
    return node.nodeId >= 0 && node.actionName.size > 0 && node.inputScopeId == declaration.focusScopeId
}

func cjguiCommandTargetIsLive(node: CjguiComposableUiLayoutNode, declaration: CjguiComposableUiCommand,
    focusedScope: String, controller: CjguiComposableUiController, lastControllerSceneVersion: Int64,
    currentOwnerAvailability!: Bool = false): Bool {
    if (!cjguiCommandTargetIsDeclared(node, declaration) ||
        (declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope)) { return false }
    if (currentOwnerAvailability && controller.uiSceneVersion() != lastControllerSceneVersion &&
        node.acceptsInput() && !node.isReadOnly) {
        if (let Some(provider) <- (controller as CjguiComposableUiCurrentCommandAvailabilityProvider)) {
            if (let Some(available) <- provider.currentCommandAvailability(declaration.id, node)) {
                return available
            }
        }
    }
    return declaration.isEnabled && node.canReceiveInput()
}

func cjguiCommandsValidForResolvedScene(identityRegistry: CjguiComposableUiIdentityRegistry,
    commands: ArrayList<CjguiComposableUiCommand>, scene: CjguiComposableUiScene,
    candidateReferences: Bool): Bool {
    var index: Int64 = 0
    while (index < commands.size) {
        let command = commands[index]
        if (!command.isValid()) {
            return false
        }
        let target = if (candidateReferences) {
            cjguiCommandTargetForCandidateScene(identityRegistry, scene, command)
        } else {
            cjguiCommandTargetForAcceptedScene(identityRegistry, scene, command)
        }
        // A disabled command remains a valid declaration so a menu can
        // project its disabled state.  Invocation still checks current
        // availability in `cjguiCommandTargetIsLive`.
        if (!cjguiCommandTargetIsDeclared(target, command)) {
            return false
        }
        var prior: Int64 = 0
        while (prior < index) {
            if (commands[prior].id == command.id || (commands[prior].hasShortcut() && command.hasShortcut() &&
                commands[prior].shortcut.encoded() == command.shortcut.encoded() && commands[prior].focusScopeId == command
                .focusScopeId)) {
                return false
            }
            prior += 1
        }
        index += 1
    }
    return true
}

/// Stage only scalar menu projection data. Native copies every string,
/// owns no action callback, and promotes the staged values with the scene
/// transaction (or by this explicit state-only commit).
func cjguiNativeInputScopesFor(scene: CjguiComposableUiScene): CjguiComposableUiNativeInputScopeTable {
    // Scope values are opaque within a scene. Assign compact IDs rather
    // than hashing arbitrary layer names into checked UInt64 arithmetic.
    let scopes = CjguiComposableUiNativeInputScopeTable()
    for (node in scene.nodes()) {
        let _ = scopes.codeFor(node.inputScopeId)
    }
    return scopes
}

func cjguiCommandOriginIdentityFor(identityRegistry: CjguiComposableUiIdentityRegistry,
    command: CjguiComposableUiCommand, scene: CjguiComposableUiScene, candidateReferences: Bool,
    ownerRevision: Int64, bindingEpoch: UInt64): ?CjguiComposableUiCommandOriginIdentity {
    let target = if (candidateReferences) {
        cjguiCommandTargetForCandidateScene(identityRegistry, scene, command)
    } else {
        cjguiCommandTargetForAcceptedScene(identityRegistry, scene, command)
    }
    if (!cjguiCommandTargetIsDeclared(target, command)) {
        if (getVariable("CJGUI_COMMAND_ORIGIN_TRACE").isSome()) {
            println("CJGUI_COMMAND_ORIGIN_INVALID id=${command.id} " +
                "target=${target.nodeId}:${target.resourceId}:${target.nodeKind} " +
                "action=[${target.actionName}] scope=[${target.inputScopeId}] " +
                "declared_scope=[${command.focusScopeId}] candidate=${candidateReferences}")
        }
        return None
    }
    return Some(CjguiComposableUiCommandOriginIdentity(command.id, cjguiCommandTargetReferenceKey(command),
        command.focusScopeId, if (command.hasShortcut()) { command.shortcut.encoded() } else { "" },
        command.hasShortcut(), target, command.isEnabled, ownerRevision, bindingEpoch,
        completionPolicy: cjguiCommandCompletionPolicyCode(command.completionPolicy)))
}

/// `matchesId` distinguishes a Cangjie menu invocation from a normalized
/// native shortcut. Both paths still resolve current availability and
/// scope against `nativeInputScene` before they can produce event 27.
/// Resolve a declared keyboard command that asks the window to open the
/// ordinary context-menu request. The declaration still owns the target,
/// enabled state, scope and shortcut. A declared intent is refused when its
/// target is stale, disabled, out of scope or is not the current focus; it
/// never falls through to the target's business action.
func cjguiContextMenuOpenIntent(nativeInputScene: CjguiComposableUiScene,
    commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
    controller: CjguiComposableUiController, lastControllerSceneVersion: Int64,
    command: String): CjguiContextMenuOpenIntent {
    let focused = nativeInputScene.nodeForId(focusedNodeId)
    let focusIsCurrent = focusedNodeId >= 0 && focused.nodeId == focusedNodeId &&
        focused.resourceId == focusedResourceId && focused.nodeKind == focusedNodeKind
    let focusedScope = if (focusIsCurrent) { focused.inputScopeId } else { "" }
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        let declaration = binding.declaration
        if (!declaration.id.startsWith(CJGUI_CONTEXT_MENU_OPEN_PREFIX) ||
            !cjguiCommandMatches(declaration, command, false)) { continue }
        if ((declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope) ||
            (declaration.focusScopeId.size == 0 && focusedScope.size > 0)) { continue }
        let target = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
        if (!focusIsCurrent || !cjguiCommandTargetIsLive(target, declaration, focusedScope,
            controller, lastControllerSceneVersion) ||
            target.nodeId != focusedNodeId || target.resourceId != focusedResourceId ||
            target.nodeKind != focusedNodeKind) {
            return CjguiContextMenuOpenIntent(true, CjguiComposableUiLayoutNode.missing())
        }
        return CjguiContextMenuOpenIntent(true, target)
    }
    return CjguiContextMenuOpenIntent(false, CjguiComposableUiLayoutNode.missing())
}

func cjguiBoundCommandTarget(nativeInputScene: CjguiComposableUiScene,
    commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
    controller: CjguiComposableUiController, lastControllerSceneVersion: Int64,
    command: String, matchesId: Bool, nativeProjectionVersion: Int64,
    currentOwnerAvailability!: Bool = false): CjguiComposableUiLayoutNode {
    // A native key intent belongs to its captured scene. A visual refresh
    // may retain a similarly named declaration, but it must not turn that
    // old input into a command on an external Cangjie update. Direct menu
    // invocation (`matchesId`) has no native scene to validate.
    if (nativeProjectionVersion >= 0 && Int64(nativeInputScene.version) != nativeProjectionVersion) {
        return CjguiComposableUiLayoutNode.missing()
    }
    let focused = nativeInputScene.nodeForId(focusedNodeId)
    let focusedScope = if (focused.nodeId == focusedNodeId && focused.resourceId == focusedResourceId &&
        focused.nodeKind == focusedNodeKind) {
        focused.inputScopeId
    } else {
        ""
    }
    // Exact focused-scope declaration wins. This keeps a top layer or a
    // repeated editor from accidentally invoking a sibling's command.
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        let declaration = binding.declaration
        if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size > 0 &&
            declaration.focusScopeId == focusedScope) {
            let node = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
            if (cjguiCommandTargetIsLive(node, declaration, focusedScope, controller, lastControllerSceneVersion,
                currentOwnerAvailability: currentOwnerAvailability)) {
                return node
            }
        }
    }
    // A global declaration is a fallback only for base focus. It cannot
    // punch through an active component/layer focus scope, except for an
    // explicitly presentation-only declaration (appearance controls).
    if (focusedScope.size > 0) {
        for (commandIndex in 0..commandState.acceptedCount()) {
            let binding = commandState.acceptedAt(commandIndex)

            let declaration = binding.declaration
            if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0 &&
                declaration.presentationOnly) {
                let node = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
                if (cjguiCommandTargetIsLive(node, declaration, focusedScope, controller, lastControllerSceneVersion,
                    currentOwnerAvailability: currentOwnerAvailability)) {
                    return node
                }
            }
        }
        return CjguiComposableUiLayoutNode.missing()
    }
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        let declaration = binding.declaration
        if (cjguiCommandMatches(declaration, command, matchesId) && declaration.focusScopeId.size == 0) {
            let node = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
            if (cjguiCommandTargetIsLive(node, declaration, focusedScope, controller, lastControllerSceneVersion,
                currentOwnerAvailability: currentOwnerAvailability)) {
                return node
            }
        }
    }
    return CjguiComposableUiLayoutNode.missing()
}

func cjguiResolveNativeCommandSource(nativeInputScene: CjguiComposableUiScene,
    commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
    focusedNodeId: Int64, focusedResourceId: Int64, focusedNodeKind: Int64,
    controller: CjguiComposableUiController, lastControllerSceneVersion: Int64,
    currentOwnerRevision: Int64, textSessionBindingEpoch: UInt64,
    ownerHandoff: CjguiWindowOwnerHandoff, ownedTextSession: ?CjguiTextSession,
    command: String, matchesId: Bool, nativeEvent: InternalRendererPumpResult,
    source: CjguiInternalRendererCommandSource, traceOrigin: Bool): ?CjguiResolvedNativeCommandDispatch {
    let expectedOriginKind = nativeEvent.eventKind
    let focused = nativeInputScene.nodeForId(focusedNodeId)
    let focusIsCurrent = focusedNodeId >= 0 && focused.nodeId == focusedNodeId &&
        focused.resourceId == focusedResourceId &&
        focused.nodeKind == focusedNodeKind
    let focusedScope = if (focusIsCurrent) { focused.inputScopeId } else { "" }
    let sourceFocusNodeId = if (focusIsCurrent) { UInt64(focusedNodeId) } else { 0u64 }
    let sourceFocusResourceId = if (focusIsCurrent) { focusedResourceId } else { -1 }
    let sourceFocusNodeKind = if (focusIsCurrent) { UInt32(focusedNodeKind) } else { 0u32 }
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        let declaration = binding.declaration
        let matchesDeclaration = cjguiCommandMatches(declaration, command, matchesId)
        if (traceOrigin && matchesDeclaration) { println("CJGUI_COMMAND_ORIGIN_BINDING seq=${nativeEvent.inputSequence} token=${binding.originToken} source_token=${source.declarationToken} identity=${binding.identity.isSome()} scope_match=${declaration.focusScopeId == focusedScope}") }
        if (!matchesDeclaration || binding.originToken == 0u64) { continue }
        if ((declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope) ||
            (declaration.focusScopeId.size == 0 && focusedScope.size > 0)) { continue }
        if (let Some(identity) <- binding.identity) {
            let currentIdentity = cjguiCommandOriginIdentityFor(identityRegistry, declaration, nativeInputScene, false,
                currentOwnerRevision, textSessionBindingEpoch)
            if (let Some(value) <- currentIdentity) {
                let receiptPolicy = identity.completionPolicy == 1u32 && source.completionPolicy == 1u32 &&
                    internalRendererOwnerCommandReceiptSupported()
                if (receiptPolicy) {
                    let sameIdentity = identity.sameAs(value, throughOwnerReceipt: true)
                    if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_IDENTITY seq=${nativeEvent.inputSequence} same=${sameIdentity} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind} current_target=${value.targetNodeId}:${value.targetResourceId}:${value.targetNodeKind} binding=${identity.textSessionBindingEpoch}:${textSessionBindingEpoch} policy=${identity.completionPolicy}:${value.completionPolicy} business=${identity.businessOwnerRevision}:${currentOwnerRevision}") }
                    if (!sameIdentity) { continue }
                    let business = ownerHandoff.ownerCommandBusinessConversion(identity.businessOwnerRevision,
                        currentOwnerRevision, ownedTextSession, textSessionBindingEpoch)
                    if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_BUSINESS seq=${nativeEvent.inputSequence} pass=${business}") }
                    if (!business) { continue }
                    let continuity = cjguiCommandSourceContinuityMatches(source, expectedOriginKind,
                            nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion,
                            source.focusedNodeId, source.focusedResourceId, source.focusedNodeKind,
                            binding.originToken, UInt64(identity.targetNodeId), identity.targetResourceId,
                            UInt32(identity.targetNodeKind), identity.textSessionBindingEpoch,
                            textSessionBindingEpoch, identity.businessOwnerRevision, identity.businessOwnerRevision)
                    if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_CONTINUITY seq=${nativeEvent.inputSequence} pass=${continuity} source_target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} token=${source.declarationToken}:${binding.originToken} event_scene=${nativeEvent.projectionVersion}:${source.capturedScene} generation=${nativeEvent.inputSessionGeneration}:${source.sessionGeneration}") }
                    if (!continuity) { continue }
                } else if (!identity.sameAs(value) || !identity.matchesSource(source, expectedOriginKind,
                    nativeEvent.inputSessionGeneration, nativeEvent.projectionVersion, sourceFocusNodeId,
                    sourceFocusResourceId, sourceFocusNodeKind, binding.originToken, currentOwnerRevision,
                    textSessionBindingEpoch)) { continue }
            } else { continue }
            let target = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
            let liveTarget = cjguiCommandTargetIsLive(target, declaration, focusedScope,
                controller, lastControllerSceneVersion)
            if (traceOrigin) { println("CJGUI_COMMAND_ORIGIN_TARGET seq=${nativeEvent.inputSequence} pass=${liveTarget} target=${target.nodeId}") }
            if (!liveTarget) { continue }
            return Some(CjguiResolvedNativeCommandDispatch(target,
                CjguiComposableUiCommandDispatchProof(source, UInt64(nativeInputScene.version), declaration.id)))
        }
    }
    return None
}

func cjguiMatchAdmittedTextCommand(nativeInputScene: CjguiComposableUiScene,
    commandState: CjguiWindowCommandState, identityRegistry: CjguiComposableUiIdentityRegistry,
    controller: CjguiComposableUiController, lastControllerSceneVersion: Int64,
    currentOwnerRevision: Int64, textSessionBindingEpoch: UInt64, sessionToken: UInt64,
    nativeEvent: InternalRendererPumpResult, continuation: CjguiComposableUiLayoutNode,
    commandSequence: UInt64, traceOrigin: Bool): ?CjguiAdmittedTextCommandCandidate {
    // The caller is the ordinary generic ACTIVATE branch, after the real
    // physical lease or the actual AX FOCUS/ACTIVATE terminal has passed.
    // Neither source can borrow the other's scalar identity.
    if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=entry seq=${nativeEvent.inputSequence} action=${commandSequence} target=${continuation.nodeId} binding=${textSessionBindingEpoch}") }
    if (nativeEvent.eventKind != 27u32 || commandSequence == 0u64 ||
        continuation.nodeId < 0 || continuation.nodeKind < 0) { return None }
    let source = match (internalRendererOwnerConsumedCommandSource(sessionToken)) {
        case Some(value) => value
        case None =>
            if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=getter_invalid seq=${nativeEvent.inputSequence}") }
            return None
    }
    if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=source seq=${nativeEvent.inputSequence} serial=${source.originSerial} token=${source.declarationToken} valid=${source.isValid} kind=${source.originEventKind} scene=${source.capturedScene}:${nativeEvent.projectionVersion} target=${source.targetNodeId}:${source.targetResourceId}:${source.targetNodeKind} expected_target=${continuation.nodeId}:${continuation.resourceId}:${continuation.nodeKind} binding=${source.bindingEpoch}:${textSessionBindingEpoch} generation=${source.sessionGeneration}:${nativeEvent.inputSessionGeneration} focus=${source.focusedNodeId}:${source.focusedResourceId}:${source.focusedNodeKind} owner=${source.ownerVersion}") }
    if (source.isValid != 1u32 || source.originEventKind != 27u32 || source.originSerial == 0u64 ||
        source.declarationToken == 0u64 || source.capturedScene != nativeEvent.projectionVersion ||
        source.targetNodeId != UInt64(continuation.nodeId) ||
        source.targetResourceId != continuation.resourceId ||
        source.targetNodeKind != UInt32(continuation.nodeKind) ||
        source.bindingEpoch != textSessionBindingEpoch ||
        (nativeEvent.bindingEpoch == 0u64 &&
            (nativeEvent.activationPrefix.nonce != commandSequence ||
                nativeEvent.activationPrefix.sessionGeneration != source.sessionGeneration)) ||
        (nativeEvent.inputSessionGeneration != 0u64 &&
            nativeEvent.inputSessionGeneration != source.sessionGeneration)) { return None }

    // A scoped declaration must still be in the scope of the focus that
    // existed before DOWN. The button receiving focus on activation is an
    // expected platform effect and is not substituted for that origin.
    var focusedScope = ""
    if (source.focusedNodeId != 0u64) {
        if (source.focusedNodeId > UInt64(Int64.Max)) { return None }
        let originFocus = nativeInputScene.nodeForId(Int64(source.focusedNodeId))
        if (originFocus.nodeId != Int64(source.focusedNodeId) ||
            originFocus.resourceId != source.focusedResourceId ||
            originFocus.nodeKind != Int64(source.focusedNodeKind)) { return None }
        focusedScope = originFocus.inputScopeId
    }
    if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=focus seq=${nativeEvent.inputSequence} scope=[${focusedScope}] bindings=${commandState.acceptedCount()}") }
    for (commandIndex in 0..commandState.acceptedCount()) {
        let binding = commandState.acceptedAt(commandIndex)

        let declaration = binding.declaration
        if (traceOrigin && binding.originToken == source.declarationToken) {
            println("CJGUI_ACTIVATE_ADMISSION phase=declaration seq=${nativeEvent.inputSequence} token=${binding.originToken} identity=${binding.identity.isSome()} enabled=${declaration.isEnabled} scope=[${declaration.focusScopeId}]:[${focusedScope}]")
            if (let Some(identity) <- binding.identity) {
                println("CJGUI_ACTIVATE_ADMISSION phase=identity seq=${nativeEvent.inputSequence} binding=${identity.textSessionBindingEpoch}:${textSessionBindingEpoch}:${source.bindingEpoch} business=${identity.businessOwnerRevision}:${currentOwnerRevision} target=${identity.targetNodeId}:${identity.targetResourceId}:${identity.targetNodeKind}")
            }
        }
        if (binding.originToken != source.declarationToken || binding.identity.isNone() ||
            !declaration.isEnabled || declaration.focusScopeId != focusedScope) { continue }
        let identity = binding.identity.getOrThrow()
        if (identity.textSessionBindingEpoch != textSessionBindingEpoch) { continue }
        // Re-resolve the complete current target while pinning the owner
        // revision to the declaration. A real owner change is authorized
        // only by the separately validated selection handoff below.
        let currentIdentity = cjguiCommandOriginIdentityFor(identityRegistry, declaration, nativeInputScene, false,
            identity.businessOwnerRevision, textSessionBindingEpoch)
        if (traceOrigin) { println("CJGUI_ACTIVATE_ADMISSION phase=current_identity seq=${nativeEvent.inputSequence} exists=${currentIdentity.isSome()} same=${currentIdentity.isSome() && identity.sameAs(currentIdentity.getOrThrow())}") }
        if (currentIdentity.isNone() || !identity.sameAs(currentIdentity.getOrThrow())) { continue }
        let target = cjguiCommandTargetForAcceptedScene(identityRegistry, nativeInputScene, declaration)
        if (target.nodeId != continuation.nodeId || target.resourceId != continuation.resourceId ||
            target.nodeKind != continuation.nodeKind ||
            !cjguiCommandTargetIsLive(target, declaration, focusedScope,
                controller, lastControllerSceneVersion)) { continue }

        // Every branch past this point settles admission for this binding, so
        // the first fully matching binding is also the last one examined.
        return Some(CjguiAdmittedTextCommandCandidate(source, identity.businessOwnerRevision))
    }
    return None
}