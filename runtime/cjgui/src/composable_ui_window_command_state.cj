package cjgui

import std.collection.*

func cjguiWindowNonnegativeUInt32(value: Int64): UInt32 {
    if (value <= 0) {
        return 0u32
    }
    if (value > 4294967295) {
        return 4294967295u32
    }
    return UInt32(value)
}

/// Owns command identities, staged menu rows, and accepted publication revision.
class CjguiWindowCommandState {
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

    func reusableCommandOriginToken(identity: CjguiComposableUiCommandOriginIdentity,
        throughOwnerReceipt: (Int64, Int64) -> Bool): UInt64 {
        for (binding in commandBindings) {
            if (binding.originToken != 0u64) {
                if (let Some(previous) <- binding.identity) {
                    if (identity.sameAs(previous) || (identity.completionPolicy == 1u32 &&
                        previous.completionPolicy == 1u32 && identity.sameAs(previous, throughOwnerReceipt: true) &&
                        throughOwnerReceipt(previous.businessOwnerRevision, identity.businessOwnerRevision))) {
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

    func stageNativeMenu(sessionToken: UInt64, commands: ArrayList<CjguiComposableUiCommand>,
        projectionVersion: UInt64, inputScopes: CjguiComposableUiNativeInputScopeTable,
        identityFor: (CjguiComposableUiCommand) -> ?CjguiComposableUiCommandOriginIdentity,
        throughOwnerReceipt: (Int64, Int64) -> Bool): Int32 {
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
            let identity = if (let Some(value) <- identityFor(command)) { value } else {
                return CJGUI_INTERNAL_RENDERER_INTERNAL_ERROR
            }
            let originToken = reusableCommandOriginToken(identity, throughOwnerReceipt)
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
}
