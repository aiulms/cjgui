package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*
import std.unicode.*
import std.time.*

class PrototypePublishedLayout {
    let path: String
    let digest: String
    let contractIssue: (PrototypeProject) -> String

    init(path: String, digest: String, contractIssue: (PrototypeProject) -> String) {
        this.path = path
        this.digest = digest
        this.contractIssue = contractIssue
    }
}

private class PrototypeRecordRevealRequest {
    let key: String
    let query: String
    let selectedKey: String
    let afterScene: Int64
    let viewportGeneration: Int64

    init(key: String, query: String, selectedKey: String, afterScene: Int64, viewportGeneration: Int64) {
        this.key = key
        this.query = query
        this.selectedKey = selectedKey
        this.afterScene = afterScene
        this.viewportGeneration = viewportGeneration
    }
}

func prototypeRecordListIndex(nodes: ArrayList<CjguiComposableUiLayoutNode>,
    viewport: CjguiComposableUiScrollViewport): Int64 {
    for (index in 0..nodes.size) {
        let node = nodes[index]
        if (node.nodeId == 40 && node.nodeKind == CJGUI_COMPOSABLE_UI_SCROLL_AREA &&
            node.semanticId == "prototype-record-list") {
            if (let Some(boundViewport) <- node.scrollViewport) {
                if (refEq(boundViewport, viewport)) { return index }
            }
        }
    }
    return -1
}

func prototypeRecordBoundsContain(outer: CjguiComposableUiRect, inner: CjguiComposableUiRect): Bool {
    return inner.width > 0 && inner.height > 0 && inner.x >= outer.x && inner.y >= outer.y &&
        inner.x + inner.width <= outer.x + outer.width && inner.y + inner.height <= outer.y + outer.height
}

func prototypeVisibleRecordTitle(nodes: ArrayList<CjguiComposableUiLayoutNode>, listIndex: Int64,
    key: String, resourceId: Int64): Bool {
    if (listIndex < 0) { return false }
    let list = nodes[listIndex]
    let semantic = "prototype-record-${key}"
    let end = min(nodes.size, listIndex + list.subtreeNodeCount)
    for (index in (listIndex + 1)..end) {
        let node = nodes[index]
        if (node.semanticId == semantic && node.resourceId == resourceId && node.isEnabled &&
            node.nodeKind == CJGUI_COMPOSABLE_UI_BUTTON && node.actionName == "SELECT_RECORD" &&
            prototypeRecordBoundsContain(node.clip, node.bounds) &&
            prototypeRecordBoundsContain(list.bounds, node.bounds) && prototypeRecordBoundsContain(list.clip, node.bounds)) {
            return true
        }
    }
    return false
}

/// 宿主的 chrome 是少量手写工具栏/状态区 + 项目声明驱动的浏览面板；**原型主体**来自
/// 生成式区域（模型通过公开能力目录生成/修改）。列表复用公共虚拟列表原语，
/// 卡片复用公共 Wrap/图片节点，宿主不新写第二套滚动、选择或虚拟化状态机。
class PrototypeHostController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant &
    CjguiMacosApplicationExitDecisionProvider & CjguiMacosApplicationExitDecisionLifecycle {
    private var session: PrototypeSession
    private var bridge: PrototypeHostBridge
    private var projectPath: String
    private var window: ?CjguiComposableUiWindow = None
    private var revisionValue: Int64 = 1
    private var buildEpoch: Int64 = 1
    private var statusMessage: String = "就绪"
    private var recordKeyInput: String = ""
    private var pendingRecordReveal: ?PrototypeRecordRevealRequest = None
    private let traceRecordRows = getVariable("CJGUI_PROTOTYPE_TRACE_RECORD_ROWS") == Some("1")
    private var diagnosticsVisible: Bool = false
    private var projectsVisible: Bool = false
    private var narrowListVisible: Bool = false
    private var regionViewport: CjguiComposableUiScrollViewport = CjguiComposableUiScrollViewport()
    private var startupDocumentPending: Bool = true
    private var startupDocumentStatus: String = ""
    private var startupSessionStatus: String = ""
    /// 界面文档的启动载入提交了一张候选票据；必须等它在空闲边界结算后才能
    /// 保存/再次载入（否则文档会话会以 ui_document_submitted 正当地拒绝保存）。
    private var documentSettlePending: Bool = false
    private var workSession: ?CjguiComposableUiWorkSession = None
    private var projectRoot: String
    private var projectPathInput: String = ""
    /// 诊断用：>0 时 buildUi 只构造 N 层嵌套裁剪容器，用于复现裁剪约束数量上限。
    private var clipProbeLevels: Int64 = 0
    /// F 项验证入口：纵向 splitState 的最小公开消费者（上/下两栏 + 可拖分隔条）。
    private var splitDemo: Bool = false
    /// F 项验证入口的轴选择：vertical（默认）或 horizontal，仅切换演示 splitState 的轴，
    /// 走同一公开 scopedSplitView/分割拖动路径，不新增私有拖动入口。
    private var splitDemoHorizontal: Bool = false
    public var demoSplit = CjguiComposableUiSplitState(120, 40, 40)
    private var demoTranslation: Float64 = 0.0
    private var demoBinding: Int64 = 1
    private var demoObservedVersion: Int64 = -1
    private var demoLastPointerTrace: String = ""
    /// §11.6 末尾跟随小场景（--tail-demo）：手写滚动区 + 应用层跟随策略，演示
    /// LAYOUT_PRIMITIVES.md「末尾跟随」配方四态；与 split-demo 一样不驱动生成式区域事务。
    private var tailDemo: Bool = false
    private var tailFollow: Bool = true
    private var tailLines = ArrayList<String>()
    private var tailTallFooter: Bool = false
    private var tailViewport = CjguiComposableUiScrollViewport()
    private var tailSelfRequestedOffset: Int64 = 0
    private var tailObservedSolves: Int64 = -1
    private var tailObservedExtent: Int64 = -1
    private var tailObservedVersion: Int64 = -1
    private var tailStatus: String = ""
    private var measurementEnabled = false
    private let measurementOrigin = MonoTime.now()
    private var measurementLastNs: Int64 = -1000000000
    private var measurementRecorder: ?PrototypeMeasurementRecorder = None

    /// 生命周期 trace 默认关闭；只有诊断入口（裁剪探针/窗口诊断）打开，避免正常 stderr 嘈杂。
    private var traceEnabled: Bool = false
    /// 有未保存状态时，同一次“打开项目”的第二次点击作为明确确认；不是静默丢弃。
    private var pendingSwitchPath: String = ""
    /// 外部连接（main 创建后注入）：AI 面板与连接说明从它读 descriptor 与状态。
    private var connection: ?CjguiSharedOperationExternalConnection = None
    private var aiPanelVisible: Bool = false
    private var aiPanelMessage: String = ""
    private let publishedProject: Bool
    private var collaborationRequested: Bool = false
    private let publishedLayout: ?PrototypePublishedLayout
    // The import session issues the normal candidate ticket. The existing
    // working document session retains its file association and saved digest.
    private var publishedLayoutLoad: ?(CjguiGeneratedUiDocumentSession, CjguiUiDocumentSessionState) = None
    private var publishedLayoutViewport = CjguiComposableUiScrollViewport()

    init(projectPath: String, clipProbeLevels!: Int64 = 0, splitDemo!: Bool = false,
        splitDemoAxis!: String = "vertical", tailDemo!: Bool = false, sharedBridge!: ?PrototypeHostBridge = None,
        publishedProject!: Bool = false, publishedLayout!: ?PrototypePublishedLayout = None) {
        this.projectPath = projectPath
        this.publishedProject = publishedProject
        this.publishedLayout = publishedLayout
        this.clipProbeLevels = clipProbeLevels
        this.splitDemo = splitDemo
        this.splitDemoHorizontal = splitDemoAxis == "horizontal"
        this.tailDemo = tailDemo
        if (tailDemo) {
            var seed: Int64 = 1
            while (seed <= 40) {
                this.tailLines.add("种子行 ${seed}")
                seed += 1
            }
        }
        this.traceEnabled = clipProbeLevels > 0
        this.projectRoot = prototypeParentDirectory(projectPath)
        this.session = PrototypeSession(PrototypeProjectLoader.load(projectPath), false)
        if (let Some(existing) <- sharedBridge) {
            // 欢迎页流程：连接在宿主 start 前绑定这一个桥；这里把新会话交给同一桥，
            // 外部能力与窗口内容指向同一个 owner（代 +1，旧会话请求落在旧版本带外）。
            this.bridge = existing
            existing.adopt(session)
        } else {
            this.bridge = PrototypeHostBridge(session: session)
        }
        this.workSession = prototypeOpenWorkSession(session.project,
            {payload => prototypeValidateSessionPayload(payload)})
        this.projectPathInput = projectPath
        restoreWorkSession()
    }

    private func restoreWorkSession(): Unit {
        if (let Some(loaded) <- workSession) {
            let result = loaded.load()
            if (result.ok) {
                if (prototypeRestoreSessionPayload(session.domain, result.payload, session)) {
                    startupSessionStatus = "restored"
                    statusMessage = "已恢复原型会话（草稿与已应用值，按字段 ID 匹配）"
                } else {
                    let reason = prototypeSessionRestoreReason(session.domain, result.payload)
                    startupSessionStatus = "refused:${reason}"
                    statusMessage = "原型会话未载入：${reason}；保留项目默认值，未使用文件内容"
                }
            } else if (result.reason == "file_read_failed" && !exists(Path(session.project.sessionPath))) {
                startupSessionStatus = "new"
                statusMessage = "新建原型会话；尚无保存文件"
            } else if (result.reason == "work_session_schema") {
                // 旧格式（v1）会话：没有字段身份，按位置映射属于猜测。保留原件后改用新格式，
                // 不静默删除、不部分采用旧值。
                let sessionPath = session.project.sessionPath
                let backupPath = "${sessionPath}.v1.bak"
                let preserved = prototypePreserveLegacySessionFile(sessionPath, backupPath)
                startupSessionStatus = if (preserved) {
                    "legacy_preserved"
                } else {
                    "legacy_preserve_failed"
                }
                statusMessage = if (preserved) {
                    "旧格式会话已保留为 ${backupPath}（不按位置猜测字段对应）；当前使用项目默认值"
                } else {
                    "旧格式会话未使用；备份 ${backupPath} 失败或已存在，原文件保留原处"
                }
            } else {
                startupSessionStatus = "refused:${result.reason}"
                statusMessage = "原型会话未载入：${result.reason}；未使用文件内容"
            }
        }
    }

    func projectName(): String {
        return session.project.title
    }

    func sessionProject(): PrototypeProject {
        return session.project
    }

    /// 外部连接的 domain/provider 都取这同一个桥；切换项目后它指向新会话。
    func connectionBridge(): PrototypeHostBridge {
        return bridge
    }

    func regionForConnection(): CjguiGeneratedUiWindowRegion {
        return bridge.currentSession().region
    }

    func projectDomain(): PrototypeProjectDomain {
        return bridge.currentSession().domain
    }

    func sdkIdentityLine(): String {
        return "project=${session.project.id} root=${session.project.root}"
    }

    // ——— 场景刷新参与：生成式区域的候选事务由控制器在正常刷新边界开启/提交，
    // 拒绝或异常时回滚到上一份 accepted 界面（不保留半份候选）。 ———

    /// 手写场景模式（clip-probe/split-demo）的 buildUi 不经过 region.buildNode，
    /// 因此不得驱动生成式区域的候选事务：begin 而不 build 会让下一轮 prepare
    /// 因票据不一致被具名拒绝（9fd477c8 的 internal_error 归因）。
    private func handwrittenSceneMode(): Bool {
        return clipProbeLevels > 0 || splitDemo || tailDemo
    }

    public func beginSceneRefresh(): Bool {
        if (handwrittenSceneMode()) {
            if (traceEnabled) {
                getStdErr().writeln("PROTOTYPE_TRACE beginSceneRefresh=true")
                getStdErr().flush()
            }
            return true
        }
        let began = session.region.beginSceneRefresh()
        if (traceEnabled) {
            getStdErr().writeln("PROTOTYPE_TRACE beginSceneRefresh=${began}")
        }
        getStdErr().flush()
        return began
    }

    public func prepareSceneRefresh(): Bool {
        if (handwrittenSceneMode()) {
            if (traceEnabled) {
                getStdErr().writeln("PROTOTYPE_TRACE prepareSceneRefresh=true")
                getStdErr().flush()
            }
            return true
        }
        let prepared = session.region.prepareSceneRefresh()
        if (traceEnabled) {
            getStdErr().writeln("PROTOTYPE_TRACE prepareSceneRefresh=${prepared}")
        }
        getStdErr().flush()
        return prepared
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        if (handwrittenSceneMode()) {
            return ArrayList<CjguiComposableUiCommand>()
        }
        return session.region.generatedSceneCommands()
    }

    public func commitSceneRefresh(): Unit {
        if (handwrittenSceneMode()) {
            return
        }
        session.region.commitSceneRefresh()
    }

    public func rollbackSceneRefresh(): Unit {
        if (handwrittenSceneMode()) {
            return
        }
        session.region.rollbackSceneRefresh()
    }

    public func rollbackSceneRefresh(reason: String): Unit {
        if (traceEnabled) {
            getStdErr().writeln("PROTOTYPE_TRACE rollback reason=${reason}")
            // R6: the additive location detail (offending node / depth / limit /
            // clip chain). The reason token itself is unchanged.
            if (let Some(value) <- window) {
                let detail = value.lastCandidateLayoutDiagnostic()
                if (detail.size > 0) {
                    getStdErr().writeln("PROTOTYPE_TRACE layoutDiagnostic=${detail}")
                }
            }
        }
        getStdErr().flush()
        if (handwrittenSceneMode()) {
            return
        }
        session.region.rollbackSceneRefresh(reason)
    }

    public func disposeSceneRefreshResources(): Unit {
        if (handwrittenSceneMode()) {
            return
        }
        session.region.disposeSceneRefreshResources()
    }

    public func attachWindow(value: CjguiComposableUiWindow): Unit {
        window = Some(value)
        session.region.attachWindow(value)
    }

    /// main 在创建外部连接后注入；AI 面板与连接说明从这里取 descriptor。
    func attachConnection(value: CjguiSharedOperationExternalConnection): Unit {
        connection = Some(value)
    }

    func takeCollaborationRequest(): Bool {
        let requested = collaborationRequested
        collaborationRequested = false
        return requested
    }

    func reportCollaborationOpened(opened: Bool): Unit {
        aiPanelMessage = if (opened) { "本地协作已开启" } else { "未能开启本地协作，可重试" }
        refresh()
    }

    public func uiSceneVersion(): Int64 {
        return revisionValue + session.sceneVersion()
    }

    private func refresh(): Unit {
        revisionValue += 1
        if (let Some(value) <- window) {
            value.requestRefresh()
        }
    }

    // ——— 构建界面 ———

    public func buildUi(): CjguiComposableUiNode {
        buildEpoch += 1
        let built = buildUiInner()
        return built
    }

    /// 裁剪约束容量探针：每层都是 clipsContent 容器（与滚动区同一条约束链），
    /// 用于在不改框架的前提下复现“第几层开始整场候选被拒绝”。
    private func buildClipProbe(levels: Int64): CjguiComposableUiNode {
        var node = cjguiComposableVertical(9000, "clip-probe-leaf",
            CjguiComposableUiStyle(fixedHeight: 20, clipsContent: true))
        node.add(cjguiComposableText(9001, "clip-probe-label", "leaf", CjguiComposableUiStyle(fontSize: 12.0)))
        var level = 0
        while (level < levels) {
            let parent = cjguiComposableVertical(8900 + level, "clip-probe-${level}",
                CjguiComposableUiStyle(growX: 1, fixedHeight: 60, clipsContent: true))
            parent.add(node)
            node = parent
            level += 1
        }
        return node
    }

    private func buildUiInner(): CjguiComposableUiNode {
        if (clipProbeLevels > 0) {
            return buildClipProbe(clipProbeLevels)
        }
        if (splitDemo) {
            return buildSplitDemo()
        }
        if (tailDemo) {
            return buildTailDemo()
        }
        let theme = session.theme
        let root = cjguiComposableVertical(1, "prototype-root",
            CjguiComposableUiStyle(background: theme.page.background, padding: 10, gap: 8, growX: 1, growY: 1,
                clipsContent: true))
        root.add(buildHeader(theme))
        if (let Some(layout) <- publishedLayout) {
            if (let Some((load, _)) <- publishedLayoutLoad) {
                if (let Some(preview) <- load.preview()) {
                    root.add(buildPublishedLayoutPreview(theme, preview, load.stateFor(session.workspace.surface()).mode))
                }
            } else if (session.documentPhase == "ready" &&
                       session.workspace.surface().acceptedUiDocument().digest != layout.digest) {
                let actions = cjguiComposableHorizontal(5850, "prototype-published-layout-offer",
                    CjguiComposableUiStyle(growX: 1, gap: 8))
                actions.add(chromeButton(5851, "prototype-preview-published-layout", "查看新版布局",
                    "PROTOTYPE_PUBLISHED_LAYOUT_PREVIEW", theme.actionStyle(), theme))
                root.add(actions)
            }
        }
        let body = cjguiComposableHorizontal(2, "prototype-body", CjguiComposableUiStyle(gap: 10, growX: 1, growY: 1))
        let width = currentContentWidth()
        let narrow = width > 0 && width < 900
        if (session.project.hasView("reader")) {
            // reader 视图：正文权威是共享文本文档工作区，对象详情区域始终挂载
            // （外部生成式候选仍有场景事务）。布局由 reader 模块自行消耗剩余高度。
            body.add(prototypeReaderBuildBody(session, buildRegionArea(theme, fixedHeight: 240), narrow))
        } else if (usesRecordList()) {
            if (narrow) {
                // issue 08 修正归因：本列位于 horizontal 父容器中，交叉轴伸展
                // 需要显式 alignY STRETCH（见 LAYOUT_PRIMITIVES.md 横排交叉轴配方）；
                // 仅 growY 不足以让列占满父容器高度，导致生成式区域只拿到
                // 剩余测量高度而被裁剪。保持纵向排列，不改成叠放子项的 Stack。
                let column = cjguiComposableVertical(3, "prototype-narrow-body",
                    CjguiComposableUiStyle(gap: 8, growX: 1, growY: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
                column.add(buildHeaderRow(theme, narrow))
                if (narrowListVisible) {
                    if (recordLocatorAvailable()) {
                        column.add(buildRecordLocator(theme))
                    }
                    column.add(buildRecordList(theme, 220))
                }
                column.add(buildRegionArea(theme))
                body.add(column)
            } else {
                body.add(buildRecordSidebar(theme))
                body.add(buildRegionArea(theme))
            }
        } else if (session.project.hasRecords() && session.project.hasView("cards")) {
            let column = cjguiComposableVertical(4, "prototype-card-body",
                CjguiComposableUiStyle(gap: 8, growX: 1, growY: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
            column.add(buildCardToolbar(theme))
            column.add(buildCardGrid(theme, width))
            // 卡片视图也挂生成式区域（详情面板）：区域不挂载就没有场景事务，
            // 外部候选会以 candidate_not_prepared 被拒。
            column.add(buildRegionArea(theme, fixedHeight: 420))
            body.add(column)
        } else {
            body.add(buildRegionArea(theme))
        }
        root.add(body)
        if (narrow && usesRecordList()) {
            // 窄窗的列表开关在头部行（buildHeaderRow）中已经出现。
        }
        root.add(
            cjguiComposableText(5, "prototype-status", overallStatus(),
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 2,
                    textOverflow: "ellipsis")))
        if (diagnosticsVisible) {
            root.add(buildDiagnosticsPanel(theme))
        }
        if (projectsVisible) {
            root.add(buildProjectPicker(theme))
        }
        if (aiPanelVisible) {
            root.add(buildAiPanel(theme))
        }
        return root
    }

    // ———「交给 AI」面板：当前实例/项目生成的连接说明 ———

    private func connectionDescriptorPath(): String {
        if (let Some(value) <- connection) {
            if (let Some(info) <- value.connectionInfo()) {
                return info.descriptorPath
            }
        }
        return ""
    }

    private func aiConnectionFacts(): ?PrototypeAiConnectionFacts {
        let descriptor = connectionDescriptorPath()
        if (descriptor.size == 0) {
            return None
        }
        let project = session.project
        let dataHint = if (project.hasRecords()) {
            "${project.root}/data（按声明 records.file）"
        } else {
            "${project.root}/data（当前声明没有外部数据文件，可新建）"
        }
        return Some(
            PrototypeAiConnectionFacts(project.title, project.id, project.root, project.uiDocumentPath,
                project.sessionPath, dataHint, descriptor, bridge.generation(),
                prototypeResolveBundledDirectory("model-tools")))
    }

    private func buildAiPanel(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let panel = cjguiComposableVertical(5601, "prototype-ai-panel",
            CjguiComposableUiStyle(gap: 6, growX: 1, padding: 10, cornerRadius: 8, background: theme.card.background,
                border: theme.card.border))
        panel.add(
            cjguiComposableText(5602, "prototype-ai-panel-title", "交给 AI：连接说明",
                CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600, textColor: theme.heading.textColor)))
        let facts = aiConnectionFacts()
        var summary = "连接未就绪：当前实例没有可用的外部连接（--no-connection 启动）。"
        if (publishedProject && facts.isNone()) {
            summary = "本地协作已关闭。开启后可向本机客户端提供当前窗口的连接说明。"
        }
        if (let Some(value) <- facts) {
            let tools = if (value.modelToolsDirectory.size > 0) {
                value.modelToolsDirectory
            } else {
                "（app 包内 model-tools 缺失：请从交付目录取模型工具）"
            }
            summary = "项目 ${value.projectTitle} · descriptor ${value.descriptorPath} · 连接第 ${value.generation} 代 · 模型工具 ${tools}"
        }
        panel.add(
            cjguiComposableText(5603, "prototype-ai-panel-summary", summary,
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3,
                    textOverflow: "ellipsis")))
        let actions = cjguiComposableHorizontal(5605, "prototype-ai-panel-actions",
            CjguiComposableUiStyle(gap: 8, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        if (publishedProject && facts.isNone()) {
            actions.add(chromeButton(5609, "prototype-enable-collaboration", "开启本地协作",
                "PROTOTYPE_ENABLE_COLLABORATION", theme.actionStyle(primary: true), theme))
        } else {
            panel.add(
                cjguiComposableText(5604, "prototype-ai-panel-help",
                    "把连接说明写入项目目录（AI-CONNECTION.md），再把该文件交给外部 AI；或让 AI 直接读取它。说明含项目位置、可编辑文件、descriptor、模型客户端命令、配方与重开规则；重新生成会覆盖该文件。",
                    CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3,
                        textOverflow: "ellipsis")))
            actions.add(chromeButton(5606, "prototype-ai-write", "写入连接说明", "PROTOTYPE_AI_WRITE_FILE",
                theme.actionStyle(primary: true), theme))
        }
        actions.add(cjguiComposableSpacer(5607, "prototype-ai-panel-spacer"))
        panel.add(actions)
        if (aiPanelMessage.size > 0) {
            panel.add(
                cjguiComposableText(5608, "prototype-ai-panel-status", aiPanelMessage,
                    CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3,
                        textOverflow: "ellipsis")))
        }
        return panel
    }

    /// 生成并把「交给 AI」连接说明写入项目根（AI-CONNECTION.md）；失败具名报告。
    func writeAiConnectionDocument(): String {
        let facts = aiConnectionFacts()
        if (let None <- facts) {
            return "连接说明未写入：外部连接不可用"
        }
        let target = "${session.project.root}/AI-CONNECTION.md"
        try {
            File.writeTo(Path(target), prototypeAiConnectionDocument(facts.getOrThrow()).toArray())
        } catch (error: Exception) {
            return "连接说明写入失败：${prototypeBriefError(error)}；目标 ${target}"
        }
        var copied = false
        if (let Some(value) <- window) {
            copied = value.copyToPasteboard(target)
        }
        return "已写入 ${target}（宿主管理的生成文件，重新生成会覆盖）" + if (copied) {
            "；路径已复制到剪贴板，可直接粘贴给 AI"
        } else {
            ""
        }
    }

    /// 纵向 splitState 最小消费者：公开 scopedSplitView(axis=VERTICAL, splitState=…)，
    /// 分隔条拖动走框架共同拖动路径；firstSize 经状态文本对外可读。
    private func buildSplitDemo(): CjguiComposableUiNode {
        let theme = session.theme
        let root = cjguiComposableVertical(1, "prototype-root",
            CjguiComposableUiStyle(background: theme.page.background, padding: 10, gap: 8, growX: 1, growY: 1))
        let horizontal = splitDemoHorizontal
        let top = cjguiComposableText(8801, "split-demo-top", if (horizontal) {
            "左栏内容"
        } else {
            "上栏内容"
        }, CjguiComposableUiStyle())
        let bottom = cjguiComposableText(8802, "split-demo-bottom", if (horizontal) {
            "右栏内容"
        } else {
            "下栏内容"
        }, CjguiComposableUiStyle())
        let axis = if (horizontal) {
            CjguiComposableUiSplitAxis.HORIZONTAL
        } else {
            CjguiComposableUiSplitAxis.VERTICAL
        }
        let actions = cjguiComposableHorizontal(8810, "split-demo-actions", CjguiComposableUiStyle(gap: 8))
        actions.add(
            chromeButton(8811, "split-demo-translate", "平移祖先", "SPLIT_DEMO_TRANSLATE", theme.actionStyle(), theme))
        actions.add(chromeButton(8812, "split-demo-rebind", "切换绑定", "SPLIT_DEMO_REBIND", theme.actionStyle(), theme))
        root.add(actions)
        let ancestor = cjguiComposableVertical(8813, "split-demo-ancestor",
            CjguiComposableUiStyle(growX: 1, growY: 1, translateX: if (horizontal) {
                demoTranslation
            } else {
                0.0
            }, translateY: if (horizontal) {
                0.0
            } else {
                demoTranslation
            }))
        ancestor.add(
            cjguiComposableScopedSplitView(CjguiComposableUiIdentityScope("split-demo"), "split-demo", top, bottom, axis,
                demoSplit.firstSize(), 40, 40, CjguiComposableUiStyle(growX: 1, growY: 1), splitState: demoSplit))
        root.add(ancestor)
        root.add(
            cjguiComposableText(8803, "split-demo-status",
                "axis=${if (horizontal) { "horizontal" } else { "vertical" }} " +
                    "firstSize=${demoSplit.firstSize()} accepted=${demoSplit.acceptedFirstSize()} " +
                    "track=${demoSplit.acceptedTrack()} translate=${demoTranslation} binding=${demoBinding}",
                CjguiComposableUiStyle(fontSize: 12.0, textColor: theme.body.textColor)))
        return root
    }

    // Bounded observation of the normal public window path, used only by --split-demo.
    // No capture/test API or synthetic owner state is consulted.
    func observeSplitDemo(): Unit {
        if (!splitDemo) {
            return
        }
        if (let Some(value) <- window) {
            for (kind in [CJGUI_COMPOSABLE_UI_EVENT_POINTER_BEGIN, CJGUI_COMPOSABLE_UI_EVENT_POINTER_UPDATE,
                CJGUI_COMPOSABLE_UI_EVENT_POINTER_END]) {
                let trace = value.consumedPointerTraceIdentity(kind)
                if (!trace.isEmpty() && trace != demoLastPointerTrace) {
                    demoLastPointerTrace = trace
                    getStdOut().writeln("SPLIT_POINTER kind=${kind} fifo=${trace} first=${demoSplit.firstSize()}")
                }
            }
            let version = value.windowProgress().acceptedSceneVersion
            if (version != demoObservedVersion) {
                demoObservedVersion = version
                let snapshot = value.diagnosticSnapshot(maximumNodes: 32, includeNonVisible: true)
                getStdOut().writeln(
                    "SPLIT_ACCEPTED version=${version} first=${demoSplit.firstSize()} " +
                        "acceptedFirst=${demoSplit.acceptedFirstSize()} translate=${demoTranslation} binding=${demoBinding}")
                for (node in snapshot.nodes) {
                    if (node.nodeKind == CJGUI_COMPOSABLE_UI_SPLIT_HANDLE) {
                        getStdOut().writeln(
                            "SPLIT_GEOMETRY version=${version} id=${node.nodeId} " +
                                "bounds=${node.bounds.x},${node.bounds.y},${node.bounds.width},${node.bounds.height}")
                    }
                }
                getStdOut().flush()
            }
        }
    }

    /// 末尾跟随小场景：工具栏（新增/末尾高度/跟随开关/返回尾部）+ 共享 viewport
    /// 滚动区 + 状态行。跟随策略是应用层 Bool，框架只提供请求/accepted 分离。
    private func buildTailDemo(): CjguiComposableUiNode {
        let theme = session.theme
        let root = cjguiComposableVertical(1, "prototype-root",
            CjguiComposableUiStyle(background: theme.page.background, padding: 10, gap: 8, growX: 1, growY: 1))
        let actions = cjguiComposableHorizontal(8710, "tail-demo-actions",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        actions.add(
            chromeButton(8711, "tail-demo-append", "新增一行", "TAIL_DEMO_APPEND", theme.actionStyle(primary: true),
                theme))
        actions.add(
            chromeButton(8712, "tail-demo-reflow", if (tailTallFooter) {
                "收起末尾"
            } else {
                "增高末尾"
            }, "TAIL_DEMO_REFLOW", theme.actionStyle(), theme))
        actions.add(
            chromeButton(8713, "tail-demo-toggle-follow", if (tailFollow) {
                "暂停跟随"
            } else {
                "恢复跟随"
            }, "TAIL_DEMO_TOGGLE_FOLLOW", theme.actionStyle(), theme))
        actions.add(chromeButton(8714, "tail-demo-return", "返回尾部", "TAIL_DEMO_RETURN", theme.actionStyle(), theme))
        root.add(actions)
        let scroll = cjguiComposableScrollArea(8720, "tail-demo-scroll", tailViewport,
            CjguiComposableUiStyle(growX: 1, growY: 1, cornerRadius: 8, clipsContent: true,
                background: theme.card.background, border: theme.card.border))
        let column = cjguiComposableVertical(8721, "tail-demo-content",
            CjguiComposableUiStyle(growX: 1, gap: 2, padding: 8))
        var index: Int64 = 0
        while (index < tailLines.size) {
            column.add(
                cjguiComposableText(8730 + index, "tail-demo-line-${index}", tailLines[index],
                    CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 24, textColor: theme.body.textColor)))
            index += 1
        }
        if (tailTallFooter) {
            column.add(
                cjguiComposableText(8725, "tail-demo-footer", "末尾高度块（重排演示：不新增行，只改变末尾高度）",
                    CjguiComposableUiStyle(fontSize: 12.0, fixedHeight: 120, textColor: theme.body.textColor,
                        background: theme.input.background, cornerRadius: 6, padding: 8)))
        }
        scroll.add(column)
        root.add(scroll)
        root.add(
            cjguiComposableText(8703, "tail-demo-status", tailFactsLine(),
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 1,
                    textOverflow: "ellipsis")))
        // 宿主提示单独成行：与诊断事实挤在一行会被 ellipsis 截掉可操作部分。
        if (statusMessage.size > 0) {
            root.add(
                cjguiComposableText(8704, "tail-demo-host", statusMessage,
                    CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        }
        return root
    }

    private func tailFactsLine(): String {
        let note = if (tailStatus.size > 0) {
            " · ${tailStatus}"
        } else {
            ""
        }
        return "跟随=${tailFollow} 行数=${tailLines.size} 请求=${tailViewport.offset()} " +
            "accepted=${tailViewport.acceptedOffset()} 内容=${tailViewport.contentExtent()} " +
            "视口=${tailViewport.viewportExtent()} 上界=${tailViewport.maximumOffset()} " +
            "solves=${tailViewport.acceptedSolveCount()}${note}"
    }

    private func tailStatusLine(): String {
        let host = if (statusMessage.size > 0) {
            " · 宿主=${statusMessage}"
        } else {
            ""
        }
        return "${tailFactsLine()}${host}"
    }

    /// 每回合结算（与 observeSplitDemo 同一泵循环位置）：先区分用户输入——请求值
    /// 偏离应用自己写入的值即退出跟随；再按 accepted extent 变化校正一次。
    /// 无固定定时器；requestOffset 相同请求自行去重，不产生忙循环。
    func observeTailDemo(): Unit {
        if (!tailDemo) {
            return
        }
        if (let Some(value) <- window) {
            let solves = tailViewport.acceptedSolveCount()
            let extent = tailViewport.contentExtent()
            var needsRefresh = false
            if (tailFollow && tailViewport.offset() != tailSelfRequestedOffset) {
                if (tailViewport.offset() < tailViewport.maximumOffset()) {
                    tailFollow = false
                    tailStatus = "用户滚动：已退出跟随"
                    needsRefresh = true
                } else {
                    // 内容收缩时框架把请求夹紧到新上界（clampToAccepted）；夹紧落在
                    // 上界处，不是用户输入，采纳后继续跟随。
                    tailSelfRequestedOffset = tailViewport.offset()
                }
            } else if (tailFollow && solves > 0 && (solves != tailObservedSolves || extent != tailObservedExtent)) {
                if (tailViewport.requestOffset(tailViewport.maximumOffset())) {
                    tailSelfRequestedOffset = tailViewport.offset()
                    needsRefresh = true
                }
            }
            tailObservedSolves = solves
            tailObservedExtent = extent
            let version = value.windowProgress().acceptedSceneVersion
            if (version != tailObservedVersion) {
                tailObservedVersion = version
                getStdOut().writeln("TAIL_ACCEPTED version=${version} ${tailStatusLine()}")
                getStdOut().flush()
            }
            if (needsRefresh) {
                refresh()
            }
        }
    }

    func enableMeasurement(): Unit {
        measurementEnabled = true
        let recorder = PrototypeMeasurementRecorder(measurementOrigin, {=> this.uiSceneVersion()},
            {=> this.session.domain.revision()})
        measurementRecorder = Some(recorder)
        bridge.setMeasurementRecorder(recorder)
        if (let Some(value) <- window) {
            let workload = value.setWorkloadDiagnostics(true)
            let timing = value.setTimingDiagnostics(true)
            getStdOut().writeln("CANDIDATE_COLLECTION workload=${workload} timing=${timing}")
            getStdOut().flush()
        }
    }

    func flushMeasurement(): Unit {
        if (let Some(recorder) <- measurementRecorder) {
            recorder.flushUnresolved()
        }
    }

    func observeMeasurement(): Unit {
        if (!measurementEnabled) {
            return
        }
        let elapsed = (MonoTime.now() - measurementOrigin).toNanoseconds()
        if (let Some(value) <- window) {
            if (let Some(recorder) <- measurementRecorder) {
                recorder.observe(value)
            }
            if (elapsed - measurementLastNs < 1000000000) {
                return
            }
            measurementLastNs = elapsed
            let d = value.diagnosticSnapshot(maximumNodes: 1)
            getStdOut().writeln(
                "CANDIDATE_COST elapsed_ns=${elapsed} session=${d.sessionIdentity} " +
                    "accepted=${d.acceptedSceneVersion} submitted=${d.submittedSceneVersion} frame=${d.submittedFrameIndex} " +
                    "completed=${d.completedFrameIndex} failed=${d.failedFrameIndex} gpu_us=${d.gpuDurationMicros} " +
                    "build_ns=${d.buildNanoseconds} layout_ns=${d.layoutNanoseconds} native_ns=${d.nativeStageAndSubmitNanoseconds} " +
                    "text_live=${d.textTextureLiveBytes} text_peak=${d.textCandidatePeakBytes} reusable=${d.reusableResourceBytes} " +
                    "effect_live=${d.effectLiveBytes} effect_cached=${d.effectCachedBytes} in_flight=${d.effectInFlightBytes} " +
                    "raster=${d.textRasterCount} upload=${d.textUploadCount} allocations=${d.nodeAllocationCount}")
            getStdOut().flush()
        }
    }

    private func currentContentWidth(): Int64 {
        if (let Some(value) <- window) {
            if (let Some(bounds) <- value.contentBounds()) {
                return bounds.width
            }
        }
        return session.project.windowWidth
    }

    private func overallStatus(): String {
        let dirty = if (session.domain.activeObject().isDirty()) {
            "草稿未应用"
        } else {
            "草稿已应用"
        }
        let base = "${session.project.title} · ${dirty} · ${session.domain.statusLine()}"
        return if (statusMessage.size > 0) {
            "${base} · ${statusMessage}"
        } else {
            base
        }
    }

    /// 侧栏标题用声明里的字段标签，不把内部字段键（如 title）显示给用户。
    private func recordTitleFieldLabel(): String {
        for (field in session.project.fields) {
            if (field.id == session.project.recordSet.titleField) {
                return field.label
            }
        }
        return "标题"
    }

    private func buildHeader(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let header = cjguiComposableHorizontal(10, "prototype-header",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        // 窄窗时工具栏按钮优先：标题退到状态行显示，不在被挤压的行里截成单字。
        if (currentContentWidth() >= 900) {
            header.add(
                cjguiComposableText(11, "prototype-title", session.project.title,
                    CjguiComposableUiStyle(fontSize: 17.0, fontWeight: 600, textColor: theme.heading.textColor,
                        textMaxLines: 1, textOverflow: "ellipsis", maxWidth: 360)))
        }
        header.add(cjguiComposableSpacer(12, "prototype-header-spacer"))
        header.add(
            chromeButton(13, "prototype-theme", if (session.dark) {
                "浅色"
            } else {
                "深色"
            }, "PROTOTYPE_THEME_TOGGLE", theme.actionStyle(), theme))
        header.add(
            chromeButton(24, "prototype-ai-info", "交给 AI", "PROTOTYPE_AI_INFO", theme.actionStyle(primary: true),
                theme))
        if (session.project.recordSet.allowCreate) {
            header.add(chromeButton(26, "prototype-create-record", "新增记录", PROTOTYPE_CREATE_RECORD,
                theme.actionStyle(), theme, enabled: session.domain.recordCount() < PROTOTYPE_RECORD_LIMIT))
        }
        header.add(
            chromeButton(14, "prototype-apply", "应用草稿", "PROTOTYPE_APPLY", theme.actionStyle(primary: true), theme,
                enabled: draftActionsAvailable()))
        header.add(
            chromeButton(15, "prototype-cancel", "取消草稿", "PROTOTYPE_CANCEL", theme.actionStyle(), theme,
                enabled: draftActionsAvailable()))
        header.add(chromeButton(16, "prototype-save-ui", "保存界面", "PROTOTYPE_SAVE_UI", theme.actionStyle(), theme))
        header.add(
            chromeButton(17, "prototype-save-session", "保存会话", "PROTOTYPE_SAVE_SESSION", theme.actionStyle(), theme))
        header.add(
            chromeButton(18, "prototype-reload", "重载声明", "PROTOTYPE_RELOAD", theme.actionStyle(quiet: true), theme))
        header.add(
            chromeButton(19, "prototype-diagnostics", "诊断", "PROTOTYPE_DIAGNOSTICS", theme.actionStyle(quiet: true),
                theme))
        if (!publishedProject) {
            header.add(chromeButton(20, "prototype-projects", "项目", "PROTOTYPE_PROJECTS",
                theme.actionStyle(quiet: true), theme))
        }
        return header
    }

    private func usesRecordList(): Bool {
        return session.project.hasView("list") && (session.domain.recordCount() > 0 || session.project.recordSet.allowCreate)
    }

    private func recordLocatorAvailable(): Bool {
        return session.project.recordSet.allowCreate || !session.project.recordSet.summaryField.isEmpty()
    }

    private func buildHeaderRow(theme: CjguiComposableUiTheme, narrow: Bool): CjguiComposableUiNode {
        let _ = narrow
        let row = buildFilterRow(theme, 21, "prototype-narrow")
        row.add(
            chromeButton(25, "prototype-narrow-list", if (narrowListVisible) {
                "隐藏列表"
            } else {
                "显示列表"
            }, "PROTOTYPE_NARROW_LIST", theme.actionStyle(quiet: true), theme))
        return row
    }

    private func buildPublishedLayoutPreview(theme: CjguiComposableUiTheme, preview: CjguiUiDocumentPreview,
        mode: String): CjguiComposableUiNode {
        let panel = cjguiComposableVertical(5860, "prototype-published-layout-preview",
            CjguiComposableUiStyle(growX: 1, padding: 8, gap: 6, cornerRadius: 8,
                background: theme.card.background, border: theme.card.border))
        panel.add(cjguiComposableText(5861, "prototype-published-layout-preview-title",
            "采用后请保存界面。已有业务和本地保存位置会保留。", theme.body))
        let height = if (preview.diff.size > 6) { 140 } else { preview.diff.size * 22 + 8 }
        let changes = cjguiComposableScrollArea(5862, "prototype-published-layout-diff", publishedLayoutViewport,
            CjguiComposableUiStyle(growX: 1, fixedHeight: height, clipsContent: true))
        let diff = StringBuilder()
        for (index in 0..preview.diff.size) {
            if (index > 0) { diff.append("\n") }
            diff.append(preview.diff[index])
        }
        let content = cjguiComposableVertical(5863, "prototype-published-layout-diff-content",
            CjguiComposableUiStyle(growX: 1))
        content.add(cjguiComposableText(5867, "prototype-published-layout-diff-text", diff.toString(),
            CjguiComposableUiStyle(growX: 1, fontSize: 12.5, lineHeight: 18.0, textColor: theme.body.textColor)))
        changes.add(content)
        panel.add(changes)
        let actions = cjguiComposableHorizontal(5864, "prototype-published-layout-actions",
            CjguiComposableUiStyle(growX: 1, gap: 8))
        actions.add(chromeButton(5865, "prototype-adopt-published-layout", "采用新版布局",
            "PROTOTYPE_PUBLISHED_LAYOUT_ADOPT", theme.actionStyle(primary: true), theme, enabled: mode == "preview"))
        actions.add(chromeButton(5866, "prototype-cancel-published-layout", "取消预览",
            "PROTOTYPE_PUBLISHED_LAYOUT_CANCEL", theme.actionStyle(), theme, enabled: mode == "preview"))
        panel.add(actions)
        return panel
    }

    private func buildRecordSidebar(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let sidebar = cjguiComposableVertical(30, "prototype-sidebar",
            theme
                .surfaceStyle()
                .localStyle(fixedWidth: Some(280), growY: Some(1), padding: Some(12), gap: Some(8),
                    alignY: Some(CJGUI_COMPOSABLE_UI_ALIGN_STRETCH)))
        sidebar.add(
            cjguiComposableText(31, "prototype-sidebar-title", "记录 · ${recordTitleFieldLabel()}",
                CjguiComposableUiStyle(fontSize: 12.0, textColor: theme.body.textColor)))
        sidebar.add(buildFilterRow(theme, 32, "prototype-sidebar"))
        if (recordLocatorAvailable()) {
            sidebar.add(buildRecordLocator(theme))
        }
        sidebar.add(buildRecordList(theme, -1))
        return sidebar
    }

    /// 筛选行：输入框 + 有筛选内容时的「清除筛选」入口；空结果显示在列表区。
    private func buildFilterRow(theme: CjguiComposableUiTheme, idBase: Int64, semanticPrefix: String): CjguiComposableUiNode {
        let filterInput = session.domain.queryText()
        let row = cjguiComposableHorizontal(idBase, "${semanticPrefix}-filter-row",
            CjguiComposableUiStyle(gap: 6, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        row.add(
            cjguiComposableTextInput(idBase + 1, "prototype-filter", "筛选记录", filterInput, 1,
                theme.fieldStyle().boundStyle(growX: Some(1)), fieldId: "prototype-filter", displayValueRole: "filter"))
        if (filterInput.trim().size > 0) {
            row.add(
                chromeButton(idBase + 2, "prototype-clear-filter", "清除", "PROTOTYPE_CLEAR_FILTER",
                    theme.actionStyle(quiet: true), theme))
        }
        return row
    }

    private func buildRecordLocator(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(43, "prototype-record-locator",
            CjguiComposableUiStyle(gap: 6, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        row.add(cjguiComposableTextInput(44, "prototype-record-key", "记录键", recordKeyInput, 1,
            theme.fieldStyle().boundStyle(growX: Some(1)), fieldId: "prototype-record-key"))
        row.add(chromeButton(45, "prototype-locate-record", "定位", "PROTOTYPE_LOCATE_RECORD",
            theme.actionStyle(), theme))
        return row
    }

    private func buildRecordList(theme: CjguiComposableUiTheme, fixedHeight: Int64): CjguiComposableUiNode {
        let style = if (fixedHeight > 0) {
            CjguiComposableUiStyle(growX: 1, fixedHeight: fixedHeight, cornerRadius: 6, clipsContent: true)
        } else {
            CjguiComposableUiStyle(growX: 1, growY: 1, cornerRadius: 6, clipsContent: true)
        }
        if (session.domain.visibleIndices().size == 0) {
            // 空筛选结果要有明确说明，不能只留空白；清除入口在筛选行。
            let empty = cjguiComposableVertical(40, "prototype-record-list", style)
            let filterInput = session.domain.queryText()
            empty.add(
                cjguiComposableText(42, "prototype-record-list-empty", if (filterInput.trim().size > 0) {
                    "没有匹配的记录（${filterInput.trim()}）"
                } else {
                    "还没有记录"
                },
                    CjguiComposableUiStyle(fontSize: 12.0,
                        textColor: theme.feedbackStyle(CjguiComposableUiFeedbackKind.EMPTY).base.textColor, padding: 8,
                        textMaxLines: 3, textOverflow: "ellipsis")))
            return empty
        }
        // 选中态的权威是 owner 的业务选择，列表状态只是它的投影：每次构建都按
        // 当前选择重投，失焦后高亮仍在，选择/恢复/筛选/切换项目后的刷新都覆盖。
        session.listState.setSelectedKey(session.domain.selectedKey())
        let source = PrototypeListSource(session.domain, buildEpoch, theme)
        if (!session.project.recordSet.summaryField.isEmpty()) {
            let summaries = PrototypeSummaryListSource(source, session.domain, traceRecordRows)
            return cjguiComposableVariableHeightList(40, "prototype-record-list", 41, session.listViewport, summaries,
                session.listState, 112, 6, 2, style)
        }
        return cjguiComposableVirtualList(40, "prototype-record-list", 41, session.listViewport, source,
            session.listState, PROTOTYPE_RECORD_ROW_HEIGHT, 2, 4, style)
    }

    private func buildRegionArea(theme: CjguiComposableUiTheme, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        let _ = theme
        // 横排父容器里的交叉轴伸展必须由子项自己的 alignY 声明（只写 growY 不够，
        // 这是公开布局配方的明确要求）；否则滚动区只有自然高度，内容被裁剪。
        let areaStyle = if (fixedHeight > 0) {
            CjguiComposableUiStyle(growX: 1, fixedHeight: fixedHeight, gap: 4, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH)
        } else {
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 4, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH)
        }
        let area = cjguiComposableVertical(50, "prototype-region-area", areaStyle)
        if (session.domain.recordCount() > 0 && !session.domain.selectionVisible()) {
            // 空筛选结果的显式空态：不再把旧记录详情当当前项展示。区域仍挂载（外部
            // 候选可提交），字段/动作经反馈与可用性以 record_not_in_filter 停用。
            area.add(buildFilteredOutNotice())
        }
        let feedback = session.binding.formFeedback()
        let regionNode = session.region.buildNode(feedback: feedback)
        if (regionNode.style.growY > 0) {
            // 显式填充根直接消费有界工作区；内部单一 growY ScrollArea 与操作行分工。
            // 不在外面再套自然高度滚动区，否则内部 growY 得不到窗口剩余高度。
            area.add(session.region.attachTransientLayers(regionNode))
        } else {
            // 旧项目及自然高度表单保留原承载：整个文档滚动，内容不强行拉高。
            let scroll = cjguiComposableScrollArea(51, "prototype-region-scroll", regionViewport,
                CjguiComposableUiStyle(growX: 1, growY: 1, cornerRadius: 8, clipsContent: true))
            scroll.add(session.region.attachTransientLayers(regionNode))
            area.add(scroll)
        }
        return area
    }

    /// 选中记录被筛掉时的显式空态说明：说明正在查看筛选外记录、操作已停用，
    /// 并提供清除筛选入口。不删除任何草稿/owner 状态。
    private func buildFilteredOutNotice(): CjguiComposableUiNode {
        let theme = session.theme
        let notice = cjguiComposableVertical(55, "prototype-filtered-out",
            CjguiComposableUiStyle(growX: 1, padding: 10, cornerRadius: 8, gap: 6, background: theme.card.background,
                border: theme.card.border))
        notice.add(
            cjguiComposableText(56, "prototype-filtered-out-title", "当前筛选没有选中记录",
                CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600,
                    textColor: theme.feedbackStyle(CjguiComposableUiFeedbackKind.EMPTY).base.textColor)))
        notice.add(
            cjguiComposableText(57, "prototype-filtered-out-help",
                "下方字段属于筛选外的记录，仅作参考（只读）；应用/取消已停用。清除筛选后恢复编辑。",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3,
                    textOverflow: "ellipsis")))
        let row = cjguiComposableHorizontal(58, "prototype-filtered-out-actions",
            CjguiComposableUiStyle(gap: 8, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        row.add(
            chromeButton(59, "prototype-filtered-out-clear", "清除筛选", "PROTOTYPE_CLEAR_FILTER",
                theme.actionStyle(primary: true), theme))
        row.add(cjguiComposableSpacer(60, "prototype-filtered-out-spacer"))
        notice.add(row)
        return notice
    }

    private func buildCardToolbar(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(60, "prototype-card-toolbar",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        row.add(
            cjguiComposableTextInput(61, "prototype-card-filter", "筛选素材", session.domain.queryText(), 1,
                theme.fieldStyle().boundStyle(growX: Some(1)), fieldId: "prototype-filter", displayValueRole: "filter"))
        for (columns in [2, 3, 4]) {
            let selected = session.domain.columnCount() == columns
            row.add(
                cjguiComposableButton(62 + columns, "prototype-columns-${columns}", "${columns} 列",
                    "PROTOTYPE_COLUMNS_${columns}", 0, theme.actionStyle(primary: selected).boundStyle(),
                    ownerInteractionState: if (selected) {
                        CjguiComposableUiInteractionState.SELECTED
                    } else {
                        CjguiComposableUiInteractionState.NONE
                    }))
        }
        row.add(
            chromeButton(67, "prototype-clear-filter", "清除筛选", "PROTOTYPE_CLEAR_FILTER",
                theme.actionStyle(quiet: true), theme))
        return row
    }

    private func buildCardGrid(theme: CjguiComposableUiTheme, contentWidth: Int64): CjguiComposableUiNode {
        let scroll = cjguiComposableScrollArea(70, "prototype-card-scroll", session.cardViewport,
            CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true))
        let grid = cjguiComposableWrap(71, "prototype-card-grid", CjguiComposableUiStyle(gap: 10, growX: 1), rowGap: 10)
        let columns = session.domain.columnCount()
        let available = if (contentWidth > 0) {
            contentWidth - 40
        } else {
            900
        }
        let cardWidth = max(140, (available - (columns - 1) * 10) / columns)
        let visible = session.domain.visibleIndices()
        if (visible.size == 0) {
            grid.add(
                cjguiComposableText(72, "prototype-card-empty", if (session.domain.queryText().trim().size > 0) {
                    "没有匹配的素材"
                } else {
                    "还没有素材"
                }, CjguiComposableUiStyle(fontSize: 13.0, textColor: theme.body.textColor)))
            scroll.add(grid)
            return scroll
        }
        var position: Int64 = 0
        for (index in visible) {
            grid.add(buildCard(theme, index, cardWidth, 80 + position * 10))
            position += 1
        }
        scroll.add(grid)
        return scroll
    }

    private func buildCard(theme: CjguiComposableUiTheme, recordIndex: Int64, cardWidth: Int64, nodeBase: Int64): CjguiComposableUiNode {
        let key = session.domain.recordKey(recordIndex)
        let selected = session.domain.activeIndex() == recordIndex
        // 卡片容器本身不建立裁剪：滚动区 + 图片已经消耗嵌套裁剪深度，
        // 再嵌套会以 clip_constraint_capacity 拒绝整场候选（属框架既有上限）。
        let card = cjguiComposableVertical(nodeBase, "prototype-card-${key}",
            CjguiComposableUiStyle(fixedWidth: cardWidth, gap: 4, padding: 6, cornerRadius: 8,
                background: theme.card.background, border: theme.card.border))
        let image = session.domain.recordImage(recordIndex)
        let imagePath = if (image.size > 0) {
            "${session.project.root}/${image}"
        } else {
            ""
        }
        if (imagePath.size > 0 && exists(Path(imagePath))) {
            card.add(
                cjguiComposableImage(nodeBase + 1, "prototype-card-image-${key}", imagePath,
                    CjguiComposableUiStyle(fixedWidth: cardWidth - 12, fixedHeight: 96, cornerRadius: 6,
                        clipsContent: true), imageResourceId: key, imageResourceVersion: 1))
        } else {
            card.add(
                cjguiComposableText(nodeBase + 2, "prototype-card-image-missing-${key}", "图片缺失",
                    CjguiComposableUiStyle(fixedHeight: 96,
                        textColor: theme.feedbackStyle(CjguiComposableUiFeedbackKind.ERROR).base.textColor,
                        fontSize: 12.0)))
        }
        card.add(
            cjguiComposableButton(nodeBase + 3, "prototype-card-title-${key}", session.domain.recordTitle(recordIndex),
                "SELECT_RECORD", recordIndex,
                CjguiComposableUiStyle(fixedHeight: 24, growX: 1, padding: 4, fontSize: 12.0,
                    textColor: theme.heading.textColor, textMaxLines: 1, textOverflow: "ellipsis", cornerRadius: 4),
                ownerInteractionState: if (selected) {
                    CjguiComposableUiInteractionState.SELECTED
                } else {
                    CjguiComposableUiInteractionState.NONE
                }))
        card.add(
            cjguiComposableText(nodeBase + 4, "prototype-card-meta-${key}", session.domain.recordCardMeta(recordIndex),
                CjguiComposableUiStyle(fontSize: 10.5, textColor: theme.body.textColor, textMaxLines: 1,
                    textOverflow: "ellipsis")))
        return card
    }

    private func buildDiagnosticsPanel(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let panel = cjguiComposableVertical(90, "prototype-diagnostics",
            CjguiComposableUiStyle(padding: 8, gap: 2, cornerRadius: 6, background: theme.card.background,
                border: theme.card.border))
        let region = session.region
        panel.add(
            cjguiComposableText(91, "prototype-diagnostics-title", "只读诊断（不改任何 owner 状态）",
                CjguiComposableUiStyle(fontSize: 11.0, fontWeight: 600, textColor: theme.heading.textColor)))
        panel.add(
            cjguiComposableText(92, "prototype-diagnostics-lines",
                "scene=${region.sceneState()} acceptedVersion=${region.acceptedStructureVersion()} " +
                    "candidateVersion=${region.candidateStructureVersion()} idle=${region.sceneTransactionIdle()} " +
                    "structures=${region.acceptedStructurePayload().size}B fields=${region.fieldsPayload().size}B",
                CjguiComposableUiStyle(fontSize: 10.5, textColor: theme.body.textColor, textMaxLines: 4,
                    textOverflow: "ellipsis")))
        panel.add(
            cjguiComposableText(93, "prototype-diagnostics-document",
                "uiDocument=${session.project.uiDocumentPath} status=${session.workspace.statusText()}",
                CjguiComposableUiStyle(fontSize: 10.5, textColor: theme.body.textColor, textMaxLines: 3,
                    textOverflow: "ellipsis")))
        coreDiagnostics(panel, theme)
        return panel
    }

    private func coreDiagnostics(panel: CjguiComposableUiNode, theme: CjguiComposableUiTheme): Unit {
        let _ = panel
        let _ = theme
    }

    private func buildProjectPicker(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let panel = cjguiComposableHorizontal(95, "prototype-project-picker",
            CjguiComposableUiStyle(gap: 6, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER, padding: 6,
                cornerRadius: 6, background: theme.card.background, border: theme.card.border))
        panel.add(
            cjguiComposableText(96, "prototype-project-picker-label", "项目目录：",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        panel.add(
            cjguiComposableTextInput(97, "prototype-project-path", "绝对路径", projectPathInput, 1,
                theme.fieldStyle().boundStyle(growX: Some(1)), fieldId: "prototype-project-path",
                displayValueRole: "path"))
        panel.add(
            chromeButton(99, "prototype-browse-project", "浏览…", "PROTOTYPE_BROWSE_PROJECT",
                theme.actionStyle(quiet: true), theme))
        panel.add(
            chromeButton(98, "prototype-open-project", "打开", "PROTOTYPE_OPEN_PROJECT",
                theme.actionStyle(primary: true), theme))
        return panel
    }

    private func chromeButton(nodeId: Int64, semanticId: String, label: String, actionName: String,
        role: CjguiComposableUiNamedStyle, theme: CjguiComposableUiTheme, enabled!: Bool = true): CjguiComposableUiNode {
        let _ = theme
        let bound = role.boundStyle()
        return cjguiComposableButton(nodeId, semanticId, label, actionName, -1, bound.style, enabled: enabled,
            interactionStyle: bound.interaction, semanticHelp: label)
    }

    /// 头部应用/取消与生成动作同一可用性口径：选中记录被筛掉时停用，
    /// 按钮外观与点击拒绝保持一致，不画成可用却拒绝写入。
    private func draftActionsAvailable(): Bool {
        return !(session.domain.recordCount() > 0 && !session.domain.selectionVisible())
    }

    // ——— 事件 ———

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_SCROLL && event.node.nodeId == 40 &&
            event.frameworkScrollApplied && cancelRecordReveal("已滚动，定位已取消", keepOffset: true)) {
            refresh()
            return CjguiComposableUiDispatchResult(true)
        }
        var observation: ?PrototypeMeasurementRecord = None
        if (measurementEnabled) {
            if (let Some(recorder) <- measurementRecorder) {
                observation = recorder.begin("window_input", event.node.fieldId, event.inputSequence)
            }
        }
        if (let Some(generated) <- session.region.handleEventIfClaimed(event)) {
            if (generated.didApply) {
                refresh()
            }
            if (let Some(recorder) <- measurementRecorder) {
                recorder.complete(observation, generated.didApply, if (generated.didApply) {
                    "owner_applied"
                } else {
                    "region_not_applied"
                })
            }
            return generated
        }
        if (let Some(recorder) <- measurementRecorder) {
            recorder.complete(observation, false, "not_claimed_by_region")
        }
        if (session.project.hasView("reader")) {
            if (let Some(readerResult) <- prototypeReaderApplyEvent(session, event)) {
                if (readerResult.didApply) {
                    // reader 动作（保存/切换/编辑）自带的状态要进 chrome 状态行，
                    // 否则上一次退出拒绝等旧消息会一直留在画面上。
                    statusMessage = session.readerStatus
                    refresh()
                }
                return readerResult
            }
        }
        if (event.eventKind == 28) {
            if (event.node.semanticId == "prototype-project-path") {
                projectPathInput = event.text
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.semanticId == "prototype-record-key") {
                recordKeyInput = event.text
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.semanticId == "prototype-filter" || event.node.semanticId == "prototype-filter-compact" ||
                event.node.semanticId == "prototype-card-filter") {
                if (session.domain.setQuery(event.text)) {
                    // 筛选变化后旧通知（如“已切换到 X”）不再描述当前状态：清掉它。
                    // 当前状态仍由 overallStatus 从当前选择与可用性投影。
                    if (!cancelRecordReveal("筛选已变化，定位已取消")) { statusMessage = "" }
                    refresh()
                }
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == 27) {
            let action = event.node.actionName
            if (tailDemo && action.startsWith("TAIL_DEMO_")) {
                if (action == "TAIL_DEMO_APPEND") {
                    tailLines.add("新增行 ${tailLines.size + 1}")
                    tailStatus = if (tailFollow) {
                        "已新增：等待 accepted 结算后揭示"
                    } else {
                        "已新增：跟随已退出，保留当前位置"
                    }
                } else if (action == "TAIL_DEMO_REFLOW") {
                    tailTallFooter = !tailTallFooter
                    tailStatus = "末尾高度变化：按 accepted extent 结算"
                } else if (action == "TAIL_DEMO_TOGGLE_FOLLOW") {
                    tailFollow = !tailFollow
                    if (tailFollow) {
                        let _ = tailViewport.requestOffset(tailViewport.maximumOffset())
                        tailSelfRequestedOffset = tailViewport.offset()
                    }
                    tailStatus = if (tailFollow) {
                        "已恢复跟随（明确动作）"
                    } else {
                        "已暂停跟随（明确动作）"
                    }
                } else if (action == "TAIL_DEMO_RETURN") {
                    tailFollow = true
                    let _ = tailViewport.requestOffset(tailViewport.maximumOffset())
                    tailSelfRequestedOffset = tailViewport.offset()
                    tailStatus = "已返回尾部并恢复跟随"
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (splitDemo && (action == "SPLIT_DEMO_TRANSLATE" || action == "SPLIT_DEMO_REBIND")) {
                getStdOut().writeln(
                    "SPLIT_CHANGE_REQUEST action=${action} sequence=${event.inputSequence} " +
                        "before=${demoSplit.firstSize()} binding=${demoBinding}")
                if (action == "SPLIT_DEMO_TRANSLATE") {
                    demoTranslation = if (demoTranslation == 0.0) {
                        24.0
                    } else {
                        0.0
                    }
                } else {
                    demoSplit = CjguiComposableUiSplitState(demoSplit.firstSize(), 40, 40)
                    demoBinding += 1
                }
                refresh()
                getStdOut().flush()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "SELECT_RECORD") {
                let recordIndex = event.node.resourceId
                if (!session.domain.visibleIndices().contains(recordIndex)) {
                    return CjguiComposableUiDispatchResult(false)
                }
                let cancelledReveal = cancelRecordReveal("已选择记录，定位已取消")
                if (session.domain.selectRecordIndex(recordIndex)) {
                    session.binding.rebind()
                    // 与状态行同一口径：标题只负责显示，空标题回退稳定 key。
                    statusMessage = "已切换到 ${session.domain.selectionDisplayName()}"
                    refresh()
                } else if (cancelledReveal) {
                    refresh()
                }
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == PROTOTYPE_CREATE_RECORD) {
                let wasFiltered = !session.domain.queryText().isEmpty()
                let result = bridge.executeFromHuman(CjguiSharedOperationActionInvocation(PROTOTYPE_CREATE_RECORD, -1,
                    ArrayList<Int64>([PROTOTYPE_PROJECT_RESOURCE_ID]), ArrayList<CjguiSharedOperationActionArgument>()))
                if (result.applied) {
                    let _ = cancelRecordReveal("新增记录，定位已取消")
                    recordKeyInput = session.domain.selectedKey()
                    statusMessage = "已新增 ${recordKeyInput}" + if (wasFiltered) { "（已清除筛选）" } else { "" }
                } else {
                    statusMessage = "新增记录被拒绝：${result.reason}"
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_LOCATE_RECORD") {
                statusMessage = requestRecordReveal()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_APPLY" || action == "PROTOTYPE_CANCEL") {
                // 与生成动作/字段同一可用性口径：选中记录被筛掉时头部动作也停用，
                // 不在看不见的记录上应用/取消草稿。
                if (!draftActionsAvailable()) {
                    statusMessage = "当前筛选没有选中记录：已停用应用/取消；清除筛选后恢复"
                    refresh()
                    return CjguiComposableUiDispatchResult(true)
                }
            }
            if (action == "PROTOTYPE_APPLY") {
                let (ok, reason) = session.domain.activeObject().applyDraft()
                statusMessage = if (ok) {
                    "已应用草稿"
                } else {
                    "应用被拒绝：${reason}"
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_CANCEL") {
                let _ = session.domain.activeObject().cancelDraft()
                statusMessage = "已取消草稿"
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_THEME_TOGGLE") {
                session.setDark(!session.dark)
                // higAppearanceName 是持久化/诊断 token，用户状态用按钮同款浅色/深色。
                let appearance = if (session.dark) {
                    "深色"
                } else {
                    "浅色"
                }
                statusMessage = "外观：${appearance}"
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_SAVE_UI") {
                statusMessage = saveUiDocument()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_PUBLISHED_LAYOUT_PREVIEW" || action == "PROTOTYPE_PUBLISHED_LAYOUT_ADOPT" ||
                action == "PROTOTYPE_PUBLISHED_LAYOUT_CANCEL") {
                statusMessage = handlePublishedLayoutAction(action)
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_SAVE_SESSION") {
                statusMessage = saveSession()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_RELOAD") {
                statusMessage = reloadDeclaration()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_DIAGNOSTICS") {
                diagnosticsVisible = !diagnosticsVisible
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_PROJECTS" && !publishedProject) {
                projectsVisible = !projectsVisible
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_AI_INFO") {
                aiPanelVisible = !aiPanelVisible
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_ENABLE_COLLABORATION" && publishedProject && connection.isNone()) {
                collaborationRequested = true
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_AI_WRITE_FILE") {
                aiPanelMessage = writeAiConnectionDocument()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_NARROW_LIST") {
                narrowListVisible = !narrowListVisible
                if (!narrowListVisible) {
                    let _ = cancelRecordReveal("列表已收起，定位已取消")
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_CLEAR_FILTER") {
                let _ = session.domain.setQuery("")
                if (!cancelRecordReveal("已清除筛选，定位已取消")) { statusMessage = "已清除筛选" }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action.startsWith("PROTOTYPE_COLUMNS_")) {
                let parsed = Int64.parse(action["PROTOTYPE_COLUMNS_".size..])
                let _ = session.domain.setColumnCount(parsed)
                statusMessage = "列数：${session.domain.columnCount()}"
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_BROWSE_PROJECT") {
                if (let Some(value) <- window) {
                    match (value.chooseDirectoryResult()) {
                        case CjguiDirectoryChoice.Selected(path) =>
                            projectPathInput = path
                            pendingSwitchPath = ""
                        case CjguiDirectoryChoice.Failed =>
                            statusMessage = "系统目录选择未完成。可手动输入目录路径。"
                        case CjguiDirectoryChoice.Cancelled => ()
                    }
                }
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "PROTOTYPE_OPEN_PROJECT") {
                statusMessage = switchProject(projectPathInput.trim())
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (publishedLayoutSubmitting()) {
            return closeDecisionStatus("新版布局正在采用，请等候结算", false)
        }
        // reader 正文未保存时具名拒绝，不提供“再次点击放弃”：正文丢失不可恢复，
        // 必须先走公开保存动作。表单草稿/界面结构的二次确认语义保持独立。
        if (prototypeReaderHasUnsavedDocuments(session)) {
            return closeDecisionStatus("有未保存的阅读正文（含其他对象）：请先保存再关闭", false)
        }
        // R2: any record in the project may hold an unsaved draft, not only the
        // active one (edit A, select clean B, then close). The UI-document
        // guard below keeps its own independent meaning.
        if (session.domain.hasAnyDraftChanges()) {
            let allowed = secondCloseIntent()
            return closeDecisionStatus(if (allowed) {
                "放弃未应用草稿并关闭"
            } else {
                "有未应用草稿（含其他记录）：请应用、取消，或再次关闭窗口以放弃"
            }, allowed)
        }
        if (!session.workspace.closeDecision().canClose) {
            let allowed = secondCloseIntent()
            return closeDecisionStatus(if (allowed) {
                "放弃未保存界面并关闭"
            } else {
                "有未保存界面结构：再次关闭窗口以放弃，或先保存界面"
            }, allowed)
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    /// 关闭决定会被框架在决策版本变化后重新确认。重写同一文案并再次 refresh
    /// 会自己推高决策版本（场景接受也计入），形成“重确认→刷新→再重确认”的
    /// 循环，退出 preflight 永远等不到空闲。文案未变化时不刷新。
    private func closeDecisionStatus(message: String, allowed: Bool): CjguiComposableUiDispatchResult {
        if (statusMessage != message) {
            statusMessage = message
            refresh()
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: allowed)
    }
    /// 应用级退出（⌘Q/原生 Quit）走与窗口关闭相同的业务判据，但不消费
    /// “再次关闭以放弃”的窗口确认意图：退出拒绝后窗口原样保留。
    public func requestApplicationExit(): Bool {
        if (publishedLayoutSubmitting()) {
            let _ = closeDecisionStatus("新版布局正在采用，请等候结算", false)
            return false
        }
        if (prototypeReaderHasUnsavedDocuments(session)) {
            statusMessage = "有未保存的阅读正文（含其他对象）：请先保存再退出"
            refresh()
            return false
        }
        if (session.domain.hasAnyDraftChanges()) {
            statusMessage = "有未应用草稿（含其他记录）：请应用或取消后再退出"
            refresh()
            return false
        }
        if (!session.workspace.closeDecision().canClose) {
            statusMessage = "有未保存界面结构：请先保存界面再退出"
            refresh()
            return false
        }
        return true
    }

    public func applicationExitDidCommit(): Unit {
        firstCloseAttempt = false
    }

    public func applicationExitDidCancel(): Unit {
        statusMessage = "已取消退出，可继续编辑"
        refresh()
    }

    /// 保存界面：导出当前已接受结构到项目 ui 文档；失败保留旧文件与旧界面。
    /// 模板新建的项目可能还没有 ui/ 目录：文档会话按契约拒绝不存在的父目录，
    /// 宿主在这里补建（只建界面文档的直接父目录，路径仍以项目根为锚）。
    func saveUiDocument(): String {
        let settled = settleDocument()
        if (settled == "pending_scene" || settled == "pending_ticket") {
            return "界面文档保存稍后再试：${settled}"
        }
        let documentDirectory = Path(session.project.uiDocumentPath).parent
        if (!exists(documentDirectory)) {
            try {
                Directory.create(documentDirectory, recursive: true)
            } catch (error: Exception) {
                return "界面文档保存失败：无法创建目录 ${documentDirectory.toString()}" +
                    "（${prototypeBriefError(error)}）"
            }
        }
        let result = session.documentSession.save(session.workspace.surface())
        if (result.applied) {
            // 首次保存把「尚无界面文档」变成「已有已接受结构」：阶段随之可提交。
            session.documentPhase = "ready"
            session.documentPhaseReason = "document_saved"
        }
        return "界面文档保存：${prototypeDescribeSessionResult(result)} path=${session.project.uiDocumentPath}"
    }

    /// 保存原型会话：只写业务草稿/已应用值与视图选择，不隐式 Apply。
    func saveSession(): String {
        if (session.project.recordSet.allowCreate && startupSessionStatus != "new" &&
            startupSessionStatus != "restored" && startupSessionStatus != "legacy_preserved") {
            return "原有会话未能载入，原文件已保留。"
        }
        if (let Some(loaded) <- workSession) {
            let saved = loaded.save(prototypeSessionPayload(session))
            return if (saved.ok) {
                "已保存原型会话：${session.project.sessionPath}"
            } else {
                "原型会话保存失败：${saved.reason}"
            }
        }
        return "未启用原型会话"
    }

    private func publishedLayoutSubmitting(): Bool {
        if (let Some((load, _)) <- publishedLayoutLoad) {
            return load.stateFor(session.workspace.surface()).mode == "submitted"
        }
        return false
    }

    private func publishedLayoutBasisIssue(layout: PrototypePublishedLayout,
        basis: CjguiUiDocumentSessionState): String {
        let current = session.documentSession.stateFor(session.workspace.surface())
        if (session.documentPhase != "ready" || current.mode != "idle" || current.path != basis.path ||
            current.savedDigest != basis.savedDigest || current.savedBaseline != basis.savedBaseline) {
            return "本地界面保存关联或基线已变化，请重新查看"
        }
        let saved = cjguiReadUiDocument(current.path)
        if (!saved.ok || saved.structureSha256 != current.savedDigest) {
            return "本地界面文件已变化，请先恢复或重新打开这个项目"
        }
        let issue = layout.contractIssue(session.project)
        return if (issue.size == 0) { "" } else { "项目业务或资源已变化（${issue}），请使用原布局" }
    }

    private func handlePublishedLayoutAction(action: String): String {
        let layout = match (publishedLayout) {
            case Some(value) => value
            case None => return "当前项目没有已发布布局"
        }
        let surface = session.workspace.surface()
        if (!session.region.sceneTransactionIdle() || publishedLayoutSubmitting()) {
            return "界面操作正在结算，请稍后再试"
        }
        if (action == "PROTOTYPE_PUBLISHED_LAYOUT_PREVIEW") {
            let basis = session.documentSession.stateFor(surface)
            let issue = publishedLayoutBasisIssue(layout, basis)
            if (issue.size > 0) { return "新版布局无法预览：${issue}" }
            let load = CjguiGeneratedUiDocumentSession()
            let preview = load.previewReloadPath(surface, layout.path, policy: CJGUI_UI_DOCUMENT_POLICY_REPLACE)
            if (!preview.applied) { return "新版布局无法预览：${preview.detail}" }
            let plan = load.preview().getOrThrow()
            if (plan.fileDigest != layout.digest) { return "新版布局来源已变化，请重新打开新版应用" }
            if (!plan.changed) { return "当前已经使用新版布局" }
            publishedLayoutViewport = CjguiComposableUiScrollViewport()
            publishedLayoutLoad = Some((load, basis))
            return "正在查看新版布局"
        }
        let (load, basis) = match (publishedLayoutLoad) {
            case Some(value) => value
            case None => return "请先查看新版布局"
        }
        if (action == "PROTOTYPE_PUBLISHED_LAYOUT_CANCEL") {
            let _ = load.cancelPreview()
            publishedLayoutLoad = None
            return "已取消预览，保留当前布局"
        }
        let issue = publishedLayoutBasisIssue(layout, basis)
        if (issue.size > 0) {
            publishedLayoutLoad = None
            return "新版布局未采用：${issue}"
        }
        let result = load.confirmReload(surface)
        if (!result.submitted) {
            publishedLayoutLoad = None
            return if (result.reason == "ui_document_baseline_changed") {
                "预览后已有布局变化，请重新查看新版布局"
            } else {
                "新版布局未采用：${result.detail}"
            }
        }
        return "新版布局已提交，正在等待票据 ${result.token}"
    }

    private func settlePublishedLayout(): String {
        if (!publishedLayoutSubmitting()) { return "" }
        let load = publishedLayoutLoad.getOrThrow()[0]
        let result = load.finishReload(session.workspace.surface())
        if (result.reason == "ui_document_pending") { return "pending_ticket" }
        publishedLayoutLoad = None
        statusMessage = if (result.accepted) {
            "已采用新版布局（票据 ${result.token}），待保存界面"
        } else {
            "新版布局未采用（票据 ${result.token}）：${result.detail}"
        }
        refresh()
        return statusMessage
    }

    /// 重新载入项目声明（不重编译、不重启）：新增字段保留同身份字段的草稿与焦点，
    /// 声明不合法时保留旧项目。
    func reloadDeclaration(): String {
        let loaded: ?PrototypeProject = try {
            Some(PrototypeProjectLoader.load(projectPath))
        } catch (error: Exception) {
            None
        }
        if (let Some(updated) <- loaded) {
            if (updated.id != session.project.id) {
                return "声明的项目 id 与当前会话不同：请用“项目”打开另一个项目"
            }
            let outcome = session.adoptDeclaration(updated)
            if (outcome.startsWith("declaration_updated")) {
                session.binding.rebind()
                return "声明重载：${outcome}（owner/目录/绑定已同步）"
            }
            if (outcome == "declaration_unchanged") {
                return "声明重载：没有新增字段或动作"
            }
            return "声明重载被拒绝：${outcome}；保留当前项目与已有草稿"
        }
        return "声明重载被拒绝：prototype_declaration 不合法或文件缺失；保留当前项目"
    }

    /// 打开另一个项目：先完整准备新会话（声明/owner/目录/工作区），成功后才切换；
    /// 外部连接通过桥与新会话成为同一目标，旧会话随后关闭。失败或未确认时保留旧项目。
    func switchProject(path: String): String {
        if (path.size == 0) {
            return "项目目录不能为空"
        }
        if (!session.region.sceneTransactionIdle()) {
            return "场景刷新进行中：请稍后再切换项目"
        }
        let draftDirty = session.domain.hasAnyDraftChanges()
        let documentDirty = !session.workspace.closeDecision().canClose
        if ((draftDirty || documentDirty) && pendingSwitchPath != path) {
            pendingSwitchPath = path
            let reasons = if (draftDirty && documentDirty) {
                "未应用草稿和未保存界面"
            } else if (draftDirty) {
                "未应用草稿"
            } else {
                "未保存的界面结构"
            }
            return "当前项目有${reasons}：再次打开同一项目将放弃${reasons}并切换；旧项目不会被静默覆盖"
        }
        let updated = try {
            PrototypeProjectLoader.load(path)
        } catch (error: Exception) {
            return "项目打开被拒绝：${prototypeBriefError(error)}。请修正声明后重试"
        }
        // 新会话完整准备成功后才动旧会话；构造/构建失败时旧项目保持可用。
        let prepared: ?PrototypeSession = try {
            Some(PrototypeSession(updated, session.dark))
        } catch (error: Exception) {
            None
        }
        if (let None <- prepared) {
            return "项目准备失败：${updated.id} 的会话/能力目录无法建立；保留当前项目"
        }
        let nextSession = prepared.getOrThrow()
        session.close()
        session = nextSession
        // 同一个外部连接改指新会话：窗口可见内容与模型读到的 owner 是同一个。
        // 成功收养新会话后把原生窗口标题同步到实际当前项目。标题是展示元数据，
        // 窗口/target/会话身份不变；守卫拒绝或加载失败已在此之前返回，旧标题保留。
        if (let Some(win) <- window) {
            let _ = win.setWindowTitle(updated.title)
        }
        projectPath = path
        projectRoot = prototypeParentDirectory(path)
        projectPathInput = path
        workSession = prototypeOpenWorkSession(session.project, {payload => prototypeValidateSessionPayload(payload)})
        if (session.project.recordSet.allowCreate) {
            restoreWorkSession()
        }
        bridge.adopt(nextSession)
        recordKeyInput = ""
        pendingRecordReveal = None
        startupDocumentPending = true
        startupDocumentStatus = ""
        documentSettlePending = false
        pendingSwitchPath = ""
        narrowListVisible = false
        refresh()
        return "已切换到项目 ${updated.title}（${updated.root}；连接目标第 ${bridge.generation()} 代）"
    }

    /// 启动后按空闲场景边界导入项目界面文档；失败保留默认空界面并给出具名原因。
    func startupDocument(): String {
        if (!startupDocumentPending) {
            return startupDocumentStatus
        }
        if (!session.region.sceneTransactionIdle() || session.workspace.startupPending()) {
            return startupDocumentStatus
        }
        startupDocumentPending = false
        if (!exists(Path(session.project.uiDocumentPath))) {
            session.documentPhase = "absent"
            session.documentPhaseReason = "no_ui_document"
            startupDocumentStatus = "项目界面文档尚不存在（保存界面后会生成）"
            // 空生成区要说明下一步，不能只留空白：尚无界面文档时给出可执行入口。
            // 不依赖区域结构版本号（空结构提交后版本也会前进，按版本判断会漏提示）。
            statusMessage = "还没有界面文档：点「交给 AI」生成连接说明交给外部 AI，由它生成首个界面并保存；或用「项目」打开带界面的示例模板"
            return startupDocumentStatus
        }
        let result = session.workspace.beginStartup(session.project.uiDocumentPath)
        startupDocumentStatus = prototypeDescribeSessionResult(result)
        if (result.submitted) {
            session.documentPhase = "loading"
            session.documentPhaseReason = "startup_in_flight"
            documentSettlePending = true
            refresh()
        } else {
            // 没有进入在途就是启动终态失败：具名发布，不继续假装“仍在载入”。
            session.documentPhase = "failed"
            session.documentPhaseReason = result.reason
        }
        return startupDocumentStatus
    }

    /// 每个正常空闲回合消费既有文档会话结算接口。启动载入票据、公开
    /// undo/redo 票据以及“无在途时仍可观察历史”都由 `workspace.finish()`
    /// 统一处理；这里只做门控和状态投影，不手工清 pending、不改 mode。
    /// 返回 "" 表示本回合无终态变化；否则返回最近一次真实结算状态。
    func settleDocument(): String {
        if (!session.region.sceneTransactionIdle()) {
            return if (documentSettlePending || publishedLayoutSubmitting()) {
                "pending_scene"
            } else {
                ""
            }
        }
        settleRecordReveal()
        let published = settlePublishedLayout()
        if (published.size > 0) { return published }
        let result = session.workspace.finish()
        if (result.reason == "ui_document_pending") {
            // 票据仍在途：保留待结算标记，下个空闲回合继续消费同一接口。
            documentSettlePending = true
            return "pending_ticket"
        }
        let hadPending = documentSettlePending
        documentSettlePending = false
        if (result.reason == "ui_document_no_submission") {
            // 普通空闲回合：finish() 只做了历史观察，没有终态变化，
            // 不刷新、不覆盖状态文案，避免制造忙循环。
            return ""
        }
        startupDocumentStatus = prototypeDescribeSessionResult(result)
        if (result.startup) {
            // 启动载入的真实终态：成功=可提交，失败=具名原因。普通历史/保存结算
            // 不改启动阶段，避免把一次 undo 的终态当成启动结果发布。
            session.documentPhase = if (result.applied) {
                "ready"
            } else {
                "failed"
            }
            session.documentPhaseReason = if (result.applied) {
                "startup_settled"
            } else {
                result.reason
            }
        }
        if (result.applied || hadPending || result.reason != "ui_document_no_submission") {
            refresh()
        }
        return startupDocumentStatus
    }

    private func requestRecordReveal(): String {
        let _ = cancelRecordReveal("定位已被新请求取代")
        let key = recordKeyInput
        let index = session.domain.objectIndexForKey(key)
        if (index < 0) {
            return if (key.isEmpty()) { "请输入记录键" } else { "找不到记录 ${key}" }
        }
        if (!session.domain.visibleIndices().contains(index)) {
            return "记录 ${key} 在当前筛选之外"
        }
        if (let Some(value) <- window) {
            let scene = value.windowProgress().acceptedSceneVersion
            let nodes = value.acceptedSceneNodes()
            let list = prototypeRecordListIndex(nodes, session.listViewport)
            if (prototypeVisibleRecordTitle(nodes, list, key, index)) {
                traceRecordReveal("already_visible", key, scene)
                return "已定位 ${key}"
            }
            if (value.revealVirtualListItem("prototype-record-list", key, session.listViewport)) {
                pendingRecordReveal = Some(PrototypeRecordRevealRequest(key, session.domain.queryText(),
                    session.domain.selectedKey(), scene, session.listViewport.requestGeneration()))
                traceRecordReveal("requested", key, scene)
                return "正在定位 ${key}"
            }
        }
        return "当前列表无法定位 ${key}"
    }

    private func traceRecordReveal(phase: String, key: String, scene: Int64): Unit {
        if (traceRecordRows) {
            getStdErr().writeln("CJGUI_PROTOTYPE_RECORD_REVEAL phase=${phase} key=${key} scene=${scene}")
        }
    }

    private func cancelRecordReveal(message: String, keepOffset!: Bool = false): Bool {
        let pending = match (pendingRecordReveal) {
            case Some(value) => value
            case None => return false
        }
        pendingRecordReveal = None
        if (!keepOffset && session.listViewport.requestGeneration() == pending.viewportGeneration) {
            let _ = session.listViewport.requestOffset(session.listViewport.acceptedOffset())
        }
        traceRecordReveal("cancelled", pending.key, pending.afterScene)
        if (statusMessage == "正在定位 ${pending.key}") { statusMessage = message }
        return true
    }

    private func settleRecordReveal(): Unit {
        let pending = match (pendingRecordReveal) {
            case Some(value) => value
            case None => return
        }
        if (session.domain.queryText() != pending.query || session.domain.selectedKey() != pending.selectedKey) {
            let _ = cancelRecordReveal("当前记录或筛选已变化，定位已取消")
            refresh()
            return
        }
        let value = match (window) {
            case Some(w) => w
            case None => return
        }
        let scene = value.windowProgress().acceptedSceneVersion
        if (scene <= pending.afterScene) { return }
        let nodes = value.acceptedSceneNodes()
        let list = prototypeRecordListIndex(nodes, session.listViewport)
        let index = session.domain.objectIndexForKey(pending.key)
        if (session.domain.visibleIndices().contains(index) && prototypeVisibleRecordTitle(nodes, list, pending.key, index)) {
            pendingRecordReveal = None
            traceRecordReveal("accepted", pending.key, scene)
            statusMessage = "已定位 ${pending.key}"
            refresh()
        } else if (!value.hasPendingSceneRefresh()) {
            let _ = cancelRecordReveal("当前列表未显示 ${pending.key}")
            refresh()
        }
    }

    func startupStatus(): String {
        return startupDocumentStatus
    }

    func sessionStartupStatus(): String {
        return startupSessionStatus
    }

    func enableTrace(): Unit {
        traceEnabled = true
    }

    func projectsPanelVisible(): Bool {
        return projectsVisible
    }

    func diagnosticsPayload(): String {
        return "project=${session.project.root} ui=${session.project.uiDocumentPath} " +
            "session=${session.project.sessionPath} dark=${session.dark}"
    }

    private var firstCloseAttempt: Bool = false

    private func secondCloseIntent(): Bool {
        if (firstCloseAttempt) {
            return true
        }
        firstCloseAttempt = true
        return false
    }
}
