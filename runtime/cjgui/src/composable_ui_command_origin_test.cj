package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private func commandOriginSource(token!: UInt64 = 19u64, capturedScene!: UInt64 = 17u64,
    eventKind!: UInt32 = 34u32, sessionGeneration!: UInt64 = 6u64,
    targetNodeId!: UInt64 = 41u64, targetResourceId!: Int64 = 3,
    targetNodeKind!: UInt32 = 13u32, focusedNodeId!: UInt64 = 41u64,
    focusedResourceId!: Int64 = 3, focusedNodeKind!: UInt32 = 13u32,
    bindingEpoch!: UInt64 = 8u64, ownerVersion!: Int64 = -1): CjguiInternalRendererCommandSource {
    var source = CjguiInternalRendererCommandSource()
    source.originSerial = 22u64
    source.sessionGeneration = sessionGeneration
    source.capturedScene = capturedScene
    source.declarationToken = token
    source.targetNodeId = targetNodeId
    source.targetResourceId = targetResourceId
    source.targetNodeKind = targetNodeKind
    source.isValid = 1u32
    source.focusedNodeId = focusedNodeId
    source.focusedResourceId = focusedResourceId
    source.focusedNodeKind = focusedNodeKind
    source.originEventKind = eventKind
    source.bindingEpoch = bindingEpoch
    source.ownerVersion = ownerVersion
    return source
}

@Test
func commandOriginContinuityAllowsNativeVerifiedPureRedrawWithUnownedBodyVersion(): Unit {
    let source = commandOriginSource()
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), true)
}

@Test
func commandOriginContinuityRejectsChangedDeclarationTargetFocusAndBinding(): Unit {
    let source = commandOriginSource()
    @Assert(cjguiCommandSourceContinuityMatches(source, 41u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 18u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 20u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 42u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 4, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 14u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        42u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 0u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 9u64, 12, 12), false)
}

@Test
func commandOriginContinuityRejectsNonzeroEventGenerationMismatchAndOwnerRevisionChange(): Unit {
    let source = commandOriginSource(ownerVersion: 12)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 6u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), true)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 7u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 12), false)
    @Assert(cjguiCommandSourceContinuityMatches(source, 34u32, 6u64, 17u64,
        41u64, 3, 13u32, 19u64, 41u64, 3, 13u32, 8u64, 8u64, 12, 13), false)
}

@Test
func commandDispatchProofPreservesNoBodyOwnerSentinel(): Unit {
    let proof = CjguiComposableUiCommandDispatchProof(commandOriginSource(), 18u64, "undo")
    @Assert(proof.ownerVersion, -1)
    @Assert(proof.capturedScene, 17u64)
    @Assert(proof.acceptedScene, 18u64)
    @Assert(proof.commandId, "undo")
}

private class CommandOriginWriteFixture <: CjguiComposableUiController {
    var writes: Int64 = 0
    var allowUnprovedPumpDispatch = false
    var action = ""
    var owner: Int64 = -1
    var incarnation: Int64 = -1

    public func uiSceneVersion(): Int64 { return 0 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(1, "command-origin-root", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE ||
            (event.commandProof.isNone() && !allowUnprovedPumpDispatch)) {
            return CjguiComposableUiDispatchResult(false)
        }
        writes += 1
        action = if (event.node.operationActionName.isEmpty()) { event.node.actionName } else {
            event.node.operationActionName
        }
        owner = event.node.operationResourceId
        incarnation = event.node.semanticIncarnation
        return CjguiComposableUiDispatchResult(true)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func commandOriginScene(version: Int64, operation: String, owner: Int64, incarnation: Int64,
    action!: String = "GENERATED_ACTION", label!: String = "Command"): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 200, 32)
    let button = cjguiComposableButton(41, "same-key-command", label, action, 3, CjguiComposableUiStyle(),
        operationActionName: operation, operationResourceId: owner)
    button.semanticIncarnation = incarnation
    return CjguiComposableUiScene(version, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(button, bounds, bounds)]))
}

private func windowShortcutSource(token: UInt64, scene: UInt64): CjguiInternalRendererCommandSource {
    return commandOriginSource(token: token, capturedScene: scene, targetNodeKind: UInt32(CJGUI_COMPOSABLE_UI_BUTTON),
        focusedNodeId: 0u64, focusedResourceId: -1, focusedNodeKind: 0u32, bindingEpoch: 0u64)
}

private func assertReboundCommandSourceRetires(operation: String, owner: Int64, incarnation: Int64): Unit {
    let fixture = CommandOriginWriteFixture()
    let window = CjguiComposableUiWindow(fixture)
    let shortcut = CjguiComposableUiShortcut("r")
    let command = CjguiComposableUiCommand("same-key-command", 41, shortcut)
    let tokenA = window.commandProbe().testAcceptCommandOriginScene(commandOriginScene(17, "APPLY_DRAFT", 101, 7), command)
    @Assert(tokenA > 0u64, true)
    let oldQueuedSource = windowShortcutSource(tokenA, 17u64)
    let tokenB = window.commandProbe().testAcceptCommandOriginScene(commandOriginScene(18, operation, owner, incarnation), command)
    @Assert(tokenB > 0u64, true)

    let oldApplied = window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), oldQueuedSource)
    @Assert(fixture.writes, 0)
    @Assert(oldApplied, false)
    @Assert(tokenB != tokenA, true)
    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), windowShortcutSource(tokenB, 18u64)), true)
    @Assert(fixture.writes, 1)
    @Assert(fixture.action, operation)
    @Assert(fixture.owner, owner)
    @Assert(fixture.incarnation, incarnation)
}

@Test
func commandOriginRetiresQueuedSourceWhenGeneratedActionChanges(): Unit {
    assertReboundCommandSourceRetires("CANCEL_DRAFT", 101, 7)
}

@Test
func commandOriginRetiresQueuedSourceWhenGeneratedOwnerChanges(): Unit {
    assertReboundCommandSourceRetires("APPLY_DRAFT", 102, 7)
}

@Test
func commandOriginRetiresQueuedSourceWhenSemanticIncarnationChanges(): Unit {
    assertReboundCommandSourceRetires("APPLY_DRAFT", 101, 8)
}

@Test
func commandOriginKeepsHandwrittenShortcutAcrossPureRedraw(): Unit {
    let fixture = CommandOriginWriteFixture()
    let window = CjguiComposableUiWindow(fixture)
    let shortcut = CjguiComposableUiShortcut("s")
    let command = CjguiComposableUiCommand("save", 41, shortcut)
    let token = window.commandProbe().testAcceptCommandOriginScene(commandOriginScene(17, "", -1, 0,
        action: "SAVE", label: "Save"), command)
    @Assert(token > 0u64, true)
    let beforeRedraw = windowShortcutSource(token, 17u64)
    @Assert(window.commandProbe().testAcceptCommandOriginScene(commandOriginScene(18, "", -1, 0,
        action: "SAVE", label: "Save document"), command), token)
    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), beforeRedraw), true)
    @Assert(fixture.writes, 1)
    @Assert(fixture.action, "SAVE")
}


@Test
func commandPumpEventRoutesAcceptedShortcutWithoutWindow(): Unit {
    let fixture = CommandOriginWriteFixture()
    fixture.allowUnprovedPumpDispatch = true
    let window = CjguiComposableUiWindow(fixture)
    let shortcut = CjguiComposableUiShortcut("s")
    let command = CjguiComposableUiCommand("save", 41, shortcut)
    let scene = commandOriginScene(17, "", -1, 0, action: "SAVE", label: "Save")
    @Assert(window.commandProbe().testAcceptCommandOriginScene(scene, command) > 0u64, true)
    let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 34u32,
        0u32, 0u32, 0u32, 41u64, 17u64, 3, UInt32(CJGUI_COMPOSABLE_UI_BUTTON),
        0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0,
        0u64, 0u64, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
    let outcome = window.commandProbe().testDispatchPumpCommandWithoutWindow(scene, shortcut.encoded(), event)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(outcome.dispatch.isSome(), true)
    @Assert(outcome.didApply, true)
    @Assert(outcome.requiresProjection, true)
    @Assert(fixture.writes, 1)
    @Assert(fixture.action, "SAVE")
}

@Test
func programmaticCommandsDispatchOnlyTheirAcceptedTargetWithoutWindow(): Unit {
    let fixture = CommandOriginWriteFixture()
    fixture.allowUnprovedPumpDispatch = true
    let window = CjguiComposableUiWindow(fixture)
    let shortcut = CjguiComposableUiShortcut("s")
    let command = CjguiComposableUiCommand("save", 41, shortcut)
    let scene = commandOriginScene(17, "", -1, 0, action: "SAVE", label: "Save")
    @Assert(window.commandProbe().testAcceptCommandOriginScene(scene, command) > 0u64, true)
    @Assert(window.invokeCommand(command.id), false)
    @Assert(window.invokeShortcut(shortcut.encoded()), false)
    @Assert(window.commandProbe().testDispatchAcceptedCommandWithoutWindow("undeclared", true).isNone(), true)
    @Assert(fixture.writes, 0)
    @Assert(window.commandProbe().testDispatchAcceptedCommandWithoutWindow(command.id, true).getOrThrow().didApply, true)
    @Assert(window.commandProbe().testDispatchAcceptedCommandWithoutWindow(shortcut.encoded(), false).getOrThrow().didApply, true)
    @Assert(fixture.writes, 2)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}
