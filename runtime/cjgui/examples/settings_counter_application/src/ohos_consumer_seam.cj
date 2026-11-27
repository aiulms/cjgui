// 鸿蒙宿主与业务包之间的标准接缝（2026-11-09）。
//
// 平台宿主文件（entry/src/main/cangjie/ohos_app.cj，来自 SDK 模板）只依赖这组
// 函数：应用用自己的业务类型构造控制器/外部连接/生成区，宿主只负责 ingress、
// 应用循环、生命周期、传输与渲染。这样同一个 `ohos_app.cj` 可以被任何业务包
// 复用，SDK 建项时只替换业务包名，不需要改 native，也不需要复制作者的应用。
//
// 边界：
//   * 宿主不解释业务字段、动作或持久化格式；这些全部留在业务包里。
//   * 未初始化就调用返回安全默认值（不伪造成功）：文档状态返回空串、
//     settle 返回 false、生成区为空，宿主据此照常跑完生命周期。
package cjgui_settings_counter_application

import cjgui.*
import cjgui_shared_operation_core.*
import cjgui_ohos_transport.*

private var consumerDomain: ?CjguiSettingsCounterDomain = None
private var consumerController: ?CjguiSettingsCounterController = None
// 启动摘要由业务包产生、宿主负责打印（业务包不依赖平台日志通道）。
private var consumerStartupNote: String = ""

private func requireController(): ?CjguiSettingsCounterController {
    return consumerController
}

private func requireDomain(): ?CjguiSettingsCounterDomain {
    return consumerDomain
}

/// 业务包自己的授权文本与动作范围（外部连接准入的唯一依据）。
private func consumerAuthorization(): CjguiSharedOperationExternalAuthorization {
    return settingsCounterAuthorization()
}

/// 由宿主在应用循环开始时调用一次：建立业务域与控制器、恢复界面文档。
/// 返回的控制器交给平台宿主创建窗口；宿主不保留任何业务类型。
public func cjguiOhosConsumerInitialize(filesDir: String, exitRequest: () -> Unit): CjguiComposableUiController {
    let statePath: Option<String> = if (filesDir.size == 0) {
        None
    } else {
        Some("${filesDir}/settings_counter.state")
    }
    // 系统外观：宿主每轮把平台声明发布到平台包；控制器在建场景时读取并切换配色。
    settingsThemeDark = cjguiOhosSystemAppearance().dark()
    let domain = CjguiSettingsCounterDomain(persistPath: statePath)
    let snapshot = domain.counterSnapshot()
    var note = "settings state: ${domain.lastPersistReason} version=${snapshot.version} count=${snapshot.count}" 
    // 沙箱路径由平台提供；打开/预览/确认/保存/脏态/文件保护归公共 UI document
    // session，文档内容不与业务状态混存。
    let uiDocumentPath: Option<String> = match (statePath) {
        case Some(path) => Some("${path}.ui-document")
        case None => None
    }
    let controller = CjguiSettingsCounterController(domain, uiDocumentPath: uiDocumentPath,
        showExitApp: true, exitRequest: exitRequest)
    match (uiDocumentPath) {
        case Some(path) =>
            let startup = controller.beginUiDocumentStartup()
            note += "; ui document startup: ${startup} path=${path}"
        case None =>
            note += "; ui document startup skipped: no sandbox path"
    }
    consumerDomain = domain
    consumerController = controller
    consumerStartupNote = note
    return controller
}

/// 外部共同操作连接：领域、授权、owner 刷新提供者都来自业务包。
public func cjguiOhosConsumerExternalConnection(): CjguiSharedOperationExternalConnection {
    match (requireDomain()) {
        case Some(domain) => return CjguiSharedOperationExternalConnection(domain, consumerAuthorization(), domain)
        case None => throw IllegalStateException("consumer not initialized")
    }
}

/// 生成区（候选表/预览/提交票据）由业务控制器持有，宿主只注册它。
/// 返回 None 表示这个应用不提供运行时生成界面（纯手写起点）：宿主照常运行，
/// 只是不注册生成提供者、不接受生成候选——不是"声称成功"。
public func cjguiOhosConsumerGeneratedRegion(): ?CjguiGeneratedUiWindowRegion {
    match (requireController()) {
        case Some(controller) => return Some(controller.generatedUiRegion())
        case None => return None
    }
}

/// 公共 UI document 会话的提交结算：返回 true 表示终态变化、需要重绘状态。
public func cjguiOhosConsumerSettleDocument(): Bool {
    match (requireController()) {
        case Some(controller) => return controller.settleUiDocument()
        case None => return false
    }
}

public func cjguiOhosConsumerDocumentStatus(): String {
    match (requireController()) {
        case Some(controller) => return controller.uiDocumentStatus()
        case None => return ""
    }
}

/// 业务控制器挂起的语义焦点请求（屏外 reveal 导航）；宿主在 pump 后提交。
public func cjguiOhosConsumerTakePendingFocus(): ?String {
    match (requireController()) {
        case Some(controller) => return controller.takePendingFocusRequest()
        case None => return None
    }
}

/// 生成区有界工作量计数（诊断只读）。
public func cjguiOhosConsumerGeneratedDiagnostics(): String {
    match (requireController()) {
        case Some(controller) => return controller.generatedUiRegion().testWorkCounts()
        case None => return ""
    }
}

/// 关闭前准备：文档会话收尾原因（只会写日志，不改变业务状态）。
public func cjguiOhosConsumerPrepareShutdown(): String {
    match (requireController()) {
        case Some(controller) => return controller.prepareUiDocumentForShutdown()
        case None => return ""
    }
}

/// 启动摘要（状态装载 + 文档恢复结果），由宿主打印到平台日志。
public func cjguiOhosConsumerStartupNote(): String {
    return consumerStartupNote
}
