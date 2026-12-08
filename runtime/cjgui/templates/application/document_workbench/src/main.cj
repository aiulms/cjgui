// Single-window document workbench for the Linux development-preview SDK.
//
// The document body, version, undo/redo history and file binding all belong to
// the shared `CjguiTextDocumentWorkspace` from cjgui_shared_operation_core.
// This window is only a projection: the multiline editor commits one native
// text projection per user edit, the controller forwards it to the workspace
// owner (which resolves the cluster-safe UTF-8 delta), and every visible status
// value is read back from that owner. The public connection carries the same
// workspace, so an external client and the human edit one document, not two.
package cjgui_linux_document_workbench

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*
import std.time.*

// ---- node identities -------------------------------------------------------
private let NODE_TITLE: Int64 = 2
private let NODE_SUBTITLE: Int64 = 3
private let NODE_DOC_ROW: Int64 = 10
private let NODE_ACTION_ROW: Int64 = 11
private let NODE_DECISION_ROW: Int64 = 12
private let NODE_PATH: Int64 = 20
private let NODE_OPEN_PATH: Int64 = 21
private let NODE_OPEN_A: Int64 = 22
private let NODE_OPEN_B: Int64 = 23
private let NODE_SAVE: Int64 = 24
private let NODE_TOGGLE_READ: Int64 = 25
private let NODE_UNDO: Int64 = 26
private let NODE_REDO: Int64 = 27
private let NODE_CLOSE_DOC: Int64 = 28
private let NODE_CLOSE_WINDOW: Int64 = 29
private let NODE_BODY: Int64 = 30
private let NODE_STATUS: Int64 = 40
private let NODE_SCROLL: Int64 = 41
private let NODE_SCROLL_HOST: Int64 = 42
private let NODE_DECISION_SAVE: Int64 = 51
private let NODE_DECISION_DISCARD: Int64 = 52
private let NODE_DECISION_CANCEL: Int64 = 53

// Fixed chrome heights used to size the page fallback. The body always takes
// the remaining height; the page-level scroll area only engages when the
// window is shorter than this minimum content (so status/actions stay reachable
// without shrinking or hiding them).
private let LAYOUT_TITLE_H: Int64 = 34
private let LAYOUT_SUBTITLE_H: Int64 = 44
private let LAYOUT_PATH_ROW_H: Int64 = 36
private let LAYOUT_DOC_ROW_H: Int64 = 34
private let LAYOUT_ACTION_ROW_MIN_H: Int64 = 68
private let LAYOUT_STATUS_H: Int64 = 44
private let LAYOUT_DECISION_H: Int64 = 42
private let LAYOUT_BODY_MIN_H: Int64 = 120
private let LAYOUT_PADDING: Int64 = 32
private let LAYOUT_GAPS: Int64 = 48

private func workbenchMinContentHeight(decisionVisible: Bool): Int64 {
    let base = LAYOUT_TITLE_H + LAYOUT_SUBTITLE_H + LAYOUT_PATH_ROW_H + LAYOUT_DOC_ROW_H +
        LAYOUT_ACTION_ROW_MIN_H + LAYOUT_BODY_MIN_H + LAYOUT_STATUS_H + LAYOUT_PADDING + LAYOUT_GAPS
    if (decisionVisible) {
        return base + LAYOUT_DECISION_H
    }
    return base
}

private let WELCOME_DOCUMENT_ID: Int64 = 7200
private let WELCOME_DOCUMENT_TITLE: String = "工作台说明"

private func workbenchHex(bytes: Array<UInt8>): String {
    let digits = "0123456789abcdef".toArray()
    let output = ArrayList<UInt8>()
    for (byte in bytes) {
        let value = UInt64(byte)
        output.add(digits[Int64(value / 16u64)])
        output.add(digits[Int64(value % 16u64)])
    }
    return String.fromUtf8(output.toArray())
}

/// Number of UTF-16 code units in a UTF-8 string. The native plain editor
/// reports and restores selection in UTF-16 units; the shared owner accepts
/// that unit explicitly, so after a focus re-install the two are re-aligned.
private func workbenchUtf16Length(text: String): Int64 {
    let bytes = text.toArray()
    var units: Int64 = 0
    var index: Int64 = 0
    while (index < bytes.size) {
        let first = UInt64(bytes[index])
        if (first < 128u64) {
            index += 1
        } else if (first < 224u64) {
            index += 2
        } else if (first < 240u64) {
            index += 3
        } else {
            units += 1
            index += 4
        }
        units += 1
    }
    return units
}

private func workbenchBaseName(path: String): String {
    let normalized = if (path.contains("\\")) {
        path.split("\\")[path.split("\\").size - 1]
    } else {
        path
    }
    if (normalized.size > 0) { return normalized }
    return path
}

/// One application-authorized file path from `workbench.cfg`. The template
/// never accepts an arbitrary path from the public client: OPEN_DOCUMENT only
/// consumes this ordered list.
public class WorkbenchDocumentEntry {
    public let key: String
    public let title: String
    public let path: String

    public init(key: String, path: String) {
        this.key = key
        this.title = workbenchBaseName(path)
        this.path = path
    }
}

private func workbenchConfigPath(): String {
    if (let Some(value) <- getVariable("CJGUI_DOCUMENT_WORKBENCH")) {
        if (value.size > 0) { return value }
    }
    return "workbench.cfg"
}

/// `workbench.cfg` is UTF-8 with one `KEY|PATH` line per authorized file. A
/// The configured path cannot contain `|`, so the split is unambiguous. Missing or
/// malformed lines are skipped rather than inventing paths.
private func loadWorkbenchDocuments(): ArrayList<WorkbenchDocumentEntry> {
    let entries = ArrayList<WorkbenchDocumentEntry>()
    let configPath = workbenchConfigPath()
    if (!exists(configPath)) { return entries }
    var text = ""
    try {
        text = String.fromUtf8(File.readFrom(configPath))
    } catch (_) {
        return entries
    }
    for (rawLine in text.split("\n")) {
        let line = if (rawLine.contains("\r")) { rawLine.split("\r")[0] } else { rawLine }
        if (line.size == 0 || line.startsWith("#")) { continue }
        let parts = line.split("|")
        if (parts.size != 2) { continue }
        if (parts[0].size == 0 || parts[1].size == 0) { continue }
        entries.add(WorkbenchDocumentEntry(parts[0], parts[1]))
    }
    return entries
}

private func workbenchAuthorization(): CjguiSharedOperationExternalAuthorization {
    // Content reads/writes are granted per exact live document when it opens,
    // then revoked when it closes. The aggregate reads stay all-resource.
    let all = ArrayList<Int64>()
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    scopes.add(CjguiSharedOperationExternalActionScope("GET_CONTEXT", all, true))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_CHANGES", all, true))
    scopes.add(CjguiSharedOperationExternalActionScope("READ_RANGE", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("REPLACE_RANGE", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("OPEN_DOCUMENT", ArrayList<Int64>(), false))
    scopes.add(CjguiSharedOperationExternalActionScope("CLOSE_DOCUMENT", ArrayList<Int64>(), false))
    return CjguiSharedOperationExternalAuthorization(
        "Linux 文档工作台公开客户端",
        "linux-document-workbench-client-20261207",
        scopes
    )
}

class DocumentWorkbenchController <: CjguiComposableUiController & CjguiTextDocumentLifecycleDomain &
    CjguiComposableUiDataTransferProvider {
    let workspace: CjguiTextDocumentWorkspace
    private let externalDocuments: ArrayList<WorkbenchDocumentEntry>
    private let authorization: CjguiSharedOperationExternalAuthorization
    private let bindings: HashMap<Int64, CjguiTextDocumentFileBinding>
    private let documentByPath: HashMap<String, Int64>
    private var windowValue: Option<CjguiComposableUiWindow> = None
    private var activeDocumentId: Int64 = WELCOME_DOCUMENT_ID
    private var readOnlyView: Bool = false
    private var localRevision: Int64 = 1
    private var status: String = "欢迎；用顶部路径或 A/B 打开一份已授权文件。"
    private var pathInput: String = ""
    private var pendingDecision: String = ""
    private var pendingDocumentId: Int64 = -1
    private var externalDocumentCursor: Int64 = 0
    // 窄窗时整页可在同一滚动视口内到达；正文自己也有内部滚动。
    private let scrollViewport = CjguiComposableUiScrollViewport()
    private var actionsApplied: Int64 = 0
    private var externalReplacements: Int64 = 0
    // A document switch changes the body node's resource identity. The native
    // plain editor keeps the previous resource binding, so the window must
    // re-install focus on the accepted node once the new scene is accepted;
    // otherwise the first keystroke after an open/switch is dropped.
    private var bodyFocusPending: Bool = false
    // Optional measurement receipts (CJGUI_DOC_PERF_TRACE=1). They report the
    // controller-handler endpoint only; pixels and session lifetime are not
    // claimed by this number.
    private let perfTraceEnabled: Bool = getVariable("CJGUI_DOC_PERF_TRACE").isSome()

    public init(workspace: CjguiTextDocumentWorkspace, documents: ArrayList<WorkbenchDocumentEntry>) {
        this.workspace = workspace
        this.externalDocuments = documents
        this.authorization = workbenchAuthorization()
        this.bindings = HashMap<Int64, CjguiTextDocumentFileBinding>()
        this.documentByPath = HashMap<String, Int64>()
        // The initial in-memory document is visible to the public client too;
        // file documents are granted individually when they open.
        this.grantDocumentActions(WELCOME_DOCUMENT_ID)
    }

    /// The connection and the controller must share ONE authorization object:
    /// per-document grants are applied to it, and the transport reads them on
    /// every request.
    public func externalAuthorization(): CjguiSharedOperationExternalAuthorization {
        return this.authorization
    }

    public func bindWindow(window: CjguiComposableUiWindow): Unit {
        this.windowValue = Some(window)
    }

    // ---- owner readback helpers -------------------------------------------
    private func activeSnapshot(): ?CjguiTextDocumentSnapshot {
        if (activeDocumentId < 0) { return None }
        return this.workspace.documentSnapshot(activeDocumentId)
    }

    private func activeBinding(): ?CjguiTextDocumentFileBinding {
        // A window that selected a document opened elsewhere has no local
        // binding entry; the workspace's binding is the one that owns the file.
        if (let Some(binding) <- this.bindings.get(activeDocumentId)) {
            return Some(binding)
        }
        return this.workspace.fileBindingForDocument(activeDocumentId)
    }

    private func activePersistedState(): String {
        let snapshot = match (activeSnapshot()) {
            case Some(value) => value
            case None => return "no_document"
        }
        let binding = match (activeBinding()) {
            case Some(value) => value
            case None => return "no_binding"
        }
        return binding.persistedState(snapshot, binding.currentPath())
    }

    private func snapshotPersistedState(documentId: Int64): String {
        let snapshot = match (this.workspace.documentSnapshot(documentId)) {
            case Some(value) => value
            case None => return "no_document"
        }
        // A shared document keeps the workspace's binding; the file state must
        // be read from that same binding so every window reports it identically.
        var bindingValue = this.bindings.get(documentId)
        if (bindingValue.isNone()) {
            bindingValue = this.workspace.fileBindingForDocument(documentId)
        }
        if (bindingValue.isNone()) {
            return "no_binding"
        }
        let binding = bindingValue.getOrThrow()
        let path = if (binding.currentPath().size > 0) {
            binding.currentPath()
        } else {
            this.workspace.filePathForDocument(documentId)
        }
        return binding.persistedState(snapshot, path)
    }

    private func selectionText(): String {
        let selection = this.workspace.selection()
        if (!selection.isAvailable) { return "无选区" }
        return "选区 UTF-8 ${selection.start}..${selection.end}（文档 v${selection.documentVersion}）"
    }

    private func fileStateText(state: String): String {
        return match (state) {
            case "clean" => "文件 clean"
            case "dirty" => "文件 dirty"
            case "unbound" => "文件未绑定"
            case "no_binding" => "无文件绑定"
            case "no_document" => "无文档"
            case "no_file_path" => "无保存路径"
            case _ => state
        }
    }

    private func receipt(kind: String): Unit {
        let context = this.workspace.contextSnapshot().version
        let selection = this.workspace.selection()
        let snapshot = match (activeSnapshot()) {
            case Some(value) => value
            case None => CjguiTextDocumentSnapshot(-1, "", "", 0)
        }
        getStdOut().writeln("CJGUI_DOC_WORKBENCH action=${kind} context_version=${context} " +
            "active=${this.activeDocumentId} doc_version=${snapshot.version} " +
            "doc_title=${workbenchHex(snapshot.title.toArray())} bytes=${snapshot.content.toArray().size} " +
            "content_hex=${workbenchHex(snapshot.content.toArray())} " +
            "persisted=${activePersistedState()} read_only=${if (this.readOnlyView) { 1 } else { 0 }} " +
            "selection=${selection.start}:${selection.end} selection_doc=${selection.documentVersion} " +
            "actions=${this.actionsApplied} external_replaces=${this.externalReplacements} " +
            "status_hex=${workbenchHex(this.status.toArray())}")
        getStdOut().flush()
        println("CJGUI_DOC_ACTION ${kind} context=${context} active=${this.activeDocumentId} " +
            "doc_version=${snapshot.version} persisted=${activePersistedState()} " +
            "selection=${selection.start}:${selection.end}")
        getStdOut().flush()
    }

    // ---- document lifecycle ------------------------------------------------
    private func openPath(title: String, path: String): Bool {
        if (path.size == 0) {
            status = "打开失败：路径为空"
            localRevision += 1
            return false
        }
        // Another window's controller may already have opened this exact path.
        // One file is one document: select it instead of creating a second
        // document with its own version and binding.
        for (summary in this.workspace.openDocumentSummaries()) {
            if (summary.title == title && this.workspace.documentLiveness(summary.documentId) == "open") {
                let selected = this.workspace.selectDocumentFromHuman(summary.documentId)
                if (selected.applied) {
                    this.activeDocumentId = summary.documentId
                    this.readOnlyView = false
                    this.pathInput = path
                    let _ = this.documentByPath.add(path, summary.documentId)
                    this.cueBodyFocus()
                    this.status = "已切换到已打开的文档 ${title}"
                    this.localRevision += 1
                    this.receipt("select_document")
                    return true
                }
            }
        }
        if (let Some(existingId) <- this.documentByPath.get(path)) {
            if (this.workspace.documentLiveness(existingId) == "open") {
                let selected = this.workspace.selectDocumentFromHuman(existingId)
                if (selected.applied) {
                    this.activeDocumentId = existingId
                    this.readOnlyView = false
                    this.pathInput = path
                    this.cueBodyFocus()
                    status = "已切换到文档 ${title}"
                    localRevision += 1
                    receipt("select_document")
                    return true
                }
                status = "切换失败：${selected.reason}"
                localRevision += 1
                return false
            }
            let _ = this.documentByPath.remove(path)
            let _ = this.bindings.remove(existingId)
        }
        let binding = CjguiTextDocumentFileBinding()
        var openApplied = false
        var openReason = ""
        var openResourceId: Int64 = -1
        try {
            let opened = this.workspace.openDocumentFromFileFromHuman(title, binding, path)
            openApplied = opened.applied
            openReason = opened.reason
            openResourceId = opened.resourceId
        } catch (_) {
            this.status = "打开失败：invalid_file_binding"
            this.localRevision += 1
            return false
        }
        if (!openApplied) {
            this.status = "打开失败：${openReason}"
            this.localRevision += 1
            receipt("open_rejected")
            return false
        }
        this.activeDocumentId = openResourceId
        this.readOnlyView = false
        this.pathInput = path
        this.cueBodyFocus()
        let _ = this.bindings.add(openResourceId, binding)
        let _ = this.documentByPath.add(path, openResourceId)
        this.status = "已打开 ${title}（文档 ${openResourceId}）"
        this.localRevision += 1
        this.grantDocumentActions(openResourceId)
        receipt("open_document")
        return true
    }

    private func grantDocumentActions(documentId: Int64): Unit {
        for (action in ["READ_RANGE", "REPLACE_RANGE", "CLOSE_DOCUMENT"]) {
            let _ = this.authorization.grantResource(action, documentId)
        }
    }

    private func revokeDocumentActions(documentId: Int64): Unit {
        for (action in ["READ_RANGE", "REPLACE_RANGE", "CLOSE_DOCUMENT"]) {
            let _ = this.authorization.revokeResource(action, documentId)
        }
    }

    private func bindConfigurationEntry(index: Int64): Bool {
        if (index < 0 || index >= Int64(this.externalDocuments.size)) {
            this.status = "没有配置第 ${index + 1} 份文档（workbench.cfg）"
            this.localRevision += 1
            return false
        }
        let entry = this.externalDocuments[index]
        return this.openPath(entry.title, entry.path)
    }

    private func closeDocumentNow(documentId: Int64): Bool {
        let closed = this.workspace.closeDocumentFromHuman(documentId)
        if (!closed.applied) {
            this.status = "关闭文档失败：${closed.reason}"
            this.localRevision += 1
            return false
        }
        if (let Some(binding) <- this.bindings.get(documentId)) {
            let _ = binding.releaseDocument(documentId)
            let _ = this.bindings.remove(documentId)
        }
        let path = this.pathForDocument(documentId)
        if (path.size > 0) { let _ = this.documentByPath.remove(path) }
        this.revokeDocumentActions(documentId)
        if (this.activeDocumentId == documentId) {
            this.activeDocumentId = this.firstOpenDocumentId()
            this.readOnlyView = false
            this.cueBodyFocus()
        }
        this.status = "已关闭文档 ${documentId}"
        this.localRevision += 1
        receipt("close_document")
        return true
    }

    private func pathForDocument(documentId: Int64): String {
        for ((path, id) in this.documentByPath) {
            if (id == documentId) { return path }
        }
        return ""
    }

    private func firstOpenDocumentId(): Int64 {
        for (summary in this.workspace.openDocumentSummaries()) {
            return summary.documentId
        }
        return -1
    }

    private func saveDocument(documentId: Int64): Bool {
        let snapshotValue = this.workspace.documentSnapshot(documentId)
        if (snapshotValue.isNone()) {
            this.status = "保存失败：no_document"
            this.localRevision += 1
            return false
        }
        let snapshot = snapshotValue.getOrThrow()
        // A document opened by another window keeps the workspace's binding;
        // saving from this window must use that same binding, not a copy.
        var bindingValue = this.bindings.get(documentId)
        if (bindingValue.isNone()) {
            bindingValue = this.workspace.fileBindingForDocument(documentId)
        }
        if (bindingValue.isNone()) {
            this.status = "保存失败：文档没有文件绑定（只能放弃或取消）"
            this.localRevision += 1
            return false
        }
        let binding = bindingValue.getOrThrow()
        let path = if (binding.currentPath().size > 0) {
            binding.currentPath()
        } else {
            this.workspace.filePathForDocument(documentId)
        }
        if (path.size == 0) {
            this.status = "保存失败：没有保存路径（只能放弃或取消）"
            this.localRevision += 1
            return false
        }
        let saved = binding.saveFromHuman(snapshot, path)
        if (saved.applied) {
            // Tell the shared workspace so every window refreshes its file state.
            let _ = this.workspace.recordDocumentSavedFromHuman(documentId)
            this.status = "已保存 ${saved.path}"
            this.localRevision += 1
            receipt("save_document")
            return true
        }
        this.status = "保存失败：${saved.reason}"
        this.localRevision += 1
        receipt("save_failed")
        return false
    }

    private func saveActive(): Bool {
        return this.saveDocument(this.activeDocumentId)
    }

    private func saveAllDirtyDocuments(): Bool {
        for (summary in this.workspace.openDocumentSummaries()) {
            let state = this.snapshotPersistedState(summary.documentId)
            if (state == "dirty") {
                if (!this.saveDocument(summary.documentId)) { return false }
            }
        }
        // A dirty in-memory document has no save target; the prompt then only
        // offers discard/cancel instead of pretending a save happened.
        for (summary in this.workspace.openDocumentSummaries()) {
            if (!this.bindings.contains(summary.documentId) &&
                this.workspace.fileBindingForDocument(summary.documentId).isNone()) {
                let snapshot = match (this.workspace.documentSnapshot(summary.documentId)) {
                    case Some(value) => value
                    case None => CjguiTextDocumentSnapshot(-1, "", "", 0)
                }
                if (snapshot.version > 0) {
                    this.status = "存在未绑定文件的已修改文档，无法全部保存（只能放弃或取消）"
                    this.localRevision += 1
                    return false
                }
            }
        }
        return true
    }

    private func dirtyDocumentsExist(): Bool {
        for (summary in this.workspace.openDocumentSummaries()) {
            if (this.snapshotPersistedState(summary.documentId) == "dirty") { return true }
            if (!this.bindings.contains(summary.documentId)) {
                let snapshot = match (this.workspace.documentSnapshot(summary.documentId)) {
                    case Some(value) => value
                    case None => CjguiTextDocumentSnapshot(-1, "", "", 0)
                }
                if (snapshot.version > 0) { return true }
            }
        }
        return false
    }

    private func performPendingClose(saveFirst: Bool): CjguiComposableUiDispatchResult {
        if (this.pendingDecision.size == 0) { return CjguiComposableUiDispatchResult(false) }
        let kind = this.pendingDecision
        let documentId = this.pendingDocumentId
        if (saveFirst) {
            let saved = if (kind == "window") {
                this.saveAllDirtyDocuments()
            } else {
                this.saveDocument(documentId)
            }
            if (!saved) { return CjguiComposableUiDispatchResult(true) }
        }
        this.pendingDecision = ""
        this.pendingDocumentId = -1
        if (kind == "window") {
            this.status = "关闭窗口"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true, shouldClose: true)
        }
        if (kind == "document") {
            let closed = this.closeDocumentNow(documentId)
            return CjguiComposableUiDispatchResult(closed)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    private func requestCloseFlow(kind: String, documentId: Int64): CjguiComposableUiDispatchResult {
        if (this.pendingDecision.size > 0) { return CjguiComposableUiDispatchResult(false) }
        if (!this.dirtyDocumentsExist()) {
            if (kind == "window") {
                this.status = "关闭窗口"
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(true, shouldClose: true)
            }
            let closed = this.closeDocumentNow(documentId)
            return CjguiComposableUiDispatchResult(closed)
        }
        this.pendingDecision = kind
        this.pendingDocumentId = documentId
        this.status = "有未保存更改：选择保存并关闭、放弃更改或取消"
        this.localRevision += 1
        return CjguiComposableUiDispatchResult(true)
    }

    // ---- public lifecycle domain --------------------------------------------
    public func openAuthorizedDocumentFromExternal(): CjguiSharedOperationActionResult {
        let before = this.workspace.contextSnapshot().version
        if (this.externalDocuments.size == 0) {
            return CjguiSharedOperationActionResult(false, false, before, before, "no_authorized_document")
        }
        let index = this.externalDocumentCursor % Int64(this.externalDocuments.size)
        this.externalDocumentCursor += 1
        let entry = this.externalDocuments[index]
        let opened = this.openPath(entry.title, entry.path)
        let after = this.workspace.contextSnapshot().version
        return CjguiSharedOperationActionResult(opened, false, before, after,
            if (opened) { "document_opened" } else { "document_open_rejected" })
    }

    public func closeDocumentFromExternal(documentId: Int64, expectedVersion: Int64,
        decision: String): CjguiSharedOperationActionResult {
        let before = this.workspace.contextSnapshot().version
        let snapshot = match (this.workspace.documentSnapshot(documentId)) {
            case Some(value) => value
            case None => return CjguiSharedOperationActionResult(false, false, before, before, "unknown_document")
        }
        if (expectedVersion != 0 && expectedVersion != snapshot.version) {
            return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
        }
        if (this.workspace.documentLiveness(documentId) != "open") {
            return CjguiSharedOperationActionResult(false, false, before, before, "document_closed")
        }
        let dirty = this.snapshotPersistedState(documentId) == "dirty" ||
            (!this.bindings.contains(documentId) && snapshot.version > 0)
        if (dirty && decision.size == 0) {
            return CjguiSharedOperationActionResult(false, false, before, before, "unsaved_decision_required")
        }
        if (decision == "cancel") {
            return CjguiSharedOperationActionResult(false, false, before, before, "cancelled")
        }
        if (decision == "save" && dirty) {
            if (!this.saveDocument(documentId)) {
                return CjguiSharedOperationActionResult(false, false, before, before, "save_failed")
            }
        }
        if (dirty && decision != "discard" && decision != "save") {
            return CjguiSharedOperationActionResult(false, false, before, before, "invalid_decision")
        }
        let closed = this.closeDocumentNow(documentId)
        let after = this.workspace.contextSnapshot().version
        return CjguiSharedOperationActionResult(closed, false, before, after,
            if (closed) { "document_closed" } else { "document_close_rejected" })
    }

    // ---- scene --------------------------------------------------------------
    public func uiSceneVersion(): Int64 {
        // File state (dirty/clean, path) changes on save without a content
        // version change; include its revision so the other window refreshes
        // its status line too.
        return (this.workspace.contextSnapshot().version * 1000003 +
                this.workspace.fileStateRevision() * 101 + this.localRevision)
    }

    /// True while a document switch still needs the body focus re-installed on
    /// the accepted scene (see `cueBodyFocus`).
    public func bodyFocusRequested(): Bool {
        return this.bodyFocusPending
    }

    public func clearBodyFocusRequest(): Unit {
        this.bodyFocusPending = false
    }

    private func cueBodyFocus(): Unit {
        this.bodyFocusPending = true
    }

    /// After the window re-installs focus on a switched document, the native
    /// caret is at the accepted text end while the shared owner still holds the
    /// previous selection. Re-align the owner's UTF-16 selection so the status
    /// projection and the next edit agree on the same caret.
    public func syncSelectionAfterFocus(): Unit {
        if (this.activeDocumentId < 0) { return }
        let snapshot = match (this.workspace.documentSnapshot(this.activeDocumentId)) {
            case Some(value) => value
            case None => return
        }
        let units = workbenchUtf16Length(snapshot.content)
        let selected = this.workspace.setSelectionFromNativeUtf16(this.activeDocumentId, units, units)
        this.localRevision += 1
        if (this.perfTraceEnabled) {
            println("CJGUI_DOC_FOCUS_SELECTION doc=${this.activeDocumentId} utf16=${units} " +
                "accepted=${selected.isAvailable}")
            getStdOut().flush()
        }
    }

    /// Accepted page viewport height from the last accepted scene (0 before the
    /// first accept). The next build uses this to decide whether the body gets
    /// the remaining height or the page keeps a scrollable minimum.
    public func acceptedViewportHeight(): Int64 {
        return this.scrollViewport.viewportExtent()
    }

    /// Accepted page scroll facts for diagnostics/evidence. These are the
    /// layout's accepted extents, not a second copy of the application state.
    public func acceptedScrollFacts(): String {
        return "offset=${this.scrollViewport.acceptedOffset()} " +
            "content=${this.scrollViewport.contentExtent()} viewport=${this.scrollViewport.viewportExtent()} " +
            "max=${this.scrollViewport.maximumOffset()}"
    }

    /// A document this window selected may be closed by its owner or by an
    /// authorized external client. The workspace already moved its selection;
    /// this projection must follow instead of showing a closed document.
    private func reconcileActiveDocument(): Unit {
        if (this.activeDocumentId < 0) { return }
        if (this.workspace.documentLiveness(this.activeDocumentId) == "open") { return }
        let closedId = this.activeDocumentId
        let selection = this.workspace.selection()
        if (selection.isAvailable) {
            this.activeDocumentId = selection.documentId
        } else {
            let summaries = this.workspace.openDocumentSummaries()
            this.activeDocumentId = if (summaries.size > 0) { summaries[0].documentId } else { -1 }
        }
        this.readOnlyView = false
        this.status = "文档 ${closedId} 已关闭；已切换到文档 ${this.activeDocumentId}"
        this.localRevision += 1
    }

    public func buildUi(): CjguiComposableUiNode {
        this.reconcileActiveDocument()
        let theme = CjguiComposableUiTheme.beaconDark()
        let snapshot = match (activeSnapshot()) {
            case Some(value) => value
            case None => CjguiTextDocumentSnapshot(-1, "（没有打开的文档）", "", 0)
        }
        let bodyEnabled = this.activeDocumentId >= 0
        let dirty = this.activePersistedState() == "dirty"
        let decisionVisible = this.pendingDecision.size > 0
        let minimumContent = workbenchMinContentHeight(decisionVisible)
        let acceptedViewport = this.scrollViewport.viewportExtent()
        let rootHeight = if (acceptedViewport > minimumContent) { acceptedViewport } else { minimumContent }
        let root = cjguiComposableVertical(1, "workbench-root",
            CjguiComposableUiStyle(padding: 16, gap: 8, growX: 1, fixedHeight: rootHeight,
                background: theme.page.background))
        root.add(cjguiComposableText(NODE_TITLE, "workbench-title", "Linux 单窗文档工作台",
            CjguiComposableUiStyle(fixedHeight: 34, fontSize: 22.0, fontWeight: 700,
                textColor: theme.heading.textColor)))
        root.add(cjguiComposableText(NODE_SUBTITLE, "workbench-subtitle",
            "正文、版本、撤销历史与文件绑定都属于同一个 CjguiTextDocumentWorkspace；窗口只是投影。",
            CjguiComposableUiStyle(fixedHeight: 44, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 2, textOverflow: "ellipsis")))
        let input = CjguiComposableUiStyle(fixedHeight: 34, background: theme.input.background,
            border: theme.input.border, textColor: theme.input.textColor, pointerInteractive: true)
        let secondary = CjguiComposableUiStyle(minWidth: 72, fixedHeight: 32, background: theme.card.background,
            border: theme.card.border, textColor: theme.body.textColor, pointerInteractive: true)
        let primary = CjguiComposableUiStyle(minWidth: 88, fixedHeight: 32,
            background: theme.primaryAction.background, textColor: theme.primaryAction.textColor,
            pointerInteractive: true)
        let pathRow = cjguiComposableHorizontal(9, "workbench-path-row", CjguiComposableUiStyle(fixedHeight: 36, gap: 8))
        pathRow.add(cjguiComposableTextInput(NODE_PATH, "workbench-path", "文件路径", this.pathInput, 0, input,
            fieldId: "path", operationActionName: "OPEN_PATH_TEXT", displayValueRole: "local",
            interactionStyle: theme.inputInteraction))
        pathRow.add(cjguiComposableButton(NODE_OPEN_PATH, "workbench-open-path", "打开路径", "OPEN_PATH", 0,
            primary, interactionStyle: theme.primaryActionInteraction))
        root.add(pathRow)
        let docRow = cjguiComposableHorizontal(NODE_DOC_ROW, "workbench-doc-row",
            CjguiComposableUiStyle(fixedHeight: 34, gap: 8))
        let hasA = this.externalDocuments.size > 0
        let hasB = this.externalDocuments.size > 1
        docRow.add(cjguiComposableButton(NODE_OPEN_A, "workbench-open-a", "A", "OPEN_A", 0, secondary,
            enabled: hasA, interactionStyle: theme.cardInteraction))
        docRow.add(cjguiComposableButton(NODE_OPEN_B, "workbench-open-b", "B", "OPEN_B", 0, secondary,
            enabled: hasB, interactionStyle: theme.cardInteraction))
        docRow.add(cjguiComposableText(13, "workbench-doc-list", this.documentListText(),
            CjguiComposableUiStyle(fixedHeight: 30, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 1, textOverflow: "ellipsis")))
        root.add(docRow)
        // Wrap keeps every action reachable when the window is narrower than one
        // full row; at normal width it stays a single 34-high row.
        let actionRow = cjguiComposableWrap(NODE_ACTION_ROW, "workbench-action-row",
            CjguiComposableUiStyle(gap: 8), rowGap: 8)
        actionRow.add(cjguiComposableButton(NODE_SAVE, "workbench-save", "保存", "SAVE", 0, primary,
            enabled: bodyEnabled, interactionStyle: theme.primaryActionInteraction))
        actionRow.add(cjguiComposableButton(NODE_TOGGLE_READ, "workbench-toggle-read",
            if (this.readOnlyView) { "回到编辑" } else { "阅读模式" }, "TOGGLE_READ", 0, secondary,
            enabled: bodyEnabled, interactionStyle: theme.cardInteraction))
        actionRow.add(cjguiComposableButton(NODE_UNDO, "workbench-undo", "撤销", "UNDO", 0, secondary,
            enabled: bodyEnabled, interactionStyle: theme.cardInteraction))
        actionRow.add(cjguiComposableButton(NODE_REDO, "workbench-redo", "重做", "REDO", 0, secondary,
            enabled: bodyEnabled, interactionStyle: theme.cardInteraction))
        actionRow.add(cjguiComposableButton(NODE_CLOSE_DOC, "workbench-close-doc", "关闭文档", "CLOSE_DOCUMENT", 0,
            secondary, enabled: bodyEnabled, interactionStyle: theme.cardInteraction))
        actionRow.add(cjguiComposableButton(NODE_CLOSE_WINDOW, "workbench-close-window", "关闭窗口", "CLOSE_WINDOW", 0,
            secondary, interactionStyle: theme.cardInteraction))
        root.add(actionRow)
        // The body stays an editable multiline input in both modes so pointer
        // selection, keyboard range selection and copy keep working. Read mode
        // is a business-level write refusal below, not a second document copy.
        // The body owns the remaining height. Long content scrolls inside the
        // multiline input; the page-level scroll area is only the fallback for
        // windows shorter than the fixed chrome + minimum body.
        // The accessible name is stable across edits: a version in the name made
        // every keystroke announce the whole path again. Version/dirty state is
        // the status text's job.
        let body = cjguiComposableMultilineTextInput(NODE_BODY, "workbench-body",
            "${workbenchBaseName(snapshot.title)} 正文", snapshot.content, this.activeDocumentId,
            CjguiComposableUiStyle(minHeight: LAYOUT_BODY_MIN_H, growY: 1, padding: 10,
                background: theme.input.background, border: theme.input.border, textColor: theme.input.textColor,
                fontSize: 15.0, pointerInteractive: true),
            enabled: bodyEnabled, fieldId: "documentContent", operationActionName: "REPLACE_RANGE",
            operationResourceId: this.activeDocumentId, displayValueRole: "document",
            interactionStyle: theme.inputInteraction)
        root.add(body)
        if (this.pendingDecision.size > 0) {
            let decisionRow = cjguiComposableHorizontal(NODE_DECISION_ROW, "workbench-decision-row",
                CjguiComposableUiStyle(fixedHeight: 34, gap: 8))
            decisionRow.add(cjguiComposableButton(NODE_DECISION_SAVE, "workbench-decision-save",
                "保存并关闭", "DECISION_SAVE", 0, primary, interactionStyle: theme.primaryActionInteraction))
            decisionRow.add(cjguiComposableButton(NODE_DECISION_DISCARD, "workbench-decision-discard",
                "放弃更改", "DECISION_DISCARD", 0, secondary, interactionStyle: theme.cardInteraction))
            decisionRow.add(cjguiComposableButton(NODE_DECISION_CANCEL, "workbench-decision-cancel",
                "取消", "DECISION_CANCEL", 0, secondary, interactionStyle: theme.cardInteraction))
            root.add(decisionRow)
        }
        let draftIndicator = if (dirty) { " · 未保存" } else { "" }
        let modeText = if (this.readOnlyView) { "阅读（不可写入）" } else { "编辑" }
        root.add(cjguiComposableText(NODE_STATUS, "workbench-status",
            "文档 ${snapshot.title} #${this.activeDocumentId} v${snapshot.version} · " +
            "上下文 v${this.workspace.contextSnapshot().version} · ${fileStateText(activePersistedState())}${draftIndicator} · " +
            "${modeText} · ${selectionText()} · ${this.status}",
            CjguiComposableUiStyle(fixedHeight: 44, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 2, textOverflow: "ellipsis")))
        let scroller = cjguiComposableScrollArea(NODE_SCROLL, "workbench-scroll", this.scrollViewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroller.add(root)
        // The viewport needs a definite parent extent for its overflow to be
        // measurable at narrow window sizes; the layer host supplies it.
        let host = cjguiComposableLayerHost(NODE_SCROLL_HOST, "workbench-scroll-host",
            CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(scroller)
        return host
    }

    private func documentListText(): String {
        let summaries = this.workspace.openDocumentSummaries()
        if (summaries.size == 0) { return "没有打开的文档" }
        var text = "打开："
        var first = true
        for (summary in summaries) {
            if (!first) { text += "；" }
            first = false
            text += "${summary.title}#${summary.documentId} v${summary.version}"
        }
        return text
    }

    // ---- events -------------------------------------------------------------
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        this.reconcileActiveDocument()
        if (!this.perfTraceEnabled) {
            return this.applyUiEventCore(event)
        }
        let started = MonoTime.now()
        let result = this.applyUiEventCore(event)
        let elapsedMicros = (MonoTime.now() - started).toNanoseconds() / 1000
        println("CJGUI_DOC_PERF event=${event.eventKind} node=${event.node.nodeId} " +
            "elapsed_us=${elapsedMicros} applied=${result.didApply}")
        getStdOut().flush()
        return result
    }

    private func applyUiEventCore(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED) {
            if (event.node.nodeId == NODE_PATH) {
                this.pathInput = event.text
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.nodeId == NODE_BODY && this.activeDocumentId >= 0) {
                if (this.readOnlyView) {
                    // The view may select and copy, but a read-only view never
                    // writes through to the shared owner. Re-projecting the
                    // owner content restores the visible text.
                    this.status = "阅读模式：正文未写入（切回编辑后可修改）"
                    this.localRevision += 1
                    this.receipt("read_only_write_refused")
                    return CjguiComposableUiDispatchResult(true)
                }
                let replaced = this.workspace.replaceProjectionTextFromHuman(this.activeDocumentId, event.text)
                let selected = this.workspace.setSelectionFromNativeUtf16(this.activeDocumentId,
                    event.selectionStart, event.selectionEnd)
                if (replaced.applied) {
                    this.status = "正文已更新：文档 v${replaced.versionAfter}" +
                        (if (selected.isAvailable) { "" } else { "（选区未接受：${selected.reason}）" })
                    this.actionsApplied += 1
                } else {
                    this.status = "正文未更新：${replaced.reason}"
                }
                this.localRevision += 1
                this.receipt("document_edited")
                return CjguiComposableUiDispatchResult(replaced.applied)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_SELECTION_CHANGED) {
            if (event.node.nodeId == NODE_BODY && this.activeDocumentId >= 0) {
                let selected = this.workspace.setSelectionFromNativeUtf16(this.activeDocumentId,
                    event.selectionStart, event.selectionEnd)
                if (selected.isAvailable) {
                    this.localRevision += 1
                    return CjguiComposableUiDispatchResult(true)
                }
                this.status = "选区未接受：${selected.reason}"
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(false)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.node.nodeId == NODE_OPEN_PATH) {
            return CjguiComposableUiDispatchResult(this.openPath(workbenchBaseName(this.pathInput), this.pathInput))
        }
        if (event.node.nodeId == NODE_OPEN_A) {
            return CjguiComposableUiDispatchResult(this.bindConfigurationEntry(0))
        }
        if (event.node.nodeId == NODE_OPEN_B) {
            return CjguiComposableUiDispatchResult(this.bindConfigurationEntry(1))
        }
        if (event.node.nodeId == NODE_SAVE) {
            return CjguiComposableUiDispatchResult(this.saveActive())
        }
        if (event.node.nodeId == NODE_TOGGLE_READ) {
            this.readOnlyView = !this.readOnlyView
            this.status = if (this.readOnlyView) { "已进入阅读模式（正文只读视图，可选可复制）" } else { "已回到编辑模式" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.node.nodeId == NODE_UNDO) {
            let result = this.workspace.undoDocumentFromHuman(this.activeDocumentId)
            this.status = if (result.applied) { "已撤销：文档 v${result.versionAfter}" } else { "撤销未生效：${result.reason}" }
            this.localRevision += 1
            this.receipt("undo")
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (event.node.nodeId == NODE_REDO) {
            let result = this.workspace.redoDocumentFromHuman(this.activeDocumentId)
            this.status = if (result.applied) { "已重做：文档 v${result.versionAfter}" } else { "重做未生效：${result.reason}" }
            this.localRevision += 1
            this.receipt("redo")
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (event.node.nodeId == NODE_CLOSE_DOC) {
            return this.requestCloseFlow("document", this.activeDocumentId)
        }
        if (event.node.nodeId == NODE_CLOSE_WINDOW) {
            return this.requestCloseFlow("window", this.activeDocumentId)
        }
        if (event.node.nodeId == NODE_DECISION_SAVE) {
            return this.performPendingClose(true)
        }
        if (event.node.nodeId == NODE_DECISION_DISCARD) {
            return this.performPendingClose(false)
        }
        if (event.node.nodeId == NODE_DECISION_CANCEL) {
            this.pendingDecision = ""
            this.pendingDocumentId = -1
            this.status = "已取消关闭，正文保留"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    // Linux XDND (and the same paste seam) target the accepted document body.
    // The declaration names the body node; the shared workspace owner applies
    // the text exactly like a paste, so history, version and the file binding
    // stay in one place. Linux native receives COPY drops only; starting a
    // drag out of the selection is not part of this consumer yet.
    public func dataTransferDeclarations(): ArrayList<CjguiComposableUiDataTransferDeclaration> {
        let declarations = ArrayList<CjguiComposableUiDataTransferDeclaration>()
        declarations.add(CjguiComposableUiDataTransferDeclaration.target("workbench-body",
            CjguiSharedOperationTransferFormat.utf8Text()))
        return declarations
    }

    public func applyDataTransfer(event: CjguiComposableUiDataTransferEvent): CjguiComposableUiDispatchResult {
        if (this.activeDocumentId < 0) {
            this.status = "没有打开的文档，拖入文本被拒绝"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_DATA_TRANSFER_COPY) {
            this.status = "已复制当前选区"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        // A user drop carries the accepted UTF-16 insertion point; move the
        // caret there before the owner applies the transfer.
        if (event.dropTextOffset16 >= 0) {
            let _ = this.workspace.setSelectionFromNativeUtf16(this.activeDocumentId,
                event.dropTextOffset16, event.dropTextOffset16)
        }
        let selection = this.workspace.selection()
        if (!selection.isAvailable || selection.documentId != this.activeDocumentId) {
            this.status = "拖入文本未应用：没有可写入的选区"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(false)
        }
        let result = this.workspace.acceptTextTransferFromHuman(this.activeDocumentId,
            CjguiTextDocumentRange(selection.start, selection.end), event.offer)
        this.status = if (result.applied) {
            "已接收拖入文本：文档 v${result.versionAfter}"
        } else {
            "拖入文本未应用：${result.reason}"
        }
        this.localRevision += 1
        this.bodyFocusPending = true
        this.receipt("data_transfer")
        // The exchange receipt needs the exact owner CAS result: Linux turns it
        // into XdndFinished success/action for the external source. A bare
        // didApply=true would leave the source told the drop failed.
        return CjguiComposableUiDispatchResult(result.applied, transferResult: result)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        this.status = "输入未应用：事件 ${eventKind} 的原控件已刷新或移除（节点 ${nodeId}）"
        this.localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return this.requestCloseFlow("window", this.activeDocumentId)
    }
}

/// Per-window turn state for the shared workspace. The workspace owns the
/// document; each window only keeps its viewport height and last scroll facts.
class WorkbenchWindowLoop {
    let controller: DocumentWorkbenchController
    let window: CjguiComposableUiWindow
    private var lastViewportHeight: Int64 = -1
    private var lastScrollFacts: String = ""
    private var ready: Bool = false

    init(controller: DocumentWorkbenchController, window: CjguiComposableUiWindow) {
        this.controller = controller
        this.window = window
    }

    public func accepted(): Bool {
        return this.window.acceptedNodeCount() > 0
    }

    public func markReady(): Unit {
        this.ready = true
        let _ = this.window.focusAcceptedNodeById(NODE_BODY)
        this.lastViewportHeight = -1
        this.lastScrollFacts = ""
    }

    public func service(): Unit {
        if (!this.ready) {
            if (this.accepted()) { this.markReady() }
            return
        }
        let viewportHeight = this.controller.acceptedViewportHeight()
        if (viewportHeight != this.lastViewportHeight) {
            this.lastViewportHeight = viewportHeight
            this.window.requestRefresh()
        }
        if (this.controller.bodyFocusRequested() && this.window.acceptedNodeCount() > 0) {
            if (this.window.focusAcceptedNodeById(NODE_BODY)) {
                this.controller.clearBodyFocusRequest()
                this.controller.syncSelectionAfterFocus()
            }
        }
        if (getVariable("CJGUI_DOC_PERF_TRACE").isSome()) {
            let facts = this.controller.acceptedScrollFacts()
            if (facts != this.lastScrollFacts) {
                this.lastScrollFacts = facts
                println("CJGUI_DOC_SCROLL ${facts}")
                getStdOut().flush()
            }
        }
    }
}

main(args: Array<String>): Int64 {
    var twoWindows = false
    for (arg in args) {
        if (arg == "--two-windows" && !twoWindows) {
            twoWindows = true
        } else {
            getStdErr().writeln("用法：./run.sh run -- [--two-windows]")
            return 2
        }
    }
    let documents = loadWorkbenchDocuments()
    let welcome = CjguiTextDocument(WELCOME_DOCUMENT_ID, WELCOME_DOCUMENT_TITLE,
        "这是单窗文档工作台。\n\n" +
        "· 用顶部路径或 A/B 按钮打开已授权的 UTF-8 文件；\n" +
        "· 正文、版本与撤销历史由同一个共同文档 owner 持有；\n" +
        "· 阅读模式允许选择/复制但不能写入；\n" +
        "· 外部客户端通过公开 descriptor 读取真实正文/版本并局部替换，人可在原窗口继续编辑并保存。\n\n" +
        "emoji 边界 🙂 与空行都走同一正文契约。")
    let workspace = CjguiTextDocumentWorkspace(ArrayList<CjguiTextDocument>([welcome]))
    let primary = DocumentWorkbenchController(workspace, documents)
    let group = CjguiLinuxApplicationHostGroup()
    let host = CjguiLinuxApplicationHost(primary,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Linux 文档工作台", 1000u32, 780u32))
    let window = host.window()
    primary.bindWindow(window)
    // Public OPEN_DOCUMENT/CLOSE_DOCUMENT are application-lived lifecycle
    // actions: the workspace routes the exact target, this controller keeps
    // path admission, dirty-close decisions and save ownership.
    let _ = workspace.attachLifecycleDomainFromHuman(primary)
    let connection = CjguiSharedOperationExternalConnection(workspace, primary.externalAuthorization(), workspace, window)
    // Optional second window over the same workspace: separate viewport and
    // path state, one document truth. Both windows leave through their own
    // close flow; the group exits when the last one closes.
    var second: ?WorkbenchWindowLoop = None
    var secondHost: ?CjguiLinuxApplicationHost = None
    if (twoWindows) {
        let secondary = DocumentWorkbenchController(workspace, documents)
        let host2 = CjguiLinuxApplicationHost(secondary,
            configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Linux 文档工作台 · 窗口 2", 1000u32, 780u32))
        secondary.bindWindow(host2.window())
        second = Some(WorkbenchWindowLoop(secondary, host2.window()))
        secondHost = Some(host2)
        let _ = group.add(host2)
    }
    let _ = group.add(host)
    if (!connection.enableTargetedContextReads(workspace) || !connection.enableRangeReads(workspace) ||
        !host.attachExternalConnection(connection) || !host.start()) {
        host.close()
        let _ = group.closeAll()
        return 1
    }
    if (let Some(host2) <- secondHost) {
        if (!host2.start()) {
            let _ = group.closeAll()
            return 1
        }
    }
    println(if (twoWindows) { "CJGUI_APP_READY windows=2" } else { "CJGUI_APP_READY windows=1" })
    if (let Some(info) <- connection.connectionInfo()) {
        println("CJGUI_APP_DESCRIPTOR ${info.descriptorPath}")
        println("CJGUI_APP_PROTOCOL ${info.protocol}")
        // The SDK client example can point at a stable file instead of parsing
        // stdout; the application still owns the descriptor and its lifetime.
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
    let mainLoop = WorkbenchWindowLoop(primary, window)
    while (group.pumpOneTurn()) {
        if (host.isOpen()) {
            mainLoop.service()
        }
        if (let Some(slot) <- second) {
            slot.service()
        }
    }
    let context = workspace.contextSnapshot().version
    var details = ""
    for (summary in workspace.openDocumentSummaries()) {
        details += " doc=${summary.documentId} v=${summary.version} title_hex=${workbenchHex(summary.title.toArray())}"
    }
    println("CJGUI_APP_CLOSED context_version=${context} open_documents=${workspace.openDocumentCount()}${details}")
    getStdOut().flush()
    let settled = group.closeAll()
    if (!settled) {
        println("CJGUI_EXIT_UNSETTLED windows=${group.count()}")
        getStdOut().flush()
        return 1
    }
    return 0
}
