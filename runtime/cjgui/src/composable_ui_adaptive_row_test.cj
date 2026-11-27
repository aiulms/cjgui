package cjgui

private func adaptiveRowFixture(parentWidth: Int64, threshold: Int64): CjguiComposableUiNode {
    let root = cjguiComposableVertical(801, "adaptive-root", CjguiComposableUiStyle())
    let parent = cjguiComposableVertical(802, "adaptive-parent", CjguiComposableUiStyle(fixedWidth: parentWidth))
    let row = cjguiComposableAdaptiveRow(803, "adaptive-row", threshold,
        CjguiComposableUiStyle(padding: 10, gap: 12), layoutReuseKey: "adaptive-row")
    row.add(cjguiComposableText(804, "chapter", "Chapter", CjguiComposableUiStyle(fixedHeight: 30, minWidth: 100,
        growX: 1, alignX: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH)))
    row.add(cjguiComposableText(805, "review", "Review", CjguiComposableUiStyle(fixedHeight: 24, minWidth: 100,
        growX: 1, alignX: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH)))
    parent.add(row)
    root.add(parent)
    return root
}

@Test
func adaptiveRowMeasuresAndPlacesUsingParentInnerWidth(): Unit {
    let viewport = CjguiComposableUiRect(0, 0, 1200, 300)
    let measurer = CjguiComposableUiFallbackTextMeasurer()
    let cache = CjguiComposableUiLayoutReuseCache()
    let wide = CjguiComposableUiLayoutEngine.layoutWithMetrics(adaptiveRowFixture(420, 400), viewport, 1, measurer,
        reuseCache: cache).scene
    @Assert(wide.isValid())
    @Assert(wide.nodeForId(803).bounds.height, 50)
    @Assert(wide.nodeForId(804).bounds.width + wide.nodeForId(805).bounds.width, 388)
    @Assert(wide.nodeForId(804).bounds.y, wide.nodeForId(805).bounds.y)
    @Assert(wide.nodeForId(805).bounds.x, wide.nodeForId(804).bounds.x + wide.nodeForId(804).bounds.width + 12)

    let narrow = CjguiComposableUiLayoutEngine.layoutWithMetrics(adaptiveRowFixture(419, 400), viewport, 2, measurer,
        reuseCache: cache).scene
    @Assert(narrow.isValid())
    @Assert(narrow.nodeForId(803).bounds.height, 86)
    @Assert(narrow.nodeForId(804).bounds.width, 399)
    @Assert(narrow.nodeForId(805).bounds.width, 399)
    @Assert(narrow.nodeForId(804).bounds.x, narrow.nodeForId(805).bounds.x)
    @Assert(narrow.nodeForId(805).bounds.y, narrow.nodeForId(804).bounds.y + 42)

    // Keep the same width and identities, and change only the threshold.
    let changed = CjguiComposableUiLayoutEngine.layoutWithMetrics(adaptiveRowFixture(419, 399), viewport, 3, measurer,
        reuseCache: cache).scene
    @Assert(changed.isValid())
    @Assert(changed.nodeForId(803).bounds.height, 50)
    @Assert(changed.nodeForId(804).bounds.y, changed.nodeForId(805).bounds.y)
}

@Test
func adaptiveRowRejectsAnInvalidThreshold(): Unit {
    let root = adaptiveRowFixture(420, 0)
    let result = CjguiComposableUiLayoutEngine.layoutWithMetrics(root, CjguiComposableUiRect(0, 0, 1200, 300), 1,
        CjguiComposableUiFallbackTextMeasurer()).scene
    @Assert(result.layoutError(), "invalid_adaptive_row_threshold")
}
