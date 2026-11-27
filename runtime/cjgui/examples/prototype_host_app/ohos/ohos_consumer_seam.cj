// OHOS-only seam for the general prototype workspace host.
//
// The platform host file (entry/src/main/cangjie/ohos_app.cj) never names a
// business type. This file is the narrow adapter that creates the shared
// PrototypeWorkspaceController/Session and exposes it through the same
// cjguiOhosConsumer* contract used by the SDK template.
package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import cjgui_ohos_transport.*
import std.collection.*
import std.fs.*
import std.env.*

// Platform keyboard overlay top in window vp (-1 when closed); the renderer
// publishes it from the ArkTS geometry observer. This is the only keyboard
// geometry the shared layout consumes.
foreign func ohos_renderer_keyboard_overlay_top_vp(): Float64

private var ohosWorkspace: ?PrototypeWorkspace = None
private var ohosController: ?PrototypeWorkspaceController = None
private var ohosBridge: ?PrototypeWorkspaceBridge = None
private var ohosConnection: ?CjguiSharedOperationExternalConnection = None
private var ohosTargetProvider: ?PrototypeWorkspaceTargetProvider = None
private var ohosStartupNote: String = ""
private var ohosExitRequest: ?() -> Unit = None
private var ohosLastKeyboardTop: Float64 = -2.0
private var ohosCurrentRoot: String = ""

private let OHOS_WORKSPACE_DECLARATION: String = """
{
  "schema": "cjgui.prototype-workspace.v2",
  "id": "workspace",
  "title": "原型工作区",
  "entities": [
    { "id": "projects", "title": "项目",
      "fields": [ { "id": "name", "label": "名称", "kind": "text", "sourceField": "title" } ],
      "records": { "file": "data/projects.json", "titleField": "title" } },
    { "id": "tasks", "title": "任务",
      "fields": [
        { "id": "title", "label": "标题", "kind": "text", "sourceField": "title", "required": true },
        { "id": "project", "label": "项目", "kind": "text", "sourceField": "projectId" },
        { "id": "body", "label": "正文", "kind": "text", "sourceField": "body", "maximumLength": 4000 }
      ],
      "records": { "file": "data/tasks.json", "titleField": "title", "filterField": "title" } }
  ],
  "relations": [ { "from": "tasks.project", "to": "projects.name", "kind": "reference" } ],
  "commands": [ { "name": "CREATE_TASK", "label": "新建任务", "kind": "create", "entity": "tasks" } ],
  "regions": [
    { "id": "navigation", "title": "任务导航", "entity": "tasks", "view": "list",
      "layout": "left", "ui": "ui/navigation.json" },
    { "id": "detail", "title": "任务详情", "entity": "tasks", "view": "form",
      "layout": "right", "ui": "ui/detail.json" }
  ]
}
"""

private let OHOS_PROJECTS_DATA: String = """
{ "records": [
  { "id": "p1", "title": "通用宿主" },
  { "id": "p2", "title": "客户项目" },
  { "id": "p3", "title": "归档项目" }
] }
"""

private let OHOS_TASKS_DATA: String = """
{ "records": [
  { "id": "t1", "title": "打开项目", "projectId": "p1", "body": "验证同一 HAP 打开工作区。" },
  { "id": "t2", "title": "连续编辑", "projectId": "p1", "body": "选择、编辑、切换并返回。" },
  { "id": "t3", "title": "外部生成", "projectId": "p1", "body": "公开客户端生成详情表单。" },
  { "id": "t4", "title": "客户需求", "projectId": "p2", "body": "第二个项目的业务内容。" },
  { "id": "t5", "title": "保存重开", "projectId": "p2", "body": "保存后关闭并重新打开。" },
  { "id": "t6", "title": "只读复核", "projectId": "p3", "body": "归档项目的只读内容。" }
] }
"""

private let OHOS_SECOND_DECLARATION: String = """
{
  "schema": "cjgui.prototype-workspace.v2",
  "id": "second",
  "title": "第二项目",
  "entities": [
    { "id": "notes", "title": "笔记",
      "fields": [
        { "id": "title", "label": "标题", "kind": "text", "sourceField": "title" },
        { "id": "status", "label": "状态", "kind": "text", "sourceField": "status" }
      ],
      "records": { "file": "data/notes.json", "titleField": "title" } }
  ],
  "regions": [
    { "id": "navigation", "title": "笔记导航", "entity": "notes", "view": "list",
      "layout": "left", "ui": "ui/navigation.json" },
    { "id": "detail", "title": "笔记详情", "entity": "notes", "view": "form",
      "layout": "right", "ui": "ui/detail.json" }
  ]
}
"""

private let OHOS_SECOND_DATA: String = """
{ "records": [
  { "id": "n1", "title": "第二条项目记录", "status": "独立" },
  { "id": "n2", "title": "独立声明生效", "status": "已打开" }
] }
"""

private let OHOS_COMPOSITE_DECLARATION: String = """
{
  "schema": "cjgui.prototype-workspace.v2",
  "id": "composite-notes",
  "title": "组合实例工作区",
  "entities": [
    { "id": "notes", "title": "笔记",
      "fields": [
        { "id": "title", "label": "标题", "kind": "text", "sourceField": "title" },
        { "id": "body", "label": "正文", "kind": "text", "sourceField": "body", "maximumLength": 4000 },
        { "id": "status", "label": "状态", "kind": "text", "sourceField": "status" }
      ],
      "records": { "file": "data/notes.json", "titleField": "title" } }
  ],
  "regions": [
    { "id": "instance-a", "title": "实例 A", "entity": "notes", "view": "form", "layout": "right",
      "record": "note-a", "ui": "ui/a.json",
      "instances": [ { "key": "noteA", "record": "note-a" } ] },
    { "id": "instance-b", "title": "实例 B", "entity": "notes", "view": "form", "layout": "bottom",
      "record": "note-b", "ui": "ui/b.json",
      "instances": [ { "key": "noteB", "record": "note-b" } ] }
  ]
}
"""

private let OHOS_COMPOSITE_DATA: String = """
{ "records": [
  { "id": "note-a", "title": "实例 A 的笔记", "body": "实例 A 初始正文", "status": "draft" },
  { "id": "note-b", "title": "实例 B 的笔记", "body": "实例 B 初始正文", "status": "草稿" }
] }
"""

private func ohosCompositeUiDocument(heading: String, instanceKey: String): String {
    let parameters = ArrayList<CjguiCompositionParameter>()
    parameters.add(CjguiCompositionParameter("heading", "STRING", maxLength: 64, defaultValue: "实例"))
    let elements = ArrayList<CjguiCompositeElementSpec>()
    elements.add(CjguiCompositeElementSpec("title", CJGUI_COMPOSITE_ELEMENT_FIELD,
        fieldId: "title", argumentName: "text", label: "标题"))
    elements.add(CjguiCompositeElementSpec("body", CJGUI_COMPOSITE_ELEMENT_FIELD,
        fieldId: "body", argumentName: "text", label: "正文"))
    elements.add(CjguiCompositeElementSpec("status", CJGUI_COMPOSITE_ELEMENT_FIELD,
        fieldId: "status", argumentName: "text", label: "状态"))
    elements.add(CjguiCompositeElementSpec("apply", CJGUI_COMPOSITE_ELEMENT_ACTION,
        actionName: "APPLY_DRAFT", label: "应用"))
    elements.add(CjguiCompositeElementSpec("cancel", CJGUI_COMPOSITE_ELEMENT_ACTION,
        actionName: "CANCEL_DRAFT", label: "取消"))
    let actions = ArrayList<CjguiCompositionTemplateNode>()
    actions.add(CjguiCompositionTemplateNode("apply", CJGUI_COMPOSITION_NODE_ELEMENT,
        elementKey: "apply", presentation: CJGUI_COMPOSITION_PRESENTATION_TEXT))
    actions.add(CjguiCompositionTemplateNode("cancel", CJGUI_COMPOSITION_NODE_ELEMENT,
        elementKey: "cancel", presentation: CJGUI_COMPOSITION_PRESENTATION_TEXT))
    let children = ArrayList<CjguiCompositionTemplateNode>()
    children.add(CjguiCompositionTemplateNode("heading", CJGUI_COMPOSITION_NODE_LABEL,
        text: "$" + "{heading}"))
    children.add(CjguiCompositionTemplateNode("title", CJGUI_COMPOSITION_NODE_ELEMENT,
        elementKey: "title", presentation: CJGUI_COMPOSITION_PRESENTATION_TEXT))
    children.add(CjguiCompositionTemplateNode("body", CJGUI_COMPOSITION_NODE_ELEMENT,
        elementKey: "body", presentation: CJGUI_COMPOSITION_PRESENTATION_TEXT))
    children.add(CjguiCompositionTemplateNode("status", CJGUI_COMPOSITION_NODE_ELEMENT,
        elementKey: "status", presentation: CJGUI_COMPOSITION_PRESENTATION_TEXT))
    children.add(CjguiCompositionTemplateNode("actions", CJGUI_COMPOSITION_NODE_HORIZONTAL,
        gap: 8, children: actions))
    let template = CjguiCompositionTemplateNode("root", CJGUI_COMPOSITION_NODE_VERTICAL,
        gap: 12, padding: 12, children: children)
    let definition = CjguiRuntimeCompositionDefinition("noteCard", parameters, elements,
        template, expandedNodeLimit: 64, expandedDepthLimit: 8)
    let definitionText = cjguiCompositionDefinitionPayload(definition)
    let properties = HashMap<String, String>()
    properties.add("heading", heading)
    let cards = ArrayList<CjguiGeneratedUiNodeSpec>()
    cards.add(CjguiGeneratedUiNodeSpec(instanceKey, "noteCard", properties: properties))
    let root = CjguiGeneratedUiNodeSpec("composite-root", "vertical", children: cards)
    let structure = CjguiGeneratedUiEncoding.encodeCandidate(root, 2, definitions: definitionText)
    // The public exporter derives requirements/SHA and reloads its own output;
    // hand-assembling the document kept drifting from the accepted structure
    // (a missing composition name made cold open reject the region).
    let exported = cjguiExportUiDocument(structure)
    if (!exported.ok) {
        throw IllegalStateException("组合界面文档导出失败：${exported.issue}")
    }
    return exported.text
}

private func ohosEnsureCompositeProject(filesDir: String): String {
    let root = "${filesDir}/projects/composite-notes"
    ohosEnsureDirectory(root)
    ohosEnsureDirectory("${root}/data")
    ohosEnsureDirectory("${root}/ui")
    ohosWriteIfMissing("${root}/prototype.json", OHOS_COMPOSITE_DECLARATION)
    ohosWriteIfMissing("${root}/data/notes.json", OHOS_COMPOSITE_DATA)
    let marker = "${root}/ui.version"
    if (!exists(Path(marker))) {
        File.writeTo(Path("${root}/ui/a.json"), ohosCompositeUiDocument("实例 A", "noteA").toArray())
        File.writeTo(Path("${root}/ui/b.json"), ohosCompositeUiDocument("实例 B", "noteB").toArray())
        File.writeTo(Path(marker), "1".toArray())
    }
    return root
}

private func ohosEnsureDirectory(path: String): Unit {
    let directory = Path(path)
    if (!exists(directory)) {
        Directory.create(directory, recursive: true)
    }
}

private func ohosWriteIfMissing(path: String, text: String): Unit {
    let file = Path(path)
    if (!exists(file)) {
        File.writeTo(file, text.toArray())
    }
}

private func ohosEnsureSampleProject(filesDir: String): String {
    let root = "${filesDir}/projects/workspace"
    ohosEnsureDirectory(root)
    ohosEnsureDirectory("${root}/data")
    ohosEnsureDirectory("${root}/ui")
    ohosWriteIfMissing("${root}/prototype.json", OHOS_WORKSPACE_DECLARATION)
    ohosWriteIfMissing("${root}/data/projects.json", OHOS_PROJECTS_DATA)
    ohosWriteIfMissing("${root}/data/tasks.json", OHOS_TASKS_DATA)
    // Built-in sample upgrades are one-time. A marker means the user has
    // already received this sample generation; their edits are never replaced.
    let marker = "${root}/sample.version"
    if (!exists(Path(marker))) {
        File.writeTo(Path("${root}/prototype.json"), OHOS_WORKSPACE_DECLARATION.toArray())
        File.writeTo(Path(marker), "2".toArray())
    }
    return root
}

private func ohosEnsureSecondProject(filesDir: String): String {
    let root = "${filesDir}/projects/second"
    ohosEnsureDirectory(root)
    ohosEnsureDirectory("${root}/data")
    ohosEnsureDirectory("${root}/ui")
    ohosWriteIfMissing("${root}/prototype.json", OHOS_SECOND_DECLARATION)
    ohosWriteIfMissing("${root}/data/notes.json", OHOS_SECOND_DATA)
    return root
}

private func ohosActiveProject(filesDir: String): String {
    let pointer = "${filesDir}/projects/active.txt"
    if (!exists(Path(pointer))) {
        return "workspace"
    }
    let text = try {
        trimAscii(String.fromUtf8(File.readFrom(Path(pointer))))
    } catch (_: Exception) {
        "workspace"
    }
    return if (text.size == 0) { "workspace" } else { text }
}

private func ohosProjectRoot(filesDir: String, project: String): String {
    if (project == "workspace") {
        return ohosEnsureSampleProject(filesDir)
    }
    if (project == "second") {
        return ohosEnsureSecondProject(filesDir)
    }
    if (project == "composite-notes") {
        return ohosEnsureCompositeProject(filesDir)
    }
    return "${filesDir}/projects/${project}"
}

private func ohosImportProject(filesDir: String, bundle: String, name: String):
    PrototypeProjectBundleResult {
    let result = prototypeProjectBundleImport(filesDir, bundle, name)
    if (result.ok) {
        let projectId = prototypeBundleSanitizeId(name)
        File.writeTo(Path("${filesDir}/projects/active.txt"), projectId.toArray())
    }
    return if (result.ok) {
        PrototypeProjectBundleResult(true, "${result.reason}; restart_required", root: result.root)
    } else {
        result
    }
}

private func ohosExportProject(filesDir: String): PrototypeProjectBundleResult {
    let _ = filesDir
    if (ohosCurrentRoot.size == 0) {
        return PrototypeProjectBundleResult(false, "project_root_unavailable")
    }
    let project = ohosActiveProject(filesDir)
    let result = prototypeProjectBundleExport(ohosCurrentRoot, project)
    if (!result.ok) {
        return result
    }
    // The bundle travels as the public action result text; the app never
    // needs shell-writable storage, and the client owns the local copy.
    return PrototypeProjectBundleResult(true, prototypeBundleHex(result.text.toArray()), root: ohosCurrentRoot)
}

private func trimAscii(text: String): String {
    var start: Int64 = 0
    var end: Int64 = text.size
    while (start < end && (text[start] == 0x20u8 || text[start] == 0x0Au8 || text[start] == 0x0Du8 ||
        text[start] == 0x09u8)) {
        start += 1
    }
    while (end > start && (text[end - 1] == 0x20u8 || text[end - 1] == 0x0Au8 || text[end - 1] == 0x0Du8 ||
        text[end - 1] == 0x09u8)) {
        end -= 1
    }
    return text[start..end]
}

private func ohosSwitchProject(filesDir: String, current: String): Unit {
    let next = if (current == "workspace") {
        "second"
    } else if (current == "second") {
        "composite-notes"
    } else {
        "workspace"
    }
    File.writeTo(Path("${filesDir}/projects/active.txt"), next.toArray())
    if (let Some(request) <- ohosExitRequest) {
        request()
    }
}

private func ohosWorkspaceAuthorization(workspace: PrototypeWorkspace):
    CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    for (action in ["GET_CONTEXT", "GET_GENERATED_UI", "SUBMIT_GENERATED_UI", "GET_UI_STRUCTURE",
        "WORKSPACE_IMPORT_PROJECT", "WORKSPACE_EXPORT_PROJECT"]) {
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
    return CjguiSharedOperationExternalAuthorization("prototype-workspace-ohos-model",
        "prototype-workspace-ohos-capability", scopes)
}

private func ohosDetailRegion(controller: PrototypeWorkspaceController): ?PrototypeWorkspaceRegionRuntime {
    let session = controller.workspaceSession()
    for (runtime in session.regions) {
        if (runtime.declaration.layout == "right") {
            return Some(runtime)
        }
    }
    return if (session.regions.size > 0) { Some(session.regions[session.regions.size - 1]) } else { None }
}

/// Called once by the platform host before surface readiness.
public func cjguiOhosConsumerInitialize(filesDir: String, exitRequest: () -> Unit): CjguiComposableUiController {
    let firstRoot = ohosEnsureSampleProject(filesDir)
    let secondRoot = ohosEnsureSecondProject(filesDir)
    let compositeRoot = ohosEnsureCompositeProject(filesDir)
    var active = ohosActiveProject(filesDir)
    var root = ohosProjectRoot(filesDir, active)
    if (!prototypeIsExistingDirectory(root)) {
        active = "workspace"
        root = firstRoot
    }
    let _ = compositeRoot
    ohosCurrentRoot = root
    let workspace = PrototypeWorkspaceLoader.load(root)
    prototypeWorkspaceSetCompactLayout(true)
    let controller = PrototypeWorkspaceController(workspace)
    ohosExitRequest = Some(exitRequest)
    controller.attachExitRequest(exitRequest)
    controller.attachProjectSwitchRequest({ => ohosSwitchProject(filesDir, ohosActiveProject(filesDir)) })
    controller.attachKeyboardOverlayTopProvider({ => unsafe { ohos_renderer_keyboard_overlay_top_vp() } })
    cjguiOhosRegisterHostWindowObserver({ window => controller.attachWindow(window) })
    cjguiOhosRegisterKeyboardOverlayObserver({ =>
        cjguiOhosInfo("CjguiApp", "keyboard overlay before: ${controller.keyboardOverlayDiagnostics()}")
        controller.keyboardOverlayDidChange()
        cjguiOhosInfo("CjguiApp", "keyboard overlay after: ${controller.keyboardOverlayDiagnostics()}")
    })
    controller.attachProjectTransfer(
        { bundle, name => ohosImportProject(filesDir, bundle, name) },
        { => ohosExportProject(filesDir) })
    ohosLastKeyboardTop = -2.0
    let bridge = PrototypeWorkspaceBridge(controller.workspaceSession())
    bridge.attachController(controller)
    let connection = CjguiSharedOperationExternalConnection(bridge,
        ohosWorkspaceAuthorization(workspace))
    ohosWorkspace = Some(workspace)
    ohosController = Some(controller)
    ohosBridge = Some(bridge)
    ohosConnection = Some(connection)
    // 普通生成 UI 读回必须跟随活动区域；只注册 targeted provider 会让
    // GET_GENERATED_UI_FIELDS 固定落到首个区域，掩盖只读可用性差异。
    if (!connection.enableGeneratedUiProvider(bridge)) {
        throw IllegalStateException("generated provider registration failed")
    }
    let targetProvider = PrototypeWorkspaceTargetProvider()
    targetProvider.attachController(controller)
    targetProvider.attachActivation({ regionId => let _ = bridge.activateRegion(regionId) })
    let targetGenerations = ArrayList<Int64>()
    for (runtime in controller.workspaceSession().regions) {
        targetGenerations.add(1)
    }
    targetProvider.register("ohos-window", workspace.title,
        "ohos-${getProcessId()}", 1, targetGenerations, controller.workspaceSession().regions)
    ohosTargetProvider = Some(targetProvider)
    let targetedProvider: CjguiSharedOperationTargetedGeneratedUiProvider = targetProvider
    if (!connection.enableTargetedGeneratedUiProvider(targetedProvider)) {
        throw IllegalStateException("targeted provider registration failed")
    }
    ohosStartupNote = "prototype workspace project=${active} root=${root} entities=${workspace.entities.size} " +
        "regions=${workspace.regions.size} commands=${workspace.commands.size}"
    return controller
}

public func cjguiOhosConsumerExternalConnection(): CjguiSharedOperationExternalConnection {
    match (ohosConnection) {
        case Some(value) => return value
        case None => throw IllegalStateException("prototype workspace not initialized")
    }
}

/// The generated-UI provider visible to the platform host is the editable
/// detail region; the bridge remains the owner/action domain for the whole
/// workspace. The controller attaches every region to the same window.
public func cjguiOhosConsumerGeneratedRegion(): ?CjguiGeneratedUiWindowRegion {
    match (ohosController) {
        case Some(controller) =>
            match (ohosDetailRegion(controller)) {
                case Some(runtime) => return Some(runtime.region)
                case None => return None
            }
        case None => return None
    }
}

/// Shared targeted provider for the single OHOS window. It exposes both
/// declared regions as opaque targets and, before serving one, points the
/// ordinary bridge at the same region so context/actions/UI agree.
public func cjguiOhosConsumerTargetProvider(): ?CjguiSharedOperationTargetedGeneratedUiProvider {
    match (ohosTargetProvider) {
        case Some(value) =>
            let provider: CjguiSharedOperationTargetedGeneratedUiProvider = value
            return Some(provider)
        case None => return None
    }
}

public func cjguiOhosConsumerAttachWindow(window: CjguiComposableUiWindow): Unit {
    match (ohosController) {
        case Some(controller) => controller.attachWindow(window)
        case None => return
    }
}

public func cjguiOhosConsumerSettleDocument(): Bool {
    match (ohosController) {
        case Some(controller) =>
            let started = controller.startupDocuments()
            let settled = controller.settleDocuments()
            return started || settled
        case None => return false
    }
}

public func cjguiOhosConsumerDocumentStatus(): String {
    return ""
}

public func cjguiOhosConsumerTakePendingFocus(): ?String {
    return None
}

public func cjguiOhosConsumerGeneratedDiagnostics(): String {
    match (ohosController) {
        case Some(controller) =>
            return "workspace regions=${controller.workspaceSession().regions.size}"
        case None => return ""
    }
}

public func cjguiOhosConsumerPrepareShutdown(): String {
    return "prototype-workspace"
}

public func cjguiOhosConsumerStartupNote(): String {
    return ohosStartupNote
}

/// Poll the platform keyboard overlay for layout changes. Returns true only
/// when the value changed; the controller owns the resulting refresh.
public func cjguiOhosConsumerPollKeyboardOverlay(): Bool {
    let current = unsafe { ohos_renderer_keyboard_overlay_top_vp() }
    if (current == ohosLastKeyboardTop) {
        return false
    }
    ohosLastKeyboardTop = current
    match (ohosController) {
        case Some(controller) => controller.keyboardOverlayDidChange()
        case None => return false
    }
    return true
}