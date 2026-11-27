package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*
import std.fs.*
import std.unicode.*

/// 无参数启动的欢迎/起始控制器：新建项目、打开已有项目，或从内置示例模板开始。
///
/// 这是一个薄壳：真正打开项目后，所有控制器职责（场景刷新、事件、关闭确认、
/// 观察接口）都转发给同一个 `PrototypeHostController`；外部连接在 main 里一次创建
/// 并绑定稳定桥，欢迎态没有会话时桥以具名原因拒绝外部请求，项目打开后桥收养会话。
class PrototypeAppController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant &
    CjguiMacosApplicationExitDecisionProvider & CjguiMacosApplicationExitDecisionLifecycle {
    private var host: ?PrototypeHostController = None
    private var bridge: PrototypeHostBridge
    private var connection: ?CjguiSharedOperationExternalConnection = None
    private var window: ?CjguiComposableUiWindow = None
    private var revisionValue: Int64 = 1
    private let theme = CjguiComposableUiTheme.higLight()
    private var projectNameInput: String = ""
    private var locationInput: String = ""
    private var templateChoice: String = "blank-form"
    private var openPathInput: String = ""
    private var pendingOpenPath: String = ""
    private var message: String = "新建或打开一个原型项目后开始；界面由外部 AI 通过公开连接生成和修改。"

    init(bridge: PrototypeHostBridge) {
        this.bridge = bridge
        locationInput = prototypeDefaultProjectsDirectory()
        // 默认位置（$HOME 下）不存在则创建一次；用户自定义位置不受影响，仍具名校错。
        if (!prototypeIsExistingDirectory(locationInput)) {
            try {
                Directory.create(locationInput, recursive: true)
            } catch (_: Exception) {
                message = "默认项目目录无法创建：${locationInput}；请换一个位置"
            }
        }
        if (prototypeResolveBundledDirectory("prototype-templates").size == 0) {
            message = "模板目录不可用（app 包内 prototype-templates 缺失）：仍可按绝对路径打开已有项目。"
        }
    }

    /// 项目打开成功后由欢迎页调用：接管所有控制器职责。
    private func adoptHost(controller: PrototypeHostController): Unit {
        host = Some(controller)
        if (let Some(value) <- connection) {
            controller.attachConnection(value)
        }
        if (let Some(value) <- window) {
            controller.attachWindow(value)
        }
        refresh()
    }

    func hostController(): ?PrototypeHostController {
        return host
    }

    /// main 在创建外部连接后注入；项目打开时转交给真实控制器（AI 面板用）。
    func attachConnection(value: CjguiSharedOperationExternalConnection): Unit {
        connection = Some(value)
        if (let Some(controller) <- host) {
            controller.attachConnection(value)
        }
    }

    func sharedBridge(): PrototypeHostBridge {
        return bridge
    }

    // ——— main 泵循环需要的宿主接口：转发给当前控制器，欢迎态为安全空值 ———

    func observeSplitDemo(): Unit {
        if (let Some(controller) <- host) {
            controller.observeSplitDemo()
        }
    }

    func observeMeasurement(): Unit {
        if (let Some(controller) <- host) {
            controller.observeMeasurement()
        }
    }

    func enableMeasurement(): Unit {
        if (let Some(controller) <- host) {
            controller.enableMeasurement()
        }
    }

    func flushMeasurement(): Unit {
        if (let Some(controller) <- host) {
            controller.flushMeasurement()
        }
    }

    func settleDocument(): String {
        if (let Some(controller) <- host) {
            return controller.settleDocument()
        }
        return ""
    }

    func startupDocument(): String {
        if (let Some(controller) <- host) {
            return controller.startupDocument()
        }
        return ""
    }

    func startupStatus(): String {
        if (let Some(controller) <- host) {
            return controller.startupStatus()
        }
        return ""
    }

    func sessionStartupStatus(): String {
        if (let Some(controller) <- host) {
            return controller.sessionStartupStatus()
        }
        return "welcome"
    }

    func projectsPanelVisible(): Bool {
        if (let Some(controller) <- host) {
            return controller.projectsPanelVisible()
        }
        return false
    }

    /// 启动汇报用：当前连接区域的 accepted 结构版本；欢迎态恒为 -1（不汇报）。
    func regionAcceptedStructureVersion(): Int64 {
        if (let Some(controller) <- host) {
            return controller.regionForConnection().acceptedStructureVersion()
        }
        return -1
    }

    public func attachWindow(value: CjguiComposableUiWindow): Unit {
        window = Some(value)
        if (let Some(controller) <- host) {
            controller.attachWindow(value)
        } else {
            // 欢迎态没有 region 会话可挂：显式请求一次刷新，否则首帧永远不会排期
            // （直达路径由 region.attachWindow 触发首次请求）。
            value.requestRefresh()
        }
    }

    public func uiSceneVersion(): Int64 {
        if (let Some(controller) <- host) {
            return controller.uiSceneVersion()
        }
        return revisionValue
    }

    // ——— 场景刷新参与：项目打开前没有生成式区域，全部按“无可刷新”处理 ———

    public func beginSceneRefresh(): Bool {
        if (let Some(controller) <- host) {
            return controller.beginSceneRefresh()
        }
        // 欢迎态没有生成式区域事务：与“未实现 participant”的普通控制器同语义，
        // 直接允许本次刷新（返回 false 会整场拒绝导致空白窗口）。
        return true
    }

    public func prepareSceneRefresh(): Bool {
        if (let Some(controller) <- host) {
            return controller.prepareSceneRefresh()
        }
        return true
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        if (let Some(controller) <- host) {
            return controller.candidateSceneCommands()
        }
        return ArrayList<CjguiComposableUiCommand>()
    }

    public func commitSceneRefresh(): Unit {
        if (let Some(controller) <- host) {
            controller.commitSceneRefresh()
        }
    }

    public func rollbackSceneRefresh(): Unit {
        if (let Some(controller) <- host) {
            controller.rollbackSceneRefresh()
        }
    }

    public func rollbackSceneRefresh(reason: String): Unit {
        if (let Some(controller) <- host) {
            controller.rollbackSceneRefresh(reason)
        }
    }

    public func disposeSceneRefreshResources(): Unit {
        if (let Some(controller) <- host) {
            controller.disposeSceneRefreshResources()
        }
    }

    private func refresh(): Unit {
        revisionValue += 1
        if (let Some(value) <- window) {
            value.requestRefresh()
        }
    }

    // ——— 欢迎界面 ———

    public func buildUi(): CjguiComposableUiNode {
        if (let Some(controller) <- host) {
            return controller.buildUi()
        }
        return buildWelcome()
    }

    private func welcomeHeading(id: Int64, semanticId: String, text: String): CjguiComposableUiNode {
        return cjguiComposableText(id, semanticId, text, CjguiComposableUiStyle(fontSize: 14.0,
            fontWeight: 600, textColor: theme.heading.textColor, textMaxLines: 1, textOverflow: "ellipsis"))
    }

    private func welcomeBody(id: Int64, semanticId: String, text: String, maxLines!: Int64 = 3): CjguiComposableUiNode {
        return cjguiComposableText(id, semanticId, text, CjguiComposableUiStyle(fontSize: 12.0,
            textColor: theme.body.textColor, textMaxLines: maxLines, textOverflow: "ellipsis"))
    }

    private func welcomeFieldRow(id: Int64, semanticId: String, label: String, placeholder: String,
        value: String, fieldId: String, browseAction!: String = ""): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(id, semanticId,
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        row.add(cjguiComposableText(id + 1, "${semanticId}-label", label, CjguiComposableUiStyle(
            fontSize: 12.0, textColor: theme.body.textColor, fixedWidth: 64)))
        row.add(cjguiComposableTextInput(id + 2, "${semanticId}-input", placeholder, value, 1,
            theme.fieldStyle().boundStyle(growX: Some(1)), fieldId: fieldId, displayValueRole: "value"))
        if (browseAction.size > 0) {
            row.add(cjguiComposableButton(id + 3, "${semanticId}-browse", "浏览…", browseAction, -1,
                theme.actionStyle(quiet: true).boundStyle().style, semanticHelp: "打开目录选择"))
        }
        return row
    }

    /// 窄目录选择（实验公共入口）：把选中的目录写回对应输入并刷新。
    private func browseDirectoryInto(fieldId: String): CjguiComposableUiDispatchResult {
        if (let Some(value) <- window) {
            match (value.chooseDirectoryResult()) {
                case CjguiDirectoryChoice.Selected(path) =>
                    if (fieldId == "welcome-location") {
                        locationInput = path
                    } else if (fieldId == "welcome-open-path") {
                        openPathInput = path
                    }
                    refresh()
                case CjguiDirectoryChoice.Failed =>
                    message = "系统目录选择未完成。可手动输入目录路径。"
                    refresh()
                case CjguiDirectoryChoice.Cancelled => ()
            }
        }
        return CjguiComposableUiDispatchResult(true)
    }

    private func buildWelcome(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(100, "prototype-welcome-root",
            CjguiComposableUiStyle(background: theme.page.background, padding: 20, gap: 10, growX: 1, growY: 1,
                clipsContent: true))
        root.add(cjguiComposableText(101, "prototype-welcome-title", "CJGUI 通用原型宿主",
            CjguiComposableUiStyle(fontSize: 20.0, fontWeight: 600, textColor: theme.heading.textColor)))
        root.add(welcomeBody(102, "prototype-welcome-intro",
            "同一个应用承载不同领域的原型项目：字段、数据与动作来自项目声明，界面由外部 AI 经公开连接生成和续改，人在窗口里正常输入与操作。先新建或打开一个项目。"))
        // ——— 新建项目 ———
        let createCard = cjguiComposableVertical(110, "prototype-welcome-create",
            CjguiComposableUiStyle(gap: 8, growX: 1, padding: 12, cornerRadius: 8, background: theme.card.background,
                border: theme.card.border))
        createCard.add(welcomeHeading(111, "prototype-welcome-create-title", "新建项目"))
        createCard.add(welcomeBody(112, "prototype-welcome-create-help",
            "选择名称、位置与起点模板；模板会被复制成你自己的项目（示例模板包含可操作界面）。"))
        createCard.add(welcomeFieldRow(113, "prototype-welcome-name", "名称", "例如：书籍章节管理",
            projectNameInput, "welcome-name"))
        createCard.add(welcomeFieldRow(116, "prototype-welcome-location", "位置", "项目父目录（绝对路径）",
            locationInput, "welcome-location", browseAction: "PROTOTYPE_WELCOME_BROWSE_LOCATION"))
        let templateRow = cjguiComposableHorizontal(120, "prototype-welcome-templates",
            CjguiComposableUiStyle(gap: 6, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        templateRow.add(cjguiComposableText(121, "prototype-welcome-templates-label", "起点",
            CjguiComposableUiStyle(fontSize: 12.0, textColor: theme.body.textColor, fixedWidth: 64)))
        var templateButtonIndex: Int64 = 0
        for (choice in prototypeTemplateChoices()) {
            let selected = templateChoice == choice.id
            // 每个模板按钮一个稳定且互不相同的节点 id（重复 id 会整场拒绝）。
            templateRow.add(cjguiComposableButton(122 + templateButtonIndex,
                "prototype-welcome-template-${choice.id}",
                choice.label, "PROTOTYPE_WELCOME_TEMPLATE_${choice.id}", 0,
                theme.actionStyle(primary: selected).boundStyle().style, semanticHelp: choice.summary,
                ownerInteractionState: if (selected) {
                    CjguiComposableUiInteractionState.SELECTED
                } else {
                    CjguiComposableUiInteractionState.NONE
                }))
            templateButtonIndex += 1
        }
        createCard.add(templateRow)
        createCard.add(welcomeBody(132, "prototype-welcome-template-summary", prototypeTemplateSummary(
            templateChoice)))
        let createActionRow = cjguiComposableHorizontal(134, "prototype-welcome-create-actions",
            CjguiComposableUiStyle(gap: 8, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        createActionRow.add(cjguiComposableSpacer(135, "prototype-welcome-create-spacer"))
        createActionRow.add(cjguiComposableButton(136, "prototype-welcome-create-button", "新建项目",
            "PROTOTYPE_WELCOME_CREATE", -1, theme.actionStyle(primary: true).boundStyle().style,
            semanticHelp: "在所选位置按模板创建新项目"))
        createCard.add(createActionRow)
        root.add(createCard)
        // ——— 打开已有项目 ———
        let openCard = cjguiComposableVertical(140, "prototype-welcome-open",
            CjguiComposableUiStyle(gap: 8, growX: 1, padding: 12, cornerRadius: 8, background: theme.card.background,
                border: theme.card.border))
        openCard.add(welcomeHeading(141, "prototype-welcome-open-title", "打开已有项目"))
        openCard.add(welcomeFieldRow(142, "prototype-welcome-open-path", "路径", "项目根目录（绝对路径）",
            openPathInput, "welcome-open-path", browseAction: "PROTOTYPE_WELCOME_BROWSE_OPEN"))
        let openActionRow = cjguiComposableHorizontal(146, "prototype-welcome-open-actions",
            CjguiComposableUiStyle(gap: 8, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        openActionRow.add(cjguiComposableSpacer(147, "prototype-welcome-open-spacer"))
        openActionRow.add(cjguiComposableButton(148, "prototype-welcome-open-button", "打开项目",
            "PROTOTYPE_WELCOME_OPEN", -1, theme.actionStyle(primary: true).boundStyle().style,
            semanticHelp: "打开一个已存在的原型项目"))
        openCard.add(openActionRow)
        root.add(openCard)
        root.add(cjguiComposableText(160, "prototype-welcome-status", message, CjguiComposableUiStyle(
            fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 4, textOverflow: "ellipsis")))
        return root
    }

    private func prototypeTemplateSummary(id: String): String {
        for (choice in prototypeTemplateChoices()) {
            if (choice.id == id) {
                return "起点说明：${choice.summary}"
            }
        }
        return "起点说明：未知模板"
    }

    // ——— 事件 ———

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (let Some(controller) <- host) {
            return controller.applyUiEvent(event)
        }
        if (event.eventKind == 28) {
            if (event.node.fieldId == "welcome-name") {
                projectNameInput = event.text
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.fieldId == "welcome-location") {
                locationInput = event.text
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.fieldId == "welcome-open-path") {
                openPathInput = event.text
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == 27) {
            let action = event.node.actionName
            if (action.startsWith("PROTOTYPE_WELCOME_TEMPLATE_")) {
                templateChoice = action["PROTOTYPE_WELCOME_TEMPLATE_".size..]
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_WELCOME_CREATE") {
                let creation = prototypeCreateProject(locationInput.trim(), projectNameInput.trim(),
                    templateChoice)
                if (!creation.ok) {
                    message = "新建失败：${creation.reason}"
                    refresh()
                    return CjguiComposableUiDispatchResult(true)
                }
                return openProjectAtPath(creation.projectPath)
            }
            if (action == "PROTOTYPE_WELCOME_BROWSE_LOCATION") {
                return browseDirectoryInto("welcome-location")
            }
            if (action == "PROTOTYPE_WELCOME_BROWSE_OPEN") {
                return browseDirectoryInto("welcome-open-path")
            }
            if (action == "PROTOTYPE_WELCOME_OPEN") {
                return openProjectAtPath(openPathInput.trim())
            }
            return CjguiComposableUiDispatchResult(false)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    /// 打开（或新建后打开）一个项目：只做路径校验并登记待打开请求；真正的会话构造
    /// 与接管延迟到 `consumePendingOpen`（主泵循环的两个回合之间执行）。事件可能在
    /// 一次场景刷新的 begin/commit 之间派发，若当场换控制器，本轮刷新的 participant
    /// 配对会跨到新控制器上（begin 落在欢迎态、commit 落在项目态），把区域事务留成
    /// 不配对状态；回合之间没有在途刷新，切换是原子的。
    private func openProjectAtPath(path: String): CjguiComposableUiDispatchResult {
        if (path.size == 0) {
            message = "项目路径不能为空"
            refresh()
            return CjguiComposableUiDispatchResult(true)
        }
        if (!path.startsWith("/")) {
            message = "项目路径必须是绝对路径：${path}"
            refresh()
            return CjguiComposableUiDispatchResult(true)
        }
        if (!prototypeIsExistingDirectory(path)) {
            message = "项目目录不存在或不可读：${path}"
            refresh()
            return CjguiComposableUiDispatchResult(true)
        }
        message = "正在打开 ${path} …"
        pendingOpenPath = path
        refresh()
        return CjguiComposableUiDispatchResult(true)
    }

    /// 主泵循环每回合调用：有待打开请求且尚未接管时，在回合边界完成构造与接管。
    func consumePendingOpen(): Unit {
        if (pendingOpenPath.size == 0) {
            return
        }
        let path = pendingOpenPath
        pendingOpenPath = ""
        if (host.isSome()) {
            return
        }
        let controller = try {
            PrototypeHostController(path, sharedBridge: bridge)
        } catch (error: Exception) {
            message = "项目打开被拒绝：${error.message}；保留当前状态"
            refresh()
            return
        }
        adoptHost(controller)
        message = "已打开项目：${path}（连接目标第 ${bridge.generation()} 代）"
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        if (let Some(controller) <- host) {
            return controller.rejectUiEvent(eventKind, nodeId)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (let Some(controller) <- host) {
            return controller.requestWindowClose()
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func requestApplicationExit(): Bool {
        if (let Some(controller) <- host) {
            return controller.requestApplicationExit()
        }
        // 欢迎态没有业务会话，退出不会丢失任何草稿。
        return true
    }

    public func applicationExitDidCommit(): Unit {
        if (let Some(controller) <- host) {
            controller.applicationExitDidCommit()
        }
    }

    public func applicationExitDidCancel(): Unit {
        if (let Some(controller) <- host) {
            controller.applicationExitDidCancel()
        }
    }
}
