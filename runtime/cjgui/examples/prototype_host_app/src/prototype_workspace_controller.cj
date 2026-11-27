package cjgui_prototype_host

import cjgui.*
import std.collection.*
import std.convert.*
import std.env.*

/// 宿主可显式声明紧凑布局（手机/窄窗）。这是布局提示，不是第二套
/// target/owner 状态；默认 false，桌面仍按内容宽度自动判断。
var PROTOTYPE_WORKSPACE_COMPACT_LAYOUT: Bool = false

func prototypeWorkspaceSetCompactLayout(value: Bool): Unit {
    PROTOTYPE_WORKSPACE_COMPACT_LAYOUT = value
}

/// 单窗口工作区控制器（实验）：手写区域外壳 + 每区域自己的生成式区域。
/// 本阶段先挂载详情区域的生成式区域；导航/任务/活动用同一实体 owner 的手写列表。
class PrototypeWorkspaceController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    private let workspace: PrototypeWorkspace
    private let session: PrototypeWorkspaceSession
    private var revisionValue: Int64 = 1
    private var statusMessage: String = "工作区已打开"
    private var window: ?CjguiComposableUiWindow = None
    private var detailAttached: Bool = false
    private var startupHandled: HashSet<String> = HashSet<String>()
    private var workSession: ?CjguiComposableUiWorkSession = None
    private var firstCloseAttempt: Bool = false
    private var sessionStatus: String = "new"
    private var exitRequest: ?() -> Unit = None
    private var projectSwitchRequest: ?() -> Unit = None
    private var keyboardOverlayTopProvider: ?() -> Float64 = None
    private var keyboardOverlayOpen: Bool = false
    private var projectImportHandler: ?(String, String) -> PrototypeProjectBundleResult = None
    private var projectExportHandler: ?() -> PrototypeProjectBundleResult = None

    init(workspace: PrototypeWorkspace) {
        this.workspace = workspace
        this.session = PrototypeWorkspaceSession(workspace, false)
        let loaded = CjguiComposableUiWorkSession(workspace.sessionPath, PROTOTYPE_WORKSPACE_SESSION_SCHEMA,
            16 * 1024 * 1024, { text => prototypeWorkspaceSessionValidate(text) })
        this.workSession = Some(loaded)
        let read = loaded.load()
        if (read.ok) {
            let parsed = prototypeParseWorkspaceSession(workspace, read.payload)
            if (parsed.ok) {
                let state = parsed.state.getOrThrow()
                let (restored, reason) = prototypeRestoreWorkspaceSessionState(this.session, state)
                if (restored) {
                    sessionStatus = "restored"
                } else {
                    sessionStatus = "refused:${reason}"
                }
            } else {
                sessionStatus = "refused:${parsed.reason}"
            }
        } else if (read.reason == "file_read_failed") {
            sessionStatus = "new"
        } else {
            sessionStatus = "refused:${read.reason}"
        }
        if (this.session.region("detail").isSome()) {
            statusMessage = "工作区已打开：${workspace.entities.size} 实体 / ${workspace.regions.size} 区域（会话 ${sessionStatus}）"
        }
    }

    func workspaceDeclaration(): PrototypeWorkspace {
        return workspace
    }

    func workspaceSession(): PrototypeWorkspaceSession {
        return session
    }

    /// A host that owns an ability/window lifetime supplies this callback.
    /// The shared controller still decides whether closing is allowed.
    public func attachExitRequest(request: () -> Unit): Unit {
        exitRequest = Some(request)
    }

    public func attachProjectSwitchRequest(request: () -> Unit): Unit {
        projectSwitchRequest = Some(request)
    }

    /// Platform keyboard geometry: the top edge of the software keyboard in
    /// window coordinates, or a negative value when it is closed. The shared
    /// layout owns the resulting visible-height change; the platform never
    /// hard-codes a keyboard size.
    public func attachKeyboardOverlayTopProvider(provider: () -> Float64): Unit {
        keyboardOverlayTopProvider = Some(provider)
    }

    /// Platform project storage hooks. The shared controller never decides a
    /// sandbox path; it only forwards the public bundle entry.
    public func attachProjectTransfer(
        importHandler: (String, String) -> PrototypeProjectBundleResult,
        exportHandler: () -> PrototypeProjectBundleResult): Unit {
        projectImportHandler = Some(importHandler)
        projectExportHandler = Some(exportHandler)
    }

    public func importProjectBundle(bundle: String, name: String): PrototypeProjectBundleResult {
        return match (projectImportHandler) {
            case Some(handler) => handler(bundle, name)
            case None => PrototypeProjectBundleResult(false, "project_import_unavailable")
        }
    }

    public func exportProjectBundle(): PrototypeProjectBundleResult {
        return match (projectExportHandler) {
            case Some(handler) => handler()
            case None => PrototypeProjectBundleResult(false, "project_export_unavailable")
        }
    }

    /// Called by a host when the platform keyboard geometry changed. The
    /// controller only moves the detail viewport so the generated action row
    /// stays reachable; the text session, draft, focus and selection are not
    /// rebuilt.

    /// 只读诊断：键盘开合、遮挡带、紧凑模式与窗口内容尺寸。
    public func keyboardOverlayDiagnostics(): String {
        let inset = keyboardOverlayInset()
        let bounds = match (window) {
            case Some(value) => match (value.contentBounds()) {
                case Some(b) => "${b.width}x${b.height}"
                case None => "none"
            }
            case None => "no-window"
        }
        return "open=${keyboardOverlayOpen} inset=${inset} compact=${compactLayout()} bounds=${bounds}"
    }

    public func keyboardOverlayDidChange(): Unit {
        let open = keyboardOverlayInset() > 0
        if (open != keyboardOverlayOpen) {
            keyboardOverlayOpen = open
        }
        refresh()
    }

    private func keyboardOverlayInset(): Int64 {
        let top = match (keyboardOverlayTopProvider) {
            case Some(provider) => provider()
            case None => return 0
        }
        if (top < 0.0) {
            return 0
        }
        match (window) {
            case Some(value) =>
                match (value.contentBounds()) {
                    case Some(bounds) =>
                        let topValue = Int64(top)
                        return if (topValue >= bounds.height) { 0 } else { bounds.height - topValue }
                    case None => return 0
                }
            case None => return 0
        }
    }

    /// 外部命令/区域动作完成后，控制器统一重绑 owner 引用并通知窗口刷新。
    public func workspaceDidChange(): Unit {
        rebindAll()
        syncNavigationSelection()
        refresh()
    }

    public func uiSceneVersion(): Int64 {
        return revisionValue + session.revisionValue
    }

    private func refresh(): Unit {
        revisionValue += 1
        if (let Some(value) <- window) {
            value.requestRefresh()
        }
    }

    /// 区域 UI 文档必须在窗口/场景事务空闲后按主泵边界载入；不在构造/attach 中
    /// 同步导入，否则生成区域尚未挂载，beginStartup 会被拒绝。
    public func startupDocuments(): Bool {
        var began = false
        for (runtime in session.regions) {
            if (runtime.region.acceptedStructureVersion() > 0 || startupHandled.contains(runtime.declaration.id)) {
                continue
            }
            if (runtime.workspace.startupPending() || !runtime.region.sceneTransactionIdle()) {
                continue
            }
            let result = runtime.workspace.beginStartup(runtime.declaration.uiDocumentPath)
            getStdErr().flush()
            startupHandled.add(runtime.declaration.id)
            began = true
        }
        if (began) {
            refresh()
        }
        return began
    }

    public func settleDocuments(): Bool {
        var changed = false
        for (runtime in session.regions) {
            if (!runtime.workspace.startupPending()) {
                continue
            }
            let result = runtime.workspace.finish()
            getStdErr().flush()
            if (runtime.region.acceptedStructureVersion() > 0) {
                changed = true
            }
        }
        if (changed) {
            refresh()
        }
        return changed
    }

    public func buildUi(): CjguiComposableUiNode {
        let theme = session.theme
        let root = cjguiComposableVertical(1, "workspace-root",
            CjguiComposableUiStyle(background: theme.page.background, padding: 10, gap: 8, growX: 1, growY: 1,
                clipsContent: true))
        root.add(buildHeader(theme))
        if (workspace.commands.size > 0) {
            root.add(buildCommandBar(theme))
        }
        let compact = compactLayout()
        let keyboardInset = if (compact) { keyboardOverlayInset() } else { 0 }
        let body = if (compact) {
            cjguiComposableVertical(2, "workspace-body",
                CjguiComposableUiStyle(gap: 8, growX: 1, growY: 1))
        } else {
            cjguiComposableHorizontal(2, "workspace-body",
                CjguiComposableUiStyle(gap: 10, growX: 1, growY: 1,
                    alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
        }
        if (let Some(nav) <- firstRegionByLayout("left")) {
            // While the software keyboard is up on a phone, the navigation
            // list yields its fixed band to the focused form instead of
            // squeezing the edit surface below the keyboard.
            if (!(compact && keyboardInset > 0)) {
                body.add(buildListPane(theme, nav, if (compact) { 0 } else { 230 },
                    fixedHeight: if (compact) { 220 } else { 0 }))
            }
        }
        if (let Some(center) <- firstRegionByLayout("center")) {
            body.add(buildListPane(theme, center, 0))
        }
        if (let Some(detail) <- detailRuntime()) {
            body.add(buildDetailPane(theme, detail, if (compact) { 0 } else { 380 }))
        }
        root.add(body)
        if (let Some(bottom) <- firstRegionByLayout("bottom")) {
            // 底部区域也可声明 view=form：与右侧表单共享同一实体 owner，
            // 只读声明仍由该区域自己的 binding 执行，不因共享而放宽。
            // 表单底部区域在键盘打开时仍保留：它的字段可能正是当前编辑目标，
            // 把整个区域移出投影会让编辑节点消失、上下文退役。压缩为窄带，
            // 让 detail 表单保住完整字段与行动行；列表型底部区域仍按原语义让位。
            if (bottom.declaration.viewKind == "form") {
                let bottomHeight = if (compact) {
                    if (keyboardInset > 0) { 120 } else { 220 }
                } else {
                    240
                }
                root.add(buildDetailPane(theme, bottom, 0, fixedHeight: bottomHeight))
            } else if (!(compact && keyboardInset > 0)) {
                root.add(buildListPane(theme, bottom, 0, fixedHeight: 240))
            }
        }
        root.add(cjguiComposableText(900, "workspace-status", statusMessage,
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 2,
                textOverflow: "ellipsis")))
        if (keyboardInset > 0) {
            // Reserve the platform keyboard's covered band at the root so
            // growable panes and their scroll viewports end above it.
            root.add(cjguiComposableVertical(901, "workspace-keyboard-inset",
                CjguiComposableUiStyle(fixedHeight: keyboardInset)))
        }
        getStdErr().flush()
        return root
    }

    private func findRuntime(regionId: String): ?PrototypeWorkspaceRegionRuntime {
        return session.region(regionId)
    }

    private func firstRegionByLayout(layout: String): ?PrototypeWorkspaceRegionRuntime {
        for (runtime in session.regions) {
            if (runtime.declaration.layout == layout) {
                return Some(runtime)
            }
        }
        return None
    }

    /// 详情/表单区域按 layout=right 选择；没有 right 时退回首个 form 区域。
    /// 不按 tasks/projects 等业务 region id 查找。
    private func detailRuntime(): ?PrototypeWorkspaceRegionRuntime {
        if (let Some(found) <- firstRegionByLayout("right")) {
            return Some(found)
        }
        for (runtime in session.regions) {
            if (runtime.declaration.viewKind == "form") {
                return Some(runtime)
            }
        }
        return None
    }

    private func buildCommandBar(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let bar = cjguiComposableHorizontal(20, "workspace-commands",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        var index: Int64 = 0
        for (command in workspace.commands) {
            bar.add(cjguiComposableButton(21 + index, "workspace-command-${command.name}", command.label,
                "WS_COMMAND:${command.name}", index,
                CjguiComposableUiStyle(fixedWidth: 120, fixedHeight: 28, textColor: theme.heading.textColor)))
            index += 1
        }
        return bar
    }

    private func compactLayout(): Bool {
        if (PROTOTYPE_WORKSPACE_COMPACT_LAYOUT) {
            return true
        }
        match (window) {
            case Some(value) =>
                match (value.contentBounds()) {
                    case Some(bounds) => return bounds.width < 700
                    case None => return false
                }
            case None => return false
        }
    }

    private func buildHeader(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        if (compactLayout()) {
            let header = cjguiComposableVertical(10, "workspace-header",
                CjguiComposableUiStyle(gap: 6, growX: 1))
            let titleRow = cjguiComposableHorizontal(15, "workspace-title-row",
                CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
            titleRow.add(cjguiComposableText(11, "workspace-title", workspace.title,
                CjguiComposableUiStyle(fontSize: 16.0, fontWeight: 600,
                    textColor: theme.heading.textColor, growX: 1)))
            titleRow.add(cjguiComposableButton(12, "workspace-theme", "浅色/深色", "WS_THEME", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
            header.add(titleRow)
            let actionRow = cjguiComposableHorizontal(16, "workspace-action-row",
                CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
            actionRow.add(cjguiComposableButton(13, "workspace-save-ui", "保存界面", "WS_SAVE_UI", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
            actionRow.add(cjguiComposableButton(14, "workspace-save-session", "保存会话", "WS_SAVE_SESSION", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
            if (projectSwitchRequest.isSome()) {
                actionRow.add(cjguiComposableButton(18, "workspace-switch-project", "项目", "WS_SWITCH_PROJECT", -1,
                    CjguiComposableUiStyle(fixedWidth: 72, fixedHeight: 28, textColor: theme.heading.textColor)))
            }
            if (exitRequest.isSome()) {
                actionRow.add(cjguiComposableButton(17, "workspace-exit", "退出", "WS_EXIT", -1,
                    CjguiComposableUiStyle(fixedWidth: 72, fixedHeight: 28, textColor: theme.heading.textColor)))
            }
            header.add(actionRow)
            return header
        }
        let header = cjguiComposableHorizontal(10, "workspace-header",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        header.add(cjguiComposableText(11, "workspace-title", workspace.title,
            CjguiComposableUiStyle(fontSize: 16.0, fontWeight: 600, textColor: theme.heading.textColor,
                growX: 1)))
        header.add(cjguiComposableButton(12, "workspace-theme", "浅色/深色", "WS_THEME", -1,
            CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
        header.add(cjguiComposableButton(13, "workspace-save-ui", "保存界面", "WS_SAVE_UI", -1,
            CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
        header.add(cjguiComposableButton(14, "workspace-save-session", "保存会话", "WS_SAVE_SESSION", -1,
            CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
        if (projectSwitchRequest.isSome()) {
            header.add(cjguiComposableButton(18, "workspace-switch-project", "项目", "WS_SWITCH_PROJECT", -1,
                CjguiComposableUiStyle(fixedWidth: 72, fixedHeight: 28, textColor: theme.heading.textColor)))
        }
        if (exitRequest.isSome()) {
            header.add(cjguiComposableButton(17, "workspace-exit", "退出", "WS_EXIT", -1,
                CjguiComposableUiStyle(fixedWidth: 72, fixedHeight: 28, textColor: theme.heading.textColor)))
        }
        return header
    }

    private func relatedListIndices(entityId: String): ArrayList<Int64> {
        let result = ArrayList<Int64>()
        let navigation = match (firstRegionByLayout("left")) {
            case Some(value) => value
            case None =>
                if (session.regions.size == 0) {
                    return result
                }
                session.regions[0]
        }
        if (navigation.declaration.entityId == entityId) {
            let domain = session.domain.domain(entityId).getOrThrow()
            var archiveField = ""
            var archiveValue = ""
            for (command in workspace.commands) {
                if (command.kind == "archive" && command.entityId == entityId) {
                    archiveField = command.field
                    archiveValue = command.value
                }
            }
            var index: Int64 = 0
            while (index < domain.recordCount()) {
                var hidden = false
                if (archiveField.size > 0 && archiveValue.size > 0 && index < domain.objectCount()) {
                    hidden = domain.objectAt(index).appliedText(archiveField) == archiveValue
                }
                if (!hidden) {
                    result.add(index)
                }
                index += 1
            }
            return result
        }
        // 从 relation 推导 filtering 字段，不硬编码 tasks/projects 名称。
        for (relation in workspace.relations) {
            let parts = relation.source.split(".")
            let target = relation.target.split(".")
            if (parts.size != 2 || target.size != 2) {
                continue
            }
            if (parts[0] != entityId || target[0] != navigation.declaration.entityId) {
                continue
            }
            return session.domain.relatedIndices(entityId, parts[1], target[0], target[1])
        }
        let domain = session.domain.domain(entityId).getOrThrow()
        var index: Int64 = 0
        while (index < domain.objectCount()) {
            result.add(index)
            index += 1
        }
        return result
    }

    private func regionIndex(regionId: String): Int64 {
        var index: Int64 = 0
        while (index < session.regions.size) {
            if (session.regions[index].declaration.id == regionId) {
                return index
            }
            index += 1
        }
        return 0
    }

    private func listIndicesForRuntime(runtime: PrototypeWorkspaceRegionRuntime): ArrayList<Int64> {
        if (runtime.declaration.layout == "bottom") {
            let all = ArrayList<Int64>()
            let domain = session.domain.domain(runtime.declaration.entityId).getOrThrow()
            var index: Int64 = 0
            while (index < domain.recordCount()) {
                all.add(index)
                index += 1
            }
            return all
        }
        return relatedListIndices(runtime.declaration.entityId)
    }

    private func buildListPane(theme: CjguiComposableUiTheme, runtime: PrototypeWorkspaceRegionRuntime,
        fixedWidth: Int64, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        let regionId = runtime.declaration.id
        let base = 10000 * (regionIndex(regionId) + 1)
        let pane = cjguiComposableVertical(base + 1, "workspace-pane-${regionId}",
            CjguiComposableUiStyle(gap: 6, padding: 8, cornerRadius: 6, background: theme.card.background,
                border: theme.card.border, fixedWidth: fixedWidth, fixedHeight: fixedHeight,
                growX: if (fixedWidth > 0) { 0 } else { 1 }, growY: if (fixedHeight > 0) { 0 } else { 1 }))
        pane.add(cjguiComposableText(base + 2, "workspace-pane-title-${regionId}", runtime.declaration.title,
            CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600, textColor: theme.heading.textColor)))
        let domain = match (session.domain.domain(runtime.declaration.entityId)) {
            case Some(value) => value
            case None => return pane
        }
        let indices = listIndicesForRuntime(runtime)
        if (indices.size == 0) {
            pane.add(cjguiComposableText(base + 3, "workspace-empty-${regionId}", "当前没有记录",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
            return pane
        }
        let rows = cjguiComposableVertical(base + 4, "workspace-rows-${regionId}",
            CjguiComposableUiStyle(gap: 4, growX: 1))
        var row: Int64 = 0
        for (index in indices) {
            let record = match (domain.recordAt(index)) {
                case Some(value) => value
                case None => continue
            }
            let selected = domain.activeIndex() == index
            var title = record.title
            let entity = runtime.project
            var fieldIndex: Int64 = 0
            if (index < domain.objectCount()) {
                for (field in entity.fields) {
                    if (field.id == entity.recordSet.titleField || field.propertyName() == entity.recordSet.titleField) {
                        title = domain.objectAt(index).appliedText(field.id)
                    }
                    fieldIndex += 1
                }
            }
            let label = "${if (selected) { "● " } else { "" }}${title}"
            let action = "WS_SELECT:${runtime.declaration.entityId}:${index}"
            rows.add(cjguiComposableButton(base + 10 + row, "workspace-row-${regionId}-${row}", label, action,
                runtime.declaration.id.hashCode() + row,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: if (selected) { theme.heading.textColor } else { theme.body.textColor })))
            row += 1
        }
        let scroll = cjguiComposableScrollArea(base + 5, "workspace-list-scroll-${regionId}",
            runtime.listViewport, CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true))
        scroll.add(rows)
        pane.add(scroll)
        // 每个列表区域也挂自己的生成节点：AI 可以为导航/列表生成结构，
        // 不覆盖手写选择列表；区域事件由各自生成区域认领。
        pane.add(runtime.region.buildNode(feedback: runtime.binding.formFeedback()))
        return pane
    }

    private func buildDetailPane(theme: CjguiComposableUiTheme, runtime: PrototypeWorkspaceRegionRuntime,
        fixedWidth: Int64, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        let base = 10000 * (regionIndex(runtime.declaration.id) + 1)
        let pane = cjguiComposableVertical(base + 1, "workspace-detail",
            CjguiComposableUiStyle(gap: 6, padding: 8, cornerRadius: 6, background: theme.card.background,
                border: theme.card.border, fixedWidth: fixedWidth, fixedHeight: fixedHeight,
                growX: if (fixedWidth > 0) { 0 } else { 1 },
                growY: if (fixedHeight > 0) { 0 } else { 1 },
                // 横排里的右侧表单由子项自己的 alignY 负责交叉轴拉伸；
                // 只写 growY 只会得到自然高度，行动行便被卡片边界裁掉。
                alignY: if (fixedHeight > 0) { CJGUI_COMPOSABLE_UI_ALIGN_START } else { CJGUI_COMPOSABLE_UI_ALIGN_STRETCH }))
        // 生成表单已有标题标签时不再叠加手写标题；语义名称保留在区域节点上。
        pane.semanticLabel = runtime.declaration.title
        if (runtime.region.acceptedStructureVersion() == 0) {
            pane.add(cjguiComposableText(base + 2, "workspace-detail-title", runtime.declaration.title,
                CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600, textColor: theme.heading.textColor)))
        }
        getStdErr().flush()
        if (runtime.region.acceptedStructureVersion() == 0) {
            pane.add(cjguiComposableText(base + 3, "workspace-detail-empty", "暂无详情布局；可由 AI 生成或等待载入 UI 文档",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3)))
        }
        // 即使当前结构为空也挂载生成区域节点：启动导入的候选场景需要该区域
        // 已在渲染树里，否则 prepare/commit 永远没有目标。详情区域包有界滚动，
        // 避免窄窗表单被活动区裁切；高区命名空间避开生成节点数值 id。
        let detailScroll = cjguiComposableScrollArea(9000000 + base + 4, "workspace-detail-scroll",
            runtime.listViewport, CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true))
        detailScroll.add(runtime.region.buildNode(feedback: runtime.binding.formFeedback()))
        pane.add(detailScroll)
        return pane
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        // 每个可见区域都用自己的生成区域认领事件；命中第一个即返回，
        // 不让一个事件被多个区域处理，也不引入第二套路由状态。
        for (runtime in session.regions) {
            if (let Some(generated) <- runtime.region.handleEventIfClaimed(event)) {
                if (generated.didApply) {
                    refresh()
                }
                return generated
            }
        }
        if (event.eventKind == 27) {
            let action = event.node.actionName
            if (action.startsWith("WS_COMMAND:")) {
                let commandName = action[11..]
                let outcome = prototypeExecuteWorkspaceCommand(session, commandName)
                rebindAll()
                syncNavigationSelection()
                statusMessage = if (outcome.applied) {
                    "${commandName}：${outcome.reason}"
                } else {
                    "${commandName} 被拒绝：${outcome.reason}"
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_THEME") {
                session.setDark(!session.dark)
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_SAVE_SESSION") {
                statusMessage = saveWorkspaceSession()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_SAVE_UI") {
                statusMessage = saveUiDocuments()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_SWITCH_PROJECT") {
                let result = requestWindowClose()
                if (result.shouldClose) {
                    if (let Some(request) <- projectSwitchRequest) {
                        request()
                    }
                }
                return result
            }
            if (action == "WS_EXIT") {
                let result = requestWindowClose()
                if (result.shouldClose) {
                    if (let Some(request) <- exitRequest) {
                        request()
                    }
                }
                return result
            }
            if (action.startsWith("WS_SELECT:")) {
                let parts = action.split(":")
                if (parts.size == 3) {
                    let entityId = parts[1]
                    let index = try { Int64.parse(parts[2]) } catch (_: Exception) { -1 }
                    if (index >= 0) {
                        let domain = match (session.domain.domain(entityId)) {
                            case Some(value) => value
                            case None => return CjguiComposableUiDispatchResult(true)
                        }
                        if (domain.selectRecordIndex(index)) {
                            rebindEntity(entityId)
                            ensureDependentSelection()
                            statusMessage = "已选择 ${entityId} 第 ${index + 1} 项"
                            refresh()
                        }
                    }
                }
                return CjguiComposableUiDispatchResult(true)
            }
        }
        return CjguiComposableUiDispatchResult(false)
    }

    private func rebindAll(): Unit {
        for (runtime in session.regions) {
            runtime.binding.rebind()
        }
    }

    /// 归档等命令后，若导航当前记录不在可见集合内，选择第一条可见记录；
    /// 任务/详情列表随后按新的导航选择重新过滤。
    private func syncNavigationSelection(): Unit {
        if (let Some(nav) <- firstRegionByLayout("left")) {
            let domain = match (session.domain.domain(nav.declaration.entityId)) {
                case Some(value) => value
                case None => return
            }
            let indices = relatedListIndices(nav.declaration.entityId)
            var contains = false
            for (index in indices) {
                if (index == domain.activeIndex()) {
                    contains = true
                }
            }
            if (!contains && indices.size > 0) {
                let _ = domain.selectRecordIndex(indices[0])
            }
        }
        ensureDependentSelection()
    }

    private func rebindEntity(entityId: String): Unit {
        for (runtime in session.regions) {
            if (runtime.declaration.entityId == entityId) {
                runtime.binding.rebind()
            }
        }
    }

    /// 导航实体选择变化后，依赖该实体的列表/详情若选中项不在过滤结果内，
    /// 自动选第一条可见记录；这是区域联动，不写业务值。
    private func ensureDependentSelection(): Unit {
        let navigation = match (firstRegionByLayout("left")) {
            case Some(value) => value
            case None => return
        }
        for (runtime in session.regions) {
            if (runtime.declaration.entityId == navigation.declaration.entityId) {
                continue
            }
            let domain = match (session.domain.domain(runtime.declaration.entityId)) {
                case Some(value) => value
                case None => continue
            }
            let indices = listIndicesForRuntime(runtime)
            var contains = false
            for (index in indices) {
                if (index == domain.activeIndex()) {
                    contains = true
                }
            }
            if (!contains && indices.size > 0) {
                let _ = domain.selectRecordIndex(indices[0])
                rebindEntity(runtime.declaration.entityId)
            }
        }
    }

    private func saveWorkspaceSession(): String {
        let payload = prototypeWorkspaceSessionPayload(session)
        if (let Some(loaded) <- workSession) {
            let saved = loaded.save(payload)
            if (saved.ok) {
                sessionStatus = "saved"
                return "工作区会话已保存：${workspace.sessionPath}"
            }
            sessionStatus = "refused:${saved.reason}"
            return "工作区会话保存失败：${saved.reason}"
        }
        return "工作区会话未启用"
    }

    private func saveUiDocuments(): String {
        var saved = 0
        var failed = 0
        for (runtime in session.regions) {
            if (runtime.region.acceptedStructureVersion() <= 0) {
                continue
            }
            let result = runtime.documentSession.save(runtime.workspace.surface())
            if (result.applied) {
                saved += 1
            } else {
                failed += 1
            }
        }
        return if (failed > 0) { "界面保存：${saved} 成功 / ${failed} 失败" } else { "界面已保存（${saved} 个区域）" }
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    /// 工作区关闭保护复用旧宿主的二次确认语义，但检查所有实体（不只当前选中）
    /// 和所有区域的 UI 文档，避免“选中干净 B 时丢掉 A 的草稿”。
    private func secondCloseIntent(): Bool {
        if (firstCloseAttempt) {
            return true
        }
        firstCloseAttempt = true
        return false
    }

    public func closeIsBlocked(): Bool {
        for (entity in workspace.entities) {
            if (let Some(domain) <- session.domain.domain(entity.id)) {
                if (domain.hasAnyDraftChanges()) {
                    return true
                }
            }
        }
        for (runtime in session.regions) {
            if (!runtime.workspace.closeDecision().canClose) {
                return true
            }
        }
        return false
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (closeIsBlocked()) {
            let allowed = secondCloseIntent()
            statusMessage = if (allowed) {
                "放弃未应用草稿/未保存界面并关闭工作区"
            } else {
                "工作区有未应用草稿或未保存界面：再次关闭以放弃，或先保存/应用"
            }
            refresh()
            return CjguiComposableUiDispatchResult(true, shouldClose: allowed)
        }
        for (runtime in session.regions) {
            runtime.close()
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func attachWindow(value: CjguiComposableUiWindow): Unit {
        getStdErr().flush()
        window = Some(value)
        for (runtime in session.regions) {
            runtime.region.attachWindow(value)
        }
        detailAttached = true
    }

    public func refreshDiagnostics(): String {
        return match (window) {
            case Some(value) =>
                "open=${value.isOpen()} starting=${value.isStartingPending()} " +
                    "preparing=${value.isStartingPreparing()} native_status=${value.nativeStatus()}"
            case None => "no-window"
        }
    }

    public func beginSceneRefresh(): Bool {
        let begun = ArrayList<PrototypeWorkspaceRegionRuntime>()
        for (runtime in session.regions) {
            if (!runtime.region.beginSceneRefresh()) {
                // A window-level scene is one unit: if any region refuses, the
                // regions already begun by this attempt must not stay open
                // while the caller abandons the candidate without a rollback.
                for (started in begun) {
                    started.region.rollbackSceneRefresh("sibling_begin_failed")
                }
                getStdErr().writeln("PROTOTYPE_TRACE beginSceneRefresh=false rolled_back=${begun.size}")
                getStdErr().flush()
                return false
            }
            begun.add(runtime)
        }
        getStdErr().flush()
        return true
    }

    public func prepareSceneRefresh(): Bool {
        var result = true
        for (runtime in session.regions) {
            result = runtime.region.prepareSceneRefresh() && result
        }
        getStdErr().flush()
        return result
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        let commands = ArrayList<CjguiComposableUiCommand>()
        for (runtime in session.regions) {
            for (command in runtime.region.generatedSceneCommands()) {
                commands.add(command)
            }
        }
        getStdErr().flush()
        return commands
    }

    public func commitSceneRefresh(): Unit {
        for (runtime in session.regions) {
            runtime.region.commitSceneRefresh()
        }
        getStdErr().flush()
    }

    public func rollbackSceneRefresh(): Unit {
        rollbackSceneRefresh("")
    }

    public func rollbackSceneRefresh(reason: String): Unit {
        getStdErr().flush()
        for (runtime in session.regions) {
            runtime.region.rollbackSceneRefresh(reason)
        }
    }

    public func disposeSceneRefreshResources(): Unit {
        for (runtime in session.regions) {
            runtime.region.disposeSceneRefreshResources()
        }
    }
}
