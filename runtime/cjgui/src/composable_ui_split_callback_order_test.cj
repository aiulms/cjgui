package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private let SPLIT_CALLBACK_INPUT: Int64 = 9871
private let SPLIT_CALLBACK_VALUE = "binding order"

private class SplitCallbackOrderController <: CjguiComposableUiController &
    CjguiComposableUiContextMenuRequestHandler & CjguiComposableUiPlatformThemeConsumer &
    CjguiComposableUiSceneRefreshParticipant {
    var window: ?CjguiComposableUiWindow = None
    var bindDuringSupersession = false
    var lastRequest: ?CjguiComposableUiContextMenuRequest = None
    var superseded = 0
    var staleMenuEndCount = 0
    var staleMenuEndId: Int64 = -1
    var commandDispatches = 0

    var rollbacks = 0
    var reofferDuringRollback = false
    var reofferDelivered: ?Bool = None
    var themeOffers = 0
    var appliedScheme = ""

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(9870, "split-callback-order", CjguiComposableUiStyle())
        root.add(cjguiComposableTextInput(SPLIT_CALLBACK_INPUT, "split-callback-input", "Document",
            SPLIT_CALLBACK_VALUE, SPLIT_CALLBACK_INPUT, CjguiComposableUiStyle(fixedWidth: 200, fixedHeight: 32)))
        return root
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == 27) { commandDispatches += 1 }
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func requestContextMenu(request: CjguiComposableUiContextMenuRequest): Bool {
        lastRequest = Some(request)
        return true
    }
    public func contextMenuRequestEnded(requestId: Int64, reason: String): Unit {
        if (reason == "target_or_selection_changed") {
            staleMenuEndCount += 1
            staleMenuEndId = requestId
        }
        if (reason != "superseded") { return }
        superseded += 1
        if (bindDuringSupersession) {
            let owner = FakeTextOwner(SPLIT_CALLBACK_VALUE)
            let _ = window.getOrThrow().bindRangeTextSession(SPLIT_CALLBACK_INPUT, "split-callback-input",
                owner, owner, SPLIT_CALLBACK_INPUT, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
        }
    }
    public func applyPlatformColorScheme(scheme: CjguiComposableUiColorScheme): Bool {
        themeOffers += 1
        appliedScheme = CjguiComposableUiPlatformStateCodec.colorSchemeToken(scheme)
        return true
    }
    public func beginSceneRefresh(): Bool { return true }
    public func prepareSceneRefresh(): Bool { return true }
    public func commitSceneRefresh(): Unit {}
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> { return ArrayList() }
    public func rollbackSceneRefresh(): Unit {
        rollbacks += 1
        if (reofferDuringRollback) {
            reofferDuringRollback = false
            reofferDelivered = Some(window.getOrThrow().offerPlatformColorScheme(CjguiComposableUiColorScheme.Light))
        }
    }
}

@Test
func splitContextMenuSupersessionAfterRebindWithoutWindow(): Unit {
    let owner = SplitCallbackOrderController()
    let window = CjguiComposableUiWindow(owner,
        configuration: CjguiMacosApplicationWindowConfiguration("Context menu callback test", 420u32, 260u32))
    owner.window = Some(window)
    let bounds = CjguiComposableUiRect(0, 0, 420, 260)
    let field = cjguiComposableTextInput(SPLIT_CALLBACK_INPUT, "split-callback-input", "Document",
        SPLIT_CALLBACK_VALUE, SPLIT_CALLBACK_INPUT, CjguiComposableUiStyle())
    let scene = CjguiComposableUiScene(1, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(field, bounds, bounds)]))
    let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST, 0u32, 0u32, 0u32,
        UInt64(SPLIT_CALLBACK_INPUT), 1u64, SPLIT_CALLBACK_INPUT, UInt32(CJGUI_COMPOSABLE_UI_TEXT_INPUT),
        1, 1, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, 0, 0, 0u64, 0u64, 0u64,
        0u64, 0u64, 0u64, -1, 0u64, 0u64)
    try {
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let first = owner.lastRequest.getOrThrow()
        @Assert(first.selectionTicket.isNone(), true)
        owner.bindDuringSupersession = true
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let replacement = owner.lastRequest.getOrThrow()
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        @Assert(owner.superseded, 1)
        @Assert(window.textSession().isSome(), true)
        @Assert(replacement.requestId, first.requestId + 1)
        println("CJGUI_CALLBACK_PROBE superseded=${owner.superseded} bound=true " +
            "first_binding=${first.bindingEpoch} replacement_binding=${replacement.bindingEpoch} " +
            "replacement_ticket=${replacement.selectionTicket.isSome()}")
        @Assert(replacement.bindingEpoch, first.bindingEpoch + 1u64)
        @Assert(replacement.selectionTicket.isSome(), true)
    } finally {
        owner.window = None
    }
}

@Test
func splitColorSchemeReofferDuringRollbackWithoutWindow(): Unit {
    let owner = SplitCallbackOrderController()
    let window = CjguiComposableUiWindow(owner,
        configuration: CjguiMacosApplicationWindowConfiguration("Color callback test", 420u32, 260u32))
    owner.window = Some(window)
    try {
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        @Assert(window.offerPlatformColorScheme(CjguiComposableUiColorScheme.Light), true)
        let session = CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN
        let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 420u32, 260u32, 0u64, 0u64)
        let candidate = CjguiComposableUiStaticLayoutPreparation(Some(owner), owner.buildUi(),
            0, 1, 0, viewport, 1, "", 0u32, ArrayList<CjguiComposableUiCommand>(),
            0, session, 0u64, (-1, -1, -1), None, ArrayList<CjguiStaticLayoutViewportBasis>(),
            CjguiPreparedStaticTextMeasurer(CjguiInternalRendererTextMeasurer(session), CjguiOwnerTurnBudget()))
        @Assert(window.projectionProbe().testRetainStaticLayoutWithoutWindow(candidate), true)
        let before = owner.rollbacks
        owner.reofferDuringRollback = true
        @Assert(window.offerPlatformColorScheme(CjguiComposableUiColorScheme.Dark), true)
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
        @Assert(owner.rollbacks, before + 1)
        let delivered = owner.reofferDelivered.getOrThrow()
        println("CJGUI_CALLBACK_PROBE rollbacks=${owner.rollbacks - before} " +
            "reoffer_delivered=${delivered} offers=${owner.themeOffers} applied=${owner.appliedScheme}")
        @Assert(delivered, false)
        @Assert(owner.themeOffers, 2)
        @Assert(owner.appliedScheme, "dark")
    } finally {
        owner.window = None
    }
}

@Test
func contextMenuInvocationReconcilesAwayReboundRequestWithoutWindow(): Unit {
    let controller = SplitCallbackOrderController()
    let window = CjguiComposableUiWindow(controller)
    let bounds = CjguiComposableUiRect(0, 0, 420, 260)
    let field = cjguiComposableTextInput(SPLIT_CALLBACK_INPUT, "split-callback-input", "Document",
        SPLIT_CALLBACK_VALUE, SPLIT_CALLBACK_INPUT, CjguiComposableUiStyle())
    let scene = CjguiComposableUiScene(1, bounds,
        ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(field, bounds, bounds)]))
    let event = InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST, 0u32, 0u32, 0u32,
        UInt64(SPLIT_CALLBACK_INPUT), 1u64, SPLIT_CALLBACK_INPUT, UInt32(CJGUI_COMPOSABLE_UI_TEXT_INPUT),
        1, 1, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, 0, 0, 0u64, 0u64, 0u64,
        0u64, 0u64, 0u64, -1, 0u64, 0u64)
    @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
    let before = controller.lastRequest.getOrThrow()
    @Assert(before.selectionTicket.isNone(), true)
    let owner = FakeTextOwner(SPLIT_CALLBACK_VALUE)
    let rebound = window.bindRangeTextSession(SPLIT_CALLBACK_INPUT, "split-callback-input",
        owner, owner, SPLIT_CALLBACK_INPUT, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(rebound.isBound(), true)

    @Assert(window.invokeContextMenuCommand(before.requestId, "edit"), false)
    @Assert(controller.staleMenuEndCount, 1)
    @Assert(controller.staleMenuEndId, before.requestId)
    @Assert(window.invokeContextMenuCommand(before.requestId, "edit"), false)
    @Assert(controller.staleMenuEndCount, 1)
    @Assert(controller.commandDispatches, 0)
    @Assert(owner.writeCalls, 0)

    @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
    let after = controller.lastRequest.getOrThrow()
    @Assert(after.requestId > before.requestId, true)
    @Assert(after.bindingEpoch, before.bindingEpoch + 1u64)
    @Assert(after.selectionTicket.isSome(), true)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}
