// 系统外观（深色模式 / 系统文字缩放）在平台包里的**唯一**读取点。
//
// 分工（2026-11-10）：
//   * ArkUI 页面读真实 Configuration.colorMode / fontScale，经 napi 声明给平台桥；
//   * 平台桥转交给应用库里的 C 入口（ohos_renderer_set_system_appearance）；
//   * 宿主循环（ohos_app.cj）每轮把 C 入口的打包值**发布**到这里；
//   * 业务包只调用 cjguiOhosSystemAppearance() 读取，不直接声明 foreign 符号。
//
// 这样业务包（另一个 .so）不需要跨库未定义符号：它只依赖平台包里的普通仓颉
// 函数。声明值不是权限、不是状态机，也没有第二条写路径——业务仍按自己的
// 配色/度量建场景，框架不替应用决定主题。
package cjgui_ohos_transport

/// 未声明时的历史默认：colorMode = -1（未知，沿用调用方原有配色）、倍率 1.0。
let APPEARANCE_DEFAULT_PACKED: Int64 = (-1 << 32) | 1000

// 单线程 owner 语义：只在宿主循环线程写、在 owner 建场景/版本查询时读。
var SYSTEM_APPEARANCE_PACKED: Int64 = APPEARANCE_DEFAULT_PACKED

public struct CjguiOhosSystemAppearance {
    /// 0 = 深色，1 = 浅色，-1 = 未声明。
    public let colorMode: Int64
    public let fontScale: Float64
    public init(colorMode!: Int64 = -1, fontScale!: Float64 = 1.0) {
        this.colorMode = colorMode
        this.fontScale = fontScale
    }
    public func dark(): Bool {
        return this.colorMode != 1
    }
    public func declared(): Bool {
        return this.colorMode >= 0
    }
    /// 有界、可读的诊断串（不参与任何判定）。
    public func describe(): String {
        let scheme = if (this.dark()) { "深色" } else { "浅色" }
        let hundredths = Int64(this.fontScale * 100.0 + 0.5)
        return "${scheme} ${hundredths / 100}.${(hundredths % 100) / 10}${hundredths % 10}x" +
            if (this.declared()) { "" } else { "（未声明）" }
    }
}

/// 宿主循环每轮调用一次：把平台声明发布给业务侧。幂等、O(1)、无分配。
public func cjguiOhosPublishSystemAppearance(packed: Int64): Unit {
    SYSTEM_APPEARANCE_PACKED = packed
}

/// 业务侧读取当前系统外观声明（未声明时为历史默认）。
public func cjguiOhosSystemAppearance(): CjguiOhosSystemAppearance {
    let packed = SYSTEM_APPEARANCE_PACKED
    let mode = packed >> 32
    let milli = packed & 0xFFFFFFFF
    let scale = Float64(milli) / 1000.0
    return CjguiOhosSystemAppearance(colorMode: mode, fontScale: if (scale > 0.0) { scale } else { 1.0 })
}

/// 当前打包值（业务侧用于"声明是否变了"的比较，避免浮点比较）。
public func cjguiOhosSystemAppearancePacked(): Int64 {
    return SYSTEM_APPEARANCE_PACKED
}

// 键盘遮挡几何的可选观察者（2026-11-13）。业务接缝在建控制器时注册；
// 宿主循环每轮把平台发布的键盘上沿送进来。未注册的普通消费者安全无操作，
// 不要求任何业务包实现新的必需符号。只有上沿值真正变化才通知，避免无刷新。
private var KEYBOARD_OVERLAY_OBSERVER: ?() -> Unit = None
private var KEYBOARD_OVERLAY_LAST_TOP: ?Float64 = None

public func cjguiOhosRegisterKeyboardOverlayObserver(observer: () -> Unit): Unit {
    KEYBOARD_OVERLAY_OBSERVER = Some(observer)
    KEYBOARD_OVERLAY_LAST_TOP = None
    cjguiOhosInfo("CjguiApp", "keyboard overlay observer registered")
}

/// 返回 true 表示观察者被调用（几何实际变化）。首轮只记录基线，不刷新。
public func cjguiOhosPollKeyboardOverlay(top: Float64): Bool {
    let previous = KEYBOARD_OVERLAY_LAST_TOP
    KEYBOARD_OVERLAY_LAST_TOP = Some(top)
    match (previous) {
        case Some(value) =>
            if (value == top) { return false }
            cjguiOhosInfo("CjguiApp", "keyboard overlay top changed ${value} -> ${top}")
        case None =>
            cjguiOhosInfo("CjguiApp", "keyboard overlay baseline top=${top}")
            return false
    }
    match (KEYBOARD_OVERLAY_OBSERVER) {
        case Some(observer) =>
            cjguiOhosInfo("CjguiApp", "keyboard overlay observer fired")
            observer(); return true
        case None =>
            cjguiOhosInfo("CjguiApp", "keyboard overlay changed without observer")
            return false
    }
}
