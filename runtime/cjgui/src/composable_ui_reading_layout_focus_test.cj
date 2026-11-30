// bb552038（Pharos Mark 工单）："已接受的章节偏移是 1,053 点，随后恢复旧光标的
// 自动显露又请求 56 点。屏外反选和单插入点缩放也各自出现旧光标写回 210 点。"
//
// 应用在完成一次"阅读用"滚动后调用 `preserveFocusDuringReadingLayout`，要求下一
// 次被接受的布局——包括一次只改字号的重新排版——保持视口偏移、文档选区与焦点
// 不变，不再把视口自动写回屏外的旧光标。本测试用一条真实窗口链路固定该契约：
// 先把视口滚到第 20 行附近（光标行第 1 行留在屏外），声明窄阅读选项后提交一次
// 只改字号的重新排版，断言视口偏移、reading 行可见性与会话选区全部保持；随后
// 在同一条链路里不声明选项再提交一次更大的字号重排作对照，断言视口这次确实被
// 自动显露改写、朝旧光标回滚——证明该场景真的踩中自动显露条件，规则被删时
// 本测试不会假通过。
package cjgui

import std.time.*

// ---- 布局常量（判对依据；行高只由字号决定，可从声明直接推出）----
// 每行显式 `minHeight = fontSize * 2`：压住 AppKit 单行自然高（约 1.2×字号），
// 行高即与测量无关地等于该常量；行间无 gap、无 padding、无边框。
// 40 行 × (14pt→28, 15pt→30, 26pt→52)。
private let READING_ROW_COUNT: Int64 = 40
private let READING_SCROLL_WIDTH: Int64 = 320
private let READING_VIEWPORT_HEIGHT: Int64 = 120
private let READING_BASE_FONT: Float64 = 14.0
private let READING_PRESERVED_FONT: Float64 = 15.0
private let READING_REVEAL_FONT: Float64 = 26.0
// "正在读的段落"：第 20 行；"旧光标"：第 1 行的可聚焦 TEXT 节点。
private let READING_ROW_INDEX: Int64 = 20
private let READING_FOCUS_ROW_INDEX: Int64 = 1
private let READING_ROOT_NODE_ID: Int64 = 4097
private let READING_SCROLL_NODE_ID: Int64 = 4098
private let READING_CONTENT_NODE_ID: Int64 = 4099
private let READING_ROW_NODE_BASE: Int64 = 4100
private let READING_FOCUS_NODE_ID: Int64 = 4101 // READING_ROW_NODE_BASE + READING_FOCUS_ROW_INDEX
private let READING_FOCUS_SEMANTIC: String = "reading-caret-row"

private func readingRowHeight(fontSize: Float64): Int64 {
    return Int64(fontSize * 2.0)
}

private func readingRowTop(index: Int64, fontSize: Float64): Int64 {
    return index * readingRowHeight(fontSize)
}

/// 控制器：40 行等高文本行放在一个 320x120 的滚动视口里，`fontSize` 可被测试
/// 逐步调大以制造"只改字号"的重新排版；节点 id、语义 id、文本内容全部不变。
private class ReadingLayoutFocusController <: CjguiComposableUiController {
    let viewport: CjguiComposableUiScrollViewport
    var revision: Int64 = 1
    var fontSize: Float64 = READING_BASE_FONT

    init(viewport: CjguiComposableUiScrollViewport) { this.viewport = viewport }

    public func uiSceneVersion(): Int64 { return revision }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(READING_ROOT_NODE_ID, "reading-focus-root", CjguiComposableUiStyle())
        let scroll = cjguiComposableScrollArea(READING_SCROLL_NODE_ID, "reading-focus-scroll", viewport,
            CjguiComposableUiStyle(fixedWidth: READING_SCROLL_WIDTH, fixedHeight: READING_VIEWPORT_HEIGHT,
                borderWidth: 0))
        let content = cjguiComposableVertical(READING_CONTENT_NODE_ID, "reading-focus-content",
            CjguiComposableUiStyle())
        for (index in 0..READING_ROW_COUNT) {
            if (index == READING_FOCUS_ROW_INDEX) {
                // 演示文本（非输入框）要能收焦点必须 pointerInteractive。
                content.add(CjguiComposableUiNode(READING_FOCUS_NODE_ID, READING_FOCUS_SEMANTIC,
                    CJGUI_COMPOSABLE_UI_TEXT, "", "reading caret row", "", -1,
                    CjguiComposableUiStyle(minHeight: readingRowHeight(fontSize), fontSize: fontSize,
                        borderWidth: 0, pointerInteractive: true)))
            } else {
                content.add(cjguiComposableText(READING_ROW_NODE_BASE + index, "reading-row-${index}",
                    "reading row ${index}",
                    CjguiComposableUiStyle(minHeight: readingRowHeight(fontSize), fontSize: fontSize,
                        borderWidth: 0)))
            }
        }
        scroll.add(content)
        root.add(scroll)
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        let _ = event
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private func readingFocusTurn(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget): Unit {
    @Assert(budget.begin(), true)
    try {
        let _ = window.refreshIfNeeded()
        let _ = window.pump(0u32)
        let _ = budget.finishScheduling()
    } finally { budget.end() }
}

/// 轮询直到比 `after` 新的场景被受理，且窗口已空闲：没有排队的刷新、待定的语义焦点
/// （自动显露会同时留下这两样）或未结算的提交。只等到场景受理就停，会漏掉显露的后续一轮。
private func readingFocusSettle(window: CjguiComposableUiWindow, budget: CjguiOwnerTurnBudget,
    after: Int64): Int64 {
    let deadline = MonoTime.now() + 10 * Duration.second
    var turns: Int64 = 0
    while (turns < 4000 && MonoTime.now() < deadline) {
        let progress = window.windowProgress()
        if (progress.acceptedSceneVersion > after && progress.pendingRefreshReason == "none" &&
            window.ownerIdleWaitAllowance(UInt32.Max) == UInt32.Max) {
            return progress.acceptedSceneVersion
        }
        readingFocusTurn(window, budget)
        turns += 1
    }
    let progress = window.windowProgress()
    println("READING_LAYOUT_FOCUS_SETTLE_TIMEOUT scene=${progress.acceptedSceneVersion} wanted>${after} " +
        "pending=${progress.pendingRefreshReason} failure=${progress.lastNativeFailure}")
    @Assert(progress.acceptedSceneVersion > after, true)
    return progress.acceptedSceneVersion
}

// A real window whose drawable preparation runs under an owner budget needs the
// AppKit main loop, so the body goes through the shared owner fixture like the
// other window tests; a direct run on the test thread is refused by native.
@When[os == "macOS"]
@Test
func readingLayoutFocusKeepsViewportAcrossFontOnlyReflow(): Unit {
    cjguiMacosOwnerTestOrDirect({ => readingLayoutFocusBody() })
}

private func readingLayoutFocusBody(): Unit {
    let viewport = CjguiComposableUiScrollViewport()
    let controller = ReadingLayoutFocusController(viewport)
    let window = CjguiComposableUiWindow(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI reading layout focus bb552038",
            420u32, 360u32))
    let budget = CjguiOwnerTurnBudget()
    try {
        window.useOwnerTurnBudget(budget)
        @Assert(window.start(), true)
        // The first frame can still be presenting after start(); drive it to an
        // accepted, idle scene rather than trust one explicit refresh's return.
        let firstScene = readingFocusSettle(window, budget, 0)
        println("READING_LAYOUT_FIRST_SCENE scene=${firstScene}")
        @Assert(firstScene > 0, true)

        // ---- 判对依据：先核对布局常量本身 ----
        @Assert(viewport.acceptedOffset(), 0)
        @Assert(viewport.viewportExtent(), READING_VIEWPORT_HEIGHT)
        @Assert(viewport.contentExtent(), READING_ROW_COUNT * readingRowHeight(READING_BASE_FONT))
        @Assert(viewport.maximumOffset(),
            READING_ROW_COUNT * readingRowHeight(READING_BASE_FONT) - READING_VIEWPORT_HEIGHT)
        // 滚动内容顶点（第 0 行受理 y 值）作为窗口坐标锚点。
        let contentTop = window.acceptedNodeBounds("reading-row-0").getOrThrow().y
        println("READING_LAYOUT_FIXTURE contentTop=${contentTop} extent=${viewport.contentExtent()} " +
            "viewportExtent=${viewport.viewportExtent()}")

        // ---- 焦点落在第 1 行的演示文本节点（窗口拥有的正文会话，光标在文本开头）----
        let owner = FakeTextOwner("reading caret row")
        // The node's id doubles as its business resource id, as the other window tests do.
        let session = window.bindRangeTextSession(READING_FOCUS_NODE_ID, READING_FOCUS_SEMANTIC, owner, owner,
            READING_FOCUS_NODE_ID, CJGUI_COMPOSABLE_UI_TEXT)
        session.setSelection16(0, 0)
        @Assert(window.focusAcceptedNodeById(READING_FOCUS_NODE_ID), true)
        let focusDeadline = MonoTime.now() + 10 * Duration.second
        var focusTurns: Int64 = 0
        while (window.windowProgress().focusedControlId != READING_FOCUS_SEMANTIC && focusTurns < 4000 &&
            MonoTime.now() < focusDeadline) {
            readingFocusTurn(window, budget)
            focusTurns += 1
        }
        @Assert(window.windowProgress().focusedControlId, READING_FOCUS_SEMANTIC)
        let (selStartBefore, selEndBefore) = session.selection16()
        @Assert(selStartBefore, 0)
        @Assert(selEndBefore, 0)

        // ---- 步骤 2：滚到第 20 行中部；光标行（第 1 行）留在视口上方屏外 ----
        // 请求偏移 = 行 20 内容顶 560 - (120-28)/2 = 514，全部由常量推出。
        let requestOffset = readingRowTop(READING_ROW_INDEX, READING_BASE_FONT) -
            (READING_VIEWPORT_HEIGHT - readingRowHeight(READING_BASE_FONT)) / 2
        let sceneBeforeScroll = window.windowProgress().acceptedSceneVersion
        @Assert(viewport.requestOffset(requestOffset), true)
        window.requestRefresh()
        let scrolledScene = readingFocusSettle(window, budget, sceneBeforeScroll)
        @Assert(scrolledScene > sceneBeforeScroll, true)
        @Assert(viewport.acceptedOffset(), requestOffset)
        let readingBefore = window.acceptedNodeBounds("reading-row-${READING_ROW_INDEX}").getOrThrow()
        let caretBefore = window.acceptedNodeBounds(READING_FOCUS_SEMANTIC).getOrThrow()
        @Assert(readingBefore.height, readingRowHeight(READING_BASE_FONT))
        @Assert(caretBefore.height, readingRowHeight(READING_BASE_FONT))
        let readingTopBefore = contentTop + readingRowTop(READING_ROW_INDEX, READING_BASE_FONT) - requestOffset
        println("READING_LAYOUT_CHECK step=scrolled expectedReadingTop=${readingTopBefore} " +
            "actualReadingTop=${readingBefore.y} caretTop=${caretBefore.y}")
        @Assert(readingBefore.y, readingTopBefore)
        // 判对：reading 行确实在视口内。
        @Assert(readingBefore.y >= contentTop, true)
        @Assert(readingBefore.y + readingBefore.height <= contentTop + READING_VIEWPORT_HEIGHT, true)
        // 故障前提：光标行整体在视口上方屏外。
        @Assert(caretBefore.y + caretBefore.height <= contentTop, true)
        let caretTopBefore = caretBefore.y

        // ---- 步骤 3+4：声明窄阅读选项，提交一次只改字号的重新排版（14 -> 15）----
        window.preserveFocusDuringReadingLayout(viewport)
        controller.fontSize = READING_PRESERVED_FONT
        controller.revision += 1
        window.requestRefresh()
        let preservedScene = readingFocusSettle(window, budget, scrolledScene)
        @Assert(preservedScene > scrolledScene, true)

        // ---- 步骤 5(a)：视口偏移没有被自动显露改写 ----
        println("READING_LAYOUT_CHECK step=preserve_offset expected=${requestOffset} " +
            "actual=${viewport.acceptedOffset()}")
        @Assert(viewport.acceptedOffset(), requestOffset)
        // 重排确实到达受理场景：行高从 28 变为 30。
        let readingAfterPreserved = window.acceptedNodeBounds("reading-row-${READING_ROW_INDEX}").getOrThrow()
        let caretAfterPreserved = window.acceptedNodeBounds(READING_FOCUS_SEMANTIC).getOrThrow()
        @Assert(readingAfterPreserved.height, readingRowHeight(READING_PRESERVED_FONT))
        // 5(b)：按新布局常量推算 reading 行位置，仍应完整落在视口内。
        let readingTopPreserved = contentTop + readingRowTop(READING_ROW_INDEX, READING_PRESERVED_FONT) -
            requestOffset
        println("READING_LAYOUT_CHECK step=preserve_reading expectedTop=${readingTopPreserved} " +
            "actualTop=${readingAfterPreserved.y} viewport=[${contentTop},${contentTop + READING_VIEWPORT_HEIGHT}]")
        @Assert(readingAfterPreserved.y, readingTopPreserved)
        @Assert(readingAfterPreserved.y >= contentTop, true)
        @Assert(readingAfterPreserved.y + readingAfterPreserved.height <= contentTop + READING_VIEWPORT_HEIGHT, true)
        // 5(c)：文档选区/光标读回不变。
        let (selStartAfter, selEndAfter) = session.selection16()
        println("READING_LAYOUT_CHECK step=preserve_selection expected=${selStartBefore}:${selEndBefore} " +
            "actual=${selStartAfter}:${selEndAfter}")
        @Assert(selStartAfter, selStartBefore)
        @Assert(selEndAfter, selEndBefore)
        // 5(d)：焦点仍是该文本节点。
        @Assert(window.windowProgress().focusedControlId, READING_FOCUS_SEMANTIC)

        // ---- 步骤 6：对照——不声明选项再做一次只改字号的更大重排（15 -> 26）----
        // 同一场景下自动显露必须把视口写回屏外旧光标（旧故障），证明本测试
        // 踩中的条件真实存在：没有这一步，第 5 步在规则被删时也可能假通过。
        controller.fontSize = READING_REVEAL_FONT
        controller.revision += 1
        window.requestRefresh()
        let contrastScene = readingFocusSettle(window, budget, preservedScene)
        @Assert(contrastScene > preservedScene, true)
        let contrastOffset = viewport.acceptedOffset()
        println("READING_LAYOUT_CHECK step=contrast_offset expectedDifferentFrom=${requestOffset} " +
            "actual=${contrastOffset}")
        @Assert(contrastOffset != requestOffset, true)
        @Assert(contrastOffset < requestOffset, true)
        // 视口这次被写回旧光标：光标行回到视口内。
        let caretAfterReveal = window.acceptedNodeBounds(READING_FOCUS_SEMANTIC).getOrThrow()
        @Assert(caretAfterReveal.y != caretTopBefore, true)
        @Assert(caretAfterReveal.y >= contentTop, true)
        @Assert(caretAfterReveal.y + caretAfterReveal.height <= contentTop + READING_VIEWPORT_HEIGHT, true)
        println("READING_LAYOUT_FOCUS_PRESERVED accepted=${viewport.acceptedOffset()} requested=${requestOffset} " +
            "contrast=${contrastOffset} caretTop=${caretBefore.y}:${caretAfterReveal.y} focusTurns=${focusTurns}")
    } finally { budget.end(); window.close() }
}
