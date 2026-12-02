// Windows workspace consumer: one shared document owner + one shared business
// owner projected into two real top-level windows and several addressable
// regions. The public client addresses one live region/window by token; the
// handwritten controls and the runtime generated regions share the same owners.
//
// This template is a normal consumer: it owns only business rules and view
// choices; doc bodies/versions/history/file bindings stay in the shared
// document workspace, generated structure/drafts stay in the generated-region
// adapter, and the Windows host owns only window lifecycle and message pumping.
package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*

// ---- node ids (per native window; both windows may reuse them) -------------
private let NODE_TITLE: Int64 = 2
private let NODE_SUBTITLE: Int64 = 3
private let NODE_VIEW_LABEL: Int64 = 4
private let NODE_ACTIONS: Int64 = 5
private let NODE_EDITOR_CAPTION_A: Int64 = 8
private let NODE_EDITOR_CAPTION_B: Int64 = 9
private let NODE_EDITOR_A: Int64 = 10
private let NODE_EDITOR_B: Int64 = 11
private let NODE_REGION_HOST: Int64 = 20
private let NODE_STATUS: Int64 = 30
private let NODE_BTN_OPEN_A: Int64 = 40
private let NODE_BTN_OPEN_B: Int64 = 41
private let NODE_BTN_SAVE: Int64 = 42
private let NODE_BTN_CLOSE_DOC: Int64 = 43
private let NODE_BTN_CLOSE_WINDOW: Int64 = 44
private let NODE_BTN_REOPEN: Int64 = 45
private let NODE_BTN_EXIT: Int64 = 48
private let NODE_BTN_SWITCH_A: Int64 = 46
private let NODE_BTN_SWITCH_B: Int64 = 47
private let NODE_BTN_SAVE_CLOSE: Int64 = 50
private let NODE_BTN_DISCARD_CLOSE: Int64 = 51
private let NODE_BTN_CANCEL_CLOSE: Int64 = 52
private let NODE_PREVIEW_A: Int64 = 53
private let NODE_PREVIEW_B: Int64 = 54
private let NODE_SCROLL: Int64 = 60
private let NODE_SCROLL_HOST: Int64 = 61
private let NODE_TASK_TABS: Int64 = 100
private let NODE_TASK_SEARCH: Int64 = 101
private let NODE_TASK_LIST_A: Int64 = 102
private let NODE_TASK_LIST_B: Int64 = 103
private let NODE_TASK_EMPTY: Int64 = 104
private let NODE_TASK_LIST: Int64 = 105
private let NODE_TASK_DETAIL: Int64 = 106
private let NODE_TASK_SPLIT: Int64 = 107
private let NODE_TASK_PAGE: Int64 = 108
private let NODE_TASK_REGION_B: Int64 = 109
private let NODE_TASK_UI_DOC: Int64 = 110
private let NODE_TASK_BEACON: Int64 = 112

private let WINDOW_MAIN: String = "main"
private let WINDOW_SECOND: String = "second"
private let VIEW_ID: String = "editor"
private let DOC_LABEL_A: String = "A"
private let DOC_LABEL_B: String = "B"

private func workspaceHex(text: String): String {
    return CjguiSharedOperationFrame.encodeUtf8Hex(text)
}

private func workspaceHexBytes(hex: String): ?String {
    if (hex.size == 0) { return Some("") }
    let digits = "0123456789abcdef".toArray()
    let source = hex.toAsciiLower().toArray()
    if (source.size % 2 != 0) { return None }
    let bytes = ArrayList<UInt8>()
    var index = 0
    while (index < source.size) {
        var high: Int64 = -1
        var low: Int64 = -1
        for (i in 0..16) {
            if (source[index] == digits[i]) { high = i }
            if (source[index + 1] == digits[i]) { low = i }
        }
        if (high < 0 || low < 0) { return None }
        bytes.add(UInt8(high * 16 + low))
        index += 2
    }
    try {
        return Some(String.fromUtf8(bytes.toArray()))
    } catch (_) {
        return None
    }
}

private func workspaceBaseName(path: String): String {
    let bytes = path.toArray()
    var index = bytes.size - 1
    while (index >= 0) {
        if (bytes[index] == b'\\' || bytes[index] == b'/') {
            return path[index + 1..]
        }
        index -= 1
    }
    return path
}

/// FNV-1a 64-bit over the exact UTF-8 bytes: a cheap content identity used
/// only to decide whether a restored selection still addresses the same body.
/// It is not a security hash and it is never stored as document truth.
private func workspaceContentHash(text: String): String {
    let digits = "0123456789abcdef"
    var hash: UInt64 = 5381u64
    for (byte in text.toArray()) {
        // Rotate + XOR: fixed-width bit operations cannot raise arithmetic
        // overflow, and the 64-bit result is stable across builds.
        hash = ((hash << 5) | (hash >> 59)) ^ UInt64(byte)
    }
    hash = hash ^ UInt64(text.toArray().size)
    let builder = StringBuilder()
    var index = 0
    while (index < 16) {
        let shift = UInt64((15 - index) * 4)
        let nibble = Int64((hash >> shift) & 0xF)
        builder.append(digits[nibble..nibble + 1])
        index += 1
    }
    return builder.toString()
}

/// One view position captured for the work-session payload. `docLabel` is the
/// application's logical document address (A/B), never a runtime document id or
/// native handle. `contentHash` binds the position to the body it was read from.
class WorkspaceCapturedView {
    let windowId: String
    let viewId: String
    let docLabel: String
    let start: Int64
    let end: Int64
    let documentVersion: Int64
    let valid: Bool
    let contentHash: String
    let scroll: Int64
    let scrollVersion: Int64

    init(windowId: String, viewId: String, docLabel: String, start: Int64, end: Int64,
        documentVersion: Int64, valid: Bool, contentHash: String, scroll: Int64,
        scrollVersion: Int64) {
        this.windowId = windowId
        this.viewId = viewId
        this.docLabel = docLabel
        this.start = start
        this.end = end
        this.documentVersion = documentVersion
        this.valid = valid
        this.contentHash = contentHash
        this.scroll = scroll
        this.scrollVersion = scrollVersion
    }
}

/// A one-shot discard approval bound to the exact dirty documents and versions
/// it was granted for. The approval is consumed by the next close decision and
/// becomes invalid if any listed document changed again.
/// Native drag/selection range observed for one window, in UTF-8 bytes of the
/// owner version it was read at. Used to complete a selection replacement when
/// the native mirror reports a collapsed caret for an active range.
class WorkspaceNativeSelection {
    let label: String
    let startByte: Int64
    let endByte: Int64
    let version: Int64

    init(label: String, startByte: Int64, endByte: Int64, version: Int64) {
        this.label = label
        this.startByte = startByte
        this.endByte = endByte
        this.version = version
    }
}

class WorkspaceCloseApproval {
    let labels: ArrayList<String>
    let versions: ArrayList<Int64>
    let forExit: Bool

    init(labels: ArrayList<String>, versions: ArrayList<Int64>, forExit: Bool) {
        this.labels = labels
        this.versions = versions
        this.forExit = forExit
    }
}
/// In-run caret memory for one window's view of one document. Rebinding a view
/// to another document drops the view context; this record lets the next bind
/// request the exact previous native selection again when the body is unchanged.
class WorkspaceSwitchSelection {
    let label: String
    let start: Int64
    let end: Int64
    let version: Int64
    let contentHash: String

    init(label: String, start: Int64, end: Int64, version: Int64, contentHash: String) {
        this.label = label
        this.start = start
        this.end = end
        this.version = version
        this.contentHash = contentHash
    }
}

// The process working directory is the RESOURCES root (`workingDirectory` in
// cjgui-app.json): relative image paths resolve there. The workspace
// configuration, session and UI document belong to the APPLICATION root, which
// the package run entry passes as CJGUI_APP_ROOT. An explicit CJGUI_WORKSPACE_*
// value stays authoritative; without CJGUI_APP_ROOT the former cwd-relative
// names are kept.
private func workspaceTrimSeparators(path: String): String {
    let bytes = path.toArray()
    var end = bytes.size
    // A bare drive root (`C:\`) keeps its separator.
    while (end > 1 && (bytes[end - 1] == b'\\' || bytes[end - 1] == b'/') &&
        !(end == 3 && bytes[1] == b':')) {
        end -= 1
    }
    return path[..end]
}

private func workspaceAppRoot(): ?String {
    if (let Some(root) <- getVariable("CJGUI_APP_ROOT")) {
        let trimmed = workspaceTrimSeparators(root)
        if (trimmed.size > 0) { return Some(trimmed) }
    }
    return None
}

/// `X:…` and `\\server\share` are absolute; anything else is relative.
private func workspaceIsAbsolutePath(path: String): Bool {
    let bytes = path.toArray()
    if (bytes.size >= 2 && bytes[1] == b':') { return true }
    return bytes.size > 0 && (bytes[0] == b'\\' || bytes[0] == b'/')
}

private func workspaceJoinPath(root: String, name: String): String {
    if (root.size == 0 || workspaceIsAbsolutePath(name)) { return name }
    return "${root}\\${name}"
}

/// Directory of a configuration path; "" when the configuration itself is a
/// bare cwd-relative name (its documents then stay cwd-relative as before).
private func workspaceConfigDirectory(configPath: String): String {
    let bytes = configPath.toArray()
    var index = bytes.size - 1
    while (index >= 0) {
        if (bytes[index] == b'\\' || bytes[index] == b'/') {
            return workspaceTrimSeparators(configPath[..index + 1])
        }
        index -= 1
    }
    return ""
}

private func workspaceConfigPath(): String {
    if (let Some(path) <- getVariable("CJGUI_WORKSPACE_CONFIG")) {
        if (path.size > 0) { return path }
    }
    if (let Some(root) <- workspaceAppRoot()) {
        let candidate = "${root}\\workspace.cfg"
        if (exists(candidate)) { return candidate }
    }
    if (exists("workspace.cfg")) { return "workspace.cfg" }
    return ""
}

private func workspaceSessionPath(): String {
    if (let Some(path) <- getVariable("CJGUI_WORKSPACE_SESSION")) {
        if (path.size > 0) { return path }
    }
    if (let Some(root) <- workspaceAppRoot()) { return "${root}\\workspace.session" }
    return "workspace.session"
}

private func workspaceAuthorization(): CjguiSharedOperationExternalAuthorization {
    let all = ArrayList<Int64>()
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    scopes.add(CjguiSharedOperationExternalActionScope("GET_CONTEXT", all, true))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_WINDOW_TARGETS", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_WINDOW_CONTEXT", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_GENERATED_UI", all, true))
    scopes.add(CjguiSharedOperationExternalActionScope("SUBMIT_GENERATED_UI", all, true))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_WINDOW_PROGRESS", ArrayList<Int64>(), false))
    // This projection is a whole-window read-only fact set (focus/selection/layer),
    // so its existing contract requires all-resource read authorization.
    scopes.add(CjguiSharedOperationExternalActionScope("GET_WINDOW_INTERACTION", ArrayList<Int64>(), true))
    scopes.add(CjguiSharedOperationExternalActionScope("READ_RANGE", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("REPLACE_RANGE", ArrayList<Int64>(), false))
    let formTargets = ArrayList<Int64>([9200, 9400])
    for (action in ["EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "APPLY_DRAFT", "CANCEL_DRAFT"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, formTargets, false))
    }
    return CjguiSharedOperationExternalAuthorization(
        "Windows 多窗口工作区公开客户端",
        "windows-workspace-collaboration-client-20261113",
        scopes
    )
}

/// One configured document file. A/B are independent files; both may be
/// projected in more than one window at the same time through the shared owner.
class WorkspaceDocumentEntry {
    let label: String
    let path: String
    let title: String
    let binding: CjguiTextDocumentFileBinding = CjguiTextDocumentFileBinding()
    var documentId: Int64 = -1
    var opened: Bool = false

    init(label: String, path: String, title: String) {
        this.label = label
        this.path = path
        this.title = title
    }
}

/// One live generated region target exposed to the public client. The token is
/// application-owned and changes when the window reopens or the binding
/// generation changes; transport never substitutes another live target.
class WorkspaceRegionTargetEntry {
    let token: String
    let windowId: String
    let regionId: String
    let windowGeneration: Int64
    let bindingGeneration: Int64
    let region: CjguiGeneratedUiWindowRegion
    let window: CjguiComposableUiWindow

    init(token: String, windowId: String, regionId: String, windowGeneration: Int64,
        bindingGeneration: Int64, region: CjguiGeneratedUiWindowRegion,
        window: CjguiComposableUiWindow) {
        this.token = token
        this.windowId = windowId
        this.regionId = regionId
        this.windowGeneration = windowGeneration
        this.bindingGeneration = bindingGeneration
        this.region = region
        this.window = window
    }
}

class WorkspaceRegionTargetProvider <: CjguiSharedOperationTargetedGeneratedUiProvider {
    private let entries: ArrayList<WorkspaceRegionTargetEntry> = ArrayList<WorkspaceRegionTargetEntry>()

    func register(entry: WorkspaceRegionTargetEntry): Unit {
        entries.add(entry)
    }

    func retireWindow(windowId: String): Unit {
        var index = 0
        while (index < entries.size) {
            if (entries[index].windowId == windowId) {
                entries.remove(at: index)
            } else {
                index += 1
            }
        }
    }

    func retireAll(): Unit {
        entries.clear()
    }

    private func entryFor(target: String): ?WorkspaceRegionTargetEntry {
        for (entry in entries) {
            if (entry.token == target) { return Some(entry) }
        }
        return None
    }

    public func uiTargetsPayload(): String {
        let builder = StringBuilder()
        var first = true
        for (entry in entries) {
            if (!first) { builder.append("\n") }
            first = false
            builder.append("TARGET ${entry.token} ${entry.windowId}/${entry.regionId} " +
                "window=${entry.windowId} region=${entry.regionId} " +
                "window_generation=${entry.windowGeneration} binding=${entry.bindingGeneration}")
        }
        return builder.toString()
    }

    public func targetedCapabilitiesPayload(target: String): String {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return ""
        }
        entry.window.requestRefresh()
        return "TARGET ${entry.token}\nWINDOW ${entry.windowId}\n" +
            "WINDOW_GENERATION ${entry.windowGeneration}\nREGION ${entry.regionId}\n" +
            "BINDING_GENERATION ${entry.bindingGeneration}\n" +
            entry.region.capabilitiesPayload()
    }

    public func targetedStructurePayload(target: String): String {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return ""
        }
        entry.window.requestRefresh()
        return "TARGET ${entry.token}\nSTRUCTURE_VERSION ${entry.region.acceptedStructureVersion()}\n" +
            "CANDIDATE_VERSION ${entry.region.candidateStructureVersion()}\n" +
            "SCENE_STATE ${if (entry.region.sceneState().size > 0) { entry.region.sceneState() } else { "none" }}\n" +
            entry.region.acceptedStructurePayload()
    }

    public func targetedSubmitStructure(target: String, candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return CjguiSharedOperationGeneratedUiSubmit(false, "unknown_target", "", 0, 0)
        }
        let result = entry.region.submitStructure(candidatePayload, expectedVersion)
        if (result.accepted) { entry.window.requestRefresh() }
        return result
    }

    public func targetedCandidateTicketPayload(target: String, token: Int64): String {
        let entry = match (entryFor(target)) {
            case Some(value) => value
            case None => return ""
        }
        return entry.region.candidateTicketPayload(token)
    }

    public func targetedResolve(target: String): ?CjguiSharedOperationGeneratedUiProvider {
        return match (entryFor(target)) {
            case Some(value) => Some(value.region)
            case None => None
        }
    }
}

/// Shared application state: one document owner, one business owner, one view
/// registry and the live public target table. Window controllers only build
/// projections and route input.
let WORKSPACE_FORM_ACTIONS: Array<String> = [
    "EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "APPLY_DRAFT", "CANCEL_DRAFT"]

/// Public root domain for the ordinary workbench: document workspace keeps its
/// original context/actions, while the two generated form owners publish their
/// draft/apply actions through the SAME connection. Field writes still execute
/// in the binding owned by each domain; this class only routes by target id.
class WorkspacePublicBridgeDomain <: CjguiSharedOperationDomain {
    private let workspace: CjguiTextDocumentWorkspace
    private let formA: CjguiGeneratedUiFormBinding
    private let formB: CjguiGeneratedUiFormBinding

    init(workspace: CjguiTextDocumentWorkspace, formA: CjguiGeneratedUiFormBinding,
        formB: CjguiGeneratedUiFormBinding) {
        this.workspace = workspace
        this.formA = formA
        this.formB = formB
    }

    public func resourceType(): String { return workspace.resourceType() }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        return workspace.contextSnapshot()
    }

    private func formActionNames(): ArrayList<String> {
        return ArrayList<String>(WORKSPACE_FORM_ACTIONS)
    }

    private func isFormAction(name: String): Bool {
        for (candidate in WORKSPACE_FORM_ACTIONS) {
            if (candidate == name) { return true }
        }
        return false
    }

    private func formActionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let none = ArrayList<CjguiSharedOperationParameterDescriptor>()
        let textParameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
            CjguiSharedOperationParameterDescriptor("field", "STRING", true),
            CjguiSharedOperationParameterDescriptor("text", "STRING", true)])
        let booleanParameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
            CjguiSharedOperationParameterDescriptor("field", "STRING", true),
            CjguiSharedOperationParameterDescriptor("value", "BOOLEAN", true)])
        let result = ArrayList<CjguiSharedOperationActionDescriptor>()
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_TEXT", "编辑文本草稿", textParameters, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("EDIT_DRAFT_BOOLEAN", "编辑开关草稿", booleanParameters, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("APPLY_DRAFT", "应用草稿", none, 1, 1))
        result.add(CjguiSharedOperationActionDescriptor("CANCEL_DRAFT", "取消草稿", none, 1, 1))
        return result
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let result = workspace.actionDescriptors()
        for (descriptor in formActionDescriptors()) { result.add(descriptor) }
        return result
    }

    private func actionArgument(invocation: CjguiSharedOperationActionInvocation,
        name: String): ?CjguiSharedOperationValue {
        for (item in invocation.arguments) {
            if (item.name == name) { return Some(item.value) }
        }
        return None
    }

    private func bindingFor(target: Int64): ?CjguiGeneratedUiFormBinding {
        return if (target == 9200) { Some(formA) } else if (target == 9400) { Some(formB) } else { None }
    }

    private func executeForm(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (invocation.targetResourceIds.size != 1) {
            return CjguiSharedOperationActionResult(false, false, 0, 0, "unexpected_target")
        }
        let target = invocation.targetResourceIds[0]
        let binding = match (bindingFor(target)) {
            case Some(value) => value
            case None => return CjguiSharedOperationActionResult(false, false, 0, 0, "unknown_target")
        }
        let before = binding.ownerRevision()
        if (invocation.actionName == "APPLY_DRAFT" || invocation.actionName == "CANCEL_DRAFT") {
            let result = binding.executeAction(invocation.actionName, "")
            let after = binding.ownerRevision()
            return CjguiSharedOperationActionResult(result.applied, false, before, after,
                if (result.applied) { "none" } else if (result.reason.size > 0) { result.reason } else { "form_action_refused" })
        }
        let field = actionArgument(invocation, "field")
        if (field.isNone() || field.getOrThrow().valueType != "STRING") {
            return CjguiSharedOperationActionResult(false, false, before, before, "missing_field")
        }
        let intent = if (invocation.actionName == "EDIT_DRAFT_TEXT") {
            let text = actionArgument(invocation, "text")
            if (text.isNone() || text.getOrThrow().valueType != "STRING") {
                return CjguiSharedOperationActionResult(false, false, before, before, "missing_text")
            }
            CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, "", "external",
                fieldId: field.getOrThrow().stringValue, writerOperation: "EDIT_DRAFT_TEXT",
                ownerTargetResourceId: target, argumentName: "text",
                value: CjguiSharedOperationValue.string(text.getOrThrow().stringValue))
        } else {
            let value = actionArgument(invocation, "value")
            if (value.isNone() || value.getOrThrow().valueType != "BOOLEAN") {
                return CjguiSharedOperationActionResult(false, false, before, before, "missing_value")
            }
            CjguiGeneratedUiIntent(CJGUI_GENERATED_INTENT_FIELD_EDIT, "", "external",
                fieldId: field.getOrThrow().stringValue, writerOperation: "EDIT_DRAFT_BOOLEAN",
                ownerTargetResourceId: target, argumentName: "value",
                value: CjguiSharedOperationValue.boolean(value.getOrThrow().booleanValue))
        }
        let applied = binding.applyFieldIntent(intent).didApply
        let after = binding.ownerRevision()
        return CjguiSharedOperationActionResult(applied, false, before, after,
            if (applied) { "none" } else { "form_edit_refused" })
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (isFormAction(invocation.actionName)) { return executeForm(invocation) }
        return workspace.executeFromHuman(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        if (isFormAction(invocation.actionName)) { return executeForm(invocation) }
        return workspace.executeFromExternal(invocation)
    }
}

class WorkspaceApplication {
    private let welcome: CjguiTextDocument = CjguiTextDocument(7200, "工作区说明",
        "这是 Windows 双窗多区域工作区。\n\n· 两个窗口共享同一个文档 owner；\n· 运行时生成区域可由公开客户端按目标定向读写；\n· 会话恢复逻辑工作区关系。\n\nemoji 🙂 与空行走同一正文契约。")
    let workspace: CjguiTextDocumentWorkspace = CjguiTextDocumentWorkspace(ArrayList<CjguiTextDocument>([welcome]))
    let domain: CjguiWorkspaceNoteDomain = CjguiWorkspaceNoteDomain()
    /// The two ordinary workbench business objects share the same field rules
    /// and action catalog code, but each has its own owner resource, field ids,
    /// draft, applied values and public region target. Object A reuses the
    /// existing domain/region; object B is the second independent owner.
    let taskObjectB: CjguiWorkspaceNoteDomain = CjguiWorkspaceNoteDomain(ownerResourceId: 9400,
        fieldBase: 9400, objectKey: "B")
    private var selectedTaskKeyValue: String = "A"
    private let authorization: CjguiSharedOperationExternalAuthorization
    let targetProvider: WorkspaceRegionTargetProvider = WorkspaceRegionTargetProvider()
    private let views: CjguiComposableUiViewRegistry = CjguiComposableUiViewRegistry()
    // Legacy single-target generated-UI entry: a stable explicitly named
    // adapter, never "the first live window". Multi-window consumers use the
    // region target tokens instead.
    private let legacyForm: CjguiGeneratedUiFormBinding
    let taskFormBPublic: CjguiGeneratedUiFormBinding
    let publicBridge: WorkspacePublicBridgeDomain
    private let legacyRegion: CjguiGeneratedUiWindowRegion
    private var layoutMainOpenValue: Bool = true
    private var layoutSecondOpenValue: Bool = true
    private var exitingValue: Bool = false
    private var hasRestoredSession: Bool = false
    private var restoredMainOpenValue: Bool = true
    private var restoredDocStates: HashMap<String, String> = HashMap<String, String>()
    private var restoredDocOpened: HashMap<String, Bool> = HashMap<String, Bool>()
    private var restoredViews: ArrayList<WorkspaceCapturedView> = ArrayList<WorkspaceCapturedView>()
    private let switchSelections: HashMap<String, WorkspaceSwitchSelection> = HashMap<String, WorkspaceSwitchSelection>()
    private let nativeSelections: HashMap<String, WorkspaceNativeSelection> = HashMap<String, WorkspaceNativeSelection>()
    private let externalRebaseAttempts: HashMap<String, Int64> = HashMap<String, Int64>()
    private var capturedViews: ArrayList<WorkspaceCapturedView> = ArrayList<WorkspaceCapturedView>()
    private var restoreNotes: ArrayList<String> = ArrayList<String>()
    private let documents: ArrayList<WorkspaceDocumentEntry> = ArrayList<WorkspaceDocumentEntry>()
    private let controllers: HashMap<String, WorkspaceWindowController> = HashMap<String, WorkspaceWindowController>()
    private var hostValue: ?CjguiWindowsWorkspaceHost = None
    private var sessionValue: ?CjguiComposableUiWorkSession = None
    private var secondWindowOpenValue: Bool = false
    private var restoredActive: HashMap<String, String> = HashMap<String, String>()
    // A window reopened while the application runs owes the same startup steps as
    // the windows opened at startup (see startReopenedWindows): -1 waits for the
    // first accepted scene, then two turns let the restored selection settle.
    private var reopenedStartup: HashMap<String, Int64> = HashMap<String, Int64>()
    // Logical window id -> the window whose click asked for it. A reopen queued
    // during a turn reports its real result later, so the requesting window is
    // needed to show "opened" or "failed" where the user clicked.
    private var pendingReopenRequesters: HashMap<String, String> = HashMap<String, String>()
    private var startupSeeded: Bool = false
    private var sessionStatus: String = "new"
    private var statusMessage: String = ""

    public init(authorization: CjguiSharedOperationExternalAuthorization) {
        this.authorization = authorization
        this.legacyForm = CjguiGeneratedUiFormBinding(domain, domain.ownerResourceId)
        this.legacyRegion = CjguiGeneratedUiWindowRegion(legacyForm.capabilityCatalog(), legacyForm,
            "workspace-legacy")
        this.taskFormBPublic = CjguiGeneratedUiFormBinding(taskObjectB, taskObjectB.ownerResourceId)
        this.publicBridge = WorkspacePublicBridgeDomain(workspace, legacyForm, taskFormBPublic)
        this.sessionValue = Some(CjguiComposableUiWorkSession(workspaceSessionPath(),
            "cjgui-workspace-collaboration/1", 256 * 1024, { text => validateSessionPayload(text) }))
        loadConfiguration()
        loadSession()
        domain.setSelectedObject(selectedTaskKeyValue)
        taskObjectB.setSelectedObject(selectedTaskKeyValue)
    }

    func attachHost(host: CjguiWindowsWorkspaceHost): Unit {
        hostValue = Some(host)
    }

    func currentHost(): ?CjguiWindowsWorkspaceHost {
        return hostValue
    }

    private func loadConfiguration(): Unit {
        let configPath = workspaceConfigPath()
        if (configPath.size == 0) {
            statusMessage = "缺少 workspace.cfg（或设置 CJGUI_WORKSPACE_CONFIG）"
            return
        }
        if (!exists(configPath)) {
            statusMessage = "配置文件不存在：${configPath}"
            return
        }
        var text = ""
        try {
            text = String.fromUtf8(File.readFrom(configPath))
        } catch (_) {
            statusMessage = "配置文件读取失败：${configPath}"
            return
        }
        // A relative document path is resolved against the configuration
        // file's directory, so a restored session always compares the same
        // absolute path and the file binding never depends on the resources
        // working directory.
        let configDirectory = workspaceConfigDirectory(configPath)
        for (rawLine in text.split("\n")) {
            let line = if (rawLine.contains("\r")) { rawLine.split("\r")[0] } else { rawLine }
            if (line.size == 0 || line.startsWith("#")) { continue }
            let parts = line.split("|")
            if (parts.size != 2 || parts[0].size == 0 || parts[1].size == 0) { continue }
            let documentPath = workspaceJoinPath(configDirectory, parts[1])
            documents.add(WorkspaceDocumentEntry(parts[0], documentPath, workspaceBaseName(documentPath)))
        }
        if (documents.size == 0) { statusMessage = "配置中没有可用文档" }
    }

    func uiDocumentPath(): String {
        if (let Some(value) <- getVariable("CJGUI_WORKSPACE_UI_DOCUMENT")) {
            if (value.size > 0) { return value }
        }
        let sessionPath = workspaceSessionPath()
        return if (sessionPath.size > 0) { sessionPath + ".ui.json" } else { "" }
    }

    func selectedTaskKey(): String { return selectedTaskKeyValue }
    func selectTask(key: String): Unit {
        if (key != "A" && key != "B") { return }
        selectedTaskKeyValue = key
        domain.setSelectedObject(key)
        taskObjectB.setSelectedObject(key)
    }
    func taskDomain(key: String): ?CjguiWorkspaceNoteDomain {
        if (key == "A") { return Some(domain) }
        if (key == "B") { return Some(taskObjectB) }
        return None
    }

    func documentEntry(label: String): ?WorkspaceDocumentEntry {
        for (entry in documents) {
            if (entry.label == label) { return Some(entry) }
        }
        return None
    }

    func documentLabels(): ArrayList<String> {
        let result = ArrayList<String>()
        for (entry in documents) { result.add(entry.label) }
        return result
    }

    /// Open the configured documents according to the restored work session.
    /// A restored `opened=0` stays closed (the button opens it on demand); a
    /// restored path/title mismatch is a named fallback to the configured file,
    /// never a silent use of an old runtime resource id.
    func restoreDocumentsOnStartup(): Bool {
        var all = true
        for (entry in documents) {
            var shouldOpen = true
            if (hasRestoredSession) {
                let opened = match (restoredDocOpened.get(entry.label)) {
                    case Some(value) => value
                    case None => true
                }
                shouldOpen = opened
                if (opened) {
                    if (let Some(pathHex) <- restoredDocStates.get(entry.label)) {
                        let restoredPath = match (workspaceHexBytes(pathHex)) {
                            case Some(value) => value
                            case None => ""
                        }
                        if (restoredPath != entry.path) {
                            restoreNotes.add("doc=${entry.label} path_changed fallback=configured")
                            statusMessage = "会话文档 ${entry.label} 路径已变化，按配置重新打开"
                        }
                    }
                }
            }
            if (shouldOpen && !openDocument(entry)) { all = false }
        }
        if (documents.size > 0 && openedDocumentCount() == 0) {
            if (documents.size > 0) {
                restoreNotes.add("fallback=open_first_configured")
                let _ = openDocument(documents[0])
            }
        }
        return all
    }

    private func openedDocumentCount(): Int64 {
        var count: Int64 = 0
        for (entry in documents) { if (entry.opened) { count += 1 } }
        return count
    }

    func documentsForVersion(): ArrayList<WorkspaceDocumentEntry> {
        return documents
    }

    func openConfiguredDocument(label: String): Bool {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return false
        }
        return openDocument(entry)
    }

    func isLastOpenWindow(windowId: String): Bool {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return false
        }
        return host.openWindowCount() == 1 && host.isWindowOpen(windowId)
    }

    private func openDocument(entry: WorkspaceDocumentEntry): Bool {
        if (entry.opened) { return true }
        var openApplied = false
        var openReason = ""
        var openResourceId: Int64 = -1
        try {
            let opened = workspace.openDocumentFromFileFromHuman(entry.title, entry.binding, entry.path)
            openApplied = opened.applied
            openReason = opened.reason
            openResourceId = opened.resourceId
        } catch (_) {
            statusMessage = "打开失败：invalid_file_binding ${entry.path}"
            return false
        }
        if (!openApplied) {
            statusMessage = "打开失败：${openReason} ${entry.path}"
            return false
        }
        entry.documentId = openResourceId
        entry.opened = true
        grantDocumentActions(openResourceId)
        return true
    }

    private func grantDocumentActions(documentId: Int64): Unit {
        for (action in ["READ_RANGE", "REPLACE_RANGE", "CLOSE_DOCUMENT"]) {
            let _ = authorization.grantResource(action, documentId)
        }
    }

    private func revokeDocumentActions(documentId: Int64): Unit {
        for (action in ["READ_RANGE", "REPLACE_RANGE", "CLOSE_DOCUMENT"]) {
            let _ = authorization.revokeResource(action, documentId)
        }
    }

    func snapshotFor(entry: WorkspaceDocumentEntry): ?CjguiTextDocumentSnapshot {
        if (!entry.opened) { return None }
        return workspace.documentSnapshot(entry.documentId)
    }

    func entryForDocumentId(documentId: Int64): ?WorkspaceDocumentEntry {
        for (entry in documents) {
            if (entry.opened && entry.documentId == documentId) { return Some(entry) }
        }
        return None
    }

    func persistedStateFor(entry: WorkspaceDocumentEntry): String {
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return "unopened"
        }
        return entry.binding.persistedState(snapshot, entry.binding.currentPath())
    }

    func dirtyLabels(): ArrayList<String> {
        let result = ArrayList<String>()
        for (entry in documents) {
            if (persistedStateFor(entry) == "dirty") { result.add(entry.label) }
        }
        return result
    }

    func anyDirty(): Bool {
        return dirtyLabels().size > 0
    }

    func dirtyVersions(labels: ArrayList<String>): ArrayList<Int64> {
        let result = ArrayList<Int64>()
        for (label in labels) {
            let entry = match (documentEntry(label)) {
                case Some(value) => value
                case None => result.add(-1); continue
            }
            let snapshot = match (snapshotFor(entry)) {
                case Some(value) => value.version
                case None => -1
            }
            result.add(snapshot)
        }
        return result
    }

    func saveDocument(label: String): Bool {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return false
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return false
        }
        let saved = entry.binding.saveFromHuman(snapshot, entry.binding.currentPath())
        if (saved.applied) {
            statusMessage = "已保存 ${saved.path}"
            saveSession()
            return true
        }
        statusMessage = "保存失败：${saved.reason}"
        return false
    }

    func saveAllDirty(): Bool {
        var savedAll = true
        for (label in dirtyLabels()) {
            if (!saveDocument(label)) { savedAll = false }
        }
        return savedAll
    }

    /// Close one explicit document. A dirty document is refused here (the user
    /// saves first); every view bound to it loses its binding explicitly, and a
    /// later reopen gets a fresh workspace document id (no old resource reuse).
    func closeDocument(label: String): Bool {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return false
        }
        if (!entry.opened) {
            statusMessage = "文档 ${label} 未打开"
            return false
        }
        if (persistedStateFor(entry) == "dirty") {
            statusMessage = "文档 ${label} 有未保存更改：先保存再关闭"
            return false
        }
        let closed = workspace.closeDocumentFromHuman(entry.documentId)
        if (!closed.applied) {
            statusMessage = "关闭文档失败：${closed.reason}"
            return false
        }
        revokeDocumentActions(entry.documentId)
        let _ = entry.binding.releaseDocument(entry.documentId)
        views.retireDocument(entry.documentId)
        for (view in views.views()) {
            if (view.documentId() == entry.documentId) {
                let _ = view.unbind()
            }
        }
        for (id in controllers.keys()) {
            if (let Some(controller) <- controllers.get(id)) {
                controller.handleDocumentClosed(label)
            }
        }
        entry.opened = false
        entry.documentId = -1
        statusMessage = "已关闭文档 ${label}"
        requestAllWindowsRefresh()
        saveSession()
        return true
    }

    /// Record a committed native projection from the exact source window. The
    /// source view's native caret belongs to the new version; other views that
    /// project the same document only get an invalidated (never rewritten) range.
    func replaceDocumentText(windowId: String, entry: WorkspaceDocumentEntry, text: String,
        selectionStart: Int64, selectionEnd: Int64): Bool {
        if (!entry.opened) { return false }
        let replaced = workspace.replaceProjectionTextFromHuman(entry.documentId, text)
        let _ = workspace.setSelectionFromNativeUtf16(entry.documentId, selectionStart, selectionEnd)
        if (!replaced.applied) {
            statusMessage = "正文未更新：${replaced.reason}"
            return false
        }
        let view = views.view(windowId, VIEW_ID)
        if (let Some(source) <- view) {
            if (source.documentId() == entry.documentId) {
                let _ = source.setSelectionFromNative(selectionStart, selectionEnd, replaced.versionAfter)
                printViewMarker(source, "document_edited")
            }
        }
        for (other in views.viewsForDocument(entry.documentId)) {
            if (other.windowId == windowId) { continue }
            let _ = other.noteDocumentVersion(replaced.versionAfter)
            printViewMarker(other, "document_version_changed")
        }
        statusMessage = "正文已更新：文档 ${entry.label} v${replaced.versionAfter}"
        return true
    }

    /// Selection events are source-tagged: only the reporting window's view
    /// context is written. The aggregate owner selection is updated separately
    /// (it is a context field of the shared workspace, not a per-view copy).
    func recordSelection(windowId: String, entry: WorkspaceDocumentEntry, start: Int64, end: Int64): Bool {
        if (!entry.opened) { return false }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return false
        }
        let _ = workspace.setSelectionFromNativeUtf16(entry.documentId, start, end)
        let view = match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value
            case None => return false
        }
        if (view.documentId() != entry.documentId) { return false }
        let applied = view.setSelectionFromNative(start, end, snapshot.version)
        if (applied) { printViewMarker(view, "selection_changed") }
        return applied
    }

    /// Native scroll observation from the exact source view. The native surface
    /// remains the producer; the view context keeps only a snapshot used by
    /// diagnostics and the work session.
    func recordScroll(windowId: String, entry: WorkspaceDocumentEntry, position: Int64): Bool {
        if (!entry.opened) { return false }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return false
        }
        let view = match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value
            case None => return false
        }
        if (view.documentId() != entry.documentId) { return false }
        view.setScrollFromNative(position, snapshot.version)
        printViewMarker(view, "scroll_changed")
        return true
    }

    func focusView(windowId: String): Unit {
        views.focus(windowId, VIEW_ID)
        if (let Some(view) <- views.view(windowId, VIEW_ID)) {
            printViewMarker(view, "focus")
        }
    }

    func registerController(controller: WorkspaceWindowController): Unit {
        controllers.add(controller.windowId, controller)
    }

    func controllerFor(windowId: String): ?WorkspaceWindowController {
        return controllers.get(windowId)
    }

    /// Bind one view to one document with a NEW global binding generation. The
    /// caller must handle a `-1` (no silent success); the old binding is retired
    /// by the generation change itself.
    func bindViewToDocument(windowId: String, label: String): Int64 {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return -1
        }
        if (!entry.opened) { return -1 }
        if (views.view(windowId, VIEW_ID).isNone()) {
            let _ = views.register(windowId, VIEW_ID)
        }
        let view = match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value
            case None => return -1
        }
        let generation = views.allocateBindingGeneration()
        if (!view.bind(entry.documentId, generation)) {
            statusMessage = "视图绑定失败：window=${windowId} document=${entry.documentId}"
            return -1
        }
        printViewMarker(view, "bind")
        return entry.documentId
    }

    func viewFor(windowId: String): ?CjguiComposableUiViewContext {
        return views.view(windowId, VIEW_ID)
    }

    func viewBindingGeneration(windowId: String): Int64 {
        return match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value.bindingGeneration()
            case None => 0
        }
    }

    /// Re-read the owner version for every live view. A view whose selection was
    /// recorded at another version is explicitly invalidated (never relocated by
    /// guessing); the next native selection event re-reads it from the surface.
    func refreshViewVersions(): Unit {
        for (view in views.views()) {
            if (view.documentId() < 0) { continue }
            let snapshot = match (workspace.documentSnapshot(view.documentId())) {
                case Some(value) => value
                case None => continue
            }
            if (!view.noteDocumentVersion(snapshot.version)) {
                printViewMarker(view, "selection_invalidated_by_version")
            }
        }
    }

    private func printViewMarker(view: CjguiComposableUiViewContext, reason: String): Unit {
        let selection = view.selection()
        let docLabel = match (entryForDocumentId(view.documentId())) {
            case Some(value) => value.label
            case None => "-"
        }
        println("CJGUI_WORKSPACE_VIEW window=${view.windowId} view=${view.viewId} reason=${reason} " +
            "doc=${docLabel} generation=${view.bindingGeneration()} focus=${if (view.isFocused()) { 1 } else { 0 }} " +
            "selection=${selection.start},${selection.end}@${selection.documentVersion} valid=${if (selection.valid) { 1 } else { 0 }} " +
            "scroll=${view.scrollPosition()}@${view.scrollDocumentVersion()}")
        getStdOut().flush()
    }

    /// Capture one window's view positions before its native objects retire, so
    /// an application exit can still persist the last valid logical layout.
    func captureWindowViews(windowId: String): Unit {
        for (view in views.viewsForWindow(windowId)) {
            let entry = match (entryForDocumentId(view.documentId())) {
                case Some(value) => value
                case None => continue
            }
            let snapshot = match (snapshotFor(entry)) {
                case Some(value) => value
                case None => continue
            }
            let selection = view.selection()
            let captured = WorkspaceCapturedView(windowId, view.viewId, entry.label,
                selection.start, selection.end, selection.documentVersion, selection.valid,
                workspaceContentHash(snapshot.content), view.scrollPosition(),
                view.scrollDocumentVersion())
            capturedViews.add(captured)
        }
    }

    func captureViewPosition(windowId: String): Unit {
        var index = 0
        while (index < capturedViews.size) {
            let item = capturedViews[index]
            if (item.windowId == windowId && item.viewId == VIEW_ID) {
                capturedViews.remove(at: index)
            } else {
                index += 1
            }
        }
        captureWindowViews(windowId)
    }

    private func capturedViewFor(windowId: String): ?WorkspaceCapturedView {
        for (item in capturedViews) {
            if (item.windowId == windowId && item.viewId == VIEW_ID) { return Some(item) }
        }
        return None
    }

    /// Single writer for native range edits of one view's active document.
    /// The window-owned range session calls this; it applies exactly one owner
    /// range edit with the caller's base version and refreshes every live view.
    func applyRangeTextEdit(windowId: String, label: String, baseVersion: Int64,
        startByte: Int64, endByte: Int64, inserted: String): CjguiRangeTextEditOutcome {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return CjguiRangeTextEditOutcome.rejected(0, "document_missing")
        }
        if (!entry.opened) { return CjguiRangeTextEditOutcome.rejected(0, "document_closed") }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return CjguiRangeTextEditOutcome.rejected(0, "document_missing")
        }
        if (snapshot.version != baseVersion) {
            return CjguiRangeTextEditOutcome.conflict(snapshot.version, "version_conflict")
        }
        let size = Int64(snapshot.content.toArray().size)
        if (startByte < 0 || endByte < startByte || endByte > size) {
            return CjguiRangeTextEditOutcome.rejected(snapshot.version, "invalid_range")
        }
        let replaced = workspace.replaceRangeFromHuman(entry.documentId,
            CjguiTextDocumentRange(startByte, endByte), inserted)
        if (!replaced.applied) {
            return CjguiRangeTextEditOutcome.rejected(snapshot.version, replaced.reason)
        }
        let after = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => snapshot
        }
        let caretByte = startByte + Int64(inserted.toArray().size)
        var caret16: Int64 = 0
        if (caretByte > 0 && caretByte <= Int64(after.content.toArray().size)) {
            let prefix = String.fromUtf8(after.content.toArray().slice(0, caretByte))
            caret16 = cjguiUtf16Length(prefix)
        }
        if (let Some(source) <- views.view(windowId, VIEW_ID)) {
            if (source.documentId() == entry.documentId) {
                let _ = source.setSelectionFromNative(caret16, caret16, after.version)
                printViewMarker(source, "range_edit")
            }
        }
        for (other in views.viewsForDocument(entry.documentId)) {
            if (other.windowId == windowId) { continue }
            let _ = other.noteDocumentVersion(after.version)
            printViewMarker(other, "document_version_changed")
        }
        statusMessage = "正文已更新：文档 ${label} v${replaced.versionAfter}"
        println("CJGUI_WORKSPACE_RANGE_EDIT window=${windowId} doc=${label} base=${baseVersion} " +
            "range=${startByte}..${endByte} inserted_bytes=${inserted.toArray().size} " +
            "version=${replaced.versionAfter}")
        getStdOut().flush()
        requestAllWindowsRefresh()
        saveSession()
        return CjguiRangeTextEditOutcome.accepted(snapshot.version, replaced.versionAfter)
    }

    /// Apply one native edit whose base version moved forward through an
    /// external change. The owner side already mapped the byte range onto the
    /// current exact body; this applies that mapped range with the current
    /// version and records both identities in the receipt.
    func applyMappedRangeTextEdit(windowId: String, label: String, currentVersion: Int64,
        startByte: Int64, endByte: Int64, inserted: String, baseVersion: Int64): CjguiRangeTextEditOutcome {
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return CjguiRangeTextEditOutcome.rejected(0, "document_missing")
        }
        if (!entry.opened) { return CjguiRangeTextEditOutcome.rejected(0, "document_closed") }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return CjguiRangeTextEditOutcome.rejected(0, "document_missing")
        }
        if (snapshot.version != currentVersion) {
            return CjguiRangeTextEditOutcome.conflict(snapshot.version, "version_conflict")
        }
        if (startByte < 0 || endByte < startByte || endByte > Int64(snapshot.content.toArray().size)) {
            return CjguiRangeTextEditOutcome.rejected(snapshot.version, "invalid_range")
        }
        let replaced = workspace.replaceRangeFromHuman(entry.documentId,
            CjguiTextDocumentRange(startByte, endByte), inserted)
        if (!replaced.applied) {
            return CjguiRangeTextEditOutcome.rejected(snapshot.version, replaced.reason)
        }
        let after = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => snapshot
        }
        let caretByte = startByte + Int64(inserted.toArray().size)
        var caret16: Int64 = 0
        if (caretByte > 0 && caretByte <= Int64(after.content.toArray().size)) {
            let prefix = String.fromUtf8(after.content.toArray().slice(0, caretByte))
            caret16 = cjguiUtf16Length(prefix)
        }
        if (let Some(source) <- views.view(windowId, VIEW_ID)) {
            if (source.documentId() == entry.documentId) {
                let _ = source.setSelectionFromNative(caret16, caret16, after.version)
                printViewMarker(source, "range_edit_rebased")
            }
        }
        for (other in views.viewsForDocument(entry.documentId)) {
            if (other.windowId == windowId) { continue }
            let _ = other.noteDocumentVersion(after.version)
            printViewMarker(other, "document_version_changed")
        }
        statusMessage = "正文已更新：文档 ${label} v${replaced.versionAfter}"
        println("CJGUI_WORKSPACE_RANGE_EDIT window=${windowId} doc=${label} base=${baseVersion} " +
            "mapped_base=${currentVersion} range=${startByte}..${endByte} " +
            "inserted_bytes=${inserted.toArray().size} version=${replaced.versionAfter}")
        getStdOut().flush()
        requestAllWindowsRefresh()
        saveSession()
        return CjguiRangeTextEditOutcome.accepted(snapshot.version, replaced.versionAfter)
    }

    /// Bind the window's single owned range-text session to its active editor.
    /// The session is the framework's real native mirror/selection authority;
    /// the application supplies only the owner reads/writes above.
    func bindTextSession(windowId: String, controller: WorkspaceWindowController,
        owner: WorkspaceRangeTextOwner): Bool {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return false
        }
        let window = match (host.window(windowId)) {
            case Some(value) => value
            case None => return false
        }
        let entry = match (documentEntry(controller.activeLabel())) {
            case Some(value) => value
            case None => return false
        }
        if (!entry.opened) { return false }
        let nodeId = controller.activeEditorNodeId()
        if (nodeId < 0) { return false }
        window.releaseTextSession()
        let session = window.bindRangeTextSession(nodeId, "workspace-editor-" + controller.activeLabel(),
            owner, owner, entry.documentId, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
        println("CJGUI_WORKSPACE_TEXT_SESSION window=${windowId} node=${nodeId} doc=${controller.activeLabel()} " +
            "bound=${if (session.isBound()) { 1 } else { 0 }}")
        getStdOut().flush()
        return session.isBound()
    }

    /// Record the native selection observed for a view. The range is converted
    /// to UTF-8 bytes at the owner version it was observed on.
    func noteNativeSelection(windowId: String, label: String, start16: Int64, end16: Int64): Unit {
        if (start16 < 0 || end16 < 0) { nativeSelections.remove(windowId); return }
        if (start16 == end16) { nativeSelections.remove(windowId); return }
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return
        }
        let startByte = match (cjguiUtf16OffsetToUtf8(snapshot.content, start16)) {
            case Some(value) => value
            case None => return
        }
        let endByte = match (cjguiUtf16OffsetToUtf8(snapshot.content, end16)) {
            case Some(value) => value
            case None => return
        }
        if (startByte >= endByte) { return }
        nativeSelections.add(windowId, WorkspaceNativeSelection(label, startByte, endByte, snapshot.version))
    }

    /// Consume one observed native range for a selection replacement. The range
    /// must still belong to the exact current owner version and start where the
    /// collapsed native edit reports; otherwise it is not used.
    func takeSelectionForReplace(windowId: String, label: String, startByte: Int64,
        endByte: Int64): ?(Int64, Int64) {
        if (startByte != endByte) { return None }
        let record = match (nativeSelections.get(windowId)) {
            case Some(value) => value
            case None => return None
        }
        nativeSelections.remove(windowId)
        if (record.label != label || record.startByte != startByte || record.startByte >= record.endByte) {
            return None
        }
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return None
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return None
        }
        if (record.version != snapshot.version) { return None }
        return Some((record.startByte, record.endByte))
    }

    /// Remember this window's current view caret/selection before rebinding the
    /// view to another document. The body hash ties the position to exact bytes.
    func storeViewSelection(windowId: String): Unit {
        let view = match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value
            case None => return
        }
        let documentId = view.documentId()
        if (documentId < 0) { return }
        let entry = match (entryForDocumentId(documentId)) {
            case Some(value) => value
            case None => return
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return
        }
        let selection = view.selection()
        if (!selection.valid || selection.documentVersion != snapshot.version) { return }
        switchSelections.add(windowId, WorkspaceSwitchSelection(entry.label,
            selection.start, selection.end, snapshot.version, workspaceContentHash(snapshot.content)))
    }

    /// Re-request the remembered native caret after the view bound back to its
    /// old document. A changed body is a named fallback, never a stale range.
    func restoreSwitchSelection(windowId: String, label: String): Unit {
        let record = match (switchSelections.get(windowId)) {
            case Some(value) => value
            case None => return
        }
        if (record.label != label) { return }
        let entry = match (documentEntry(label)) {
            case Some(value) => value
            case None => return
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return
        }
        let currentHash = workspaceContentHash(snapshot.content)
        if (currentHash != record.contentHash) {
            println("CJGUI_WORKSPACE_SWITCH_RESTORE window=${windowId} doc=${label} " +
                "selection=invalid reason=content_hash_changed")
            getStdOut().flush()
            return
        }
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let window = match (host.window(windowId)) {
            case Some(value) => value
            case None => return
        }
        let view = match (views.view(windowId, VIEW_ID)) {
            case Some(value) => value
            case None => return
        }
        let nodeId = if (label == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
        let length = cjguiUtf16Length(snapshot.content)
        var start = if (record.start < 0) { 0 } else { record.start }
        var end = if (record.end < start) { start } else { record.end }
        if (start > length) { start = length }
        if (end > length) { end = length }
        if (let Some(session) <- window.textSession()) {
            session.setSelection16(start, end)
        }
        let restoreId = window.requestTextSelectionRestore(nodeId, entry.documentId,
            CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT, snapshot.content, start, end)
        if (restoreId > 0) {
            let _ = view.setSelectionFromNative(start, end, snapshot.version)
            printViewMarker(view, "selection_switch_restored")
            println("CJGUI_WORKSPACE_SWITCH_RESTORE window=${windowId} doc=${label} " +
                "selection=requested start=${start} end=${end}")
        } else {
            println("CJGUI_WORKSPACE_SWITCH_RESTORE window=${windowId} doc=${label} " +
                "selection=unavailable reason=native_selection_restore_rejected start=${start} end=${end}")
        }
        getStdOut().flush()
    }

    /// Apply one restored view position after the window accepted its scene.
    /// The saved position is bound to the exact content hash it was read from;
    /// a changed body, a changed binding or a missing native restore entry is a
    /// named fallback rather than a stale selection written into a new body.
    func restoreViewPosition(windowId: String, controller: WorkspaceWindowController): Unit {
        var index = 0
        var record: ?WorkspaceCapturedView = None
        while (index < restoredViews.size) {
            let item = restoredViews[index]
            if (item.windowId == windowId && item.viewId == VIEW_ID) {
                record = Some(item)
                restoredViews.remove(at: index)
            } else {
                index += 1
            }
        }
        let saved = match (record) {
            case Some(value) => value
            case None =>
                println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} selection=none")
                getStdOut().flush()
                return
        }
        let active = controller.activeLabel()
        if (saved.docLabel != active) {
            println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} doc=${saved.docLabel} " +
                "selection=invalid reason=active_binding_changed active=${active}")
            getStdOut().flush()
            return
        }
        let entry = match (documentEntry(saved.docLabel)) {
            case Some(value) => value
            case None => return
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return
        }
        let currentHash = workspaceContentHash(snapshot.content)
        if (currentHash != saved.contentHash || saved.contentHash.size == 0) {
            println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} doc=${saved.docLabel} " +
                "selection=invalid reason=content_hash_changed " +
                "saved=${saved.contentHash} current=${currentHash}")
            getStdOut().flush()
            return
        }
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let window = match (host.window(windowId)) {
            case Some(value) => value
            case None => return
        }
        let nodeId = controller.activeEditorNodeId()
        var start = saved.start
        var end = saved.end
        let utf16Length = cjguiUtf16Length(snapshot.content)
        if (start < 0) { start = 0 }
        if (end < start) { end = start }
        if (start > utf16Length) { start = utf16Length }
        if (end > utf16Length) { end = utf16Length }
        // Restore the accepted owner selection through the existing accepted
        // selection transaction when the scene has one. The public proxy
        // request alone paints native but leaves the common plain/semantic
        // keyboard session at its old (0,0) choice; the first Shift+Left then
        // reports at_document_start. Fall back to the public proxy request only
        // when no accepted ticket exists (for example before the scene).
        // Admit the existing accepted selection transaction with source
        // coordinates. The Windows restore path owns the real source install
        // and commits the plain/semantic selection; the proxy-only public
        // request would leave the same keyboard session at (0,0).
        // New view selection is written before the proxy request so the
        // request's frozen semantic ticket describes the restored caret. The
        // public proxy path remains responsible for native installation; the
        // same common text session authorizes the first keyboard intent.
        if (let Some(session) <- window.textSession()) {
            session.setSelection16(start, end)
        }
        let restoreId = window.requestTextSelectionRestore(nodeId, entry.documentId,
            CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT, snapshot.content, start, end)
        if (restoreId > 0) {
            if (let Some(view) <- views.view(windowId, VIEW_ID)) {
                let _ = view.setSelectionFromNative(start, end, snapshot.version)
                printViewMarker(view, "selection_restored")
            }
            let _ = window.requestRefresh()
            println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} doc=${saved.docLabel} " +
                "selection=requested request=${restoreId} start=${start} end=${end}")
        } else {
            println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} doc=${saved.docLabel} " +
                "selection=unavailable reason=native_selection_restore_rejected start=${start} end=${end}")
        }
        println("CJGUI_WORKSPACE_RESTORE window=${windowId} view=${VIEW_ID} doc=${saved.docLabel} " +
            "scroll=unavailable reason=native_multiline_scroll_restore_unavailable saved=${saved.scroll}")
        getStdOut().flush()
    }

    func requestAllWindowsRefresh(): Unit {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        for (id in host.windowIds()) {
            if (let Some(window) <- host.window(id)) {
                if (window.isOpen()) { window.requestRefresh() }
            }
        }
    }

    func incarnationToken(): String {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return "run0"
        }
        return host.incarnation()
    }

    func regionTargetToken(windowId: String, regionId: String, windowGeneration: Int64,
        bindingGeneration: Int64): String {
        return "rgn:${incarnationToken()}:${windowId}:${regionId}:${windowGeneration}:${bindingGeneration}"
    }

    func registerRegionTarget(windowId: String, regionId: String, windowGeneration: Int64,
        bindingGeneration: Int64, region: CjguiGeneratedUiWindowRegion,
        window: CjguiComposableUiWindow): Unit {
        targetProvider.register(WorkspaceRegionTargetEntry(
            regionTargetToken(windowId, regionId, windowGeneration, bindingGeneration),
            windowId, regionId, windowGeneration, bindingGeneration, region, window))
    }

    func registerTaskRegionTarget(windowId: String, windowGeneration: Int64,
        bindingGeneration: Int64, region: CjguiGeneratedUiWindowRegion,
        window: CjguiComposableUiWindow): Unit {
        registerRegionTarget(windowId, "region-task-b", windowGeneration, bindingGeneration, region, window)
    }

    func retireWindowTargets(windowId: String): Unit {
        targetProvider.retireWindow(windowId)
    }

    /// Rebinding one view retires the previous region token before the new
    /// generation is published, so a stale token cannot be served by the new
    /// binding (even when the structure version value is unchanged).
    func reregisterRegionTarget(windowId: String): Unit {
        retireWindowTargets(windowId)
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let controller = match (controllers.get(windowId)) {
            case Some(value) => value
            case None => return
        }
        if (!host.isWindowOpen(windowId)) { return }
        let window = match (host.window(windowId)) {
            case Some(value) => value
            case None => return
        }
        registerRegionTarget(windowId, controller.regionId, host.windowGeneration(windowId),
            controller.regionBindingGeneration(), controller.regionValue(), window)
        registerTaskRegionTarget(windowId, host.windowGeneration(windowId),
            controller.regionBindingGeneration(), controller.taskRegionBValue(), window)
        window.requestRefresh()
    }

    func legacyGeneratedProvider(): CjguiGeneratedUiWindowRegion {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return legacyRegion
        }
        if (host.isWindowOpen(WINDOW_MAIN)) {
            if (let Some(controller) <- controllers.get(WINDOW_MAIN)) {
                return controller.regionValue()
            }
        }
        return legacyRegion
    }

    /// The restored logical layout: whether each declared window should be
    /// created at startup. Explicit window closes update this intent while the
    /// application keeps running; the exit sequence never rewrites it to
    /// "everything closed".
    func shouldOpenWindowOnStartup(id: String): Bool {
        if (id == WINDOW_MAIN) { return layoutMainOpenValue }
        return layoutSecondOpenValue
    }

    func isSecondWindowOpen(): Bool { return layoutSecondOpenValue }

    func isExiting(): Bool { return exitingValue }

    func markExiting(): Unit { exitingValue = true }

    private func closeAllOpenWindows(): Unit {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        for (id in host.windowIds()) {
            if (let Some(window) <- host.window(id)) {
                if (window.isOpen()) { let _ = window.requestCloseFromApplication() }
            }
        }
    }

    /// Explicit "exit workspace": saves the current layout/session and closes
    /// the windows as an application exit, without recording them as
    /// user-closed layout changes. Dirty documents keep the normal decision flow.
    func requestExit(): Bool {
        if (anyDirty()) { return false }
        exitingValue = true
        saveSession()
        closeAllOpenWindows()
        return true
    }

    func requestExitAfterDiscard(): Bool {
        exitingValue = true
        saveSession()
        closeAllOpenWindows()
        return true
    }

    func reopenableWindowId(currentWindowId: String): String {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return ""
        }
        for (id in [WINDOW_MAIN, WINDOW_SECOND]) {
            if (id == currentWindowId) { continue }
            if (!host.isWindowOpen(id)) { return id }
        }
        return ""
    }

    /// Ask the host to reopen one logical window. Returns the live generation
    /// when the window was created and started in this call, 0 when the request
    /// was queued for the turn boundary, and -1 when it failed. The layout is
    /// persisted only for a confirmed live window; a queued request is resolved
    /// by consumeReopenOutcomes() once the host reports the native result.
    func reopenWindow(id: String, requesterId: String): Int64 {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return -1
        }
        if (host.isWindowOpen(id)) { return -1 }
        if (!host.reopenWindow(id)) { return -1 }
        if (!host.isWindowOpen(id)) {
            pendingReopenRequesters.add(id, requesterId)
            return 0
        }
        if (id == WINDOW_SECOND) { layoutSecondOpenValue = true } else { layoutMainOpenValue = true }
        saveSession()
        return host.windowGeneration(id)
    }

    /// Apply the actual results of reopen requests the host queued during a
    /// turn. A failed creation is recorded as a closed window (and its prepared
    /// targets are retired) instead of keeping the request's wish in the saved
    /// layout. One outcome per logical id; duplicate clicks share it.
    func consumeReopenOutcomes(): Unit {
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let outcomes = host.takeReopenOutcomes()
        if (outcomes.size == 0) { return }
        for (outcome in outcomes) {
            let requester = match (pendingReopenRequesters.remove(outcome.id)) {
                case Some(value) => value
                case None => ""
            }
            if (outcome.opened) {
                if (outcome.id == WINDOW_SECOND) { layoutSecondOpenValue = true } else { layoutMainOpenValue = true }
            } else {
                if (outcome.id == WINDOW_SECOND) { layoutSecondOpenValue = false } else { layoutMainOpenValue = false }
                // The prepared callback already registered targets and bound a
                // controller for a window that never opened; retire them so no
                // stale generation or region answers for this logical id.
                retireWindowTargets(outcome.id)
                views.retireWindow(outcome.id)
                let _ = controllers.remove(outcome.id)
            }
            let text = if (outcome.opened) {
                "已重开 ${outcome.id}：窗口代次 ${outcome.generation}"
            } else {
                "重开失败：${outcome.id}（布局仍记为关闭）"
            }
            if (requester.size > 0) {
                if (let Some(controller) <- controllers.get(requester)) {
                    controller.setStatusText(text)
                }
            }
            println("CJGUI_WORKSPACE_WINDOW_REOPEN id=${outcome.id} " +
                "opened=${if (outcome.opened) { 1 } else { 0 }} generation=${outcome.generation} " +
                "layout_main=${if (layoutMainOpenValue) { 1 } else { 0 }} " +
                "layout_second=${if (layoutSecondOpenValue) { 1 } else { 0 }}")
        }
        // The saved layout follows the confirmed live window set, so a failed
        // reopen is persisted as closed instead of as an open wish.
        saveSession()
        requestAllWindowsRefresh()
        getStdOut().flush()
    }

    func restoredActiveLabel(windowId: String, fallback: String): String {
        return match (restoredActive.get(windowId)) {
            case Some(value) => if (value == DOC_LABEL_A || value == DOC_LABEL_B) { value } else { fallback }
            case None => fallback
        }
    }

    /// Pick the initial active document for one window: the restored label when
    /// that document is open, otherwise the first open configured document.
    func startupActiveLabel(windowId: String): String {
        let restored = restoredActiveLabel(windowId, "")
        if (restored.size > 0) {
            if (let Some(entry) <- documentEntry(restored)) {
                if (entry.opened) { return restored }
            }
            restoreNotes.add("window=${windowId} active=${restored} fallback=doc_not_open")
        }
        for (entry in documents) { if (entry.opened) { return entry.label } }
        return DOC_LABEL_A
    }

    func statusText(): String {
        if (statusMessage.size > 0) { return statusMessage }
        return sessionStatus
    }

    func setStatus(text: String): Unit { statusMessage = text }

    func sessionStatusText(): String {
        if (restoreNotes.size == 0) { return sessionStatus }
        return "${sessionStatus}:${String.join(restoreNotes.toArray(), delimiter: ",")}"
    }

    // ---- workspace work session -------------------------------------------
    private func loadSession(): Unit {
        let session = match (sessionValue) {
            case Some(value) => value
            case None => return
        }
        let loaded = session.load()
        if (!loaded.ok) {
            sessionStatus = if (loaded.reason == "file_read_failed") { "new" } else { "refused:${loaded.reason}" }
            return
        }
        hasRestoredSession = true
        sessionStatus = "restored"
        var layoutSeen = false
        for (rawLine in loaded.payload.split("\n")) {
            let line = if (rawLine.contains("\r")) { rawLine.split("\r")[0] } else { rawLine }
            if (line == "END" || line.startsWith("CJGUI_WORKSPACE_STATE ")) { continue }
            let parts = line.split(" ")
            if (parts.size == 0) { continue }
            if (parts[0] == "LAYOUT") {
                layoutSeen = true
                layoutMainOpenValue = sessionFlag(parts, "main_open", true)
                layoutSecondOpenValue = sessionFlag(parts, "second_open", true)
            } else if (parts[0] == "WINDOW" && parts.size >= 3) {
                let windowId = parts[1]
                var active = ""
                for (index in 2..parts.size) {
                    let value = sessionValueOf(parts[index], "active=")
                    if (value.size > 0) { active = value }
                }
                if (active == DOC_LABEL_A || active == DOC_LABEL_B) {
                    restoredActive.add(windowId, active)
                }
            } else if (parts[0] == "DOC" && parts.size >= 2) {
                let label = parts[1]
                var opened = true
                var pathHex = ""
                var titleHex = ""
                for (index in 2..parts.size) {
                    let openedText = sessionValueOf(parts[index], "opened=")
                    if (openedText.size > 0) { opened = openedText == "1" }
                    let pathText = sessionValueOf(parts[index], "path=")
                    if (pathText.size > 0) { pathHex = pathText }
                    let titleText = sessionValueOf(parts[index], "title=")
                    if (titleText.size > 0) { titleHex = titleText }
                }
                restoredDocOpened.add(label, opened)
                if (pathHex.size > 0) { restoredDocStates.add(label, pathHex) }
                let _ = titleHex
            } else if (parts[0] == "VIEW" && parts.size >= 3) {
                let windowId = parts[1]
                let viewId = parts[2]
                var docLabel = ""
                var start: Int64 = 0
                var end: Int64 = 0
                var version: Int64 = -1
                var valid = false
                var contentHash = ""
                var scroll: Int64 = 0
                var scrollVersion: Int64 = -1
                for (index in 3..parts.size) {
                    let docText = sessionValueOf(parts[index], "doc=")
                    if (docText.size > 0) { docLabel = docText }
                    let startText = sessionValueOf(parts[index], "start=")
                    if (startText.size > 0) { start = Int64.parse(startText) }
                    let endText = sessionValueOf(parts[index], "end=")
                    if (endText.size > 0) { end = Int64.parse(endText) }
                    let versionText = sessionValueOf(parts[index], "version=")
                    if (versionText.size > 0) { version = Int64.parse(versionText) }
                    let validText = sessionValueOf(parts[index], "valid=")
                    if (validText.size > 0) { valid = validText == "1" }
                    let hashText = sessionValueOf(parts[index], "hash=")
                    if (hashText.size > 0) { contentHash = hashText }
                    let scrollText = sessionValueOf(parts[index], "scroll=")
                    if (scrollText.size > 0) { scroll = Int64.parse(scrollText) }
                    let scrollVersionText = sessionValueOf(parts[index], "scroll_version=")
                    if (scrollVersionText.size > 0) { scrollVersion = Int64.parse(scrollVersionText) }
                }
                if (docLabel.size > 0) {
                    restoredViews.add(WorkspaceCapturedView(windowId, viewId, docLabel, start, end,
                        version, valid, contentHash, scroll, scrollVersion))
                }
            }
        }
        if (!layoutSeen) {
            // Legacy v1 session: window open flags were the only layout record.
            let mainOpen = sessionFlagFromWindows(loaded.payload, WINDOW_MAIN)
            let secondOpen = sessionFlagFromWindows(loaded.payload, WINDOW_SECOND)
            if (!mainOpen && !secondOpen) {
                layoutMainOpenValue = true
                layoutSecondOpenValue = true
                restoreNotes.add("layout=legacy_all_closed fallback=declared_windows")
            } else {
                layoutMainOpenValue = mainOpen
                layoutSecondOpenValue = secondOpen
            }
        }
    }

    private func sessionValueOf(token: String, prefix: String): String {
        if (!token.startsWith(prefix)) { return "" }
        if (token.size == prefix.size) { return "" }
        return token[prefix.size..]
    }

    private func sessionFlag(parts: Array<String>, key: String, fallback: Bool): Bool {
        for (index in 0..parts.size) {
            let text = sessionValueOf(parts[index], "${key}=")
            if (text.size > 0) { return text == "1" }
        }
        return fallback
    }

    private func sessionFlagFromWindows(payload: String, windowId: String): Bool {
        for (rawLine in payload.split("\n")) {
            let line = if (rawLine.contains("\r")) { rawLine.split("\r")[0] } else { rawLine }
            let parts = line.split(" ")
            if (parts.size < 3 || parts[0] != "WINDOW" || parts[1] != windowId) { continue }
            for (index in 2..parts.size) {
                let text = sessionValueOf(parts[index], "open=")
                if (text.size > 0) { return text == "1" }
            }
        }
        return true
    }

    func saveSession(): Unit {
        let session = match (sessionValue) {
            case Some(value) => value
            case None => return
        }
        if (hostValue.isNone()) { return }
        let payload = sessionPayload()
        let saved = session.save(payload)
        if (!saved.ok) { sessionStatus = "save_refused:${saved.reason}" }
    }

    private func sessionPayload(): String {
        let builder = StringBuilder()
        builder.append("CJGUI_WORKSPACE_STATE 2\n")
        builder.append("LAYOUT main_open=${if (layoutMainOpenValue) { 1 } else { 0 }} " +
            "second_open=${if (layoutSecondOpenValue) { 1 } else { 0 }}\n")
        builder.append("WINDOW ${WINDOW_MAIN} active=${activeLabelFor(WINDOW_MAIN)}\n")
        builder.append("WINDOW ${WINDOW_SECOND} active=${activeLabelFor(WINDOW_SECOND)}\n")
        for (entry in documents) {
            builder.append("DOC ${entry.label} opened=${if (entry.opened) { 1 } else { 0 }} " +
                "path=${workspaceHex(entry.path)} title=${workspaceHex(entry.title)}\n")
        }
        for (view in views.views()) {
            if (!appendViewSessionLine(builder, view.windowId, view.viewId)) { continue }
        }
        for (item in capturedViews) {
            // A live bound view was already serialized above; an unbound
            // registry entry is a retired window whose captured position is the
            // last valid logical state.
            if (let Some(live) <- views.view(item.windowId, item.viewId)) {
                if (live.documentId() >= 0) { continue }
            }
            appendCapturedViewLine(builder, item)
        }
        builder.append("END")
        return builder.toString()
    }

    private func appendViewSessionLine(builder: StringBuilder, windowId: String, viewId: String): Bool {
        let view = match (views.view(windowId, viewId)) {
            case Some(value) => value
            case None => return false
        }
        let entry = match (entryForDocumentId(view.documentId())) {
            case Some(value) => value
            case None => return false
        }
        let snapshot = match (snapshotFor(entry)) {
            case Some(value) => value
            case None => return false
        }
        let selection = view.selection()
        builder.append("VIEW ${windowId} ${viewId} doc=${entry.label} start=${selection.start} " +
            "end=${selection.end} version=${selection.documentVersion} " +
            "valid=${if (selection.valid) { 1 } else { 0 }} hash=${workspaceContentHash(snapshot.content)} " +
            "scroll=${view.scrollPosition()} scroll_version=${view.scrollDocumentVersion()}\n")
        return true
    }

    private func appendCapturedViewLine(builder: StringBuilder, item: WorkspaceCapturedView): Unit {
        builder.append("VIEW ${item.windowId} ${item.viewId} doc=${item.docLabel} start=${item.start} " +
            "end=${item.end} version=${item.documentVersion} valid=${if (item.valid) { 1 } else { 0 }} " +
            "hash=${item.contentHash} scroll=${item.scroll} scroll_version=${item.scrollVersion}\n")
    }

    private func activeLabelFor(windowId: String): String {
        return match (controllers.get(windowId)) {
            case Some(controller) => controller.activeLabel()
            case None => startupActiveLabel(windowId)
        }
    }

    /// Called when the host created one window object (initial or reopen). The
    /// controller binds the exact window, the generated region attaches to it,
    /// and one target token for this window generation is registered. The saved
    /// layout is NOT changed here: an object exists before the native window
    /// does, so only the actual open result persists `*_open=1`.
    func onWindowPrepared(windowId: String, window: CjguiComposableUiWindow): Unit {
        let controller = match (controllers.get(windowId)) {
            case Some(value) => value
            case None => return
        }
        controller.bindWindow(window)
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let windowGeneration = host.windowGeneration(windowId)
        registerRegionTarget(windowId, controller.regionId, windowGeneration,
            controller.regionBindingGeneration(), controller.regionValue(), window)
        registerTaskRegionTarget(windowId, windowGeneration,
            controller.regionBindingGeneration(), controller.taskRegionBValue(), window)
        if (startupSeeded) { reopenedStartup.add(windowId, -1) }
    }

    /// Called once the windows opened at startup were seeded; every window the
    /// host prepares afterwards is a reopened one.
    func markStartupSeeded(): Unit { startupSeeded = true }

    /// A window reopened while the application runs goes through the same steps
    /// as the windows opened at startup in main: once its first scene is
    /// accepted its saved view position is restored, two turns later its task
    /// structures are seeded and its UI document startup begins. Without this
    /// the reopened window keeps an empty generated region ("结构 v0") and shows
    /// none of the selected object's details. The keyboard focus is not moved.
    func startReopenedWindows(): Unit {
        if (reopenedStartup.isEmpty()) { return }
        let host = match (hostValue) {
            case Some(value) => value
            case None => return
        }
        let finished = ArrayList<String>()
        let updates = ArrayList<(String, Int64)>()
        for (windowId in reopenedStartup.keys()) {
            let window = match (host.window(windowId)) {
                case Some(value) => value
                case None =>
                    finished.add(windowId)
                    continue
            }
            let controller = match (controllerFor(windowId)) {
                case Some(value) => value
                case None =>
                    finished.add(windowId)
                    continue
            }
            if (window.windowProgress().acceptedSceneVersion < 1) { continue }
            let turns = reopenedStartup.get(windowId) ?? -1
            if (turns < 0) {
                controller.tryRestorePosition()
                println("CJGUI_WORKSPACE_WINDOW id=${windowId} generation=${host.windowGeneration(windowId)} " +
                    "active=${controller.activeLabel()} target=${host.windowTargetToken(windowId)}")
                updates.add((windowId, 2))
                continue
            }
            if (turns > 0) {
                updates.add((windowId, turns - 1))
                continue
            }
            controller.seedTaskStructures()
            println("CJGUI_UI_DOC_STARTUP window=${windowId} ${controller.beginUiDocumentStartup()}")
            println("CJGUI_WORKSPACE_REGION window=${windowId} region=${controller.regionId} " +
                "structure_version=${controller.regionValue().acceptedStructureVersion()}")
            let _ = window.requestRefresh()
            finished.add(windowId)
        }
        for ((windowId, turns) in updates) { reopenedStartup.add(windowId, turns) }
        for (windowId in finished) { let _ = reopenedStartup.remove(windowId) }
        getStdOut().flush()
    }

    /// A retired window stays retired in the logical layout only while the
    /// application keeps running; the exit sequence (last window or explicit
    /// exit) preserves the last valid layout instead of recording "all closed".
    func onWindowRetired(windowId: String): Unit {
        if (let Some(controller) <- controllers.get(windowId)) { controller.releaseOnRetire() }
        captureViewPosition(windowId)
        retireWindowTargets(windowId)
        views.retireWindow(windowId)
        let host = match (hostValue) {
            case Some(value) => value
            case None => saveSession(); return
        }
        if (!exitingValue && host.isOpen()) {
            if (windowId == WINDOW_MAIN) { layoutMainOpenValue = false } else { layoutSecondOpenValue = false }
        }
        saveSession()
        requestAllWindowsRefresh()
    }
}

/// One window controller. Both windows share the application-level document and
/// business owners; each window owns its own generated-region adapter, view
/// context and target generation.
/// The range-text owner of one window's active editor. It exposes the shared
/// document workspace through the framework's public single-writer seam, so the
/// window's native mirror, composition state and selection restore all read and
/// write the same owner. No second body copy is kept here.
class WorkspaceRangeTextOwner <: CjguiRangeTextSource & CjguiRangeTextEditSink {
    private let app: WorkspaceApplication
    private let windowId: String
    private let docLabel: String
    // Bounded recent owner bodies. An external change advances the owner while
    // the native mirror still names the previous version; mapping between those
    // two exact bodies lets an in-flight caret/edit continue instead of being
    // silently dropped. No body copy is authoritative: the workspace remains
    // the only owner.
    private let history: HashMap<Int64, Array<UInt8>> = HashMap<Int64, Array<UInt8>>()
    private let historyOrder: ArrayList<Int64> = ArrayList<Int64>()

    init(app: WorkspaceApplication, windowId: String, docLabel: String) {
        this.app = app
        this.windowId = windowId
        this.docLabel = docLabel
    }

    private func entrySnapshot(): ?CjguiTextDocumentSnapshot {
        let entry = match (app.documentEntry(docLabel)) {
            case Some(value) => value
            case None => return None
        }
        return app.snapshotFor(entry)
    }

    private func observe(version: Int64, bytes: Array<UInt8>): Unit {
        if (history.contains(version)) { return }
        history.add(version, bytes)
        historyOrder.add(version)
        while (historyOrder.size > 8) {
            let oldest = historyOrder[0]
            historyOrder.remove(at: 0)
            history.remove(oldest)
        }
    }

    private func bytesFor(version: Int64): ?Array<UInt8> {
        return history.get(version)
    }

    private static func commonPrefix(oldBytes: Array<UInt8>, newBytes: Array<UInt8>): Int64 {
        let limit = if (oldBytes.size < newBytes.size) { Int64(oldBytes.size) } else { Int64(newBytes.size) }
        var index: Int64 = 0
        while (index < limit && oldBytes[index] == newBytes[index]) { index += 1 }
        return index
    }

    private static func commonSuffix(oldBytes: Array<UInt8>, newBytes: Array<UInt8>, prefix: Int64): Int64 {
        var count: Int64 = 0
        let oldLimit = Int64(oldBytes.size) - prefix
        let newLimit = Int64(newBytes.size) - prefix
        let limit = if (oldLimit < newLimit) { oldLimit } else { newLimit }
        while (count < limit && oldBytes[oldBytes.size - 1 - count] == newBytes[newBytes.size - 1 - count]) {
            count += 1
        }
        return count
    }

    /// Map one byte offset from an older exact body to the current body. Only
    /// the single contiguous prefix/suffix edit is relocated; an ambiguous body
    /// yields None (the caller reports an explicit conflict/invalidation).
    private static func mapOffset(oldBytes: Array<UInt8>, newBytes: Array<UInt8>,
        position: Int64): Int64 {
        let prefix = commonPrefix(oldBytes, newBytes)
        let suffix = commonSuffix(oldBytes, newBytes, prefix)
        let oldLength = Int64(oldBytes.size)
        let newLength = Int64(newBytes.size)
        let oldEditEnd = oldLength - suffix
        var mapped = position
        if (position > prefix && position < oldEditEnd) {
            mapped = newLength - suffix
        } else if (position >= oldEditEnd) {
            mapped = position + (newLength - oldLength)
        }
        if (mapped < 0) { mapped = 0 }
        if (mapped > newLength) { mapped = newLength }
        return cjguiAlignToUtf8Boundary(newBytes, mapped)
    }

    private func mapRange(fromVersion: Int64, startByte: Int64, endByte: Int64,
        currentVersion: Int64, currentBytes: Array<UInt8>): ?(Int64, Int64, Int64) {
        if (fromVersion == currentVersion) {
            if (startByte < 0 || endByte < startByte || endByte > Int64(currentBytes.size)) { return None }
            return Some((currentVersion, startByte, endByte))
        }
        let oldBytes = match (bytesFor(fromVersion)) {
            case Some(value) => value
            case None => return None
        }
        if (startByte < 0 || endByte < startByte || endByte > Int64(oldBytes.size)) { return None }
        var mappedStart = mapOffset(oldBytes, currentBytes, startByte)
        var mappedEnd = mapOffset(oldBytes, currentBytes, endByte)
        if (mappedEnd < mappedStart) { mappedEnd = mappedStart }
        return Some((currentVersion, mappedStart, mappedEnd))
    }

    public func rangeTextVersion(): Int64 {
        let snapshot = match (entrySnapshot()) {
            case Some(value) => value
            case None => return 0
        }
        observe(snapshot.version, snapshot.content.toArray())
        return snapshot.version
    }

    public func confirmRangeTextVersion(expectedVersion: Int64, action: () -> Bool): Bool {
        if (rangeTextVersion() != expectedVersion) { return false }
        return action()
    }

    public func rebaseRangeTextSelection(fromVersion: Int64, startByte: Int64,
        endByte: Int64): ?(Int64, Int64, Int64) {
        let snapshot = match (entrySnapshot()) {
            case Some(value) => value
            case None => return None
        }
        let currentBytes = snapshot.content.toArray()
        observe(snapshot.version, currentBytes)
        return mapRange(fromVersion, startByte, endByte, snapshot.version, currentBytes)
    }

    public func rangeTextByteLength(): Int64 {
        let snapshot = match (entrySnapshot()) {
            case Some(value) => value
            case None => return -1
        }
        observe(snapshot.version, snapshot.content.toArray())
        return Int64(snapshot.content.toArray().size)
    }

    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        let snapshot = match (entrySnapshot()) {
            case Some(value) => value
            case None => return CjguiRangeTextSlice(startByte, startByte, "", 0, -1, false, "document_closed")
        }
        let bytes = snapshot.content.toArray()
        observe(snapshot.version, bytes)
        let size = Int64(bytes.size)
        var requested = if (startByte < 0) { 0 } else { startByte }
        if (requested > size) { requested = size }
        let aligned = cjguiAlignToUtf8Boundary(bytes, requested)
        var limit = aligned + maxBytes
        if (limit > size) { limit = size }
        let end = cjguiValidUtf8End(bytes, aligned, limit)
        let content = if (end > aligned) {
            String.fromUtf8(bytes.slice(aligned, end - aligned))
        } else {
            ""
        }
        return CjguiRangeTextSlice(startByte, aligned, content, snapshot.version, size, true, "")
    }

    public func applyRangeTextEdit(baseVersion: Int64, startByte: Int64, endByte: Int64,
        inserted: String): CjguiRangeTextEditOutcome {
        // The native mirror can report a collapsed caret for an active drag
        // selection. If we observed the exact native range at this version and
        // the edit starts at its boundary, complete the replacement in one
        // owner transaction instead of inserting in front of the selection.
        if (let Some(range) <- app.takeSelectionForReplace(windowId, docLabel, startByte, endByte)) {
            return app.applyRangeTextEdit(windowId, docLabel, baseVersion, range[0], range[1], inserted)
        }
        let snapshot = match (entrySnapshot()) {
            case Some(value) => value
            case None => return CjguiRangeTextEditOutcome.rejected(0, "document_missing")
        }
        let currentBytes = snapshot.content.toArray()
        observe(snapshot.version, currentBytes)
        if (baseVersion != snapshot.version) {
            let mapped = match (mapRange(baseVersion, startByte, endByte, snapshot.version, currentBytes)) {
                case Some(value) => value
                case None => return CjguiRangeTextEditOutcome.conflict(snapshot.version, "range_rebase_unavailable")
            }
            return app.applyMappedRangeTextEdit(windowId, docLabel, snapshot.version,
                mapped[1], mapped[2], inserted, baseVersion)
        }
        return app.applyRangeTextEdit(windowId, docLabel, baseVersion, startByte, endByte, inserted)
    }
}

/// One window controller. Both windows share the application-level document and
/// business owners; each window owns its own generated-region adapter, view
/// context and target generation.
/// The range-text owner of one window's active editor. It exposes the shared
/// document workspace through the framework's public single-writer seam, so the
/// window's native mirror, composition state and selection restore all read and
/// write the same owner. No second body copy is kept here.
class WorkspaceWindowController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    private let app: WorkspaceApplication
    let windowId: String
    let regionId: String
    private let isMainWindow: Bool
    private var windowValue: ?CjguiComposableUiWindow = None
    // Last native text-scroll observation for this window's active editor. The
    // multiline view scrolls itself (a wheel over it is not a composable scroll
    // event), so the accepted viewport is sampled and a record is written only
    // when the window, document, binding, observed content version or offset
    // really changed — the same offset under a new binding or version is a real
    // new position and must not be skipped.
    private var lastEditorScroll: Int64 = -1
    private var lastEditorScrollVersion: Int64 = -1
    private var lastEditorScrollBinding: UInt64 = 0
    private var lastEditorScrollLabel: String = ""
    private var activeLabelValue: String
    private let form: CjguiGeneratedUiFormBinding
    private let region: CjguiGeneratedUiWindowRegion
    private let taskFormB: CjguiGeneratedUiFormBinding
    private let taskRegionB: CjguiGeneratedUiWindowRegion
    private let taskTabs: CjguiComposableUiTabsState = CjguiComposableUiTabsState("tasks")
    private let uiDocSession: CjguiGeneratedUiDocumentSession
    private let uiDocWorkspace: CjguiUiDocumentWorkspace
    private var uiDocPathText: String = ""
    private let taskSplit: CjguiComposableUiSplitState = CjguiComposableUiSplitState(240, 180, 220)
    private var taskQuery: String = ""
    private let scrollViewport = CjguiComposableUiScrollViewport()
    private var localRevision: Int64 = 1
    private var status: String = ""
    private var pendingDecision: String = ""
    private var focusCueLabel: String = ""
    private var pendingFocusNode: Int64 = -1
    private var activeDocumentIdValue: Int64 = -1
    private var pendingRestore = true
    private var exitRequested = false
    private var discardApproval: ?WorkspaceCloseApproval = None
    private var textOwner: ?WorkspaceRangeTextOwner = None
    private var ownsTextSession = false

    init(app: WorkspaceApplication, windowId: String, isMainWindow: Bool, initialLabel: String) {
        this.app = app
        this.windowId = windowId
        this.isMainWindow = isMainWindow
        this.activeLabelValue = initialLabel
        let regionName = if (isMainWindow) { "region-main" } else { "region-second" }
        this.regionId = regionName
        this.form = CjguiGeneratedUiFormBinding(app.domain, app.domain.ownerResourceId)
        this.region = CjguiGeneratedUiWindowRegion(form.capabilityCatalog(), form,
            "workspace-${windowId}-note")
        this.taskFormB = CjguiGeneratedUiFormBinding(app.taskObjectB, app.taskObjectB.ownerResourceId)
        this.taskRegionB = CjguiGeneratedUiWindowRegion(taskFormB.capabilityCatalog(), taskFormB,
            "workspace-${windowId}-task-b")
        let uiScope = CjguiComposableUiIdentityScope("workspace-ui-doc-${windowId}")
        this.uiDocSession = CjguiGeneratedUiDocumentSession(path: app.uiDocumentPath(),
            historyPolicy: CjguiUiDocumentHistoryPolicy())
        this.uiDocWorkspace = CjguiUiDocumentWorkspace(uiScope, "task-b", uiDocSession,
            taskRegionB, title: "对象 B 界面文档")
        this.uiDocPathText = app.uiDocumentPath()
        app.registerController(this)
    }

    public func bindWindow(window: CjguiComposableUiWindow): Unit {
        windowValue = Some(window)
        region.attachWindow(window)
        taskRegionB.attachWindow(window)
        pendingRestore = true
        let bound = bindActiveView()
        if (bound < 0) {
            status = "视图绑定失败：窗口 ${windowId} 文档 ${activeLabelValue}"
        }
        bindTextSurface()
        focusCueLabel = activeLabelValue
        pendingFocusNode = if (activeLabelValue == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
    }

    /// Focus is installed only when the exact editor node is accepted in the
    /// current scene; main installs it between pumps so a button activation
    /// cannot leave the native focus on the control that was just clicked.
    /// Record the REAL visible position of the active editor. The native
    /// multiline view owns its text scroll; `ownedMultilineViewport` reads the
    /// accepted viewport of the exact node, and the work session stores the
    /// offset with the window, the document and the document version.
    /// An unavailable read keeps the previous real state: it is never turned
    /// into a zero observation.
    func sampleEditorScroll(window: CjguiComposableUiWindow): Unit {
        let label = activeLabelValue
        let nodeId = if (label == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
        let viewport = match (window.ownedMultilineViewport(nodeId)) {
            case Some(value) => value
            case None => return
        }
        let offset = Int64(viewport.offset)
        if (label == lastEditorScrollLabel && viewport.bindingEpoch == lastEditorScrollBinding &&
            viewport.contentVersion == lastEditorScrollVersion && offset == lastEditorScroll) {
            return
        }
        if (let Some(entry) <- app.documentEntry(label)) {
            if (app.recordScroll(windowId, entry, offset)) {
                lastEditorScrollLabel = label
                lastEditorScrollBinding = viewport.bindingEpoch
                lastEditorScrollVersion = viewport.contentVersion
                lastEditorScroll = offset
            }
        }
    }

    func pendingFocusNodeId(): Int64 { return pendingFocusNode }

    func clearPendingFocus(): Unit { pendingFocusNode = -1 }

    func regionValue(): CjguiGeneratedUiWindowRegion { return region }

    func taskRegionBValue(): CjguiGeneratedUiWindowRegion { return taskRegionB }

    func regionBindingGeneration(): Int64 { return app.viewBindingGeneration(windowId) }

    func activeLabel(): String { return activeLabelValue }

    func activeDocumentId(): Int64 { return activeDocumentIdValue }

    func activeEditorNodeId(): Int64 {
        if (activeLabelValue == DOC_LABEL_A) { return NODE_EDITOR_A }
        if (activeLabelValue == DOC_LABEL_B) { return NODE_EDITOR_B }
        return -1
    }

    private func bindActiveView(): Int64 {
        let documentId = app.bindViewToDocument(windowId, activeLabelValue)
        activeDocumentIdValue = documentId
        if (documentId < 0) {
            status = "窗口 ${windowId} 无法绑定文档 ${activeLabelValue}（文档未打开）"
        }
        return documentId
    }

    /// Bind the framework-owned range-text session to the active editor. One
    /// window owns exactly one active text surface; switching documents releases
    /// the previous session inside the window before binding the new one.
    private func bindTextSurface(): Unit {
        releaseTextSurface()
        if (activeLabelValue.size == 0) { return }
        let owner = WorkspaceRangeTextOwner(app, windowId, activeLabelValue)
        if (app.bindTextSession(windowId, this, owner)) {
            textOwner = Some(owner)
            ownsTextSession = true
        }
    }

    private func releaseTextSurface(): Unit {
        if (let Some(window) <- windowValue) { window.releaseTextSession() }
        ownsTextSession = false
        textOwner = None
    }

    func releaseOnRetire(): Unit {
        releaseTextSurface()
    }

    /// Show a deferred outcome (for example a queued reopen that failed) in the
    /// status line of the window where the user asked for it.
    func setStatusText(text: String): Unit { status = text }

    private func switchTo(label: String): Bool {
        if (label != DOC_LABEL_A && label != DOC_LABEL_B) { return false }
        let entry = match (app.documentEntry(label)) {
            case Some(value) => value
            case None =>
                status = "没有配置文档 ${label}"
                localRevision += 1
                return false
        }
        if (!entry.opened) {
            if (!app.openConfiguredDocument(label)) {
                status = "打开文档 ${label} 失败"
                localRevision += 1
                return false
            }
        }
        let previous = activeLabelValue
        app.storeViewSelection(windowId)
        activeLabelValue = label
        if (bindActiveView() < 0) {
            activeLabelValue = previous
            let _ = bindActiveView()
            localRevision += 1
            return false
        }
        bindTextSurface()
        app.restoreSwitchSelection(windowId, label)
        app.focusView(windowId)
        app.reregisterRegionTarget(windowId)
        focusCueLabel = label
        pendingFocusNode = if (label == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
        if (let Some(window) <- windowValue) {
            let _ = window.requestRefresh()
        }
        status = "窗口 ${windowId} 视图绑定到文档 ${label}（#${activeDocumentIdValue}）"
        localRevision += 1
        app.saveSession()
        return true
    }

    public func uiSceneVersion(): Int64 {
        var docVersions: Int64 = 0
        for (entry in app.documentsForVersion()) {
            if (entry.opened) {
                if (let Some(snapshot) <- app.snapshotFor(entry)) {
                    docVersions = docVersions * 31 + snapshot.version
                }
            }
        }
        let current = app.domain.notificationSnapshot()
        let second = app.taskObjectB.notificationSnapshot()
        return localRevision + docVersions * 1000003 + current.version * 7919 +
            second.version * 104729 + region.revision() * 1299709 + taskRegionB.revision() * 15485863
    }

    private func uiDocReason(outcome: ?CjguiUiDocumentSessionResult): String {
        return match (outcome) {
            case Some(value) => value.reason
            case None => "ui_document_command_unhandled"
        }
    }

    private func taskStructurePayload(objectKey: String, title: String): String {
        let children = ArrayList<CjguiGeneratedUiNodeSpec>()
        let titleProps = HashMap<String, String>()
        titleProps.add("text", title)
        titleProps.add("textColor", "#E8F0FFFF")
        children.add(CjguiGeneratedUiNodeSpec("task-${objectKey}-title", "label", properties: titleProps))
        for ((fieldId, kind) in [("deliveryChannel", "textInput"), ("triggerThreshold", "integerInput"),
            ("isEnabled", "booleanInput"), ("deliveryNote", "textInput")]) {
            let fieldProps = HashMap<String, String>()
            fieldProps.add("textColor", "#DCE6F2FF")
            children.add(CjguiGeneratedUiNodeSpec("task-${objectKey}-${fieldId}", kind,
                properties: fieldProps, fieldId: fieldId))
        }
        let applyProps = HashMap<String, String>()
        applyProps.add("textColor", "#E8F0FFFF")
        applyProps.add("background", "#1E3350FF")
        children.add(CjguiGeneratedUiNodeSpec("task-${objectKey}-apply", "action",
            properties: applyProps, actionName: "APPLY_DRAFT"))
        let cancelProps = HashMap<String, String>()
        cancelProps.add("textColor", "#E8F0FFFF")
        cancelProps.add("background", "#1E3350FF")
        children.add(CjguiGeneratedUiNodeSpec("task-${objectKey}-cancel", "action",
            properties: cancelProps, actionName: "CANCEL_DRAFT"))

        let root = CjguiGeneratedUiNodeSpec("task-${objectKey}-root", "vertical", children: children)
        return CjguiGeneratedUiEncoding.encodeCandidate(Some(root), 1)
    }

    public func seedTaskStructures(): Unit {
        if (region.acceptedStructureVersion() == 0) {
            let result = region.submitStructure(taskStructurePayload("A", "对象 A · 普通工作台详情"), 0)
            println("CJGUI_TASK_SEED region=A accepted=${result.accepted} reason=${result.reason}")
        }
        if (taskRegionB.acceptedStructureVersion() == 0) {
            let result = taskRegionB.submitStructure(taskStructurePayload("B", "对象 B · 普通工作台详情"), 0)
            println("CJGUI_TASK_SEED region=B accepted=${result.accepted} reason=${result.reason}")
        }
        if (let Some(window) <- windowValue) { let _ = window.requestRefresh() }
    }

    private func taskRowTitle(key: String): String {
        let domain = if (key == "A") { app.domain } else { app.taskObjectB }
        return "对象 ${key} · ${domain.notificationSnapshot().channel} · v${domain.notificationSnapshot().version}"
    }

    private func taskMatches(key: String): Bool {
        if (taskQuery.size == 0) { return true }
        let q = taskQuery.toAsciiLower()
        return taskRowTitle(key).toAsciiLower().contains(q) || key.toAsciiLower().contains(q)
    }

    private func buildTaskPage(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let page = cjguiComposableVertical(NODE_TASK_PAGE, "workspace-task-page",
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 6))
        let list = cjguiComposableVertical(NODE_TASK_LIST, "workspace-task-list",
            CjguiComposableUiStyle(fixedWidth: 230, growY: 1, gap: 6, padding: 6,
                background: theme.card.background, border: theme.card.border, borderWidth: 1))
        list.add(cjguiComposableText(1000, "workspace-task-list-title", "普通工作台对象",
            CjguiComposableUiStyle(fixedHeight: 22, fontSize: 14.0, fontWeight: 600,
                textColor: theme.heading.textColor)))
        list.add(cjguiComposableImage(NODE_TASK_BEACON, "workspace-task-beacon", "workspace-beacon.png",
            CjguiComposableUiStyle(fixedWidth: 48, fixedHeight: 48),
            imageResourceId: "workspace-beacon", imageResourceVersion: 1))
        list.add(cjguiComposableTextInput(NODE_TASK_SEARCH, "workspace-task-search", "搜索对象", taskQuery, -1,
            CjguiComposableUiStyle(fixedHeight: 30, padding: 4, background: theme.input.background,
                textColor: theme.input.textColor, border: theme.input.border, borderWidth: 1),
            fieldId: "task-search", operationActionName: "EDIT_TEXT"))
        let rowStyle = CjguiComposableUiStyle(fixedHeight: 34, padding: 4, fontSize: 12.0,
            background: theme.secondaryAction.background, textColor: theme.secondaryAction.textColor,
            pointerInteractive: true)
        if (taskMatches("A")) {
            list.add(cjguiComposableButton(NODE_TASK_LIST_A, "workspace-task-row-a", taskRowTitle("A"),
                "TASK_SELECT_A", 0, rowStyle))
        }
        if (taskMatches("B")) {
            list.add(cjguiComposableButton(NODE_TASK_LIST_B, "workspace-task-row-b", taskRowTitle("B"),
                "TASK_SELECT_B", 0, rowStyle))
        }
        if (!taskMatches("A") && !taskMatches("B")) {
            list.add(cjguiComposableText(NODE_TASK_EMPTY, "workspace-task-empty", "没有匹配的对象",
                CjguiComposableUiStyle(fixedHeight: 28, fontSize: 12.0, textColor: theme.body.textColor)))
        }
        let detail = cjguiComposableVertical(NODE_TASK_DETAIL, "workspace-task-detail",
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 4, padding: 6,
                background: theme.card.background, border: theme.card.border, borderWidth: 1))
        let selected = app.selectedTaskKey()
        detail.add(cjguiComposableText(111, "workspace-task-detail-title",
            "当前选择 对象 ${selected} · 公开区域 target 见下方运行区",
            CjguiComposableUiStyle(fixedHeight: 22, fontSize: 12.0, fontWeight: 600,
                textColor: theme.heading.textColor)))
        let selectedRegion = if (selected == "A") { region } else { taskRegionB }
        detail.add(selectedRegion.buildNode())
        let splitScope = CjguiComposableUiIdentityScope("workspace-task-split-${windowId}")
        let split = cjguiComposableScopedSplitView(splitScope, "workspace-task-split", list, detail,
            CjguiComposableUiSplitAxis.HORIZONTAL, 240, 180, 220,
            CjguiComposableUiStyle(growX: 1, growY: 1), splitState: Some(taskSplit),
            containerNodeId: NODE_TASK_SPLIT)
        page.add(split)
        page.add(uiDocWorkspace.build(
            CjguiComposableUiStyle(background: theme.card.background, border: theme.card.border,
                borderWidth: 1, cornerRadius: 8),
            CjguiComposableUiStyle(fixedHeight: 20, fontSize: 13.0, fontWeight: 600,
                textColor: theme.heading.textColor),
            CjguiComposableUiStyle(fontSize: 11.5, textColor: theme.body.textColor),
            CjguiComposableUiStyle(fixedWidth: 92, fixedHeight: 26, fontSize: 11.0,
                background: theme.secondaryAction.background, textColor: theme.secondaryAction.textColor,
                pointerInteractive: true)))
        page.add(uiDocWorkspace.buildPathRow(uiDocPathText,
            CjguiComposableUiStyle(fixedHeight: 30, fontSize: 10.5, growX: 1, padding: 4,
                background: theme.input.background, textColor: theme.input.textColor,
                border: theme.input.border, borderWidth: 1),
            CjguiComposableUiStyle(fixedWidth: 76, fixedHeight: 26, fontSize: 10.5,
                background: theme.secondaryAction.background, textColor: theme.secondaryAction.textColor,
                pointerInteractive: true)))
        return page
    }

    private func buildTaskTabs(theme: CjguiComposableUiTheme): CjguiComposableUiNode {
        let scope = CjguiComposableUiIdentityScope("workspace-task-tabs-${windowId}")
        let pages = ArrayList<CjguiComposableUiTabPage>()
        pages.add(CjguiComposableUiTabPage("tasks", "任务", buildTaskPage(theme)))
        let runtimePage = cjguiComposableVertical(120, "workspace-task-runtime-page",
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 4, padding: 6))
        runtimePage.add(cjguiComposableText(121, "workspace-task-runtime-note",
            "运行区保留在任务页详情中；切换本页不写业务 owner。",
            CjguiComposableUiStyle(fixedHeight: 28, fontSize: 12.0, textColor: theme.body.textColor)))
        pages.add(CjguiComposableUiTabPage("runtime", "运行区说明", runtimePage))
        let titleStyle = CjguiComposableUiStyle(fontSize: 14.0, fontWeight: 600,
            textColor: CjguiComposableUiColor(0.94, 0.97, 1.0, 1.0),
            background: CjguiComposableUiColor(0.08, 0.13, 0.21, 1.0))
        let titleInteraction = CjguiComposableUiInteractionStyle(
            hover: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.12, 0.22, 0.36, 1.0)),
                textColor: Some(CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0))),
            selected: CjguiComposableUiPaintStyle(background: Some(CjguiComposableUiColor(0.16, 0.34, 0.58, 1.0)),
                textColor: Some(CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0))))
        return cjguiComposableTabs(scope, "workspace-task-tabs", pages, taskTabs,
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 4, padding: 4,
                background: theme.page.background, border: theme.card.border, borderWidth: 1),
            titleStyle: titleStyle, titleInteraction: titleInteraction,
            containerNodeId: NODE_TASK_TABS)
    }

    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.beaconDark()
        let root = cjguiComposableVertical(1, "workspace-root",
            CjguiComposableUiStyle(padding: 14, gap: 8, growX: 1, background: theme.page.background))
        root.add(cjguiComposableText(NODE_TITLE, "workspace-title",
            if (isMainWindow) { "CJGUI Windows 多窗口工作区（主窗）" } else { "CJGUI Windows 多窗口工作区（次窗）" },
            CjguiComposableUiStyle(fixedHeight: 32, fontSize: 20.0, fontWeight: 700,
                textColor: theme.heading.textColor, textMaxLines: 1, textOverflow: "ellipsis")))
        root.add(cjguiComposableText(NODE_SUBTITLE, "workspace-subtitle",
            "两窗共享同一文档 owner 与同一生成业务 owner；公开客户端按窗口/区域目标定向读写。",
            CjguiComposableUiStyle(fixedHeight: 22, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 1, textOverflow: "ellipsis")))
        let entry = match (app.documentEntry(activeLabelValue)) {
            case Some(value) => value
            case None => WorkspaceDocumentEntry("?", "", "?")
        }
        let documentId = if (entry.opened) { entry.documentId } else { -1 }
        let persisted = app.persistedStateFor(entry)
        root.add(cjguiComposableText(NODE_VIEW_LABEL, "workspace-view-label",
            "窗口 ${windowId} · 活动文档 ${if (activeLabelValue.size > 0) { activeLabelValue } else { "-" }} · " +
            "文档 #${documentId} · ${persisted} · 视图代次 ${app.viewBindingGeneration(windowId)} · " +
            "结构 v${region.acceptedStructureVersion()}",
            CjguiComposableUiStyle(fixedHeight: 24, fontSize: 13.0, textColor: theme.body.textColor,
                textMaxLines: 1, textOverflow: "ellipsis")))
        let primary = CjguiComposableUiStyle(fixedHeight: 32, minWidth: 96, background: theme.primaryAction.background,
            textColor: theme.primaryAction.textColor, pointerInteractive: true)
        let secondary = CjguiComposableUiStyle(fixedHeight: 32, minWidth: 88, background: theme.secondaryAction.background,
            textColor: theme.secondaryAction.textColor, pointerInteractive: true)
        if (pendingDecision.size > 0) {
            let decisions = cjguiComposableHorizontal(31, "workspace-decisions", CjguiComposableUiStyle(gap: 8))
            decisions.add(cjguiComposableButton(NODE_BTN_SAVE_CLOSE, "workspace-save-close", "保存并关闭",
                "SAVE_CLOSE", 0, primary, interactionStyle: theme.primaryActionInteraction))
            decisions.add(cjguiComposableButton(NODE_BTN_DISCARD_CLOSE, "workspace-discard-close", "放弃更改",
                "DISCARD_CLOSE", 0, secondary, interactionStyle: theme.secondaryActionInteraction))
            decisions.add(cjguiComposableButton(NODE_BTN_CANCEL_CLOSE, "workspace-cancel-close", "取消",
                "CANCEL_CLOSE", 0, secondary, interactionStyle: theme.secondaryActionInteraction))
            root.add(decisions)
        }

        let actions = cjguiComposableWrap(NODE_ACTIONS, "workspace-actions", CjguiComposableUiStyle(gap: 8),
            rowGap: 8)
        actions.add(cjguiComposableButton(NODE_BTN_OPEN_A, "workspace-open-a", "打开A", "OPEN_A", 0, secondary,
            interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_OPEN_B, "workspace-open-b", "打开B", "OPEN_B", 0, secondary,
            interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_SWITCH_A, "workspace-switch-a", "切到A", "SWITCH_A", 0,
            secondary, interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_SWITCH_B, "workspace-switch-b", "切到B", "SWITCH_B", 0,
            secondary, interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_SAVE, "workspace-save", "保存", "SAVE", 0, primary,
            interactionStyle: theme.primaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_CLOSE_DOC, "workspace-close-doc", "关闭文档", "CLOSE_DOC",
            0, secondary, interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_CLOSE_WINDOW, "workspace-close-window", "关闭窗口",
            "CLOSE_WINDOW", 0, secondary, interactionStyle: theme.secondaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_BTN_EXIT, "workspace-exit", "退出工作区", "EXIT_WORKSPACE",
            0, secondary, interactionStyle: theme.secondaryActionInteraction))
        let reopenId = app.reopenableWindowId(windowId)
        if (reopenId.size > 0) {
            let reopenLabel = if (reopenId == WINDOW_MAIN) { "重开主窗" } else { "重开次窗" }
            actions.add(cjguiComposableButton(NODE_BTN_REOPEN, "workspace-reopen", reopenLabel, "REOPEN",
                0, secondary, interactionStyle: theme.secondaryActionInteraction))
        }
        root.add(actions)
        root.add(buildTaskTabs(theme))
        for (label in [DOC_LABEL_A, DOC_LABEL_B]) {
            let doc = match (app.documentEntry(label)) {
                case Some(value) => value
                case None => continue
            }
            let active = label == activeLabelValue
            let snapshot = match (app.snapshotFor(doc)) {
                case Some(value) => value
                case None => CjguiTextDocumentSnapshot(doc.documentId, doc.title, "", 0)
            }
            let captionId = if (label == DOC_LABEL_A) { NODE_EDITOR_CAPTION_A } else { NODE_EDITOR_CAPTION_B }
            root.add(cjguiComposableText(captionId, "workspace-caption-${label}",
                "文档 ${label} · ${doc.title} · v${snapshot.version}" +
                (if (active) { "（当前视图）" } else { "" }),
                CjguiComposableUiStyle(fixedHeight: 22, fontSize: 12.0,
                    textColor: if (active) { theme.heading.textColor } else { theme.body.textColor },
                    textMaxLines: 1, textOverflow: "ellipsis")))
            let editorId = if (label == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
            let content = if (doc.opened) { snapshot.content } else { "（文档 ${label} 未打开：点击 打开${label}）" }
            if (active) {
                let style = CjguiComposableUiStyle(fixedHeight: 420, padding: 8,
                    background: theme.input.background, border: theme.input.border,
                    textColor: theme.input.textColor, fontSize: 14.0, pointerInteractive: true)
                root.add(cjguiComposableMultilineTextInput(editorId, "workspace-editor-${label}",
                    "文档 ${label}", content, if (doc.opened) { doc.documentId } else { 0 }, style,
                    fieldId: "doc${label}", operationActionName: "REPLACE_RANGE",
                    displayValueRole: "owner"))
            } else {
                // The inactive document keeps a compact read preview only. A
                // full-height hidden native input would occupy an invisible
                // interactive region, so it is not built while another document
                // is the current view.
                let previewId = if (label == DOC_LABEL_A) { NODE_PREVIEW_A } else { NODE_PREVIEW_B }
                let previewText = previewOf(content)
                root.add(cjguiComposableText(previewId, "workspace-preview-${label}", previewText,
                    CjguiComposableUiStyle(fixedHeight: 40, padding: 8, background: theme.card.background,
                        border: theme.card.border, textColor: theme.body.textColor, fontSize: 12.0,
                        textMaxLines: 2, textOverflow: "ellipsis")))
            }
        }
        root.add(cjguiComposableText(NODE_STATUS, "workspace-status", statusText(),
            CjguiComposableUiStyle(fixedHeight: 40, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 2, textOverflow: "ellipsis")))
        let scroller = cjguiComposableScrollArea(NODE_SCROLL, "workspace-scroll", scrollViewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroller.add(root)
        let host = cjguiComposableLayerHost(NODE_SCROLL_HOST, "workspace-layer-host",
            CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(scroller)
        return host
    }

    private func previewOf(content: String): String {
        var result = ""
        var lines = 0
        for (line in content.split("\n")) {
            if (lines >= 2) { break }
            if (line.size == 0) { continue }
            if (result.size > 0) { result += " ⏎ " }
            result += line
            lines += 1
        }
        if (result.size > 120) {
            // 120 is a byte offset and can fall inside a multi-byte character;
            // cut at the last character boundary that is not after it.
            var end: Int64 = 0
            for (rune in result.runes()) {
                let next = end + rune.toString().size
                if (next > 120) { break }
                end = next
            }
            return result[0..end] + "…"
        }
        return result
    }

    private func statusText(): String {
        let current = app.domain.notificationSnapshot()
        let dirty = app.dirtyLabels()
        let base = if (status.size > 0) { status } else { app.statusText() }
        return "${base}｜dirty=[${String.join(dirty.toArray(), delimiter: ", ")}]｜" +
            "业务 v${current.version}｜结构 v${region.acceptedStructureVersion()}｜窗口 ${windowId}"
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        let generatedResult = region.handleEvent(event)
        if (generatedResult.didApply) {
            app.requestAllWindowsRefresh()
            return generatedResult
        }
        let taskResult = taskRegionB.handleEvent(event)
        if (taskResult.didApply) {
            app.requestAllWindowsRefresh()
            return taskResult
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            if (let Some(commandId) <- cjguiCommandToolbarCommandId(event.node.actionName)) {
                if (uiDocWorkspace.ownsCommand(commandId)) {
                    let isPath = commandId == uiDocWorkspace.pathCommandId() ||
                        commandId == uiDocWorkspace.pathCommandId(open: false)
                    let outcome = if (isPath) {
                        uiDocWorkspace.handlePathCommand(commandId, uiDocPathText)
                    } else {
                        uiDocWorkspace.handleCommand(commandId)
                    }
                    status = "界面文档 ${match (outcome) { case Some(value) => value.reason; case None => "unhandled" }}"
                    localRevision += 1
                    if (let Some(window) <- windowValue) { let _ = window.requestRefresh() }
                    return CjguiComposableUiDispatchResult(true)
                }
            }
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED &&
            event.node.semanticId == uiDocWorkspace.pathFieldSemanticId()) {
            uiDocPathText = event.text
            localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED && event.node.nodeId == NODE_TASK_SEARCH) {
            taskQuery = event.text
            localRevision += 1
            if (let Some(window) <- windowValue) { let _ = window.requestRefresh() }
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE &&
            (event.node.nodeId == NODE_TASK_LIST_A || event.node.nodeId == NODE_TASK_LIST_B)) {
            let key = if (event.node.nodeId == NODE_TASK_LIST_A) { "A" } else { "B" }
            if (app.selectedTaskKey() == key) {
                return CjguiComposableUiDispatchResult(true)
            }
            app.selectTask(key)
            status = "普通工作台选择对象 ${key}"
            localRevision += 1
            app.requestAllWindowsRefresh()
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_FOCUS) {
            let label = editorLabelForNode(event.node.nodeId)
            if (label.size > 0) {
                if (label == activeLabelValue) {
                    // Returning from a generated field may leave the native
                    // owned session on that field even though this controller
                    // still records the document surface. Rebind on every
                    // focus of the active editor so the first returning key
                    // lands in the document owner instead of a stale field.
                    bindTextSurface()
                    focusCueLabel = label
                    app.focusView(windowId)
                }
                return CjguiComposableUiDispatchResult(label == activeLabelValue)
            }
            // Generated form fields are plain accepted text controls, not the
            // window's owned multiline document session. Hand the native input
            // surface back before the first WM_CHAR so it can edit the focused
            // field; clicking the document editor later rebinds the session.
            if (ownsTextSession && event.node.nodeKind >= 5 && event.node.nodeKind <= 7 &&
                event.node.semanticId.startsWith("task-")) {
                releaseTextSurface()
                status = "焦点进入生成字段：已释放文档文本会话"
                localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_SCROLL) {
            let label = editorLabelForNode(event.node.nodeId)
            if (label.size > 0 && label == activeLabelValue) {
                if (let Some(entry) <- app.documentEntry(label)) {
                    let _ = app.recordScroll(windowId, entry, event.scrollAcceptedAfter)
                }
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED) {
            let label = editorLabelForNode(event.node.nodeId)
            if (label.size == 0) { return CjguiComposableUiDispatchResult(false) }
            if (ownsTextSession) {
                // The window-owned range session already committed this edit
                // through the single writer; a fabricate-duplicate event must
                // not write the owner twice.
                return CjguiComposableUiDispatchResult(false)
            }
            if (label != activeLabelValue) {
                status = "输入被拒绝：窗口 ${windowId} 当前视图绑定文档 ${activeLabelValue}"
                localRevision += 1
                return CjguiComposableUiDispatchResult(false)
            }
            let entry = match (app.documentEntry(label)) {
                case Some(value) => value
                case None => return CjguiComposableUiDispatchResult(false)
            }
            let applied = app.replaceDocumentText(windowId, entry, event.text,
                event.selectionStart, event.selectionEnd)
            status = if (applied) { "正文已更新：文档 ${label}" } else { app.statusText() }
            localRevision += 1
            app.saveSession()
            return CjguiComposableUiDispatchResult(applied)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED) {
            let label = editorLabelForNode(event.node.nodeId)
            if (label.size > 0 && label == activeLabelValue) {
                if (let Some(entry) <- app.documentEntry(label)) {
                    app.noteNativeSelection(windowId, label, event.selectionStart,
                        event.selectionEnd)
                    let _ = app.recordSelection(windowId, entry, event.selectionStart,
                        event.selectionEnd)
                }
                // Selection is per-view native state; do not rebuild the scene
                // for it, or the viewport/scroll position would reset on every
                // caret move.
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            return CjguiComposableUiDispatchResult(false)
        }
        let nodeId = event.node.nodeId
        if (nodeId == NODE_BTN_OPEN_A) { return CjguiComposableUiDispatchResult(switchTo(DOC_LABEL_A)) }
        if (nodeId == NODE_BTN_OPEN_B) { return CjguiComposableUiDispatchResult(switchTo(DOC_LABEL_B)) }
        if (nodeId == NODE_BTN_SWITCH_A) { return CjguiComposableUiDispatchResult(switchTo(DOC_LABEL_A)) }
        if (nodeId == NODE_BTN_SWITCH_B) { return CjguiComposableUiDispatchResult(switchTo(DOC_LABEL_B)) }
        if (nodeId == NODE_BTN_SAVE) {
            let saved = app.saveDocument(activeLabelValue)
            status = app.statusText()
            localRevision += 1
            return CjguiComposableUiDispatchResult(saved)
        }
        if (nodeId == NODE_BTN_CLOSE_DOC) {
            let closed = app.closeDocument(activeLabelValue)
            status = app.statusText()
            localRevision += 1
            return CjguiComposableUiDispatchResult(closed)
        }
        if (nodeId == NODE_BTN_CLOSE_WINDOW) {
            let window = match (windowValue) {
                case Some(value) => value
                case None => return CjguiComposableUiDispatchResult(false)
            }
            return CjguiComposableUiDispatchResult(window.requestCloseFromApplication())
        }
        if (nodeId == NODE_BTN_EXIT) {
            if (app.requestExit()) {
                status = "正在退出工作区：布局与会话已保存"
                localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            if (app.anyDirty()) {
                exitRequested = true
                pendingDecision = "exit"
                status = "退出前文档有未保存更改：保存并退出 / 放弃更改 / 取消"
                localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            status = app.statusText()
            localRevision += 1
            return CjguiComposableUiDispatchResult(false)
        }
        if (nodeId == NODE_BTN_REOPEN) {
            let targetId = app.reopenableWindowId(windowId)
            if (targetId.size == 0) { return CjguiComposableUiDispatchResult(false) }
            let generation = app.reopenWindow(targetId, windowId)
            if (generation > 0) {
                status = "已重开 ${targetId}：窗口代次 ${generation}"
            } else if (generation == 0) {
                status = "已请求重开 ${targetId}，等待窗口创建"
            } else {
                status = "重开失败"
            }
            localRevision += 1
            return CjguiComposableUiDispatchResult(generation >= 0)
        }
        if (nodeId == NODE_BTN_SAVE_CLOSE || nodeId == NODE_BTN_DISCARD_CLOSE ||
            nodeId == NODE_BTN_CANCEL_CLOSE) {
            return CjguiComposableUiDispatchResult(resolveWindowCloseDecision(nodeId))
        }
        return CjguiComposableUiDispatchResult(false)
    }

    private func editorLabelForNode(nodeId: Int64): String {
        if (nodeId == NODE_EDITOR_A) { return DOC_LABEL_A }
        if (nodeId == NODE_EDITOR_B) { return DOC_LABEL_B }
        return ""
    }

    /// Consume exactly one discard decision bound to the dirty labels/versions
    /// it was granted for. The decision is dropped if any of those documents
    /// changed again, so it can never bypass a later modification.
    private func approveDiscard(forExit: Bool): Bool {
        let labels = app.dirtyLabels()
        if (labels.size == 0) { return true }
        let versions = app.dirtyVersions(labels)
        let approval = WorkspaceCloseApproval(labels, versions, forExit)
        discardApproval = Some(approval)
        return true
    }

    private func approvalMatchesCurrentDirty(): Bool {
        let approval = match (discardApproval) {
            case Some(value) => value
            case None => return false
        }
        let labels = app.dirtyLabels()
        if (labels.size != approval.labels.size) { return false }
        for (index in 0..labels.size) {
            if (labels[index] != approval.labels[index]) { return false }
        }
        let versions = app.dirtyVersions(labels)
        for (index in 0..versions.size) {
            if (versions[index] != approval.versions[index]) { return false }
        }
        return true
    }

    private func resolveWindowCloseDecision(nodeId: Int64): Bool {
        if (nodeId == NODE_BTN_CANCEL_CLOSE) {
            pendingDecision = ""
            exitRequested = false
            discardApproval = None
            status = "取消关闭：窗口和共享文档继续可用"
            localRevision += 1
            return true
        }
        if (nodeId == NODE_BTN_SAVE_CLOSE) {
            if (!app.saveAllDirty()) {
                status = "保存失败，窗口保持打开：${app.statusText()}"
                pendingDecision = ""
                localRevision += 1
                return false
            }
            pendingDecision = ""
            localRevision += 1
            if (exitRequested) {
                exitRequested = false
                return app.requestExit()
            }
            if (let Some(window) <- windowValue) {
                return window.requestCloseFromApplication()
            }
            return false
        }
        // Discard: one explicit decision for exactly these dirty versions. No
        // document is marked clean and no byte is written; the process exits
        // after the normal close protocol.
        let _ = approveDiscard(exitRequested)
        pendingDecision = ""
        localRevision += 1
        if (exitRequested) {
            exitRequested = false
            return app.requestExitAfterDiscard()
        }
        if (let Some(window) <- windowValue) {
            return window.requestCloseFromApplication()
        }
        return false
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (app.isExiting()) {
            return CjguiComposableUiDispatchResult(true, shouldClose: true)
        }
        if (app.isLastOpenWindow(windowId) && app.anyDirty()) {
            if (approvalMatchesCurrentDirty()) {
                discardApproval = None
                return CjguiComposableUiDispatchResult(true, shouldClose: true)
            }
            if (pendingDecision.size == 0) {
                pendingDecision = "window"
                status = "窗口 ${windowId} 是最后窗口且文档有未保存更改：保存并关闭 / 放弃更改 / 取消"
                localRevision += 1
            }
            return CjguiComposableUiDispatchResult(true)
        }
        discardApproval = None
        pendingDecision = ""
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    func handleDocumentClosed(label: String): Unit {
        if (activeLabelValue == label) {
            releaseTextSurface()
            activeLabelValue = ""
            activeDocumentIdValue = -1
            pendingFocusNode = -1
            status = "文档 ${label} 已关闭：视图未绑定"
            localRevision += 1
        }
    }

    /// One-shot restore of the saved view position after the window accepted its
    /// first scene. Missing/invalid identity is a named fallback, never a silent
    /// stale range.
    func tryRestorePosition(): Unit {
        if (!pendingRestore) { return }
        pendingRestore = false
        app.restoreViewPosition(windowId, this)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        status = "输入未应用：控件已被刷新或移除"
        localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }

    /// External structure submissions are accepted by the region holder but
    /// need a real scene build to promote. Keep this bounded: only a newer
    /// candidate than the accepted version asks the window for one refresh.
    public func refreshPendingStructureCandidate(): Unit {
        let pending = region.candidateStructureVersion() > region.acceptedStructureVersion() ||
            taskRegionB.candidateStructureVersion() > taskRegionB.acceptedStructureVersion()
        if (pending) {
            if (let Some(window) <- windowValue) { let _ = window.requestRefresh() }
        }
    }

    public func beginUiDocumentStartup(): String {
        if (uiDocPathText.size == 0) { return "ui_document_no_path" }
        let result = uiDocWorkspace.beginStartup(uiDocPathText, policy: CJGUI_UI_DOCUMENT_POLICY_REPLACE)
        return "startup applied=${result.applied} reason=${result.reason} version=${result.version}"
    }

    public func settleUiDocument(): Bool {
        if (uiDocSession.stateFor(taskRegionB).mode != "submitted") { return false }
        let result = uiDocWorkspace.finish()
        status = "界面文档 ${result.applied} ${result.reason}"
        localRevision += 1
        return true
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        return ArrayList<CjguiComposableUiCommand>()
    }

    private func activeTaskRegion(): CjguiGeneratedUiWindowRegion {
        return if (app.selectedTaskKey() == "B") { taskRegionB } else { region }
    }

    public func beginSceneRefresh(): Bool {
        return activeTaskRegion().beginSceneRefresh()
    }
    public func prepareSceneRefresh(): Bool {
        return activeTaskRegion().prepareSceneRefresh()
    }
    public func commitSceneRefresh(): Unit {
        activeTaskRegion().commitSceneRefresh()
    }
    public func rollbackSceneRefresh(): Unit {
        activeTaskRegion().rollbackSceneRefresh()
    }
    public func disposeSceneRefreshResources(): Unit {
        activeTaskRegion().disposeSceneRefreshResources()
    }
}

main(args: Array<String>): Int64 {
    if (args.size != 0) { return 2 }
    let authorization = workspaceAuthorization()
    let app = WorkspaceApplication(authorization)
    if (!app.restoreDocumentsOnStartup()) {
        println("CJGUI_APP_READY open_failed=${app.statusText()}")
        println("CJGUI_APP_CLOSED")
        getStdOut().flush()
        return 1
    }
    let host = CjguiWindowsWorkspaceHost(maximumWindowCount: 4)
    app.attachHost(host)
    if (!host.addWindow(WINDOW_MAIN, "CJGUI 工作区主窗", 940u32, 760u32,
        { => WorkspaceWindowController(app, WINDOW_MAIN, true,
            app.startupActiveLabel(WINDOW_MAIN)) },
        initiallyOpen: app.shouldOpenWindowOnStartup(WINDOW_MAIN))) {
        return 3
    }
    if (!host.addWindow(WINDOW_SECOND, "CJGUI 工作区次窗", 760u32, 620u32,
        { => WorkspaceWindowController(app, WINDOW_SECOND, false,
            app.startupActiveLabel(WINDOW_SECOND)) },
        initiallyOpen: app.shouldOpenWindowOnStartup(WINDOW_SECOND))) {
        return 3
    }
    host.setPreparedCallback({ id, window => app.onWindowPrepared(id, window) })
    if (!host.prepare()) {
        println("CJGUI_WORKSPACE_FAIL prepare")
        getStdOut().flush()
        host.close()
        return 1
    }
    // Legacy single-window context reads stay pinned to the explicitly named
    // main window when it is part of the restored workspace. A restored session
    // without the main window opens the second window first; that endpoint has
    // no legacy window default, while every targeted window/region reads still
    // work. A stale/retired target never falls back to a live window.
    let connection = match (host.window(WINDOW_MAIN)) {
        case Some(mainWindow) =>
            CjguiSharedOperationExternalConnection(app.publicBridge, authorization, app.workspace, mainWindow)
        case None =>
            CjguiSharedOperationExternalConnection(app.publicBridge, authorization)
    }
    let rangeEnabled = connection.enableRangeReads(app.workspace)
    let targetedContextEnabled = connection.enableTargetedContextReads(app.workspace)
    let targetedGeneratedEnabled = connection.enableTargetedGeneratedUiProvider(app.targetProvider)
    // A targeted-only consumer does not need a business-free legacy placeholder
    // just to open the public connection. The additive legacy provider remains
    // the default; this switch is a thin consumer configuration for validating
    // the targeted-only public path (targetless GET_GENERATED_UI then reports
    // generated_ui_unavailable/ambiguous_target by contract).
    let targetedOnly = getVariable("CJGUI_WORKSPACE_TARGETED_ONLY") == Some("1")
    let legacyGeneratedEnabled = if (targetedOnly) { true } else {
        connection.enableGeneratedUiProvider(app.legacyGeneratedProvider())
    }
    let attached = host.attachExternalConnection(connection)
    println("CJGUI_WORKSPACE_CONNECTION range=${rangeEnabled} targeted_context=${targetedContextEnabled} " +
        "targeted_generated=${targetedGeneratedEnabled} legacy_generated=${legacyGeneratedEnabled} " +
        "targeted_only=${targetedOnly} attached=${attached}")
    getStdOut().flush()
    if (!rangeEnabled || !targetedContextEnabled || !targetedGeneratedEnabled ||
        (!targetedOnly && !legacyGeneratedEnabled) || !attached || !host.start()) {
        println("CJGUI_WORKSPACE_FAIL host_start reason=${host.startFailureReason()}")
        getStdOut().flush()
        host.close()
        return 1
    }
    println("CJGUI_APP_READY windows=${host.openWindowCount()} docs=${app.documentLabels().size} " +
        "session=${app.sessionStatusText()}")
    if (let Some(info) <- connection.connectionInfo()) {
        println("CJGUI_APP_DESCRIPTOR ${info.descriptorPath}")
        println("CJGUI_APP_PROTOCOL ${info.protocol}")
        if (let Some(descriptorFile) <- getVariable("CJGUI_DESCRIPTOR_FILE")) {
            try {
                File.writeTo(Path(descriptorFile), "${info.descriptorPath}\n".toArray())
            } catch (_) {
                println("CJGUI_DESCRIPTOR_FILE_FAILED")
            }
        }
    } else {
        println("CJGUI_APP_DESCRIPTOR unavailable")
    }
    getStdOut().flush()
    var accepted = false
    while (host.isOpen() && !accepted) {
        let _ = host.pumpOneTurn()
        accepted = host.allWindowsAccepted()
    }
    app.refreshViewVersions()
    app.saveSession()
    for (id in host.windowIds()) {
        if (let Some(window) <- host.window(id)) {
            if (!window.isOpen()) { continue }
            let controller = match (app.controllerFor(id)) {
                case Some(value) => value
                case None => continue
            }
            let nodeId = if (controller.activeLabel() == DOC_LABEL_A) { NODE_EDITOR_A } else { NODE_EDITOR_B }
            if (nodeId > 0) { let _ = window.focusAcceptedNodeById(nodeId) }
            // Install the restored accepted selection AFTER the final startup
            // focus is accepted. Issuing it before the focus scene advance makes
            // the source install observe a stale accepted scene (status 33) and
            // exhaust its bounded attempts without changing the keyboard session.
            controller.tryRestorePosition()
            println("CJGUI_WORKSPACE_WINDOW id=${id} generation=${host.windowGeneration(id)} " +
                "active=${controller.activeLabel()} target=${host.windowTargetToken(id)}")
        }
    }
    // Let the restored accepted selection settle on the common source first,
    // then seed the ordinary-workbench regions. Seeding before that would make
    // the restored selection request observe a fresh candidate scene.
    for (_ in 0..2) {
        let _ = host.pumpOneTurn()
    }
    for (id in host.windowIds()) {
        let controller = match (app.controllerFor(id)) {
            case Some(value) => value
            case None => continue
        }
        controller.seedTaskStructures()
        let uiStart = controller.beginUiDocumentStartup()
        println("CJGUI_UI_DOC_STARTUP window=${id} ${uiStart}")
        if (let Some(window) <- host.window(id)) { let _ = window.requestRefresh() }
    }
    for (id in host.windowIds()) {
        let controller = match (app.controllerFor(id)) {
            case Some(value) => value
            case None => continue
        }
        println("CJGUI_WORKSPACE_REGION window=${id} region=${controller.regionId} " +
            "structure_version=${controller.regionValue().acceptedStructureVersion()}")
    }
    getStdOut().flush()
    app.markStartupSeeded()
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
        app.consumeReopenOutcomes()
        app.startReopenedWindows()
        app.refreshViewVersions()
        for (id in host.windowIds()) {
            let window = match (host.window(id)) {
                case Some(value) => value
                case None => continue
            }
            if (!window.isOpen()) { continue }
            let controller = match (app.controllerFor(id)) {
                case Some(value) => value
                case None => continue
            }
            if (controller.settleUiDocument()) { let _ = window.requestRefresh() }
            controller.refreshPendingStructureCandidate()
            controller.sampleEditorScroll(window)
            let node = controller.pendingFocusNodeId()
            if (node > 0 && window.focusAcceptedNodeById(node)) {
                controller.clearPendingFocus()
            }
        }
        for (retired in host.takeRetiredWindowIds()) {
            app.onWindowRetired(retired)
            println("CJGUI_WORKSPACE_WINDOW_RETIRED ${retired}")
            getStdOut().flush()
        }
    }
    app.saveSession()
    println("CJGUI_APP_CLOSED windows=${host.windowCount()} session=${app.sessionStatusText()} " +
        "dirty=[${String.join(app.dirtyLabels().toArray(), delimiter: ",")}]")
    getStdOut().flush()
    host.close()
    return 0
}

private func validateSessionPayload(text: String): Bool {
    let lines = text.split("\n")
    if (lines.size < 4 || lines[lines.size - 1] != "END") { return false }
    if (lines[0] != "CJGUI_WORKSPACE_STATE 1" && lines[0] != "CJGUI_WORKSPACE_STATE 2") {
        return false
    }
    var windows = 0
    for (index in 1..lines.size - 1) {
        let line = lines[index]
        if (line.startsWith("WINDOW ")) { windows += 1 }
        else if (line.startsWith("DOC ") || line.startsWith("LAYOUT ") ||
            line.startsWith("VIEW ")) { () }
        else { return false }
    }
    return windows >= 1 && windows <= 4
}
