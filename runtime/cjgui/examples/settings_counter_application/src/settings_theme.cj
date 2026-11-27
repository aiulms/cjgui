// 设置示例的主题：同一组语义颜色的深色 / 浅色两份。
//
// 背景（2026-11-10）：这个示例早于系统外观通道，全部颜色是深色写死的字面量
// （39 个不同色、95 处使用）。与其手挑一套浅色导致风格漂移，这里用**保色相、
// 反相亮度**的确定性换算从原深色值生成浅色值：
//   - 保留 H 与 S，L' = 1 − L，夹到 [0.05, 0.97]；
//   - 原本偏暗的描边/填充（0.25 ≤ L ≤ 0.55）把 L' 上限压到 0.62，
//     否则浅色页面上的细线会与背景糊在一起。
// 因此深浅两套是同一份语义的两种呈现，不是第二套设计。
package cjgui_settings_counter_application

import cjgui.*

/// 当前是否使用深色配色。由控制器在每次查询场景版本时按平台声明刷新。
var settingsThemeDark: Bool = true

/// 文字色：浅色主题下应是深字（反相亮度 + 上限 0.35）。
func settingsText(r: Float64, g: Float64, b: Float64, a: Float64): CjguiComposableUiColor {
    if (settingsThemeDark) { return CjguiComposableUiColor(r, g, b, a) }
    return inverted(r, g, b, a, 0.05, 0.35)
}

/// 面/填充色：浅色主题下应是浅底（反相亮度 + 下限 0.80，纯白仍是纯白）。
func settingsSurface(r: Float64, g: Float64, b: Float64, a: Float64): CjguiComposableUiColor {
    if (settingsThemeDark) { return CjguiComposableUiColor(r, g, b, a) }
    return inverted(r, g, b, a, 0.80, 0.97)
}

/// 描边色：浅色主题下压到中灰，保证细线在浅底上仍可辨（约 2:1 以上）。
func settingsBorder(r: Float64, g: Float64, b: Float64, a: Float64): CjguiComposableUiColor {
    if (settingsThemeDark) { return CjguiComposableUiColor(r, g, b, a) }
    return inverted(r, g, b, a, 0.48, 0.62)
}

/// 保色相反相亮度，并把结果夹在 [lowCap, highCap]。
func inverted(r: Float64, g: Float64, b: Float64, a: Float64,
    lowCap: Float64, highCap: Float64): CjguiComposableUiColor {
    let (h, s, l) = rgbToHsl(r, g, b)
    var newLight = 1.0 - l
    if (newLight < lowCap) { newLight = lowCap }
    if (newLight > highCap) { newLight = highCap }
    let (nr, ng, nb) = hslToRgb(h, s, newLight)
    return CjguiComposableUiColor(nr, ng, nb, a)
}

func rgbToHsl(r: Float64, g: Float64, b: Float64): (Float64, Float64, Float64) {
    let maximum = maxOf3(r, g, b)
    let minimum = minOf3(r, g, b)
    let l = (maximum + minimum) / 2.0
    if (maximum == minimum) {
        return (0.0, 0.0, l)
    }
    let delta = maximum - minimum
    let s = if (l > 0.5) { delta / (2.0 - maximum - minimum) } else { delta / (maximum + minimum) }
    var h = 0.0
    if (maximum == r) {
        h = (g - b) / delta + (if (g < b) { 6.0 } else { 0.0 })
    } else if (maximum == g) {
        h = (b - r) / delta + 2.0
    } else {
        h = (r - g) / delta + 4.0
    }
    return (h * 60.0, s, l)
}

func hslToRgb(h: Float64, s: Float64, l: Float64): (Float64, Float64, Float64) {
    if (s == 0.0) {
        return (l, l, l)
    }
    let q = if (l < 0.5) { l * (1.0 + s) } else { l + s - l * s }
    let p = 2.0 * l - q
    let hk = h / 360.0
    return (hueToRgb(p, q, hk + 1.0 / 3.0), hueToRgb(p, q, hk), hueToRgb(p, q, hk - 1.0 / 3.0))
}

func hueToRgb(p: Float64, q: Float64, t0: Float64): Float64 {
    var t = t0
    if (t < 0.0) { t += 1.0 }
    if (t > 1.0) { t -= 1.0 }
    if (t < 1.0 / 6.0) { return p + (q - p) * 6.0 * t }
    if (t < 1.0 / 2.0) { return q }
    if (t < 2.0 / 3.0) { return p + (q - p) * (2.0 / 3.0 - t) * 6.0 }
    return p
}

func maxOf3(a: Float64, b: Float64, c: Float64): Float64 {
    var result = a
    if (b > result) { result = b }
    if (c > result) { result = c }
    return result
}

func minOf3(a: Float64, b: Float64, c: Float64): Float64 {
    var result = a
    if (b < result) { result = b }
    if (c < result) { result = c }
    return result
}

/// 文字色（返回 RGBA 分量，供文本 run 使用）。
func settingsTextRgba(r: Float64, g: Float64, b: Float64, a: Float64): (Float64, Float64, Float64, Float64) {
    let c = settingsText(r, g, b, a)
    return (c.red, c.green, c.blue, c.alpha)
}

/// 面/填充色（返回 RGBA 分量，供文本 run 的背景使用）。
func settingsSurfaceRgba(r: Float64, g: Float64, b: Float64, a: Float64): (Float64, Float64, Float64, Float64) {
    let c = settingsSurface(r, g, b, a)
    return (c.red, c.green, c.blue, c.alpha)
}
