package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*

/// 最小控制器：只验证宿主/原生窗口链本身，不参与原型界面（诊断与回归用）。
class PrototypeMinimalController <: CjguiComposableUiController {
    private var revision: Int64 = 1

    public func uiSceneVersion(): Int64 {
        return revision
    }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(1, "minimal-root", CjguiComposableUiStyle(padding: 12, gap: 8))
        root.add(cjguiComposableText(2, "minimal-title", "minimal", CjguiComposableUiStyle(fontSize: 16.0)))
        root.add(cjguiComposableButton(3, "minimal-button", "计数 +1", "INC", 0,
            CjguiComposableUiStyle(fixedHeight: 28)))
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == 27 && event.node.actionName == "INC") {
            revision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

/// 宿主本地公开连接的最小授权：只开放生成式界面的发现/提交与本项目的业务读回。
/// 这是可重复的本机 demo capability，不是生产凭据；协作 descriptor 关闭即失效。
func prototypeLocalAuthorization(allowCreate!: Bool = false): CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    for (action in ["GET_CONTEXT", "GET_GENERATED_UI", "SUBMIT_GENERATED_UI"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    let targets = ArrayList<Int64>()
    targets.add(2000)
    var targetIndex: Int64 = 0
    while (targetIndex < 400) {
        targets.add(3000 + targetIndex)
        targetIndex += 1
    }
    // 只授权项目 owner 真正声明过的动作：未声明的动作会让授权安全校验失败，
    // 连接启动被拒（这里不"顺手"放开一个没有声明的能力）。
    for (action in ["SELECT_RECORD", "FILTER_RECORDS", "RESTORE_DEFAULTS"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, targets, false))
    }
    if (allowCreate) {
        scopes.add(CjguiSharedOperationExternalActionScope(PROTOTYPE_CREATE_RECORD,
            ArrayList<Int64>([PROTOTYPE_PROJECT_RESOURCE_ID]), false))
    }
    // 表单草稿写入与业务 Apply/Cancel：字段/目标从生成式读回取得，动作名与
    // 生成式能力目录公布的 writer/ACTION 一致；仍进入应用同一会话入口。
    for (action in ["EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "APPLY_DRAFT", "CANCEL_DRAFT"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, targets, false))
    }
    // reader 视图的正文权威是共享文本文档工作区，文档 id 从 5000 起。读取
    // （READ_RANGE/SELECT_DOCUMENT）按 reader 语义开放全部资源；写入只授权
    //  reader 文档目标段，与表单字段资源分开。桥在非 reader 会话给同名占位
    // 描述符，授权门因此对表单/reader/欢迎态都安全。
    let readerTargets = ArrayList<Int64>()
    var readerIndex: Int64 = 0
    while (readerIndex < 400) {
        readerTargets.add(5000 + readerIndex)
        readerIndex += 1
    }
    for (action in ["READ_RANGE", "SELECT_DOCUMENT"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    for (action in ["INSERT_TEXT", "DELETE_RANGE", "REPLACE_RANGE", "REPLACE_RANGES",
        "SET_PREVIEW_LIMIT", "UNDO", "REDO"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, readerTargets, false))
    }
    return CjguiSharedOperationExternalAuthorization("prototype-host-local-model",
        "prototype-host-local-model-capability", scopes)
}

func prototypeArgumentValue(args: Array<String>, flag: String): String {
    var index: Int64 = 0
    while (index + 1 < args.size) {
        if (args[index] == flag) {
            return args[index + 1]
        }
        index += 1
    }
    return ""
}

func prototypeHasArgument(args: Array<String>, flag: String): Bool {
    for (argument in args) {
        if (argument == flag) {
            return true
        }
    }
    return false
}

main(args: Array<String>): Int64 { return prototypeHostMain(args) }

func prototypeHostMain(args: Array<String>): Int64 {
    if (prototypeHasArgument(args, "--minimal")) {
        let minimalController = PrototypeMinimalController()
        let minimalHost = cjguiCreatePlatformApplicationHost(minimalController,
            configuration: CjguiMacosApplicationWindowConfiguration("prototype minimal", 640u32, 420u32))
        let started = minimalHost.start()
        getStdErr().writeln("PROTOTYPE_MINIMAL started=${started} open=${minimalHost.isOpen()}")
        getStdErr().flush()
        if (started) {
            var turns: Int64 = 0
            while (turns < 40 && minimalHost.isOpen()) {
                let _ = minimalHost.pumpOneTurn()
                turns += 1
            }
        }
        minimalHost.close()
        return if (started) { 0 } else { 1 }
    }
    let workspaceCheckPath = prototypeArgumentValue(args, "--workspace-check")
    if (workspaceCheckPath.size > 0) {
        try {
            let workspace = PrototypeWorkspaceLoader.load(workspaceCheckPath)
            getStdOut().writeln("PROTOTYPE_WORKSPACE_READY id=${workspace.id} root=${workspace.root} " +
                "entities=${workspace.entities.size} regions=${workspace.regions.size} " +
                "relations=${workspace.relations.size} commands=${workspace.commands.size} " +
                "windows=${workspace.windows.size}")
            for (entity in workspace.entities) {
                getStdOut().writeln("PROTOTYPE_WORKSPACE_ENTITY id=${entity.id} fields=${entity.fields.size} " +
                    "records=${entity.recordSet.records.size}")
            }
            for (region in workspace.regions) {
                getStdOut().writeln("PROTOTYPE_WORKSPACE_REGION id=${region.id} entity=${region.entityId} " +
                    "layout=${region.layout} ui=${region.uiDocumentPath}")
            }
            getStdOut().flush()
            return 0
        } catch (error: Exception) {
            getStdOut().writeln("PROTOTYPE_WORKSPACE_REFUSED reason=${error.message}")
            getStdOut().flush()
            return 1
        }
    }
    if (prototypeHasArgument(args, "--multiwindow")) {
        let multiPath = prototypeArgumentValue(args, "--project")
        if (multiPath.size == 0) {
            getStdErr().writeln("usage: --project DIR --multiwindow")
            return 2
        }
        return prototypeRunMultiWindow(multiPath)
    }
    let parsed = prototypeProjectPathFromArguments(args)
    if (parsed[1] == "usage") {
        getStdErr().writeln("usage: CJGUIPrototypeHost [--project /absolute/project/dir] [--project-store DIR] [--collaboration]" +
            " [--self-check]\n" +
            "  无参数启动进入起始界面（新建/打开原型项目）；--project 直接打开指定项目。")
        return 2
    }
    let projectPath = parsed[0]
    // v2 工作区项目走工作区控制器；v1 继续旧控制器。schema 不同不是错误：
    // 只有“unsupported_schema”才回退旧加载器；其他 v2 声明错误具名拒绝。
    if (projectPath.size > 0) {
        try {
            let workspace = PrototypeWorkspaceLoader.load(projectPath)
            return prototypeRunWorkspaceHost(workspace, args)
        } catch (error: Exception) {
            if (!error.message.contains("prototype_workspace:unsupported_schema")) {
                getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_REFUSED reason=${error.message}")
                return 2
            }
        }
    }
    // 欢迎模式：无 --project 时先展示起始界面（新建/打开），连接绑定空桥，
    // 项目打开后桥收养会话（代 +1）。--project 保持原直达路径。
    let welcomeMode = projectPath.size == 0
    let splitDemo = prototypeHasArgument(args, "--split-demo")
    // F 补证入口：同一 --split-demo 可切横向轴，拖动仍走公开 splitState 路径。
    let splitDemoAxis = prototypeArgumentValue(args, "--split-demo-axis")
    // §11.6 末尾跟随小场景：直达路径手写演示（需 --project），见 LAYOUT_PRIMITIVES.md。
    let tailDemo = prototypeHasArgument(args, "--tail-demo")
    let clipProbe = if (prototypeArgumentValue(args, "--clip-probe").size > 0) {
        Int64.parse(prototypeArgumentValue(args, "--clip-probe"))
    } else {
        0
    }
    let welcomeBridge: ?PrototypeHostBridge = if (welcomeMode) {
        Some(PrototypeHostBridge())
    } else {
        None
    }
    // 场景控制器：直达路径仍是原 PrototypeHostController；欢迎模式是薄壳，
    // 打开项目后把所有控制器职责转发给内部真实的宿主控制器。
    let controller: CjguiComposableUiController = if (welcomeMode) {
        PrototypeAppController(welcomeBridge.getOrThrow())
    } else {
        try {
            PrototypeHostController(projectPath, clipProbeLevels: clipProbe, splitDemo: splitDemo,
                splitDemoAxis: splitDemoAxis, tailDemo: tailDemo)
        } catch (error: Exception) {
            getStdErr().writeln("CJGUI_PROTOTYPE_HOST_PROJECT_REFUSED reason=${error.message}")
            return 2
        }
    }
    // 无窗口自检：只构建一次手写+生成式场景树，用来区分“场景构建失败”和窗口/运行期问题。
    if (prototypeHasArgument(args, "--self-check")) {
        let tree: ?CjguiComposableUiNode = try {
            Some(controller.buildUi())
        } catch (error: Exception) {
            getStdErr().writeln("PROTOTYPE_SELF_CHECK_FAILED reason=${error.message}")
            None
        }
        if (let Some(root) <- tree) {
            var stack = ArrayList<CjguiComposableUiNode>()
            stack.add(root)
            var count: Int64 = 0
            while (stack.size > 0) {
                let node = stack.remove(at: stack.size - 1)
                count += 1
                for (child in node.children()) {
                    stack.add(child)
                }
            }
            getStdOut().writeln("PROTOTYPE_SELF_CHECK_OK nodes=${count}")
            getStdOut().flush()
            return 0
        }
        return 3
    }
    // 窗口：直达路径用项目声明尺寸/标题；欢迎模式用中性标题。启动后项目切换成功
    // 时由宿主调用窗口公开入口同步原生标题（见 switchProject）。
    let (windowTitle, windowWidth, windowHeight) = if (welcomeMode) {
        ("CJGUI 原型宿主", 1180, 800)
    } else {
        let direct = (controller as PrototypeHostController).getOrThrow().sessionProject()
        (direct.title, direct.windowWidth, direct.windowHeight)
    }
    let host = prototypeCreateSingleHost(controller,
        CjguiMacosApplicationWindowConfiguration(windowTitle, UInt32(windowWidth), UInt32(windowHeight)))
    let window = host.window()
    prototypeAttachWindow(controller, window)
    let withConnection = !prototypeHasArgument(args, "--no-connection")
    var connection: ?CjguiSharedOperationExternalConnection = None
    if (withConnection) {
        // 连接必须在宿主 start() 之前创建并挂载（宿主在 start 内启动它）；
        // descriptor 只有真正启动成功后才对外发布。
        // 一个稳定连接目标是桥：切换项目（或从欢迎页打开项目）后它指向新会话。
        connection = prototypeStartHostConnection(controller, window,
            { candidate => host.attachExternalConnection(candidate) })
        if (connection.isNone()) {
            host.close()
            return 1
        }
    }
    let started = host.start()
    if (!started) {
        getStdErr().writeln("CJGUI_PROTOTYPE_HOST_START_FAILED open=${host.isOpen()}")
        if (let Some(value) <- connection) {
            value.close()
        }
        host.close()
        return 1
    }
    if (prototypeHasArgument(args, "--diagnose-window")) {
        if (welcomeMode) {
            getStdErr().writeln("usage: --diagnose-window 需要同时提供 --project（诊断直达项目路径）")
            if (let Some(value) <- connection) {
                value.close()
            }
            host.close()
            return 2
        }
        let direct = (controller as PrototypeHostController).getOrThrow()
        // 只读布局诊断：读取 accepted scene 的有界快照（不重放事件、不写 owner）。
        var stableVersion: Int64 = -1
        var turns: Int64 = 0
        while (turns < 240) {
            let _ = host.pumpOneTurn()
            let _ = direct.startupDocument()
            let version = window.diagnosticSnapshot(maximumNodes: 1).acceptedSceneVersion
            // 等“导入后的场景”真正被接受并稳定：只在初始场景停在 1 会读到空生成区。
            if (version >= 2 && version == stableVersion &&
                direct.regionForConnection().acceptedStructureVersion() >= 1) {
                break
            }
            stableVersion = version
            turns += 1
        }
        let snapshot = window.diagnosticSnapshot(maximumNodes: 512, includeNonVisible: true)
        getStdOut().writeln("CJGUI_PROTOTYPE_DIAGNOSE status=${snapshot.status} " +
            "session=${snapshot.sessionIdentity} accepted=${snapshot.acceptedSceneVersion} " +
            "startup=${direct.startupStatus()} " +
            "regionVersion=${direct.regionForConnection().acceptedStructureVersion()} " +
            "total=${snapshot.totalNodes} truncated=${snapshot.truncated} " +
            "layoutDiagnostic=${window.lastCandidateLayoutDiagnostic()}")
        for (node in snapshot.nodes) {
            getStdOut().writeln("DIAG depth=${node.depth} kind=${node.nodeKind} id=${node.nodeId} " +
                "semantic=${node.semanticId} bounds=${node.bounds.x},${node.bounds.y}," +
                "${node.bounds.width}x${node.bounds.height} clip=${node.clipBounds.x},${node.clipBounds.y}," +
                "${node.clipBounds.width}x${node.clipBounds.height} style=${node.styleSummary}")
            prototypeWriteTextLayout(window, snapshot, node)
        }
        getStdOut().flush()
        if (let Some(value) <- connection) {
            value.close()
        }
        host.close()
        return 0
    }
    // READY 行：直达路径带项目身份；欢迎模式说明进入起始界面。
    if (welcomeMode) {
        getStdOut().writeln("CJGUI_PROTOTYPE_HOST_READY project=welcome mode=start " +
            "session=${prototypeSessionStartupStatus(controller)}")
    } else {
        let project = (controller as PrototypeHostController).getOrThrow().sessionProject()
        getStdOut().writeln("CJGUI_PROTOTYPE_HOST_READY project=${project.id} root=${project.root} " +
            "fields=${project.fields.size} records=${project.recordSet.records.size} view=${project.viewKind} " +
            "session=${prototypeSessionStartupStatus(controller)}")
    }
    if (let Some(value) <- connection) {
        if (let Some(info) <- value.connectionInfo()) {
            getStdOut().writeln("CJGUI_PROTOTYPE_HOST_DESCRIPTOR ${info.descriptorPath}")
        }
    }
    getStdOut().flush()
    if (prototypeHasArgument(args, "--measure")) {
        prototypeEnableMeasurement(controller)
    }
    var startupReported = false
    let observeLayout = prototypeHasArgument(args, "--observe-layout")
    var observedLayoutVersion: Int64 = -1
    var observedLayoutSubmitted = false
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
        if (let Some(app) <- (controller as PrototypeAppController)) {
            app.consumePendingOpen()
        }
        prototypeObserveSplitDemo(controller)
        prototypeObserveTailDemo(controller)
        prototypeObserveMeasurement(controller)
        let _ = prototypeSettleDocument(controller)
        let startupStatus = prototypeStartupDocument(controller)
        if (!startupReported && prototypeRegionAcceptedVersion(controller) > 0) {
            startupReported = true
            getStdOut().writeln("CJGUI_PROTOTYPE_HOST_STRUCTURE_ACCEPTED version=" +
                "${prototypeRegionAcceptedVersion(controller)} document=${startupStatus}")
            getStdOut().flush()
        }
        // 可选的只读布局原件：按 accepted 变化输出，既不刷新也不写 owner。
        if (observeLayout) {
            let progress = window.diagnosticScalarSnapshot()
            let submitted = progress.submittedSceneVersion == progress.acceptedSceneVersion &&
                progress.submittedFrameIndex > 0
            if (progress.acceptedSceneVersion != observedLayoutVersion || submitted != observedLayoutSubmitted) {
                observedLayoutVersion = progress.acceptedSceneVersion
                observedLayoutSubmitted = submitted
                if (let Some(bounds) <- window.contentBounds()) {
                    let snapshot = window.diagnosticSnapshot(maximumNodes: 256, includeNonVisible: true)
                    getStdOut().writeln("PROTOTYPE_LAYOUT accepted=${snapshot.acceptedSceneVersion} " +
                        "content=${bounds.x},${bounds.y},${bounds.width}x${bounds.height} " +
                        "total=${snapshot.totalNodes} truncated=${snapshot.truncated} " +
                        "diagnostic=${window.lastCandidateLayoutDiagnostic()}")
                    for (node in snapshot.nodes) {
                        getStdOut().writeln("LAYOUT semantic=${node.semanticId} kind=${node.nodeKind} " +
                            "bounds=${node.bounds.x},${node.bounds.y},${node.bounds.width}x${node.bounds.height} " +
                            "clip=${node.clipBounds.x},${node.clipBounds.y},${node.clipBounds.width}x${node.clipBounds.height} " +
                            "style=${node.styleSummary}")
                        prototypeWriteTextLayout(window, snapshot, node)
                    }
                    getStdOut().flush()
                }
            }
        }
    }
    if (let Some(value) <- connection) {
        value.close()
    }
    prototypeFlushMeasurement(controller)
    host.close()
    getStdOut().writeln("CJGUI_PROTOTYPE_HOST_CLOSED endpoint=cleared")
    getStdOut().flush()
    return 0
}

func prototypeWriteTextLayout(window: CjguiComposableUiWindow, snapshot: CjguiComposableUiDiagnosticSnapshot,
    node: CjguiComposableUiDiagnosticNode): Unit {
    if (node.nodeKind == CJGUI_COMPOSABLE_UI_TEXT) {
        if (let Some(layout) <- node.layout) {
            if (layout.declaredStyle.textOverflow == "ellipsis") {
                let text = window.diagnosticTextLayout(node, snapshot.sessionIdentity, snapshot.acceptedSceneVersion)
                getStdOut().writeln("TEXT_LAYOUT semantic=${node.semanticId} ${text.summary()}")
            }
        }
    }
}

/// 多窗口工作区连接授权。集合读取与选择限于已声明的集合资源。
func prototypeWorkspaceWindowsAuthorization(workspace: PrototypeWorkspace):
    CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    for (action in ["GET_CONTEXT", "GET_GENERATED_UI", "SUBMIT_GENERATED_UI", "GET_WINDOW_TARGETS",
        "GET_WINDOW_CONTEXT", "GET_WINDOW_PROGRESS", "GET_WINDOW_INTERACTION", "WS_SAVE_SESSION", "WS_SAVE_UI"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    for (descriptor in prototypeWorkspaceFormActionDescriptors()) {
        scopes.add(CjguiSharedOperationExternalActionScope(descriptor.name, ArrayList<Int64>(), true))
    }
    let collectionIds = ArrayList<Int64>()
    for ((id, _) in prototypeWorkspaceCollectionRegions(workspace)) {
        collectionIds.add(id)
    }
    if (collectionIds.size > 0) {
        scopes.add(CjguiSharedOperationExternalActionScope("READ_RANGE", collectionIds, false))
        scopes.add(CjguiSharedOperationExternalActionScope("SELECT_RECORD", collectionIds, false))
    }
    for (command in workspace.commands) {
        scopes.add(CjguiSharedOperationExternalActionScope("WORKSPACE_COMMAND_${command.name}",
            ArrayList<Int64>(), true))
    }
    for (window in workspace.windows) {
        scopes.add(CjguiSharedOperationExternalActionScope(prototypeWorkspaceReopenActionName(window.id),
            ArrayList<Int64>(), true))
    }
    return CjguiSharedOperationExternalAuthorization("prototype-workspace-windows-model",
        "prototype-workspace-windows-capability", scopes)
}

/// 工作区连接的本地授权：只开放生成 UI 与项目声明的区域选择/命令动作。
func prototypeWorkspaceAuthorization(workspace: PrototypeWorkspace):
    CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    for (action in ["GET_CONTEXT", "GET_GENERATED_UI", "SUBMIT_GENERATED_UI"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    for (region in workspace.regions) {
        scopes.add(CjguiSharedOperationExternalActionScope(prototypeWorkspaceRegionActionName(region.id),
            ArrayList<Int64>(), true))
    }
    for (command in workspace.commands) {
        scopes.add(CjguiSharedOperationExternalActionScope("WORKSPACE_COMMAND_${command.name}",
            ArrayList<Int64>(), true))
    }
    for (action in ["WORKSPACE_IMPORT_PROJECT", "WORKSPACE_EXPORT_PROJECT"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    // 重开窗口只属于声明驱动多窗口宿主；单窗口兼容路径不发布该动作。
    return CjguiSharedOperationExternalAuthorization("prototype-workspace-local-model",
        "prototype-workspace-local-capability", scopes)
}

/// v2 工作区直达宿主：声明含多个窗口时走声明驱动多窗口宿主；单窗口保持
/// 既有控制器与 WORKSPACE_SELECT 兼容路径。
func prototypeRunWorkspaceHost(workspace: PrototypeWorkspace, args: Array<String>): Int64 {
    if (workspace.windows.size > 1) {
        return prototypeRunWorkspaceWindowsHost(workspace, args)
    }
    let controller = PrototypeWorkspaceController(workspace)
    let bridge = PrototypeWorkspaceBridge(controller.workspaceSession())
    bridge.attachController(controller)
    // 项目包公开动作的桌面接缝：导出读当前项目目录，导入落宿主指定存储。
    // 沙箱路径只由宿主决定，共同 project_bundle 仍负责校验与累计上限。
    let projectStore = prototypeArgumentValue(args, "--project-store")
    controller.attachProjectTransfer(
        { bundle, name =>
            if (projectStore.size == 0) {
                PrototypeProjectBundleResult(false, "project_store_unavailable")
            } else {
                prototypeProjectBundleImport(projectStore, bundle, name)
            }
        },
        { =>
            let result = prototypeProjectBundleExport(workspace.root, workspace.id)
            if (!result.ok) {
                result
            } else if (projectStore.size == 0) {
                PrototypeProjectBundleResult(false, "project_store_unavailable")
            } else {
                // 桌面宿主把公开导出的项目包落到调用方指定目录，动作结果
                // 只返回路径；包内容仍是同一 project_bundle 的 UTF-8 投影。
                try {
                    if (!exists(Path(projectStore))) {
                        Directory.create(Path(projectStore), recursive: true)
                    }
                    let path = "${projectStore}/${workspace.id}.bundle.json"
                    File.writeTo(Path(path), result.text.toArray())
                    PrototypeProjectBundleResult(true, "exported:${path}", root: result.root)
                } catch (_: Exception) {
                    PrototypeProjectBundleResult(false, "project_export_write_failed")
                }
            }
        })
    let host = cjguiCreatePlatformApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration(workspace.title, UInt32(workspace.windowWidth),
            UInt32(workspace.windowHeight)))
    let window = host.window()
    controller.attachWindow(window)
    var connection: ?CjguiSharedOperationExternalConnection = None
    if (!prototypeHasArgument(args, "--no-connection")) {
        let candidate = CjguiSharedOperationExternalConnection(bridge,
            prototypeWorkspaceAuthorization(workspace), window)
        let targetProvider = PrototypeWorkspaceTargetProvider()
        targetProvider.attachActivation({ regionId => let _ = bridge.activateRegion(regionId) })
        let targetGenerations = ArrayList<Int64>()
        for (runtime in controller.workspaceSession().regions) {
            targetGenerations.add(1)
        }
        targetProvider.register("workspace", workspace.title,
            "prototype-${getProcessId()}", 1, targetGenerations, controller.workspaceSession().regions)
        let targetedEnabled = candidate.enableTargetedGeneratedUiProvider(targetProvider)
        let providerEnabled = candidate.enableGeneratedUiProvider(bridge)
        let connectionStarted = candidate.start()
        let attached = providerEnabled && targetedEnabled && connectionStarted &&
            host.attachExternalConnection(candidate)
        getStdErr().writeln("PROTOTYPE_TRACE workspace_provider=${providerEnabled} " +
            "targeted=${targetedEnabled} conn_start=${connectionStarted} attached=${attached}")
        if (!attached) {
            candidate.close()
            host.close()
            getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_CONNECTION_REFUSED provider=${providerEnabled} " +
                "start=${connectionStarted}")
            return 1
        }
        connection = Some(candidate)
    }
    let started = host.start()
    if (!started) {
        if (let Some(value) <- connection) {
            value.close()
        }
        getStdErr().writeln("CJGUI_PROTOTYPE_WORKSPACE_START_FAILED open=${host.isOpen()}")
        host.close()
        return 1
    }
    if (let Some(value) <- connection) {
        if (let Some(info) <- value.connectionInfo()) {
            getStdOut().writeln("CJGUI_PROTOTYPE_WORKSPACE_DESCRIPTOR ${info.descriptorPath}")
        }
    }
    getStdOut().writeln("CJGUI_PROTOTYPE_WORKSPACE_READY project=${workspace.id} root=${workspace.root} " +
        "entities=${workspace.entities.size} regions=${workspace.regions.size} " +
        "fields=${workspace.entities[0].fields.size} records=${workspace.entities[0].recordSet.records.size} " +
        "view=workspace")
    getStdOut().flush()
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
        let _ = controller.startupDocuments()
        let _ = controller.settleDocuments()
    }
    if (let Some(value) <- connection) {
        value.close()
    }
    host.close()
    return 0
}

// ——— 直达/欢迎两种控制器形态的窄接口适配（main 泵循环专用）———
// 直达路径是 PrototypeHostController；欢迎模式是薄壳 PrototypeAppController，
// 项目打开后转发到内部真实控制器。类型收窄失败属于 main 内部接线错误，直接失败退出。

func prototypeAttachWindow(controller: CjguiComposableUiController, window: CjguiComposableUiWindow): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.attachWindow(window)
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.attachWindow(window)
    }
}

func prototypeConnectionBridge(controller: CjguiComposableUiController): PrototypeHostBridge {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        return app.sharedBridge()
    }
    return (controller as PrototypeHostController).getOrThrow().connectionBridge()
}

func prototypeStartHostConnection(controller: CjguiComposableUiController, window: CjguiComposableUiWindow,
    attach: (CjguiSharedOperationExternalConnection) -> Bool): ?CjguiSharedOperationExternalConnection {
    let bridge = prototypeConnectionBridge(controller)
    let authorization = prototypeLocalAuthorization(allowCreate: bridge.allowsRecordCreation())
    let candidate = CjguiSharedOperationExternalConnection(bridge, authorization, window)
    let providerEnabled = candidate.enableGeneratedUiProvider(bridge)
    let rangeReadsEnabled = candidate.enableRangeReads(bridge)
    let connectionStarted = candidate.start()
    let attached = providerEnabled && rangeReadsEnabled && connectionStarted && attach(candidate)
    getStdErr().writeln("PROTOTYPE_TRACE provider=${providerEnabled} range_reads=${rangeReadsEnabled} " +
        "conn_start=${connectionStarted} attached=${attached}")
    getStdErr().flush()
    if (!attached) {
        candidate.close()
        getStdErr().writeln("CJGUI_PROTOTYPE_HOST_CONNECTION_REFUSED provider=${providerEnabled} " +
            "start=${connectionStarted}")
        return None
    }
    bridge.attachRecordCreationAuthorization(authorization)
    prototypeAttachConnection(controller, candidate)
    return Some(candidate)
}

func prototypeAttachConnection(controller: CjguiComposableUiController,
    connection: CjguiSharedOperationExternalConnection): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.attachConnection(connection)
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.attachConnection(connection)
    }
}

func prototypeSessionStartupStatus(controller: CjguiComposableUiController): String {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        return app.sessionStartupStatus()
    }
    return (controller as PrototypeHostController).getOrThrow().sessionStartupStatus()
}

func prototypeObserveSplitDemo(controller: CjguiComposableUiController): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.observeSplitDemo()
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.observeSplitDemo()
    }
}

// 末尾跟随小场景只在直达路径（--project + --tail-demo）；欢迎壳不承载演示。
func prototypeObserveTailDemo(controller: CjguiComposableUiController): Unit {
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.observeTailDemo()
    }
}

func prototypeObserveMeasurement(controller: CjguiComposableUiController): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.observeMeasurement()
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.observeMeasurement()
    }
}

func prototypeEnableMeasurement(controller: CjguiComposableUiController): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.enableMeasurement()
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.enableMeasurement()
    }
}

func prototypeSettleDocument(controller: CjguiComposableUiController): String {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        return app.settleDocument()
    }
    return (controller as PrototypeHostController).getOrThrow().settleDocument()
}

func prototypeStartupDocument(controller: CjguiComposableUiController): String {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        return app.startupDocument()
    }
    return (controller as PrototypeHostController).getOrThrow().startupDocument()
}

func prototypeRegionAcceptedVersion(controller: CjguiComposableUiController): Int64 {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        return app.regionAcceptedStructureVersion()
    }
    return (controller as PrototypeHostController).getOrThrow().regionForConnection()
        .acceptedStructureVersion()
}

func prototypeFlushMeasurement(controller: CjguiComposableUiController): Unit {
    if (let Some(app) <- (controller as PrototypeAppController)) {
        app.flushMeasurement()
        return
    }
    if (let Some(direct) <- (controller as PrototypeHostController)) {
        direct.flushMeasurement()
    }
}
