package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*

/// 多窗口工作区宿主：窗口与区域完全来自 v2 声明的 `windows[]/regions[]`。
/// 每个窗口控制器只组合自己声明的区域；业务 owner 与生成区域仍由共享
/// `PrototypeWorkspaceSession` 持有，窗口不复制 domain，也不另建字段状态机。
class PrototypeWorkspaceMultiHost <: CjguiSharedOperationWindowProjectionTargetProvider &
    CjguiSharedOperationWindowProgressTargetProvider {
    let workspace: PrototypeWorkspace
    let session: PrototypeWorkspaceSession
    let app: PrototypeWorkspacePlatform
    private let workSession: ?CjguiComposableUiWorkSession
    private var sessionStatus: String = "new"
    private var dark: Bool = false
    private let liveControllers: ArrayList<PrototypeWorkspaceWindowController>
    private let liveWindows: HashMap<String, String>
    private let bindingGenerations: HashMap<String, Int64>
    /// 每窗每区域各自的绑定代次：owner 实际换绑只退休该区域的目标，
    /// 固定 record 的兄弟区域与同 owner 的只读投影保持原代次。
    private let regionBindingGenerations: HashMap<String, Int64>
    private let targetProvider: PrototypeWorkspaceTargetProvider
    /// 外部重开请求在 owner turn 内到达，此时 AppKit 会话正被调度；
    /// 立即 openWindow 会被拒绝（application_turn_active）。请求先排队，
    /// 由 tick 在 turn 之外打开；动作如实返回“已排队”。
    private let pendingReopens: ArrayList<String>
    /// 启动有界等待用尽仍未落定的窗口：READY 必须如实带出，不能把
    /// “等过 180 轮”当成区域已接受启动文档。
    private let startupUnsettled: HashSet<String>
    private var status: String = ""
    private var closed: Bool = false

    init(workspace: PrototypeWorkspace) {
        this.workspace = workspace
        this.dark = getVariable("CJGUI_WORKSPACE_DARK") == Some("1")
        let session = PrototypeWorkspaceSession(workspace, this.dark)
        this.session = session
        this.app = prototypeCreateWorkspacePlatform()
        this.liveControllers = ArrayList<PrototypeWorkspaceWindowController>()
        this.liveWindows = HashMap<String, String>()
        this.bindingGenerations = HashMap<String, Int64>()
        this.regionBindingGenerations = HashMap<String, Int64>()
        this.targetProvider = PrototypeWorkspaceTargetProvider(workspaceDomain: Some(session.domain))
        this.pendingReopens = ArrayList<String>()
        this.startupUnsettled = HashSet<String>()
        let loaded = CjguiComposableUiWorkSession(workspace.sessionPath, PROTOTYPE_WORKSPACE_SESSION_SCHEMA,
            16 * 1024 * 1024, { text => prototypeWorkspaceSessionValidate(text) })
        this.workSession = Some(loaded)
        let read = loaded.load()
        if (read.ok) {
            let parsed = prototypeParseWorkspaceSession(workspace, read.payload)
            if (parsed.ok) {
                let state = parsed.state.getOrThrow()
                let (restored, reason) = prototypeRestoreWorkspaceSessionState(this.session, state)
                sessionStatus = if (restored) { "restored" } else { "refused:${reason}" }
            } else {
                sessionStatus = "refused:${parsed.reason}"
            }
        } else if (read.reason != "file_read_failed") {
            sessionStatus = "refused:${read.reason}"
        }
        this.dark = this.session.dark
        if (this.dark) { this.app.setThemePreference("dark") }
        this.status = "工作区已打开：${workspace.entities.size} 实体 / ${workspace.regions.size} 区域 / " +
            "${workspace.windows.size} 窗口（会话 ${sessionStatus}）"
    }

    func workspaceSession(): PrototypeWorkspaceSession {
        return session
    }

    func workspaceTargetProvider(): PrototypeWorkspaceTargetProvider {
        return targetProvider
    }

    public func windowProjectionTargets(): ArrayList<String> {
        let result = ArrayList<String>()
        for (declaration in workspace.windows) {
            if (let Some(identity) <- liveWindows.get(declaration.id)) {
                if (app.window(declaration.id, identity).isSome()) { result.add(identity) }
            }
        }
        return result
    }

    private func windowForTarget(target: String): ?CjguiComposableUiWindow {
        for ((key, identity) in liveWindows) {
            if (target == identity) { return app.window(key, identity) }
        }
        return None
    }

    public func windowProjectionForTarget(target: String): ?CjguiSharedOperationWindowProjection {
        return windowForTarget(target).map({ window => window.windowProjection() })
    }

    public func windowProgressForTarget(target: String): ?CjguiSharedOperationWindowProgress {
        return windowForTarget(target).map({ window => window.windowProgress() })
    }

    func collectionWindowTarget(regionId: String): String {
        for (window in workspace.windows) {
            if (window.regionIds.contains(regionId)) {
                return liveWindows.get(window.id) ?? ""
            }
        }
        return ""
    }

    /// The hand-written list builds every filtered row. Its accepted semantic
    /// projection includes clipped rows. Viewport offset is a separate fact.
    func materializedCollectionRows(regionId: String, windowTarget: String): Int64 {
        if (windowTarget.isEmpty()) { return 0 }
        let prefix = "workspace-list-row-${regionId}-"
        if (let Some(projection) <- windowProjectionForTarget(windowTarget)) {
            var count: Int64 = 0
            for (node in projection.nodes) {
                if (node.semanticId.startsWith(prefix) &&
                    Int64.tryParse(node.semanticId[prefix.size..]).isSome()) {
                    count += 1
                }
            }
            return count
        }
        return 0
    }

    func regionForTarget(target: String): ?PrototypeWorkspaceRegionRuntime {
        if (let Some(provider) <- targetProvider.targetedResolve(target)) {
            let region = match (provider as CjguiGeneratedUiWindowRegion) {
                case Some(value) => value
                case None => return None
            }
            for (controller in liveControllers) {
                let key = controller.logicalWindowId()
                if (let Some(identity) <- liveWindows.get(key)) {
                    if (app.window(key, identity).isSome()) {
                        for (runtime in controller.ownedRegions()) {
                            if (refEq(runtime.region, region)) { return Some(runtime) }
                        }
                    }
                }
            }
        }
        return None
    }

    func statusText(): String {
        return status
    }

    func isDark(): Bool {
        return dark
    }

    func setStatus(text: String): Unit {
        status = text
    }

    /// 声明顺序打开所有窗口；每个窗口只组合自己的区域。就绪判据是窗口场景
    /// 实际接受，而不是固定 pump 次数或硬编码窗口数。
    func openDeclaredWindows(): Bool {
        for (window in workspace.windows) {
            if (!openDeclaredWindow(window.id)) {
                return false
            }
        }
        return true
    }

    private func windowDeclaration(windowId: String): ?PrototypeWorkspaceWindow {
        return workspace.window(windowId)
    }

    private func regionsFor(window: PrototypeWorkspaceWindow): ArrayList<PrototypeWorkspaceRegionRuntime> {
        let result = ArrayList<PrototypeWorkspaceRegionRuntime>()
        for (regionId in window.regionIds) {
            if (let Some(runtime) <- session.region(regionId)) {
                result.add(runtime)
            }
        }
        return result
    }

    func openDeclaredWindow(windowId: String): Bool {
        if (liveWindows.contains(windowId)) {
            return false
        }
        let declaration = match (windowDeclaration(windowId)) {
            case Some(value) => value
            case None => return false
        }
        // The domain lives for the workspace. A reopened window prepares its
        // saved documents on new surfaces with new view state and history.
        if (bindingGenerations.contains(windowId)) {
            for (index in 0..session.regions.size) {
                let previous = session.regions[index]
                if (declaration.regionIds.contains(previous.declaration.id)) {
                    let domain = session.domain.domain(previous.declaration.entityId).getOrThrow()
                    session.regions[index] = PrototypeWorkspaceRegionRuntime(workspace, previous.declaration, domain,
                        session.theme)
                }
            }
        }
        let regions = regionsFor(declaration)
        if (regions.size == 0) {
            return false
        }
        let generation = (bindingGenerations.get(windowId) ?? 0) + 1
        bindingGenerations.add(windowId, generation)
        let regionGenerations = ArrayList<Int64>()
        for (runtime in regions) {
            regionBindingGenerations.add(regionGenerationKey(windowId, runtime.declaration.id), generation)
            regionGenerations.add(generation)
        }
        let controller = PrototypeWorkspaceWindowController(this, declaration, regions,
            10000000 * (dependencyWindowOrdinal(windowId) + 1), generation)
        let width = UInt32(workspace.windowWidth)
        let height = UInt32(workspace.windowHeight)
        let identifier = match (app.openWindow(windowId, controller,
            CjguiMacosApplicationWindowConfiguration(declaration.title, width, height))) {
            case Some(value) => value
            case None => return false
        }
        if (let Some(window) <- app.window(windowId, identifier)) {
            controller.attachWindow(window)
        } else {
            return false
        }
        liveControllers.add(controller)
        liveWindows.add(windowId, identifier)
        targetProvider.register(windowId, declaration.title, identifier, generation, regionGenerations, regions)
        // 以真实场景接受为就绪：有界等待，不把固定次数当证明。
        var waited: Int64 = 0
        while (waited < 240) {
            if (let Some(window) <- app.window(windowId, identifier)) {
                let progress = window.windowProgress()
                if (progress.acceptedSceneVersion > 0) {
                    break
                }
            } else {
                break
            }
            app.pumpOneTurn()
            waited += 1
        }
        let settled = settleWindowStartup(controller)
        if (settled) {
            let _ = startupUnsettled.remove(windowId)
        } else {
            startupUnsettled.add(windowId)
        }
        return true
    }

    /// 启动是否真的落定：READY 行据此如实报告，未落定的窗口具名列出。
    func startupReport(): String {
        if (startupUnsettled.size == 0) {
            return "settled"
        }
        var ids = ""
        for (window in workspace.windows) {
            if (startupUnsettled.contains(window.id)) {
                if (ids.size > 0) {
                    ids += ","
                }
                ids += window.id
            }
        }
        return "unsettled:${ids}"
    }

    /// 逐窗完成启动载入：上一个窗口的真实结构接受/拒绝落定后再开下一窗。
    /// 这是多窗启动实测采用的顺序化措施；称其为 layout_hot_prefix_budget 的
    /// 根因没有证据，该归因仍未证实。返回是否在界限内落定；用尽界限不是就绪证明。
    private func settleWindowStartup(controller: PrototypeWorkspaceWindowController): Bool {
        var began = false
        var waited: Int64 = 0
        var settled = false
        while (waited < 180) {
            app.pumpOneTurn()
            if (controller.startupDocuments()) {
                began = true
            }
            controller.requestPendingScenes()
            let _ = controller.settleDocuments()
            if (began && controller.startupSettled()) {
                settled = true
                break
            }
            if (controller.startupSettled() && controller.startupNothingToLoad()) {
                settled = true
                break
            }
            waited += 1
        }
        getStdErr().writeln("CJGUI_MW_WINDOW window=${controller.logicalWindowId()} " +
            "startup=${controller.startupSummary()} waited=${waited} settled=${settled}")
        getStdErr().flush()
        return settled
    }

    private func dependencyWindowOrdinal(windowId: String): Int64 {
        var index: Int64 = 0
        for (window in workspace.windows) {
            if (window.id == windowId) {
                return index
            }
            index += 1
        }
        return 0
    }

    /// 同一逻辑窗口关闭后重新打开获得新的 window generation 与 target 身份；
    /// 旧 target 已退休，不会落到新实例。
    /// 外部动作在 owner turn 内到达时只登记重开；窗口由 tick 在 turn 之外创建。
    /// 同一逻辑窗口必须已关闭，否则不产生第二个实例。
    func scheduleReopen(windowId: String): Bool {
        if (liveWindows.contains(windowId) || pendingReopens.contains(windowId)) {
            return false
        }
        if (windowDeclaration(windowId).isNone()) {
            return false
        }
        pendingReopens.add(windowId)
        return true
    }

    func liveWindowIds(): ArrayList<String> {
        let result = ArrayList<String>()
        for (window in workspace.windows) {
            if (liveWindows.contains(window.id)) {
                result.add(window.id)
            }
        }
        return result
    }

    /// 窗口实际关闭后才退休其 target；pending 候选按既有
    /// 完成协议终结，随后注销 provider 条目。
    func windowDidClose(windowId: String): Unit {
        var index = liveControllers.size - 1
        while (index >= 0) {
            if (liveControllers[index].logicalWindowId() == windowId) {
                let controller = liveControllers[index]
                for (runtime in controller.ownedRegions()) {
                    runtime.region.rejectPendingOnClose()
                    runtime.close()
                }
                liveControllers.remove(at: index)
            }
            index -= 1
        }
        let _ = liveWindows.remove(windowId)
        targetProvider.retire(windowId)
        status = "窗口 ${windowId} 已关闭；target 已退休"
    }

    /// 每轮主泵后运行：启动/结算区域 UI 文档、检测待接受候选、清理已由
    /// 系统关闭的窗口记录。所有动作仍走真实区域事务。
    func tick(): Unit {
        while (pendingReopens.size > 0) {
            let windowId = pendingReopens.remove(at: 0)
            let opened = openDeclaredWindow(windowId)
            getStdErr().writeln("CJGUI_MW_REOPEN window=${windowId} opened=${opened}")
            getStdErr().flush()
            if (opened) {
                status = "已重新打开窗口 ${windowId}"
                refreshAll()
            }
        }
        for (window in workspace.windows) {
            if (let Some(identifier) <- liveWindows.get(window.id)) {
                if (app.window(window.id, identifier).isNone()) {
                    windowDidClose(window.id)
                }
            }
        }
        for (controller in ArrayList<PrototypeWorkspaceWindowController>(liveControllers)) {
            let _ = controller.startupDocuments()
            let _ = controller.settleDocuments()
        }
        // 外部提交/启动载入把候选交给区域后，下一次场景必须由该窗口真实重建。
        // 只在场景事务空闲时请求一次：在途场景的 prepared 候选不能被新刷新取消。
        for (controller in liveControllers) {
            controller.requestPendingScenes()
        }
    }

    /// 人类按钮与公开动作共用同一个保存结果；返回值是真实写入/失败，
    /// 不在 AI 侧直接改 session 文件或偷偷 Apply。
    func saveWorkspaceSessionOutcome(): CjguiSharedOperationActionResult {
        let payload = prototypeWorkspaceSessionPayload(session)
        if (let Some(loaded) <- workSession) {
            let saved = loaded.save(payload)
            if (saved.ok) {
                sessionStatus = "saved"
                return CjguiSharedOperationActionResult(true, false, 0, 0, "workspace_session_saved")
            }
            sessionStatus = "refused:${saved.reason}"
            return CjguiSharedOperationActionResult(false, false, 0, 0,
                "workspace_session_save_failed:${saved.reason}")
        }
        return CjguiSharedOperationActionResult(false, false, 0, 0, "workspace_session_disabled")
    }

    /// 显式项目读取复用保存时的业务载荷及各 live 区域的 UI 文档基线。
    func saveStateJson(): String {
        let sessionDirty = match (workSession) {
            case Some(value) => value.isDirty(prototypeWorkspaceSessionPayload(session)).toString()
            case None => "null"
        }
        let documents = ArrayList<String>()
        for (controller in liveControllers) {
            for (runtime in controller.ownedRegions()) {
                let state = runtime.documentSession.stateFor(runtime.workspace.surface())
                let dirty = if (state.mode == "mismatch") { "null" } else { state.unsaved.toString() }
                let id = prototypeJsonEscape(runtime.declaration.id)
                documents.add("{\"region\":\"${id}\",\"dirty\":${dirty}}")
            }
        }
        return "{\"work_session_dirty\":${sessionDirty},\"ui_documents\":[" +
            String.join(documents.toArray(), delimiter: ",") + "]}"
    }

    func saveWorkspaceSession(): String {
        let outcome = saveWorkspaceSessionOutcome()
        return if (outcome.applied) {
            "工作区会话已保存：${workspace.sessionPath}"
        } else {
            "工作区会话保存失败：${outcome.reason}"
        }
    }

    func saveUiDocumentsOutcome(): CjguiSharedOperationActionResult {
        var saved = 0
        var failed = 0
        var firstFailure = ""
        for (controller in liveControllers) {
            for (runtime in controller.ownedRegions()) {
                if (runtime.region.acceptedStructureVersion() <= 0) { continue }
                let result = runtime.documentSession.save(runtime.workspace.surface())
                if (result.applied) {
                    saved += 1
                } else {
                    failed += 1
                    if (firstFailure.isEmpty()) { firstFailure = result.reason }
                }
            }
        }
        if (failed > 0) {
            return CjguiSharedOperationActionResult(false, false, 0, 0,
                "ui_documents_save_failed:${failed}:saved:${saved}:${firstFailure}")
        }
        return CjguiSharedOperationActionResult(true, false, 0, 0, "ui_documents_saved:${saved}")
    }

    func saveUiDocuments(): String {
        let outcome = saveUiDocumentsOutcome()
        if (!outcome.applied) {
            return "界面保存失败：${outcome.reason}"
        }
        return "界面已保存（${outcome.reason.replace("ui_documents_saved:", "")} 个区域）"
    }

    func toggleTheme(): Unit {
        dark = !dark
        session.setDark(dark)
        app.setThemePreference(if (dark) { "dark" } else { "light" })
        refreshAll()
    }

    func refreshAll(): Unit {
        for (controller in liveControllers) {
            controller.scheduleProjectionRefresh()
        }
    }

    func refreshEntity(entityId: String): Unit {
        for (controller in liveControllers) {
            for (runtime in controller.ownedRegions()) {
                if (runtime.declaration.entityId == entityId) {
                    controller.scheduleProjectionRefresh()
                    break
                }
            }
        }
    }

    func selectWorkspaceRecord(entityId: String, domain: PrototypeProjectDomain,
        invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let result = domain.executeFromExternal(invocation)
        if (result.applied && result.versionAfter != result.versionBefore) {
            let _ = rebindWorkspaceOwners(entityId: entityId)
            refreshEntity(entityId)
        }
        return result
    }

    /// 外部命令执行后统一重绑并刷新所有窗口。
    func workspaceDidChange(): Unit {
        let _ = rebindWorkspaceOwners()
        refreshAll()
    }

    private func regionGenerationKey(windowId: String, regionId: String): String {
        return "${windowId}/${regionId}"
    }

    /// 只有 owner/binding 身份实际变化才退休该目标并发布新代次：同 owner 的
    /// Apply、数据更新或主题变化不换代。pending 候选按既有拒绝协议终结。
    func rebindWorkspaceOwners(entityId!: String = ""): Bool {
        var changed = false
        for (controller in ArrayList<PrototypeWorkspaceWindowController>(liveControllers)) {
            let windowId = controller.logicalWindowId()
            if (let Some(identifier) <- liveWindows.get(windowId)) {
                for (runtime in controller.ownedRegions()) {
                    if (entityId.size > 0 && runtime.declaration.entityId != entityId) {
                        continue
                    }
                    if (runtime.declaration.recordKey.size > 0) {
                        continue
                    }
                    let before = runtime.binding.boundOwnerId()
                    runtime.binding.rebind()
                    let after = runtime.binding.boundOwnerId()
                    if (before == after) {
                        continue
                    }
                    runtime.region.rejectPendingOnOwnerChange()
                    let key = regionGenerationKey(windowId, runtime.declaration.id)
                    let generation = (regionBindingGenerations.get(key) ?? 0) + 1
                    regionBindingGenerations.add(key, generation)
                    targetProvider.retireRegion(windowId, runtime.declaration.id)
                    targetProvider.registerRegion(windowId, controller.windowTitle(), identifier, runtime, generation)
                    changed = true
                }
            }
        }
        return changed
    }

    func close(): Bool {
        if (closed) { return true }
        if (!app.close()) { return false }
        for (windowId in liveWindowIds()) {
            windowDidClose(windowId)
        }
        closed = true
        return true
    }

    func isOpen(): Bool {
        return !closed && app.isOpen()
    }
}

/// 单个声明窗口的控制器：只组合自己的区域，但共享工作区会话/owner。
class PrototypeWorkspaceWindowController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant &
    CjguiComposableUiWindowCloseLifecycle {
    private let host: PrototypeWorkspaceMultiHost
    private let declaration: PrototypeWorkspaceWindow
    private let regions: ArrayList<PrototypeWorkspaceRegionRuntime>
    private let idBase: Int64
    private let bindingGeneration: Int64
    private var window: ?CjguiComposableUiWindow = None
    private var revisionValue: Int64 = 1
    private var statusMessage: String = ""
    private var firstCloseAttempt: Bool = false
    private var startupHandled: HashSet<String> = HashSet<String>()
    private let refreshedCandidateVersions: HashMap<String, Int64> = HashMap<String, Int64>()
    private var refreshDeferred: Bool = false

    init(host: PrototypeWorkspaceMultiHost, declaration: PrototypeWorkspaceWindow,
        regions: ArrayList<PrototypeWorkspaceRegionRuntime>, idBase: Int64, bindingGeneration: Int64) {
        this.host = host
        this.declaration = declaration
        this.regions = regions
        this.idBase = idBase
        this.bindingGeneration = bindingGeneration
        this.statusMessage = declaration.title
    }

    func logicalWindowId(): String {
        return declaration.id
    }

    func windowTitle(): String {
        return declaration.title
    }

    func ownedRegions(): ArrayList<PrototypeWorkspaceRegionRuntime> {
        return regions
    }

    func requestRefresh(): Unit {
        revisionValue += 1
        if (let Some(value) <- window) {
            value.requestRefresh()
        }
    }

    func scheduleProjectionRefresh(): Unit {
        if (regionsSceneIdle()) {
            requestRefresh()
        } else {
            refreshDeferred = true
        }
    }

    /// 每个候选版本只请求一次场景；场景事务在途时等待，不用新刷新取消它。
    /// 刷新是窗口级的：本窗口任一区域仍有在途候选时推迟，否则会把兄弟区域
    /// 刚准备好的候选以 request_changed 取消（首次生成被取消的真实入口之一）。
    func requestPendingScenes(): Unit {
        if (refreshDeferred && regionsSceneIdle()) {
            refreshDeferred = false
            requestRefresh()
        }
        if (!regionsSceneIdle()) {
            return
        }
        var needRefresh = false
        for (runtime in regions) {
            if (runtime.workspace.startupPending()) {
                continue
            }
            let version = runtime.region.candidateStructureVersion()
            if (version > 0 && version > runtime.region.acceptedStructureVersion()) {
                let key = runtime.declaration.id
                if (refreshedCandidateVersions.get(key) != Some(version)) {
                    refreshedCandidateVersions.add(key, version)
                    needRefresh = true
                }
            }
        }
        if (needRefresh) {
            requestRefresh()
        }
    }

    private func regionsSceneIdle(): Bool {
        for (runtime in regions) {
            if (!runtime.region.sceneTransactionIdle()) {
                return false
            }
        }
        return true
    }

    public func uiSceneVersion(): Int64 {
        var value = revisionValue + host.workspaceSession().revisionValue
        for (runtime in regions) {
            value += runtime.region.revision()
        }
        return value
    }

    public func attachWindow(value: CjguiComposableUiWindow): Unit {
        window = Some(value)
        for (runtime in regions) {
            runtime.region.attachWindow(value)
        }
    }

    public func startupDocuments(): Bool {
        var began = false
        for (runtime in regions) {
            if (runtime.region.acceptedStructureVersion() > 0 || startupHandled.contains(runtime.declaration.id)) {
                continue
            }
            if (runtime.workspace.startupPending() || !runtime.region.sceneTransactionIdle()) {
                continue
            }
            let _ = runtime.workspace.beginStartup(runtime.declaration.uiDocumentPath)
            startupHandled.add(runtime.declaration.id)
            began = true
        }
        // 载入已把候选交给区域；场景刷新由 requestPendingScenes 在事务空闲时
        // 发起，避免立刻 requestRefresh 取消刚准备的候选。
        return began
    }

    func startupSettled(): Bool {
        for (runtime in regions) {
            if (runtime.workspace.startupPending()) {
                return false
            }
            if (!runtime.region.sceneTransactionIdle()) {
                return false
            }
        }
        return true
    }

    /// 没有启动文档可载入（已接受或声明未给路径）也算落定，
    /// 否则无文档窗口会白等满界限并被误报为未就绪。
    func startupNothingToLoad(): Bool {
        for (runtime in regions) {
            if (runtime.region.acceptedStructureVersion() == 0 &&
                runtime.declaration.uiDocumentPath.size > 0) {
                return false
            }
        }
        return true
    }

    func startupSummary(): String {
        let builder = StringBuilder()
        var first = true
        for (runtime in regions) {
            if (!first) {
                builder.append(",")
            }
            first = false
            builder.append("${runtime.declaration.id}=v${runtime.region.acceptedStructureVersion()}/" +
                "${if (runtime.region.sceneState().size > 0) { runtime.region.sceneState() } else { "none" }}")
        }
        return builder.toString()
    }

    /// 普通回合结算所有在途界面操作，不只启动载入：undo/redo 也走同一
    /// session finish 与票据终态。未终态候选保留；只有真实接受/历史失效
    /// 才请求刷新，不在这里手改 pending 或 mode。
    public func settleDocuments(): Bool {
        var changed = false
        for (runtime in regions) {
            if (!runtime.region.sceneTransactionIdle()) {
                continue
            }
            let result = runtime.workspace.finish()
            if (result.accepted || result.reason == "accepted_then_changed" ||
                result.reason == "ui_document_history_invalidated") {
                changed = true
            }
        }
        if (changed) {
            refreshDeferred = true
        }
        // 兄弟区域仍在途时不刷新：窗口级 requestRefresh 会取消它准备好的候选。
        if (refreshDeferred && regionsSceneIdle()) {
            refreshDeferred = false
            requestRefresh()
        }
        return changed
    }

    public func buildUi(): CjguiComposableUiNode {
        let theme = host.workspaceSession().theme
        let root = cjguiComposableVertical(idBase + 1, "workspace-window-${declaration.id}",
            CjguiComposableUiStyle(background: theme.page.background, padding: 10, gap: 8,
                growX: 1, growY: 1, clipsContent: true))
        root.add(buildHeader(theme))
        if (regions.size == 1) {
            root.add(buildRegion(theme, regions[0], 0))
        } else {
            let (lefts, centers, rights, bottoms) = partitionByLayout()
            let body = cjguiComposableHorizontal(idBase + 2, "workspace-window-body-${declaration.id}",
                CjguiComposableUiStyle(gap: 10, growX: 1, growY: 1))
            for (runtime in lefts) {
                body.add(buildRegion(theme, runtime, 230))
            }
            for (runtime in centers) {
                body.add(buildRegion(theme, runtime, 0))
            }
            for (runtime in rights) {
                body.add(buildRegion(theme, runtime, 380))
            }
            root.add(body)
            for (runtime in bottoms) {
                root.add(buildRegion(theme, runtime, 0, fixedHeight: 220))
            }
        }
        root.add(cjguiComposableText(idBase + 3, "workspace-window-status-${declaration.id}", statusMessage,
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 2,
                textOverflow: "ellipsis")))
        if (firstCloseAttempt) {
            let actions = cjguiComposableWrap(idBase + 4, "workspace-window-close-actions",
                CjguiComposableUiStyle(gap: 8), rowGap: 4)
            actions.add(cjguiComposableButton(idBase + 5, "workspace-window-cancel-close",
                "继续编辑", "WS_CANCEL_CLOSE", -1, CjguiComposableUiStyle(fixedHeight: 28)))
            root.add(actions)
        }
        return root
    }

    private func partitionByLayout(): (ArrayList<PrototypeWorkspaceRegionRuntime>,
        ArrayList<PrototypeWorkspaceRegionRuntime>, ArrayList<PrototypeWorkspaceRegionRuntime>,
        ArrayList<PrototypeWorkspaceRegionRuntime>) {
        let lefts = ArrayList<PrototypeWorkspaceRegionRuntime>()
        let centers = ArrayList<PrototypeWorkspaceRegionRuntime>()
        let rights = ArrayList<PrototypeWorkspaceRegionRuntime>()
        let bottoms = ArrayList<PrototypeWorkspaceRegionRuntime>()
        for (runtime in regions) {
            match (runtime.declaration.layout) {
                case "left" => lefts.add(runtime)
                case "right" => rights.add(runtime)
                case "bottom" => bottoms.add(runtime)
                case _ => centers.add(runtime)
            }
        }
        return (lefts, centers, rights, bottoms)
    }

    private func buildHeader(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let header = cjguiComposableHorizontal(idBase + 10, "workspace-window-header-${declaration.id}",
            CjguiComposableUiStyle(gap: 8, growX: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
        header.add(cjguiComposableText(idBase + 11, "workspace-window-title-${declaration.id}",
            declaration.title, CjguiComposableUiStyle(fontSize: 16.0, fontWeight: 600,
                textColor: theme.heading.textColor, growX: 1)))
        if (declaration.role == "workspace") {
            header.add(cjguiComposableButton(idBase + 12, "workspace-window-theme-${declaration.id}",
                "浅色/深色", "WS_THEME", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
            header.add(cjguiComposableButton(idBase + 13, "workspace-window-save-ui-${declaration.id}",
                "保存界面", "WS_SAVE_UI", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
            header.add(cjguiComposableButton(idBase + 14, "workspace-window-save-session-${declaration.id}",
                "保存会话", "WS_SAVE_SESSION", -1,
                CjguiComposableUiStyle(fixedHeight: 28, textColor: theme.heading.textColor)))
        }
        return header
    }

    private func regionIndex(regionId: String): Int64 {
        var index: Int64 = 0
        while (index < regions.size) {
            if (regions[index].declaration.id == regionId) {
                return index
            }
            index += 1
        }
        return 0
    }

    private func buildRegion(theme: CjguiComposableUiTheme, runtime: PrototypeWorkspaceRegionRuntime,
        fixedWidth: Int64, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        if (runtime.declaration.viewKind == "list" || runtime.declaration.viewKind == "cards") {
            return buildListPane(theme, runtime, fixedWidth, fixedHeight: fixedHeight)
        }
        return buildFormPane(theme, runtime, fixedWidth, fixedHeight: fixedHeight)
    }

    private func domainFor(runtime: PrototypeWorkspaceRegionRuntime): ?PrototypeProjectDomain {
        return host.workspaceSession().domain.domain(runtime.declaration.entityId)
    }

    private func buildListPane(theme: CjguiComposableUiTheme, runtime: PrototypeWorkspaceRegionRuntime,
        fixedWidth: Int64, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        let regionId = runtime.declaration.id
        let base = idBase + 1000 * (regionIndex(regionId) + 1)
        let pane = cjguiComposableVertical(base + 1, prototypeWorkspaceCollectionSemanticId(regionId),
            CjguiComposableUiStyle(gap: 6, padding: 8, cornerRadius: 6, background: theme.card.background,
                border: theme.card.border, fixedWidth: fixedWidth, fixedHeight: fixedHeight,
                alignY: if (fixedHeight > 0) { CJGUI_COMPOSABLE_UI_ALIGN_START } else {
                    CJGUI_COMPOSABLE_UI_ALIGN_STRETCH
                },
                growX: if (fixedWidth > 0) { 0 } else { 1 }, growY: if (fixedHeight > 0) { 0 } else { 1 }))
        pane.add(cjguiComposableText(base + 2, "workspace-list-title-${regionId}", runtime.declaration.title,
            CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600, textColor: theme.heading.textColor)))
        let domain = match (domainFor(runtime)) {
            case Some(value) => value
            case None => return pane
        }
        let rows = cjguiComposableVertical(base + 4, "workspace-list-rows-${regionId}",
            CjguiComposableUiStyle(gap: 4, growX: 1))
        var row: Int64 = 0
        for (index in domain.visibleIndices()) {
            let title = domain.recordTitle(index)
            let selected = domain.activeIndex() == index
            let label = "${if (selected) { "● " } else { "" }}${title}"
            rows.add(cjguiComposableButton(base + 10 + row, "workspace-list-row-${regionId}-${row}", label,
                "WS_SELECT:${runtime.declaration.entityId}:${index}", index,
                CjguiComposableUiStyle(fixedHeight: 28,
                    textColor: if (selected) { theme.heading.textColor } else { theme.body.textColor })))
            row += 1
        }
        if (row == 0) {
            pane.add(cjguiComposableText(base + 3, "workspace-list-empty-${regionId}", "当前没有记录",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        } else {
            let scroll = cjguiComposableScrollArea(base + 5, "workspace-list-scroll-${regionId}",
                runtime.listViewport, CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true))
            scroll.add(rows)
            pane.add(scroll)
        }
        // 同一区域也挂真实生成节点：AI 可为列表区域生成结构，手写列表不被替换。
        pane.add(runtime.region.buildNode(feedback: runtime.binding.formFeedback()))
        return pane
    }

    private func buildFormPane(theme: CjguiComposableUiTheme, runtime: PrototypeWorkspaceRegionRuntime,
        fixedWidth: Int64, fixedHeight!: Int64 = 0): CjguiComposableUiNode {
        let regionId = runtime.declaration.id
        let base = idBase + 1000 * (regionIndex(regionId) + 1)
        let pane = cjguiComposableVertical(base + 1, "workspace-form-pane-${regionId}",
            CjguiComposableUiStyle(gap: 6, padding: 8, cornerRadius: 6, background: theme.card.background,
                border: theme.card.border, fixedWidth: fixedWidth, fixedHeight: fixedHeight,
                alignY: if (fixedHeight > 0) { CJGUI_COMPOSABLE_UI_ALIGN_START } else {
                    CJGUI_COMPOSABLE_UI_ALIGN_STRETCH
                },
                growX: if (fixedWidth > 0) { 0 } else { 1 }, growY: if (fixedHeight > 0) { 0 } else { 1 }))
        let title = if (runtime.declaration.readOnly) {
            "${runtime.declaration.title}（只读）"
        } else {
            runtime.declaration.title
        }
        pane.add(cjguiComposableText(base + 2, "workspace-form-title-${regionId}", title,
            CjguiComposableUiStyle(fontSize: 13.0, fontWeight: 600, textColor: theme.heading.textColor)))
        if (runtime.region.acceptedStructureVersion() == 0) {
            pane.add(cjguiComposableText(base + 3, "workspace-form-empty-${regionId}",
                "暂无生成布局；可由 AI 生成或载入 UI 文档",
                CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 3)))
        }
        let scroll = cjguiComposableScrollArea(base + 4, "workspace-form-scroll-${regionId}",
            runtime.listViewport, CjguiComposableUiStyle(growX: 1, growY: 1, clipsContent: true))
        scroll.add(runtime.region.buildNode(feedback: runtime.binding.formFeedback()))
        pane.add(scroll)
        return pane
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        for (runtime in regions) {
            if (let Some(generated) <- runtime.region.handleEventIfClaimed(event)) {
                if (generated.didApply) {
                    // 同一 owner 可能被其他窗口的预览区域投影：Apply 后所有窗口
                    // 重新读取同一 owner，而不是只刷新发生输入的这一窗。
                    host.refreshEntity(runtime.declaration.entityId)
                }
                return generated
            }
        }
        if (event.eventKind == 27) {
            let action = event.node.actionName
            if (action == "WS_CANCEL_CLOSE" && firstCloseAttempt) {
                firstCloseAttempt = false
                statusMessage = "已取消关闭"
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_THEME") {
                host.toggleTheme()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_SAVE_SESSION") {
                statusMessage = host.saveWorkspaceSession()
                requestRefresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action == "WS_SAVE_UI") {
                statusMessage = host.saveUiDocuments()
                requestRefresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (action.startsWith("WS_SELECT:")) {
                let parts = action.split(":")
                if (parts.size == 3) {
                    let entityId = parts[1]
                    let index = try { Int64.parse(parts[2]) } catch (_: Exception) { -1 }
                    if (index >= 0) {
                        if (let Some(domain) <- host.workspaceSession().domain.domain(entityId)) {
                            let key = domain.recordKey(index)
                            if (!key.isEmpty()) {
                                let arguments = ArrayList<CjguiSharedOperationActionArgument>([
                                    CjguiSharedOperationActionArgument("key", CjguiSharedOperationValue.string(key))])
                                let result = host.selectWorkspaceRecord(entityId, domain,
                                    CjguiSharedOperationActionInvocation("SELECT_RECORD", domain.revision(),
                                        ArrayList<Int64>(), arguments))
                                if (result.applied && result.versionAfter != result.versionBefore) {
                                    statusMessage = "已选择 ${domain.selectionDisplayName()}"
                                }
                            }
                        }
                    }
                }
                return CjguiComposableUiDispatchResult(true)
            }
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    private func closeBlocked(): Bool {
        // 只检查本窗口可写实体与自己的区域 UI 文档；只读预览不因别的窗口
        // 的业务草稿被误阻断，未保存的界面仍按区域 closeDecision 保护。
        let writableEntities = HashSet<String>()
        for (runtime in regions) {
            if (!runtime.declaration.readOnly) {
                writableEntities.add(runtime.declaration.entityId)
            }
        }
        for (entityId in writableEntities) {
            if (let Some(domain) <- host.workspaceSession().domain.domain(entityId)) {
                if (domain.hasAnyDraftChanges()) {
                    return true
                }
            }
        }
        for (runtime in regions) {
            if (!runtime.workspace.closeDecision().canClose) {
                return true
            }
        }
        return false
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (closeBlocked()) {
            if (!firstCloseAttempt) {
                firstCloseAttempt = true
                statusMessage = "有未保存的界面或未应用的草稿。可先保存、继续编辑，或再次关闭此窗"
                requestRefresh()
                return CjguiComposableUiDispatchResult(true, shouldClose: false)
            }
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func windowCloseDidCommit(): Unit {
        host.windowDidClose(declaration.id)
    }

    public func beginSceneRefresh(): Bool {
        var result = true
        for (runtime in regions) {
            result = runtime.region.beginSceneRefresh() && result
        }
        return result
    }

    public func prepareSceneRefresh(): Bool {
        var result = true
        for (runtime in regions) {
            result = runtime.region.prepareSceneRefresh() && result
        }
        return result
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        let commands = ArrayList<CjguiComposableUiCommand>()
        for (runtime in regions) {
            for (command in runtime.region.generatedSceneCommands()) {
                commands.add(command)
            }
        }
        return commands
    }

    public func commitSceneRefresh(): Unit {
        for (runtime in regions) {
            runtime.region.commitSceneRefresh()
        }
    }

    public func rollbackSceneRefresh(): Unit {
        rollbackSceneRefresh("")
    }

    public func rollbackSceneRefresh(reason: String): Unit {
        for (runtime in regions) {
            runtime.region.rollbackSceneRefresh(reason)
        }
    }

    public func disposeSceneRefreshResources(): Unit {
        for (runtime in regions) {
            runtime.region.disposeSceneRefreshResources()
        }
    }
}

/// 多窗口连接的业务域：命令与窗口重开走公开动作；生成 UI 目标由
/// `ProtoWorkspaceTargetProvider` 单独提供，不再用“当前区域”猜测目标。
class PrototypeWorkspaceMultiDomain <: CjguiSharedOperationDomain & CjguiSharedOperationTargetedContextDomain &
    CjguiSharedOperationRangeReadDomain {
    private let host: PrototypeWorkspaceMultiHost
    private let collections: ArrayList<PrototypeWorkspaceCollection>

    init(host: PrototypeWorkspaceMultiHost) {
        this.host = host
        this.collections = ArrayList<PrototypeWorkspaceCollection>()
        for ((id, region) in prototypeWorkspaceCollectionRegions(host.workspace)) {
            let domain = host.workspaceSession().domain.domain(region.entityId).getOrThrow()
            collections.add(PrototypeWorkspaceCollection(id, region, domain))
        }
    }

    private func baseDomain(): ?PrototypeProjectDomain {
        if (host.workspace.entities.size == 0) {
            return None
        }
        return host.workspaceSession().domain.domain(host.workspace.entities[0].id)
    }

    public func resourceType(): String {
        return baseDomain().map({ value => value.resourceType() }) ?? "prototype-workspace"
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let base = match (baseDomain()) {
            case Some(value) => value.contextSnapshot()
            case None => CjguiSharedOperationContextSnapshot(1, host.workspace.id, "prototype-workspace",
                ArrayList<CjguiSharedOperationResource>(), streamIdentity: "workspace")
        }
        let resources = ArrayList<CjguiSharedOperationResource>(base.resources)
        for (collection in collections) {
            let region = collection.region
            let domain = collection.domain
            let windowTarget = host.collectionWindowTarget(region.id)
            let size = materializedEnd(collection, windowTarget)
            let scope = ArrayList<CjguiSharedOperationField>([
                CjguiSharedOperationField("entity", CjguiSharedOperationValue.string(region.entityId)),
                CjguiSharedOperationField("region", CjguiSharedOperationValue.string(region.id)),
                CjguiSharedOperationField("windowTarget", CjguiSharedOperationValue.string(windowTarget)),
                CjguiSharedOperationField("materialization", CjguiSharedOperationValue.string("nonvirtual")),
                CjguiSharedOperationField("selectionAction", CjguiSharedOperationValue.string("SELECT_RECORD")),
                CjguiSharedOperationField("selectionVersion", CjguiSharedOperationValue.integer(domain.revision()))])
            resources.add(collection.index.resource(domain, 0, size, focus: Some(""), scope: scope))
        }
        return CjguiSharedOperationContextSnapshot(base.version, base.contextName, base.resourceType,
            resources, relations: base.relations, streamIdentity: base.streamIdentity,
            ownerState: "windows=${host.workspace.windows.size};live=${host.liveWindowIds().size}")
    }

    public func contextSnapshotForExternalTargets(targets: ArrayList<Int64>):
        ?CjguiSharedOperationContextSnapshot {
        let base = contextSnapshot()
        for (target in targets) {
            var known = false
            for (resource in base.resources) {
                if (resource.id == target) { known = true; break }
            }
            if (!known) { return None }
        }
        // Catalog paging needs its scope, while business save state is read on
        // the explicit project resource.
        if (!targets.contains(2000)) { return Some(base) }
        return Some(CjguiSharedOperationContextSnapshot(base.version, base.contextName, base.resourceType,
            base.resources, relations: base.relations, streamIdentity: base.streamIdentity,
            ownerState: "${base.ownerState};save_state=${host.saveStateJson()}"))
    }

    private func findCollection(resourceId: Int64): ?PrototypeWorkspaceCollection {
        for (collection in collections) {
            if (collection.index.resourceId == resourceId) { return Some(collection) }
        }
        return None
    }

    private func materializedEnd(collection: PrototypeWorkspaceCollection, windowTarget: String): Int64 {
        let accepted = host.materializedCollectionRows(collection.region.id, windowTarget)
        let visible = collection.domain.visibleIndices().size
        return if (accepted < visible) { accepted } else { visible }
    }

    public func readRangeFromExternal(resourceId: Int64, start: Int64, end: Int64, expectedVersion: Int64):
        CjguiSharedOperationRangeRead {
        let collection = match (findCollection(resourceId)) {
            case Some(value) => value
            case None => return CjguiSharedOperationRangeRead(false, false, resourceId, 0, start, end, "",
                "collection_unavailable")
        }
        let size = materializedEnd(collection, host.collectionWindowTarget(collection.region.id))
        return collection.index.read(collection.domain, 0, size, start, end, expectedVersion, focus: Some(""))
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let descriptors = prototypeWorkspaceFormActionDescriptors()
        // 生成 UI 读写由连接按定向 provider 自动发布。
        if (collections.size > 0) {
            descriptors.add(CjguiSharedOperationActionDescriptor("SELECT_RECORD", "按集合选择记录",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("key", "STRING", true)]), 1, 1))
        }
        for (command in host.workspace.commands) {
            descriptors.add(CjguiSharedOperationActionDescriptor("WORKSPACE_COMMAND_${command.name}",
                "命令：${command.label}（${command.name} / ${command.kind}）",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        }
        for (window in host.workspace.windows) {
            descriptors.add(CjguiSharedOperationActionDescriptor(prototypeWorkspaceReopenActionName(window.id),
                "重新打开窗口：${window.title}（${window.id}）",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        }
        // 人和 AI 使用同一公开保存动作：人类按钮调用同一实现，AI 不需要
        // 直接改 session/ui 文件。
        descriptors.add(CjguiSharedOperationActionDescriptor("WS_SAVE_SESSION", "保存工作区会话（含未应用草稿）",
            ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        descriptors.add(CjguiSharedOperationActionDescriptor("WS_SAVE_UI", "保存开放窗口的已接受界面文档",
            ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        return descriptors
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    private func execute(invocation: CjguiSharedOperationActionInvocation):
        CjguiSharedOperationActionResult {
        if (invocation.actionName == "SELECT_RECORD") {
            let id = if (invocation.targetResourceIds.size == 1) { invocation.targetResourceIds[0] } else { -1 }
            let collection = match (findCollection(id)) {
                case Some(value) => value
                case None => return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_collection")
            }
            let before = collection.domain.revision()
            if (invocation.expectedVersion != before) {
                return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
            }
            return host.selectWorkspaceRecord(collection.region.entityId, collection.domain, invocation)
        }
        if (prototypeIsWorkspaceFormAction(invocation.actionName)) {
            let runtime = match (host.regionForTarget(prototypeArgument(invocation, "region"))) {
                case Some(value) => value
                case None => return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_target")
            }
            let result = prototypeInvokeWorkspaceForm(runtime, invocation)
            if (result.applied) { host.refreshEntity(runtime.declaration.entityId) }
            return result
        }
        if (invocation.actionName.startsWith("WORKSPACE_REOPEN_")) {
            for (window in host.workspace.windows) {
                if (prototypeWorkspaceReopenActionName(window.id) == invocation.actionName) {
                    if (host.scheduleReopen(window.id)) {
                        return CjguiSharedOperationActionResult(true, false, 0, 0, "window_reopen_scheduled")
                    }
                    return CjguiSharedOperationActionResult(false, false, 0, 0, "window_open_or_unknown")
                }
            }
            return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_window")
        }
        if (invocation.actionName == "WS_SAVE_SESSION") {
            return host.saveWorkspaceSessionOutcome()
        }
        if (invocation.actionName == "WS_SAVE_UI") {
            return host.saveUiDocumentsOutcome()
        }
        if (invocation.actionName.startsWith("WORKSPACE_COMMAND_")) {
            let commandName = invocation.actionName[18..]
            let outcome = prototypeExecuteWorkspaceCommand(host.workspaceSession(), commandName)
            if (outcome.applied) {
                host.workspaceDidChange()
                return CjguiSharedOperationActionResult(true, false, 0, 0, outcome.reason)
            }
            return CjguiSharedOperationActionResult(false, false, 0, 0, outcome.reason)
        }
        let base = match (baseDomain()) {
            case Some(value) => value
            case None => return CjguiSharedOperationActionResult(false, false, 0, 0, "no_domain")
        }
        return base.executeFromExternal(invocation)
    }
}

func prototypeWorkspaceReopenActionName(windowId: String): String {
    return "WORKSPACE_REOPEN_${windowId.replace("-", "_").replace(" ", "_").toAsciiUpper()}"
}

/// 多窗口工作区入口：声明驱动开窗、真实区域 provider、目标生命周期与恢复。
func prototypeRunWorkspaceWindowsHost(workspace: PrototypeWorkspace, args: Array<String>): Int64 {
    let host = PrototypeWorkspaceMultiHost(workspace)
    try {
        return prototypeRunOpenWorkspaceWindows(host, args)
    } finally {
        if (!host.close()) {
            getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_CLOSE_UNSETTLED")
        }
    }
}

private func prototypeRunOpenWorkspaceWindows(host: PrototypeWorkspaceMultiHost, args: Array<String>): Int64 {
    let workspace = host.workspace
    if (!host.openDeclaredWindows()) {
        getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_WINDOW_OPEN_FAILED")
        return 1
    }
    var connection: ?CjguiSharedOperationExternalConnection = None
    if (!prototypeHasArgument(args, "--no-connection")) {
        let domain = PrototypeWorkspaceMultiDomain(host)
        let candidate = CjguiSharedOperationExternalConnection(domain,
            prototypeWorkspaceWindowsAuthorization(workspace))
        let targetedOk = candidate.enableTargetedGeneratedUiProvider(host.workspaceTargetProvider())
        let contextOk = candidate.enableTargetedContextReads(domain)
        let rangesOk = candidate.enableRangeReads(domain)
        let windowsOk = candidate.enableWindowProjectionTargetReads(host) &&
            candidate.enableWindowProgressTargetReads(host)
        let attached = targetedOk && contextOk && rangesOk && windowsOk && host.app.attachExternalConnection(candidate)
        getStdErr().writeln("PROTOTYPE_TRACE workspace_windows_targeted=${targetedOk} " +
            "targeted_context=${contextOk} range_reads=${rangesOk} window_reads=${windowsOk} attached=${attached}")
        if (!attached) {
            candidate.close()
            getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_WINDOWS_CONNECTION_REFUSED")
            return 1
        }
        connection = Some(candidate)
    }
    if (let Some(value) <- connection) {
        if (let Some(info) <- value.connectionInfo()) {
            getStdOut().writeln("CJGUI_PROTOTYPE_WORKSPACE_DESCRIPTOR ${info.descriptorPath}")
        }
    }
    let startupReport = host.startupReport()
    if (startupReport != "settled") {
        getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_STARTUP_UNSETTLED ${startupReport}")
        getStdErr().flush()
    }
    getStdOut().writeln("CJGUI_PROTOTYPE_WORKSPACE_READY project=${workspace.id} root=${workspace.root} " +
        "entities=${workspace.entities.size} regions=${workspace.regions.size} " +
        "windows=${workspace.windows.size} view=workspace-windows startup=${startupReport}")
    getStdOut().flush()
    while (host.isOpen()) {
        host.app.pumpOneTurn()
        host.tick()
    }
    return if (host.close()) { 0 } else { 1 }
}
