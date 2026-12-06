package cjgui

import std.collection.*
import std.sync.*
import std.time.*
import std.unittest.*
import std.unittest.testmacro.*

private class Wave14LayoutController <: CjguiComposableUiController {
    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode { return wave14HarborTree(542) }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult { return CjguiComposableUiDispatchResult(false) }
}

private func wave14HarborTree(width: Int64): CjguiComposableUiNode {
    let root = cjguiComposableVertical(1, "page", CjguiComposableUiStyle(padding: 20, gap: 6))
    root.add(cjguiComposableText(2, "heading", "Pressure test", CjguiComposableUiStyle(fixedHeight: 18)))
    let bar = cjguiComposableHorizontal(3, "toolbar", CjguiComposableUiStyle(fixedHeight: 26, gap: 8))
    let draft = String.fromUtf8(Array<UInt8>(388, { _ => 65u8 }))
    bar.add(cjguiComposableTextInput(4, "draft", "Draft", draft, 1,
        CjguiComposableUiStyle(fixedWidth: 362, fixedHeight: 26)))
    for (i in 5..8) {
        bar.add(cjguiComposableButton(i, "tool-${i}", "Tool ${i}", "TEST", i,
            CjguiComposableUiStyle(fixedWidth: 100, fixedHeight: 26)))
    }
    root.add(bar)
    let scroll = cjguiComposableScrollArea(8, "scroll", CjguiComposableUiScrollViewport(),
        CjguiComposableUiStyle(fixedWidth: width, fixedHeight: 508, clipsContent: true))
    let content = cjguiComposableVertical(9, "content", CjguiComposableUiStyle(gap: 8))
    for (i in 0..68) {
        let id = 1000 + i * 10
        let card = cjguiComposableVertical(id, "card-${i}", CjguiComposableUiStyle(padding: 16, gap: 6, minHeight: 96))
        let head = cjguiComposableHorizontal(id + 1, "title-row-${i}", CjguiComposableUiStyle(fixedHeight: 24, gap: 8))
        head.add(cjguiComposableText(id + 2, "title-${i}", "材料 ${i} · Archive title",
            CjguiComposableUiStyle(growX: 1, fontSize: 15.0, fontWeight: 600, textMaxLines: 1, textOverflow: "ellipsis",
                alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER)))
        head.add(cjguiComposableText(id + 3, "status-${i}", "已回读", CjguiComposableUiStyle(fixedWidth: 72, fixedHeight: 21)))
        card.add(head)
        card.add(cjguiComposableText(id + 4, "excerpt-${i}",
            "纸封标签 ${i}。第二份记录留在纸箱的夹层里，待核对来源之后再登记。沿北侧的台阶到仓库，通知值班人员清点旧纸箱，把两份记录放在同一个夹子里。The second copy is kept with the signed original.",
            CjguiComposableUiStyle(growX: 1, fontSize: 13.5, lineHeight: 20.0, textMaxLines: 3, textOverflow: "ellipsis")))
        let foot = cjguiComposableHorizontal(id + 5, "footer-${i}", CjguiComposableUiStyle(fixedHeight: 28, gap: 8))
        foot.add(cjguiComposableText(id + 6, "meta-${i}", "用途 · 条目 ${i}",
            CjguiComposableUiStyle(growX: 1, fontSize: 12.0, textMaxLines: 1, textOverflow: "ellipsis",
                alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER)))
        foot.add(cjguiComposableButton(id + 7, "open-${i}", "打开", "OPEN", i,
            CjguiComposableUiStyle(fixedWidth: 76, fixedHeight: 26)))
        foot.add(cjguiComposableButton(id + 8, "bookmark-${i}", "收藏", "BOOKMARK", i,
            CjguiComposableUiStyle(fixedWidth: 76, fixedHeight: 26)))
        card.add(foot)
        content.add(card)
    }
    scroll.add(content)
    root.add(scroll)
    root.add(cjguiComposableText(10, "detail", "尚未打开资料", CjguiComposableUiStyle(fixedHeight: 30)))
    return root
}

private func wave14RunLayout(width: Int64, measurerState: CjguiWindowTextMeasurerState,
    resume!: Bool = true): CjguiComposableUiStaticLayoutPreparation {
    let lifetime = CjguiWindowNativeLifetime()
    let views = CjguiWindowViewState(1)
    let basis = CjguiWindowCandidateBasis(Wave14LayoutController(), 1, lifetime, CjguiWindowScenePublication(),
        CjguiWindowTextBinding(), CjguiWindowRefreshState(), CjguiWindowFocusState(), views,
        CjguiComposableUiAnimationDriver(1), CjguiWindowInteractionPaint(), CjguiWindowScrollState())
    let layout = CjguiWindowLayoutPreparation()
    let correlation = CjguiWindowPreparationCorrelation(enabled: false, endSemantic: "", selection: false)
    let turns = CjguiWindowOwnerTurns(lifetime, CjguiWindowLayoutSliceTrace(false), layout, basis, correlation)
    let budget = CjguiOwnerTurnBudget()
    turns.attachExplicit(budget)
    let slice = CjguiWindowLayoutSliceWork(lifetime, turns, CjguiWindowDiagnostics(), CjguiWindowPassMetrics(), measurerState)
    let registry = CjguiComposableUiIdentityRegistry()
    let root = wave14HarborTree(width)
    let viewport = InternalRendererViewportResult(CJGUI_INTERNAL_RENDERER_OK, 848u32, 640u32, 0u64, 0u64)
    @Assert(registry.beginCandidate(), true)
    cjguiFreezePreparedLayoutInputs(root, 848, 640, registry)
    let measurer = measurerState.current
    let candidate = CjguiComposableUiStaticLayoutPreparation(None, root, 0, 1, -1, viewport,
        1, CjguiWindowBackgroundPolicy.OPAQUE, 2u32, ArrayList<CjguiComposableUiCommand>(), 0,
        lifetime.sessionToken, 0u64, (-1, -1, -1), None, ArrayList<CjguiStaticLayoutViewportBasis>(),
        CjguiPreparedStaticTextMeasurer(measurer, budget), reuseDeclarationCheck: true, resumeSiblings: resume)
    let started = MonoTime.now()
    var ready = false
    var activeNs: Int64 = 0
    while (!ready && (MonoTime.now() - started).toSeconds() < 5) {
        @Assert(budget.begin(), true)
        let attemptBefore = candidate.layoutAttemptCount()
        let sliceStart = MonoTime.now()
        ready = candidate.advanceLayout(layout, budget, measurer, registry, views, slice)
        if (candidate.layoutAttemptCount() != attemptBefore) {
            activeNs += (MonoTime.now() - sliceStart).toNanoseconds()
        }
        budget.end()
        if (!ready) { sleep(Duration.Zero) }
    }
    @Assert(ready, true)
    let (_, result) = candidate.readyLayout()
    println("WAVE14_LAYOUT width=${width} resume=${resume} wall_ns=${(MonoTime.now() - started).toNanoseconds()} " +
        "active_ns=${activeNs} static_rewalks=${candidate.rewalkCount()} " +
        "intrinsic_revisits=${candidate.intrinsicRevisits()} placement_revisits=${candidate.placementRevisits()} " +
        "exact_hits=${candidate.exactWidthHitCount()} unique_misses=${candidate.workerStartCount()} " +
        "nodes=${result.scene.nodes().size}")
    @Assert(result.scene.isValid(), true)
    @Assert(result.scene.nodes().size, 622)
    @Assert(lifetime.isOpen, false)
    @Assert(measurer.measurementPassNativeCallCount(), 0)
    candidate.releaseMeasurements(true)
    views.discardStagedLayoutFacts()
    registry.rollbackCandidate()
    return candidate
}

@When[os == "macOS"]
@Test
func testWave14StaticLayoutHarborPressure(): Unit {
    let measurer = CjguiWindowTextMeasurerState()
    let wide = wave14RunLayout(808, measurer)
    let narrow = wave14RunLayout(542, measurer)
    let referenceMeasurer = CjguiWindowTextMeasurerState()
    let _ = wave14RunLayout(808, referenceMeasurer)
    let reference = wave14RunLayout(542, referenceMeasurer, resume: false)
    @Assert(narrow.workerStartCount(), 204)
    @Assert(reference.workerStartCount(), 204)
    @Assert(reference.rewalkCount(), 204)
    @Assert(narrow.rewalkCount() < 100, true)
    @Assert(narrow.intrinsicRevisits() < reference.intrinsicRevisits(), true)
    @Assert(narrow.placementRevisits() < reference.placementRevisits() / 4, true)
    let (_, wideResult) = wide.readyLayout()
    let (_, narrowResult) = narrow.readyLayout()
    let (_, referenceResult) = reference.readyLayout()
    @Assert(wideResult.scene.nodeForId(8).bounds.width, 808)
    @Assert(narrowResult.scene.nodeForId(8).bounds.width, 542)
    let expected = referenceResult.scene.nodes()
    let actual = narrowResult.scene.nodes()
    for (i in 0..actual.size) {
        if (actual[i].nodeId != 8) {
            @Assert(CjguiComposableUiProjectionComparison.sameLayoutNode(expected[i], actual[i]), true)
        }
        @Assert(CjguiComposableUiProjectionComparison.sameRect(expected[i].bounds, actual[i].bounds), true)
        @Assert(CjguiComposableUiProjectionComparison.sameRect(expected[i].clip, actual[i].clip), true)
    }
    let wideExcerpt = wideResult.scene.nodeForId(1014).bounds.height
    let narrowExcerpt = narrowResult.scene.nodeForId(1014).bounds.height
    println("WAVE14_GEOMETRY second_excerpt=${wideExcerpt}->${narrowExcerpt} clipped_last=${narrowResult.scene.nodeForId(1674).clip.height}")
    @Assert(wideExcerpt, 44)
    @Assert(narrowExcerpt, 64)
    @Assert(narrowResult.scene.nodeForId(1674).clip.height, 0)
    @Assert(narrowResult.scene.nodeForId(1014).clip.x + narrowResult.scene.nodeForId(1014).clip.width <=
        narrowResult.scene.nodeForId(8).bounds.x + 542, true)
    @Assert(narrowResult.scene.nodeForId(4).value, wideResult.scene.nodeForId(4).value)
    @Assert(narrowResult.scene.nodeForId(4).value.size, 388)
}

@Test
func testWave14StaticLayoutInteractionChunks(): Unit {
    let base = CjguiComposableUiLayoutEngine.layout(wave14HarborTree(808), CjguiComposableUiRect(0, 0, 848, 640), 1)
    let changed = ArrayList<CjguiComposableUiLayoutNode>(base.nodes())
    let button = base.nodeForId(6)
    var index = 0
    while (changed[index].nodeId != button.nodeId) { index += 1 }
    let style = button.style
    changed[index] = button.withResolvedPaintStyle(cjguiComposableUiStyleWithPaint(style,
        CjguiComposableUiColor(0.3, 0.4, 0.7, 1.0), style.border, style.textColor, style.borderWidth,
        style.shadow, style.gradient, style.effectGroup))
    let paint = CjguiComposableUiScene(2, base.viewport, changed)
    @Assert(cjguiInteractionChunkBasisMatches(base.nodes(), paint.nodes()), true)
    let focus = (6, 6, button.nodeKind, 0, 0, 9u64)
    let cursor = CjguiInteractionPaintCursor(base, paint, 622, 1, 10, 1u64, focus)
    let visits = ArrayList<Int64>()
    let append = { i: Int64, batch: CjguiComposableUiNativeSceneBatch =>
        visits.add(i)
        var geometry = CjguiInternalRendererComposableGeometry()
        geometry.nodeId = UInt64(changed[i].nodeId)
        batch.addGeometryOnly(geometry)
    }
    @Assert(cursor.advance(append), CJGUI_INTERNAL_RENDERER_OK)
    @Assert(cursor.nextIndex(), 512)
    @Assert(cursor.complete(), false)
    @Assert(cursor.matchesBasis(base, 1, 10, 1u64, focus), true)
    @Assert(cursor.matchesBasis(base, 2, 10, 1u64, focus), false)
    @Assert(cursor.matchesBasis(base, 1, 11, 1u64, focus), false)
    @Assert(cursor.matchesBasis(base, 1, 10, 1u64, (6, 6, button.nodeKind, 0, 0, 10u64)), false)
    @Assert(cursor.advance(append), CJGUI_INTERNAL_RENDERER_OK)
    @Assert(cursor.complete(), true)
    @Assert(cursor.chunks.size, 2)
    @Assert(cursor.chunks[1][0], 512)
    @Assert(visits.size, 622)
    for (i in 0..622) { @Assert(visits[i], i) }
    changed[index] = button.withResolvedPaintStyle(cjguiComposableUiStyleWithTranslation(style, 1.0, 0.0))
    @Assert(cjguiInteractionChunkBasisMatches(base.nodes(), changed), false)
}

@Test
func testWave14StaticLayoutMeasurementValidity(): Unit {
    let base = CjguiInternalRendererTextMeasurer(0u64)
    let style = CjguiComposableUiStyle(fontSize: 14.0, lineHeight: 20.0, textMaxLines: 3, textOverflow: "ellipsis")
    let clip = CjguiComposableUiStyle(fontSize: 14.0, lineHeight: 20.0, textMaxLines: 3)
    let limit = CjguiComposableUiStyle(fontSize: 14.0, lineHeight: 20.0, textMaxLines: 2, textOverflow: "ellipsis")
    let runs = [CjguiComposableUiTextStyleRun(0, 1, 16.0, 600, "system", 0.0, 0.0, 0.0, 1.0)]
    let key = cjguiTextRunsGeometryKey(style, runs)
    let environment = base.layoutMeasurementEnvironmentKey()
    let metric = CjguiComposableUiTextMeasurement(150, 60, 20, 15)
    @Assert(base.retainPreparedMeasurement("mixed font", style, 500, 2, metric, environment, runsKey: key), true)
    let pins = CjguiPreparedStaticTextMeasurer(base, CjguiOwnerTurnBudget())
    let found = pins.measureStyled("mixed font", style, runs, 500)
    @Assert(found.height, 60)
    @Assert(pins.workerStartCount(), 0)
    @Assert(pins.pinnedMeasurement("mixed font", style, 499, 2, runsKey: key).isNone(), true)
    @Assert(pins.pinnedMeasurement("mixed font", style, 500, 0, runsKey: key).isNone(), true)
    @Assert(pins.pinnedMeasurement("mixed font", style, 500, 2, runsKey: cjguiTextRunsGeometryKey(style, [])).isNone(), true)
    @Assert(pins.pinnedMeasurement("mixed font", clip, 500, 2, runsKey: key).isNone(), true)
    @Assert(pins.pinnedMeasurement("mixed font", limit, 500, 2, runsKey: key).isNone(), true)
    base.useMeasurementEnvironment(7u64)
    var stale = false
    try { let _ = pins.pollPendingMultiline() }
    catch (failure: CjguiLayoutPreparationFailure) { stale = failure.message == "layout_measurement_environment_changed" }
    @Assert(stale, true)
    pins.release()
    @Assert(pins.pinCount(), 0)
}

@When[os == "macOS"]
@Test
func testWave14StaticLayoutRetiresPendingResizeGeneration(): Unit {
    let base = CjguiInternalRendererTextMeasurer(0u64)
    base.useMeasurementEnvironment(1u64)
    let budget = CjguiOwnerTurnBudget()
    let pins = CjguiPreparedStaticTextMeasurer(base, budget)
    pins.enableSiblingWorkers()
    let style = CjguiComposableUiStyle(fontSize: 14.0, textMaxLines: 2)
    try {
        for (i in 0..2) {
            var yielded = false
            try { let _ = pins.measureStyled("stale attributed job ${i}", style, [], 500) }
            catch (_: CjguiLayoutMeasurementNeedWorker) { yielded = true }
            @Assert(yielded, true)
        }
        @Assert(pins.workerStartCount(), 2)
        base.useMeasurementEnvironment(2u64)
        var refused = false
        try { let _ = pins.pollPendingMultiline() }
        catch (failure: CjguiLayoutPreparationFailure) {
            refused = failure.message == "layout_measurement_environment_changed"
        }
        @Assert(refused, true)
        @Assert(base.measurementCacheEntryCount(), 0)
        @Assert(pins.pinCount(), 0)
    } finally {
        pins.release()
    }
    @Assert(pins.pollPendingMultiline(), true)
    let next = CjguiPreparedStaticTextMeasurer(base, budget)
    try {
        @Assert(next.pinnedMeasurement("stale attributed job 0", style, 500, 2,
            runsKey: cjguiTextRunsGeometryKey(style, [])).isNone(), true)
    } finally {
        next.release()
    }
}
