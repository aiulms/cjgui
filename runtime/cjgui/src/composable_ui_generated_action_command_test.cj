package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func generatedOrdinaryActionCanDeclareCommandOptionProperty(): Unit {
    let catalog = CjguiGeneratedUiCapabilityCatalog()
    let properties = ArrayList<CjguiGeneratedUiPropertySpec>(
        [CjguiGeneratedUiPropertySpec("commandOption", "STRING", maxLength: 64)])
    let registered = catalog.registerComponent(CjguiGeneratedUiComponentSpec("action", properties, false))
    @Assert(registered, true)
}

private func actionShortcutCatalog(): CjguiGeneratedUiCapabilityCatalog {
    let catalog = CjguiGeneratedUiCapabilityCatalog()
    @Assert(catalog.registerComponent(CjguiGeneratedUiComponentSpec("vertical",
        CjguiGeneratedUiPresentation.containerStyleProperties(), true, childLimit: 8)), true)
    @Assert(catalog.registerComponent(CjguiGeneratedUiComponentSpec("action",
        CjguiGeneratedUiPresentation.leafStyleProperties(), false)), true)
    @Assert(catalog.registerAction(CjguiGeneratedUiActionSpec("APPLY_DRAFT", "Apply")), true)
    @Assert(catalog.registerAction(CjguiGeneratedUiActionSpec("CANCEL_DRAFT", "Cancel")), true)
    @Assert(catalog.registerActionCommandOption(CjguiGeneratedUiActionCommandOption(
        "apply-option", "APPLY_DRAFT", "Apply draft", CjguiComposableUiShortcut("j", usesShift: true))), true)
    @Assert(catalog.registerActionCommandOption(CjguiGeneratedUiActionCommandOption(
        "cancel-option", "CANCEL_DRAFT", "Cancel draft", CjguiComposableUiShortcut("l", usesShift: true))), true)
    return catalog
}

private func actionShortcutSpec(action: String, option: String, key!: String = "action-button"): CjguiGeneratedUiNodeSpec {
    let props = HashMap<String, String>()
    if (!option.isEmpty()) { props.add("commandOption", option) }
    return CjguiGeneratedUiNodeSpec(key, "action", properties: props, actionName: action)
}

private func actionShortcutPayload(action: String, option: String): String {
    return CjguiGeneratedUiEncoding.encodeCandidate(Some(
        CjguiGeneratedUiNodeSpec("root-panel", "vertical", children:
            ArrayList<CjguiGeneratedUiNodeSpec>([actionShortcutSpec(action, option)]))), 1)
}

@Test
func generatedActionOptionCatalogValidatesOnlyRegisteredMatchingSingleReferences(): Unit {
    let catalog = actionShortcutCatalog()
    let directory = CjguiGeneratedUiEncoding.describe(catalog)
    @Assert(directory.contains("PROPERTY action commandOption STRING"), true)
    @Assert(directory.contains("ACTION_COMMAND_OPTION apply-option action=APPLY_DRAFT shortcut=shortcut:shift+command+j scope=window"), true)
    @Assert(catalog.registerActionCommandOption(CjguiGeneratedUiActionCommandOption(
        "other", "UNREGISTERED", "Other", CjguiComposableUiShortcut("u"))), false)
    @Assert(catalog.registrationIssue(), "action_command_action_not_registered")
    let validator = CjguiGeneratedUiValidator(catalog)
    @Assert(validator.validate(actionShortcutSpec("APPLY_DRAFT", "")).accepted, true)
    @Assert(validator.validate(actionShortcutSpec("APPLY_DRAFT", "apply-option")).accepted, true)
    @Assert(validator.validate(actionShortcutSpec("APPLY_DRAFT", "not-registered")).reason, "unknown_action_command_option")
    @Assert(validator.validate(actionShortcutSpec("APPLY_DRAFT", "cancel-option")).reason, "action_command_option_mismatch")
    let doubled = CjguiGeneratedUiNodeSpec("root-panel", "vertical", children: ArrayList<CjguiGeneratedUiNodeSpec>([
        actionShortcutSpec("APPLY_DRAFT", "apply-option"),
        actionShortcutSpec("APPLY_DRAFT", "apply-option", key: "second-action")
    ]))
    @Assert(validator.validate(doubled).reason, "duplicate_action_command_option")
    let invalidKind = CjguiGeneratedUiNodeSpec("root-panel", "vertical",
        properties: actionShortcutSpec("APPLY_DRAFT", "apply-option").properties)
    @Assert(validator.validate(invalidKind).reason, "command_option_requires_action")
}

private class ActionShortcutBinding <: CjguiGeneratedUiRegionBinding {
    var writes: Int64 = 0
    var lastAction: String = ""

    public func ownerRevision(): Int64 { return writes }
    public func fieldResourceId(fieldId: String): Int64 { return -1 }
    public func fieldOperationResourceId(fieldId: String): Int64 { return -1 }
    public func draftText(fieldId: String): String { return "" }
    public func appliedText(fieldId: String): String { return "" }
    public func draftBoolean(fieldId: String): ?Bool { return None }
    public func actionAvailable(actionName: String): Bool { return true }
    public func actionOperationResourceId(actionName: String, instanceKey: String): Int64 { return 6200 }
    public func executeAction(actionName: String, nodeKey: String): CjguiGeneratedUiActionResult {
        return CjguiGeneratedUiActionResult(false, "unexpected_untargeted_dispatch")
    }
    public func executeAction(actionName: String, nodeKey: String, instanceKey: String,
        ownerTargetResourceId: Int64, instanceIncarnation: Int64): CjguiGeneratedUiActionResult {
        if (nodeKey != "action-button" || !instanceKey.isEmpty() || ownerTargetResourceId != 6200 ||
            instanceIncarnation <= 0) {
            return CjguiGeneratedUiActionResult(false, "wrong_target")
        }
        writes += 1
        lastAction = actionName
        return CjguiGeneratedUiActionResult(true, "")
    }
    public func applyFieldIntent(intent: CjguiGeneratedUiIntent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
}

private class ActionShortcutWindow <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    let binding = ActionShortcutBinding()
    let region: CjguiGeneratedUiWindowRegion

    init() { this.region = CjguiGeneratedUiWindowRegion(actionShortcutCatalog(), this.binding, "test-action-shortcuts") }
    public func uiSceneVersion(): Int64 { return region.revision() + binding.writes }
    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(1, "action-shortcut-root", CjguiComposableUiStyle(gap: 4))
        root.add(cjguiComposableButton(2, "manual-action", "Existing command", "MANUAL", 1,
            CjguiComposableUiStyle(fixedWidth: 140, fixedHeight: 32)))
        root.add(region.buildNode())
        return root
    }
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        let commands = region.generatedSceneCommands()
        commands.add(CjguiComposableUiCommand("manual.command", 2, CjguiComposableUiShortcut("l", usesShift: true)))
        return commands
    }
    public func beginSceneRefresh(): Bool { return region.beginSceneRefresh() }
    public func prepareSceneRefresh(): Bool { return region.prepareSceneRefresh() }
    public func commitSceneRefresh(): Unit { region.commitSceneRefresh() }
    public func rollbackSceneRefresh(): Unit { region.rollbackSceneRefresh() }
    public func rollbackSceneRefresh(reason: String): Unit { region.rollbackSceneRefresh(reason) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return region.handleEvent(event)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func settleActionShortcutCandidate(window: CjguiComposableUiWindow,
    region: CjguiGeneratedUiWindowRegion, token: Int64): CjguiUiDocumentTicket {
    window.requestRefresh()
    for (_ in 0..80) {
        let _ = window.refreshIfNeeded()
        let next = region.uiDocumentTicketSnapshot(token)
        if (next.terminalState != "PENDING") { return next }
        let _ = CjguiComposableUiWindowTurnScheduler.pumpWithoutExternal(window, turnBudgetMs: 4u32)
    }
    return region.uiDocumentTicketSnapshot(token)
}

@When[os == "macOS"]
@Test
func generatedActionOptionCommandConflictKeepsAcceptedSceneAndOldCommand(): Unit {
    cjguiMacosOwnerTest(checkGeneratedActionOptionCommandConflict)
}

private func checkGeneratedActionOptionCommandConflict(): Unit {
    let controller = ActionShortcutWindow()
    let window = CjguiComposableUiWindow(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Action Shortcut Test", 420u32, 240u32))
    @Assert(window.start(), true)
    try {
        let region = controller.region
        for (_ in 0..80) {
            if (window.displayedSceneVersion() > 0 && region.sceneTransactionIdle()) { break }
            let _ = CjguiComposableUiWindowTurnScheduler.pumpWithoutExternal(window, turnBudgetMs: 4u32)
        }
        @Assert(region.sceneTransactionIdle(), true)
        let apply = region.submitStructure(actionShortcutPayload("APPLY_DRAFT", "apply-option"),
            region.acceptedStructureVersion())
        println("R67_COMMAND_SUBMIT phase=apply admitted=${apply.candidateAccepted} reason=${apply.reason} path=${apply.path}")
        @Assert(apply.candidateAccepted, true)
        @Assert(settleActionShortcutCandidate(window, region, apply.candidateToken).terminalState, "ACCEPTED")
        let accepted = region.acceptedUiDocument()
        @Assert(accepted.text.contains("commandOption apply-option"), true)
        let published = window.commandPublicationRevision()
        let cancel = region.submitStructure(actionShortcutPayload("CANCEL_DRAFT", "cancel-option"), accepted.version)
        @Assert(cancel.candidateAccepted, true)
        let rejected = settleActionShortcutCandidate(window, region, cancel.candidateToken)
        println("R67_COMMAND_CONFLICT terminal=${rejected.terminalState} reason=${rejected.reason}")
        @Assert(rejected.terminalState, "REJECTED")
        @Assert(rejected.reason, "candidate_commands_invalid")
        @Assert(region.acceptedUiDocument().digest, accepted.digest)
        @Assert(window.commandPublicationRevision(), published)
        @Assert(window.invokeCommand("generated-action.cancel-option"), false)
        @Assert(controller.binding.writes, 0)
        @Assert(window.invokeCommand("generated-action.apply-option"), true)
        @Assert(controller.binding.writes, 1)
        @Assert(controller.binding.lastAction, "APPLY_DRAFT")
    } finally {
        window.close()
    }
}
