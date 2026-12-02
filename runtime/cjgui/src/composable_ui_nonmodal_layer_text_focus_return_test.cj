package cjgui

import std.time.*

// A non-modal menu anchored at a button takes the keyboard focus of its first
// item while it is open, so the text field that had focus is displaced. When the
// menu closes the keyboard returns to that field: the person never left it.
// The first three tests build the scene the way the asset library does (the
// anchor button carries a scoped identity, the menu is an anchored layer owned
// by its semantic id): that is the shape in which the return is decided after
// the scene is accepted. The last three keep behaviour that must not change.
private let menuReturnScope = CjguiComposableUiIdentityScope("menu-return")

private class AssetLikeMenuReturnOwner <: CjguiComposableUiController {
    let viewport = CjguiComposableUiScrollViewport()
    var revision: Int64 = 1
    var menuOpen: Bool = false
    var notesPresent: Bool = true
    public func uiSceneVersion(): Int64 { return revision }
    public func buildUi(): CjguiComposableUiNode {
        let content = cjguiComposableVertical(9901, "menu-return-content", CjguiComposableUiStyle())
        if (notesPresent) {
            // The text input builder has no identity parameter; a scoped field is
            // declared the way the framework's own scoped-return fixture does it.
            content.add(CjguiComposableUiNode(9902, "menu-return-notes", CJGUI_COMPOSABLE_UI_TEXT_INPUT, "备注", "handoffx",
                "EDIT_TEXT", 0, CjguiComposableUiStyle(fixedHeight: 30), identity: Some(menuReturnScope.local("notes"))))
        }
        content.add(CjguiComposableUiNode(9903, "menu-return-title", CJGUI_COMPOSABLE_UI_TEXT_INPUT, "标题", "title",
            "EDIT_TEXT", 0, CjguiComposableUiStyle(fixedHeight: 30), identity: Some(menuReturnScope.local("title"))))
        content.add(cjguiComposableButton(9904, "menu-return-more", "更多", "MORE", 1,
            CjguiComposableUiStyle(fixedHeight: 30), identity: Some(menuReturnScope.local("open-menu"))))
        let scroll = cjguiComposableScrollArea(9900, "menu-return-scroll", viewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroll.add(content)
        let host = cjguiComposableLayerHost(9909, "menu-return-host", CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(scroll)
        if (menuOpen) {
            let menu = cjguiComposableAnchoredLayer(9910, "menu-return-layer", "menu-return-layer-id", "menu",
                "menu-return-more", 9904, CjguiComposableUiStyle(fixedWidth: 160))
            menu.add(cjguiComposableButton(9911, "menu-return-first", "切换图标", "SWITCH_ICON", -1,
                CjguiComposableUiStyle(fixedHeight: 26), identity: Some(menuReturnScope.local("menu-toggle-beacon"))))
            menu.add(cjguiComposableButton(9912, "menu-return-close", "关闭菜单", "CLOSE_MENU", -1,
                CjguiComposableUiStyle(fixedHeight: 26)))
            host.add(menu)
        }
        return host
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private class NonModalMenuReturnOwner <: CjguiComposableUiController {
    let viewport = CjguiComposableUiScrollViewport()
    var revision: Int64 = 1
    var menuOpen: Bool = false
    var notesPresent: Bool = true
    var menuAnchoredAtNotes: Bool = false
    // The asset library's "视图预设" menu leads with a text field (视图名称):
    // opening it moves focus into that field, not into a button.
    var menuLeadsWithTextField: Bool = false
    public func uiSceneVersion(): Int64 { return revision }
    public func buildUi(): CjguiComposableUiNode {
        let content = cjguiComposableVertical(9901, "menu-return-content", CjguiComposableUiStyle())
        if (notesPresent) {
            content.add(cjguiComposableTextInput(9902, "menu-return-notes", "备注", "handoffx", 0,
                CjguiComposableUiStyle(fixedHeight: 30)))
        }
        content.add(cjguiComposableTextInput(9903, "menu-return-title", "标题", "title", 0,
            CjguiComposableUiStyle(fixedHeight: 30)))
        content.add(cjguiComposableButton(9904, "menu-return-more", "更多", "MORE", 1,
            CjguiComposableUiStyle(fixedHeight: 30)))
        let scroll = cjguiComposableScrollArea(9900, "menu-return-scroll", viewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroll.add(content)
        let host = cjguiComposableLayerHost(9909, "menu-return-host", CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(scroll)
        if (menuOpen) {
            let anchor = if (menuAnchoredAtNotes) { 9902 } else { 9904 }
            let anchorSemanticId = if (menuAnchoredAtNotes) { "menu-return-notes" } else { "menu-return-more" }
            let initialFocus: Int64 = if (menuLeadsWithTextField) { -1 } else { 9911 }
            let menu = CjguiComposableUiNode(9910, "menu-return-layer", CJGUI_COMPOSABLE_UI_VERTICAL, "", "", "", -1,
                CjguiComposableUiStyle(fixedWidth: 160), layerId: "menu-return-layer-id", layerKind: "menu",
                layerOwnerSemanticId: anchorSemanticId, layerAnchorNodeId: anchor, layerInitialFocusNodeId: initialFocus)
            if (menuLeadsWithTextField) {
                menu.add(cjguiComposableTextInput(9913, "menu-return-layer-text", "视图名称", "", 0,
                    CjguiComposableUiStyle(fixedHeight: 26)))
            }
            menu.add(cjguiComposableButton(9911, "menu-return-first", "切换图标", "SWITCH_ICON", -1,
                CjguiComposableUiStyle(fixedHeight: 26)))
            menu.add(cjguiComposableButton(9912, "menu-return-close", "关闭菜单", "CLOSE_MENU", -1,
                CjguiComposableUiStyle(fixedHeight: 26)))
            host.add(menu)
        }
        return host
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func menuReturnTurn(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget): Unit {
    @Assert(budget.begin(), true)
    try {
        let _ = window.refreshIfNeeded()
        let _ = window.pump(0u32)
        let _ = budget.finishScheduling()
    } finally { budget.end() }
}

private func menuReturnBlocked(window: CjguiComposableUiWindow): Bool {
    let progress = window.windowProgress()
    return !window.isOpen() || progress.pendingRefreshReason == "refresh_modal_return_prepare_refused"
}

/** Turn until a scene newer than `after` is accepted. */
private func menuReturnAwaitScene(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    after: Int64): Int64 {
    let deadline = MonoTime.now() + 5 * Duration.second
    var turns: Int64 = 0
    // Resource preparation occasionally needs more owner turns than a scene
    // commit (measured: 240 turns can end while pending=refresh_preparing_resources
    // on a busy machine). The wall-clock deadline still bounds the wait.
    while (!menuReturnBlocked(window) && window.windowProgress().acceptedSceneVersion <= after &&
        turns < 4000 && MonoTime.now() < deadline) {
        menuReturnTurn(window, budget)
        turns += 1
    }
    return window.windowProgress().acceptedSceneVersion
}

/** Turn until the accepted scene reports `semanticId` as the focused control. */
private func menuReturnAwaitFocus(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    semanticId: String): String {
    let deadline = MonoTime.now() + 5 * Duration.second
    var turns: Int64 = 0
    while (!menuReturnBlocked(window) && window.windowProgress().focusedControlId != semanticId &&
        turns < 4000 && MonoTime.now() < deadline) {
        menuReturnTurn(window, budget)
        turns += 1
    }
    return window.windowProgress().focusedControlId
}

private func menuReturnShowMenu(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    owner: NonModalMenuReturnOwner): Unit {
    let previous = window.windowProgress().acceptedSceneVersion
    owner.menuOpen = true
    owner.revision += 1
    window.requestRefresh()
    @Assert(menuReturnAwaitScene(window, budget, previous) > previous, true)
    @Assert(window.hasAcceptedLayer("menu-return-layer-id"), true)
}

private func menuReturnCloseMenu(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    owner: NonModalMenuReturnOwner): Unit {
    let previous = window.windowProgress().acceptedSceneVersion
    owner.menuOpen = false
    owner.revision += 1
    window.requestRefresh()
    let accepted = menuReturnAwaitScene(window, budget, previous)
    println("MENU_RETURN_CLOSED scene=${accepted} focus=${window.windowProgress().focusedControlId} " +
        "pending=${window.windowProgress().pendingRefreshReason} failure=${window.windowProgress().lastNativeFailure}")
    @Assert(accepted > previous, true)
    @Assert(window.hasAcceptedLayer("menu-return-layer-id"), false)
}

private func menuReturnStart(owner: NonModalMenuReturnOwner, budget: CjguiOwnerTurnBudget): CjguiComposableUiWindow {
    let window = CjguiComposableUiWindow(owner,
        configuration: CjguiMacosApplicationWindowConfiguration("menu return", 480u32, 320u32))
    window.useOwnerTurnBudget(budget)
    @Assert(window.start(), true)
    let started = menuReturnAwaitScene(window, budget, 0)
    if (started < 1) {
        let progress = window.windowProgress()
        println("MENU_RETURN_START_FAIL open=${window.isOpen()} scene=${progress.acceptedSceneVersion} " +
            "pending=${progress.pendingRefreshReason} failure=${progress.lastNativeFailure}")
    }
    @Assert(started >= 1, true)
    return window
}

@When[os == "macOS"]
@Test
func nonModalMenuCloseKeepsItsAnchorWhenTheTextFieldLeftTheScene(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = NonModalMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = menuReturnStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedNodeById(9902), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            menuReturnShowMenu(opened, budget, owner)
            let previous = opened.windowProgress().acceptedSceneVersion
            owner.notesPresent = false
            owner.revision += 1
            opened.requestRefresh()
            @Assert(menuReturnAwaitScene(opened, budget, previous) > previous, true)
            menuReturnCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-more")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

@When[os == "macOS"]
@Test
func nonModalMenuCloseReturnsToItsOwnTextAnchorAsBefore(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = NonModalMenuReturnOwner()
        owner.menuAnchoredAtNotes = true
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = menuReturnStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedNodeById(9902), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            menuReturnShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            menuReturnCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-notes")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

@When[os == "macOS"]
@Test
func nonModalMenuCloseKeepsItsAnchorWhenNoTextFieldHadFocus(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = NonModalMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = menuReturnStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedNodeById(9904), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-more"), "menu-return-more")
            menuReturnShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            menuReturnCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-more")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

private func assetLikeShowMenu(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    owner: AssetLikeMenuReturnOwner): Unit {
    let previous = window.windowProgress().acceptedSceneVersion
    owner.menuOpen = true
    owner.revision += 1
    window.requestRefresh()
    @Assert(menuReturnAwaitScene(window, budget, previous) > previous, true)
    @Assert(window.hasAcceptedLayer("menu-return-layer-id"), true)
}

private func assetLikeCloseMenu(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    owner: AssetLikeMenuReturnOwner): Unit {
    let previous = window.windowProgress().acceptedSceneVersion
    owner.menuOpen = false
    owner.revision += 1
    window.requestRefresh()
    let accepted = menuReturnAwaitScene(window, budget, previous)
    println("ASSET_LIKE_MENU_RETURN_CLOSED scene=${accepted} focus=${window.windowProgress().focusedControlId} " +
        "pending=${window.windowProgress().pendingRefreshReason}")
    @Assert(accepted > previous, true)
    @Assert(window.hasAcceptedLayer("menu-return-layer-id"), false)
}

private func assetLikeStart(owner: AssetLikeMenuReturnOwner, budget: CjguiOwnerTurnBudget): CjguiComposableUiWindow {
    let window = CjguiComposableUiWindow(owner,
        configuration: CjguiMacosApplicationWindowConfiguration("asset-like menu return", 480u32, 320u32))
    window.useOwnerTurnBudget(budget)
    @Assert(window.start(), true)
    @Assert(menuReturnAwaitScene(window, budget, 0) >= 1, true)
    return window
}

@When[os == "macOS"]
@Test
func assetLikeMenuCloseReturnsKeyboardToTheDisplacedTextField(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = AssetLikeMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = assetLikeStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedSemanticNode("menu-return-notes"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            assetLikeShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            assetLikeCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-notes")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

@When[os == "macOS"]
@Test
func assetLikeMenuCloseReturnsToTheFieldThatHadFocusWhenItOpened(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = AssetLikeMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = assetLikeStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedSemanticNode("menu-return-notes"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            @Assert(opened.focusAcceptedSemanticNode("menu-return-title"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-title"), "menu-return-title")
            assetLikeShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            assetLikeCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-title")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

@When[os == "macOS"]
@Test
func assetLikeMenuCloseReturnsToTheFieldFocusedWhileItWasOpen(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = AssetLikeMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = assetLikeStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedSemanticNode("menu-return-notes"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            assetLikeShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            @Assert(opened.focusAcceptedSemanticNode("menu-return-title"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-title"), "menu-return-title")
            @Assert(opened.hasAcceptedLayer("menu-return-layer-id"), true)
            assetLikeCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-title")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

// The asset library's "视图预设" menu is anchored at a plain numbered button:
// that shape reaches the candidate's pre-scene focus preparation, so the return
// must be decided there and not only after the scene is accepted.
@When[os == "macOS"]
@Test
func plainAnchorNonModalMenuCloseReturnsToTheDisplacedTextField(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = NonModalMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = menuReturnStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedNodeById(9902), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            menuReturnShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-first"), "menu-return-first")
            menuReturnCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-notes")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

// A dialog may own a menu anchored at one of its plain numbered buttons. Closing
// that menu keeps the keyboard inside the dialog (its own field), never on the
// page behind the dialog.
private class DialogMenuReturnOwner <: CjguiComposableUiController {
    let viewport = CjguiComposableUiScrollViewport()
    var revision: Int64 = 1
    var dialogOpen: Bool = false
    var dialogMenuOpen: Bool = false
    public func uiSceneVersion(): Int64 { return revision }
    public func buildUi(): CjguiComposableUiNode {
        let content = cjguiComposableVertical(9801, "dialog-return-content", CjguiComposableUiStyle())
        content.add(cjguiComposableTextInput(9802, "dialog-return-page-notes", "页备注", "page", 0,
            CjguiComposableUiStyle(fixedHeight: 30)))
        content.add(cjguiComposableButton(9803, "dialog-return-open", "编辑", "OPEN_DIALOG", 1,
            CjguiComposableUiStyle(fixedHeight: 30)))
        let scroll = cjguiComposableScrollArea(9800, "dialog-return-scroll", viewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroll.add(content)
        let host = cjguiComposableLayerHost(9809, "dialog-return-host", CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(scroll)
        if (dialogOpen) {
            let dialog = cjguiComposableDialogLayer(9810, "dialog-return-layer", "dialog-return-layer-id",
                "dialog-return-open", 9803, CjguiComposableUiStyle(fixedWidth: 300, fixedHeight: 200),
                initialFocusNodeId: 9811)
            dialog.add(cjguiComposableTextInput(9811, "dialog-return-notes", "备注", "dialog", 0,
                CjguiComposableUiStyle(fixedHeight: 30)))
            dialog.add(cjguiComposableTextInput(9812, "dialog-return-title", "标题", "title", 0,
                CjguiComposableUiStyle(fixedHeight: 30)))
            dialog.add(cjguiComposableButton(9813, "dialog-return-more", "更多", "DIALOG_MORE", -1,
                CjguiComposableUiStyle(fixedHeight: 26)))
            if (dialogMenuOpen) {
                let menu = cjguiComposableAnchoredLayer(9814, "dialog-return-menu", "dialog-return-menu-id", "menu",
                    "dialog-return-more", 9813, CjguiComposableUiStyle(fixedWidth: 160))
                menu.add(cjguiComposableButton(9815, "dialog-return-menu-first", "切换图标", "SWITCH_ICON", -1,
                    CjguiComposableUiStyle(fixedHeight: 26)))
                dialog.add(menu)
            }
            host.add(dialog)
        }
        return host
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func dialogMenuRefresh(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    owner: DialogMenuReturnOwner): Int64 {
    let previous = window.windowProgress().acceptedSceneVersion
    owner.revision += 1
    window.requestRefresh()
    return menuReturnAwaitScene(window, budget, previous)
}

@When[os == "macOS"]
@Test
func menuInsideDialogCloseReturnsToTheDialogOwnField(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = DialogMenuReturnOwner()
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = CjguiComposableUiWindow(owner,
                configuration: CjguiMacosApplicationWindowConfiguration("dialog menu return", 480u32, 320u32))
            window = Some(opened)
            opened.useOwnerTurnBudget(budget)
            @Assert(opened.start(), true)
            @Assert(menuReturnAwaitScene(opened, budget, 0) >= 1, true)
            // Open the dialog: its declared initial focus is its own field.
            owner.dialogOpen = true
            @Assert(dialogMenuRefresh(opened, budget, owner) > 0, true)
            @Assert(opened.hasAcceptedLayer("dialog-return-layer-id"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "dialog-return-notes"), "dialog-return-notes")
            // Open the menu owned by the dialog's plain numbered button.
            owner.dialogMenuOpen = true
            @Assert(dialogMenuRefresh(opened, budget, owner) > 0, true)
            @Assert(opened.hasAcceptedLayer("dialog-return-menu-id"), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "dialog-return-menu-first"), "dialog-return-menu-first")
            // Close it: focus stays in the dialog, on the field that had it.
            owner.dialogMenuOpen = false
            let accepted = dialogMenuRefresh(opened, budget, owner)
            println("DIALOG_MENU_RETURN_CLOSED scene=${accepted} focus=${opened.windowProgress().focusedControlId} " +
                "pending=${opened.windowProgress().pendingRefreshReason}")
            @Assert(accepted > 0, true)
            @Assert(opened.hasAcceptedLayer("dialog-return-menu-id"), false)
            @Assert(opened.hasAcceptedLayer("dialog-return-layer-id"), true)
            @Assert(opened.windowProgress().focusedControlId, "dialog-return-notes")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}

// The reported asset-library shape: a non-modal menu whose first focusable is
// its OWN text field. Opening the menu moves the page bookmark into the menu, so
// closing it must still return to the editor the menu displaced.
@When[os == "macOS"]
@Test
func nonModalMenuThatFocusesItsOwnTextFieldReturnsToThePageEditor(): Unit {
    cjguiMacosOwnerTestOrDirect({ =>
        let owner = NonModalMenuReturnOwner()
        owner.menuLeadsWithTextField = true
        let budget = CjguiOwnerTurnBudget()
        var window: ?CjguiComposableUiWindow = None
        try {
            let opened = menuReturnStart(owner, budget)
            window = Some(opened)
            @Assert(opened.focusAcceptedNodeById(9902), true)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-notes"), "menu-return-notes")
            menuReturnShowMenu(opened, budget, owner)
            @Assert(menuReturnAwaitFocus(opened, budget, "menu-return-layer-text"), "menu-return-layer-text")
            menuReturnCloseMenu(opened, budget, owner)
            @Assert(opened.windowProgress().focusedControlId, "menu-return-notes")
        } finally { budget.end(); if (let Some(value) <- window) { value.close() } }
    })
}
