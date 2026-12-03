package cjgui

import std.collection.*
import std.env.*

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
    focusedScope: String): Bool {
    if (!cjguiCommandTargetIsDeclared(node, declaration) ||
        (declaration.focusScopeId.size > 0 && declaration.focusScopeId != focusedScope)) { return false }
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
        if (!focusIsCurrent || !cjguiCommandTargetIsLive(target, declaration, focusedScope) ||
            target.nodeId != focusedNodeId || target.resourceId != focusedResourceId ||
            target.nodeKind != focusedNodeKind) {
            return CjguiContextMenuOpenIntent(true, CjguiComposableUiLayoutNode.missing())
        }
        return CjguiContextMenuOpenIntent(true, target)
    }
    return CjguiContextMenuOpenIntent(false, CjguiComposableUiLayoutNode.missing())
}
