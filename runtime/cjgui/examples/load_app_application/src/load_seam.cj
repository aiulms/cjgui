// 负载夹具的宿主接缝：平台模板 ohos_app.cj 只调用这些函数。
//
// 与设置示例的差别就是"业务替换"本身：不同的字段/规则/布局、不同的 capability
// 文本，没有一行 native、没有一个框架内部符号需要修改。
package cjgui_load_app_application

import cjgui.*
import cjgui_shared_operation_core.*
import cjgui_ohos_transport.*
import std.collection.*
import std.env.*

private var loadDomain: ?CjguiLoadDomain = None
private var loadController: ?CjguiLoadController = None
private var loadStartupNote: String = ""

/// 系统外观通道（2026-11-10）：页面把用户的深色模式与文字缩放**声明**给平台桥，
/// 宿主循环发布到平台包，本接缝只读当前值并在建立场景时使用。没有声明时保持
/// 框架默认：-1 未知（沿用深色主题）、1.0 不缩放——不猜用户设置，也不让
/// "没有这个通道"变成一次几何变化。

public struct CjguiLoadAppearance {
    public let dark: Bool
    public let fontScale: Float64
    public let declared: Bool
    public init(dark!: Bool = true, fontScale!: Float64 = 1.0, declared!: Bool = false) {
        this.dark = dark
        this.fontScale = fontScale
        this.declared = declared
    }
    public func describe(): String {
        let scheme = if (this.dark) { "深色" } else { "浅色" }
        // 定点两位小数：浮点直接插值会打成 1.500000x（实测），读起来像原始数值。
        let hundredths = Int64(this.fontScale * 100.0 + 0.5)
        let scale = "${hundredths / 100}.${(hundredths % 100) / 10}${hundredths % 10}x"
        return "${scheme} ${scale}${if (this.declared) { "" } else { "（未声明）" }}"
    }
}

func loadAppearancePacked(): Int64 {
    return cjguiOhosSystemAppearancePacked()
}

func loadSystemAppearance(): CjguiLoadAppearance {
    let packed = loadAppearancePacked()
    let mode = packed >> 32
    let milli = packed & 0xFFFFFFFF
    let scale = Float64(milli) / 1000.0
    return CjguiLoadAppearance(dark: mode != 1, fontScale: if (scale > 0.0) { scale } else { 1.0 },
        declared: mode >= 0)
}

public func cjguiOhosConsumerInitialize(filesDir: String, exitRequest: () -> Unit): CjguiComposableUiController {
    cjguiOhosInfo("CjguiLoad", "PROTO_BUILD_12 consumer-init")
    // 负载夹具的诊断开关：打开框架已有的输入链路追踪（每个输入的 received/dequeue 时刻），
    // 供「入队→owner→提交」两段延迟测量。只影响日志，不影响调度或业务。
    try { setVariable("CJGUI_INPUT_LINK_TRACE", "1") } catch (_: Exception) {}
    let _ = exitRequest
    let _ = filesDir
    let domain = CjguiLoadDomain()
    let snapshot = domain.snapshot()
    let appearance = loadSystemAppearance()
    let controller = CjguiLoadController(domain, appearance: appearance)
    loadDomain = domain
    loadController = controller
    loadStartupNote = "load fixture: version=${snapshot.version} count=${snapshot.count} " +
        "fields=${snapshot.fields.size}; appearance=${appearance.describe()}; " +
        "generated region: disabled (handwritten only)"
    return controller
}

public func loadAuthorization(): CjguiSharedOperationExternalAuthorization {
    let all = ArrayList<Int64>()
    return CjguiSharedOperationExternalAuthorization("负载夹具本地客户端", "cjgui-load-agent-20261110",
        ArrayList<CjguiSharedOperationExternalActionScope>([
            CjguiSharedOperationExternalActionScope("GET_CONTEXT", all, true),
            CjguiSharedOperationExternalActionScope("GET_CHANGES", all, true),
            CjguiSharedOperationExternalActionScope("BUMP", all, true),
            CjguiSharedOperationExternalActionScope("SET_BUMP_ENABLED", all, true),
            CjguiSharedOperationExternalActionScope("EDIT_FIELD", all, true),
            // 数字输入的写入口径：与人类输入同一个 domain 动作、同一版本契约。
            CjguiSharedOperationExternalActionScope("SET_COUNT", all, true),
            CjguiSharedOperationExternalActionScope("SET_TREE_NODE", all, true),
            // 公开动作：滑块可见性/紧凑布局经统一 owner 入口（转移入口计数）。
            CjguiSharedOperationExternalActionScope("TOGGLE_SLIDER", all, true),
            CjguiSharedOperationExternalActionScope("COMPACT_ON", all, true),
            CjguiSharedOperationExternalActionScope("COMPACT_OFF", all, true),
            // 只读界面发现：外部调用方先"看见"手写界面（节点/字段/动作/坐标），
            // 再决定要不要动作。它不写业务，也不需要生成提供者。
            CjguiSharedOperationExternalActionScope("GET_UI_STRUCTURE", all, true)
        ]))
}


public func cjguiOhosConsumerStartupNote(): String {
    return loadStartupNote
}

public func cjguiOhosConsumerExternalConnection(): CjguiSharedOperationExternalConnection {
    match (loadDomain) {
        case Some(domain) => return CjguiSharedOperationExternalConnection(domain, loadAuthorization(), domain)
        case None => throw IllegalStateException("reading consumer not initialized")
    }
}

/// 本应用只提供手写界面：不注册运行时生成提供者（宿主据此跳过，不伪称支持）。
public func cjguiOhosConsumerGeneratedRegion(): ?CjguiGeneratedUiWindowRegion {
    return None
}

public func cjguiOhosConsumerSettleDocument(): Bool { return false }

public func cjguiOhosConsumerDocumentStatus(): String { return "界面文档：未启用（纯手写应用）" }

public func cjguiOhosConsumerTakePendingFocus(): ?String { return None }

public func cjguiOhosConsumerGeneratedDiagnostics(): String { return "" }

public func cjguiOhosConsumerPrepareShutdown(): String { return "界面文档：未启用（纯手写应用）" }
