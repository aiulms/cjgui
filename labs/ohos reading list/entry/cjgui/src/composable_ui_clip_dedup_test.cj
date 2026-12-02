package cjgui

import std.collection.*

// ——— 相同矩形/圆角裁剪去重的区分性验证 ———
//
// 共同布局引擎在 clipsContent 容器与最近已追加裁剪“矩形+圆角完全相同”时跳过该约束
// （不消耗线上固定裁剪容量）；真实更小/圆角不同的裁剪仍然追加，真实超限仍整场拒绝。
// 三个用例分别锁住：重复等价（去重后深度不受限）、真实更小（逐级追加生效）、
// 真实超限（容量门拒绝并带诊断）。

private func nestedClipRoot(levels!: Int64, padding!: Int64): CjguiComposableUiNode {
    var node = cjguiComposableVertical(9000 + levels, "clip-innermost-${levels}",
        CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true, padding: padding))
    var level = levels - 1
    while (level >= 1) {
        let parent = cjguiComposableVertical(9000 + level, "clip-level-${level}",
            CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true, padding: padding))
        parent.add(node)
        node = parent
        level -= 1
    }
    return node
}

@Test
func redundantIdenticalClipsDoNotConsumeCapacity(): Unit {
    // 6 层完全同矩形（padding 0、圆角 0）的 clipsContent 嵌套：每层 inner 与上一层
    // 相同，去重后最深节点只有 1 条裁剪约束，场景有效（不去重则 6 > 4 必然超限）。
    let root = nestedClipRoot(levels: 6, padding: 0)
    let scene = CjguiComposableUiLayoutEngine.layout(root, CjguiComposableUiRect(0, 0, 600, 800), 1)
    @Assert(scene.isValid(), true)
    let deepest = scene.nodeForId(9006)
    @Assert(deepest.clipConstraints().size, 1)
    @Assert(deepest.clipConstraints()[0].rect.width, 600)
}

@Test
func genuinelySmallerClipsStillAppend(): Unit {
    // 每层 padding 10 → inner 逐级严格变小：3 层 3 条约束全部追加，矩形逐级收窄。
    let root = nestedClipRoot(levels: 3, padding: 10)
    let scene = CjguiComposableUiLayoutEngine.layout(root, CjguiComposableUiRect(0, 0, 600, 800), 2)
    @Assert(scene.isValid(), true)
    let deepest = scene.nodeForId(9003)
    @Assert(deepest.clipConstraints().size, 3)
    var widths = ArrayList<Int64>()
    for (constraint in deepest.clipConstraints()) {
        widths.add(constraint.rect.width)
    }
    // 600 → 580 → 560：每条都保留且不同（去重不吞真实更小的裁剪）。
    @Assert(widths[0], 600)
    @Assert(widths[1], 580)
    @Assert(widths[2], 560)
}

@Test
func distinctCornerRadiusStillAppendsAndOverflowStillRefused(): Unit {
    // 同矩形但圆角不同：仍视为真实约束追加。
    let root = cjguiComposableVertical(9101, "radius-outer",
        CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true, cornerRadius: 8))
    let inner = cjguiComposableVertical(9102, "radius-inner",
        CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true, cornerRadius: 4))
    root.add(inner)
    let scene = CjguiComposableUiLayoutEngine.layout(root, CjguiComposableUiRect(0, 0, 400, 400), 3)
    @Assert(scene.isValid(), true)
    @Assert(scene.nodeForId(9102).clipConstraints().size, 2)

    // 真实超限：5 层逐级更小（padding 10）→ 5 条互不相同 > 容量 4 → 整场拒绝并带诊断。
    let overflow = nestedClipRoot(levels: 5, padding: 10)
    let refused = CjguiComposableUiLayoutEngine.layout(overflow, CjguiComposableUiRect(0, 0, 600, 800), 4)
    @Assert(refused.isValid(), false)
    @Assert(refused.layoutError(), "clip_constraint_capacity")
    @Assert(refused.layoutDiagnostic().contains("limit=4"), true)
}
