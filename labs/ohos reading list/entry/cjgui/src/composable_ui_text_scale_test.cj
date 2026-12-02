// 系统文字缩放（2026-11-10）的公共换算契约。
//
// 这条能力只允许改**文字与承托文字的盒子度量**：字号、行高、padding、gap 与
// 固定/最小/最大高度。颜色、边框、圆角、对齐、标识与业务字段一律不动，否则
// "跟随系统字体大小"会变成第二套主题，消费者无法预期。
//
// 反例（此前常见错误）：把 0 也乘上倍率。0 在框架里表示"未声明"，放大后变成
// 0 仍是未声明，缩小时却会被当成"更小"，两条路都不该发生。
package cjgui

@Test
class CjguiComposableUiTextScaleTest {
    @TestCase
    func identityKeepsEveryMetric(): Unit {
        let base = CjguiComposableUiStyle(fixedHeight: 34, fontSize: 13.0, padding: 8, gap: 6,
            lineHeight: 18.0, cornerRadius: 6, textColor: CjguiComposableUiColor(0.9, 0.9, 0.9, 1.0))
        let same = cjguiComposableUiStyleWithTextScale(base, 1.0)
        @Assert(same.fontSize == 13.0)
        @Assert(same.fixedHeight == 34)
        @Assert(same.padding == 8 && same.gap == 6)
        @Assert(same.lineHeight == 18.0)
        @Assert(same.cornerRadius == 6)
    }

    @TestCase
    func largerScaleGrowsTextAndItsBox(): Unit {
        let base = CjguiComposableUiStyle(fixedHeight: 34, fontSize: 13.0, padding: 8, gap: 6,
            lineHeight: 18.0, cornerRadius: 6, borderWidth: 1,
            textColor: CjguiComposableUiColor(0.9, 0.9, 0.9, 1.0),
            border: CjguiComposableUiColor(0.2, 0.3, 0.4, 1.0))
        let scaled = cjguiComposableUiStyleWithTextScale(base, 1.5)
        @Assert(scaled.fontSize == 19.5)
        @Assert(scaled.lineHeight == 27.0)
        @Assert(scaled.fixedHeight == 51)
        @Assert(scaled.padding == 12 && scaled.gap == 9)
        // 声明性字段不得被"顺手"改掉：它们不是度量。
        @Assert(scaled.cornerRadius == 6)
        @Assert(scaled.borderWidth == 1)
        @Assert(scaled.textColor.red == 0.9 && scaled.border.blue == 0.4)
    }

    @TestCase
    func undeclaredMetricsStayUndeclared(): Unit {
        let base = CjguiComposableUiStyle(fixedHeight: 0, fontSize: 13.0, padding: 0, gap: 0, lineHeight: 0.0)
        let scaled = cjguiComposableUiStyleWithTextScale(base, 1.5)
        @Assert(scaled.fixedHeight == 0)
        @Assert(scaled.padding == 0 && scaled.gap == 0)
        @Assert(scaled.lineHeight == 0.0)
        @Assert(scaled.fontSize == 19.5)
    }

    @TestCase
    func invalidAndOutOfRangeScalesNormalize(): Unit {
        let base = CjguiComposableUiStyle(fixedHeight: 30, fontSize: 13.0)
        let nan = cjguiComposableUiStyleWithTextScale(base, 0.0 / 0.0)
        @Assert(nan.fontSize == 13.0)
        let zero = cjguiComposableUiStyleWithTextScale(base, 0.0)
        @Assert(zero.fontSize == 13.0)
        let huge = cjguiComposableUiStyleWithTextScale(base, 8.0)
        @Assert(huge.fontSize == 26.0)
        let tiny = cjguiComposableUiStyleWithTextScale(base, 0.1)
        @Assert(tiny.fontSize == 13.0 * 0.8)
    }

    @TestCase
    func themeScaleAppliesToEveryRole(): Unit {
        let theme = CjguiComposableUiTheme.beaconDark()
        let scaled = theme.withTextScale(1.25)
        @Assert(scaled.heading.fontSize == theme.heading.fontSize * 1.25)
        @Assert(scaled.body.fontSize == theme.body.fontSize * 1.25)
        @Assert(scaled.input.fixedHeight > theme.input.fixedHeight)
        @Assert(scaled.primaryAction.textColor.red == theme.primaryAction.textColor.red)
        // 交互层是身份声明（hover/pressed/disabled 由框架解析），不参与缩放：
        // 缩放副本必须沿用同一份 disabled 前景声明。
        let beforeDisabled = match (theme.primaryActionInteraction.disabled.textColor) {
            case Some(color) => color.red
            case None => -1.0
        }
        let afterDisabled = match (scaled.primaryActionInteraction.disabled.textColor) {
            case Some(color) => color.red
            case None => -1.0
        }
        @Assert(beforeDisabled == afterDisabled)
    }
}
