package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private let TEXT_BINDING_COMMAND_NODE: Int64 = 9402
private let TEXT_BINDING_FIELD_NODE: Int64 = 9401
private let TEXT_BINDING_BODY = "same body"

private class TextBindingCommandController <: CjguiComposableUiController {
    var window: ?CjguiComposableUiWindow = None
    var replacementAccepted = false
    var activationCount: Int64 = 0

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9400, "text-binding-root", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE || event.commandProof.isNone()) {
            return CjguiComposableUiDispatchResult(false)
        }
        activationCount += 1
        let session = match (window.getOrThrow().textSession()) {
            case Some(value) => value
            case None => return CjguiComposableUiDispatchResult(false)
        }
        let edit = session.replaceRange16(0, 0, "B")
        replacementAccepted = edit.accepted
        return CjguiComposableUiDispatchResult(edit.accepted)
    }
    public func rejectUiEvent(kind: Int64, node: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func textBindingCommandScene(version: Int64): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let field = cjguiComposableTextInput(TEXT_BINDING_FIELD_NODE, "same-text-field", "Document",
        TEXT_BINDING_BODY, TEXT_BINDING_FIELD_NODE,
        CjguiComposableUiStyle(fixedWidth: 180, fixedHeight: 30), fieldId: "document",
        operationActionName: "REPLACE_DOCUMENT", operationResourceId: TEXT_BINDING_FIELD_NODE)
    let button = cjguiComposableButton(TEXT_BINDING_COMMAND_NODE, "replace-document-command", "Replace",
        "REPLACE_DOCUMENT", TEXT_BINDING_COMMAND_NODE,
        CjguiComposableUiStyle(fixedWidth: 80, fixedHeight: 30),
        operationActionName: "REPLACE_DOCUMENT", operationResourceId: TEXT_BINDING_FIELD_NODE)
    return CjguiComposableUiScene(version, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, CjguiComposableUiRect(0, 0, 180, 30), bounds),
            CjguiComposableUiLayoutNode(button, CjguiComposableUiRect(0, 40, 80, 30), bounds)
        ]))
}

private func textBindingCommandSource(token: UInt64, scene: UInt64, bindingEpoch: UInt64): CjguiInternalRendererCommandSource {
    var source = CjguiInternalRendererCommandSource()
    source.originSerial = 35u64
    source.sessionGeneration = 6u64
    source.capturedScene = scene
    source.declarationToken = token
    source.targetNodeId = UInt64(TEXT_BINDING_COMMAND_NODE)
    source.targetResourceId = TEXT_BINDING_COMMAND_NODE
    source.targetNodeKind = UInt32(CJGUI_COMPOSABLE_UI_BUTTON)
    source.isValid = 1u32
    source.focusedNodeId = 0u64
    source.focusedResourceId = -1
    source.focusedNodeKind = 0u32
    source.originEventKind = 34u32
    source.bindingEpoch = bindingEpoch
    source.ownerVersion = -1
    return source
}

@Test
func windowTextBindingRetiresQueuedCommandWithoutOpeningWindow(): Unit {
    let controller = TextBindingCommandController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let ownerA = FakeTextOwner(TEXT_BINDING_BODY)
    let ownerB = FakeTextOwner(TEXT_BINDING_BODY)
    let scene = textBindingCommandScene(17)
    let shortcut = CjguiComposableUiShortcut("r")
    let command = CjguiComposableUiCommand("replace-document", TEXT_BINDING_COMMAND_NODE, shortcut)

    let sessionA = window.bindRangeTextSession(TEXT_BINDING_FIELD_NODE, "same-text-field",
        ownerA, ownerA, TEXT_BINDING_FIELD_NODE, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    let tokenA = window.commandProbe().testAcceptCommandOriginScene(scene, command)
    @Assert(tokenA > 0u64, true)
    let ticketA = window.freezeAcceptedSelection(TEXT_BINDING_FIELD_NODE).getOrThrow()
    @Assert(ticketA.bindingEpoch != 0u64, true)
    let oldSource = textBindingCommandSource(tokenA, UInt64(scene.version), ticketA.bindingEpoch)

    let sessionB = window.bindRangeTextSession(TEXT_BINDING_FIELD_NODE, "same-text-field",
        ownerB, ownerB, TEXT_BINDING_FIELD_NODE, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(sessionA.isBound(), false)
    @Assert(refEq(window.textSession().getOrThrow(), sessionB), true)
    @Assert(sessionB.mirrorText(), ownerB.text())
    let ticketB = window.freezeAcceptedSelection(TEXT_BINDING_FIELD_NODE).getOrThrow()
    @Assert(ticketB.bindingEpoch != ticketA.bindingEpoch, true)
    @Assert(ownerA.text(), ownerB.text())

    // The old origin is rejected against the live B session even while the
    // accepted command declaration still carries A's identity.
    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), oldSource), false)
    @Assert(ownerA.writeCalls, 0)
    @Assert(ownerB.writeCalls, 0)

    // Republish the same scene and command; the command's binding identity now
    // names B, while scene version, target IDs, semantics and body are unchanged.
    let tokenB = window.commandProbe().testAcceptCommandOriginScene(scene, command)
    @Assert(tokenB > 0u64, true)
    @Assert(tokenB != tokenA, true)
    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), oldSource), false)
    let staleBinding = textBindingCommandSource(tokenB, UInt64(scene.version), ticketA.bindingEpoch)
    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(), staleBinding), false)
    @Assert(controller.activationCount, 0)
    @Assert(ownerA.writeCalls, 0)
    @Assert(ownerB.writeCalls, 0)

    @Assert(window.commandProbe().testApplyConsumedCommandSource(shortcut.encoded(),
        textBindingCommandSource(tokenB, UInt64(scene.version), ticketB.bindingEpoch)), true)
    @Assert(controller.activationCount, 1)
    @Assert(controller.replacementAccepted, true)
    @Assert(ownerA.writeCalls, 0)
    @Assert(ownerB.writeCalls, 1)
    @Assert(ownerA.text(), TEXT_BINDING_BODY)
    @Assert(ownerB.text(), "B${TEXT_BINDING_BODY}")
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    controller.window = None
}

@When[os == "macOS"]
@Test
func ownedRangeDispatchReadsLiveNativeDeliveryModeWithoutWindow(): Unit {
    let owner = FakeTextOwner("ab")
    let binding = CjguiWindowTextBinding()
    let lifetime = CjguiWindowNativeLifetime()
    let controller = TextBindingCommandController()
    let composition = CjguiWindowComposition()
    let counters = CjguiWindowTextSessionCounters()
    let recovery = CjguiWindowProxyRecovery()
    let modalReturns = CjguiWindowModalReturn()
    let layerFocus = CjguiWindowLayerFocus()
    let scenes = CjguiWindowScenePublication()
    let focus = CjguiWindowFocusState()
    let nodeId: Int64 = 9155
    let resource: Int64 = 9156
    let kind = CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT
    binding.advanceNativeEpoch()
    let _ = binding.bindSource(lifetime, CjguiWindowNativeOutcome(), nodeId, "range-mode",
        owner, owner, resource, kind, 64, false, 0)
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let node = cjguiComposableMultilineTextInput(nodeId, "range-mode", "", "ab", resource, CjguiComposableUiStyle())
    let continuation = CjguiComposableUiLayoutNode(node, bounds, bounds)
    let edit = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 51u32, 0u32, 1u32, 1u32,
        UInt64(nodeId), 2u64, resource, UInt32(kind), 0, 0, 0.0, 0.0, 0.0, 0.0, false, 0,
        0u32, -1, 0, -1, 0, 0u64, binding.nativeEpoch, 0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)

    let legacy = binding.routeRangeEdit(edit, continuation, "X", composition, controller, counters,
        recovery, modalReturns, layerFocus, lifetime, scenes, focus).getOrThrow()
    @Assert(legacy.didApply, true)
    @Assert(owner.text(), "aXb")
    @Assert(owner.writeCalls, 1)

    binding.recordRangeDeltaDeliveryEnabled(true)
    let uncaptured = binding.routeRangeEdit(edit, continuation, "Y", composition, controller, counters,
        recovery, modalReturns, layerFocus, lifetime, scenes, focus).getOrThrow()
    @Assert(uncaptured.didApply, false)
    @Assert(owner.text(), "aXb")
    @Assert(owner.writeCalls, 1)
    @Assert(lifetime.sessionToken, CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}
