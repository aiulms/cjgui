package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*

/// 独立文档 owner：只持有这一篇文档的正文/字段、draft/applied/版本和生命周期；
/// 不复制主库目录。编辑窗与预览窗绑定同一 owner，不同文档 owner 互不影响。
class PrototypeNoteDocument {
    let key: String
    var title: String
    var body: String
    var status: String
    var draftTitle: String
    var draftBody: String
    var draftStatus: String
    var appliedTitle: String
    var appliedBody: String
    var appliedStatus: String
    var revision: Int64 = 1
    var closed: Bool = false
    let listeners: ArrayList<() -> Unit> = ArrayList<() -> Unit>()

    init(key: String, title: String, body: String, status: String) {
        this.key = key
        this.title = title
        this.body = body
        this.status = status
        this.draftTitle = title
        this.draftBody = body
        this.draftStatus = status
        this.appliedTitle = title
        this.appliedBody = body
        this.appliedStatus = status
    }

    func dirty(): Bool {
        return draftTitle != appliedTitle || draftBody != appliedBody || draftStatus != appliedStatus
    }

    func setDraftTitle(value: String): Bool {
        if (value == draftTitle) { return false }
        draftTitle = value
        revision += 1
        return true
    }

    func setDraftBody(value: String): Bool {
        if (value == draftBody) { return false }
        draftBody = value
        revision += 1
        return true
    }

    func apply(): String {
        if (draftTitle.size == 0) { return "标题不能为空" }
        appliedTitle = draftTitle
        appliedBody = draftBody
        appliedStatus = draftStatus
        title = appliedTitle
        body = appliedBody
        status = appliedStatus
        revision += 1
        notify()
        return "已应用"
    }

    func cancel(): Unit {
        draftTitle = appliedTitle
        draftBody = appliedBody
        draftStatus = appliedStatus
        revision += 1
    }

    func notify(): Unit {
        for (listener in listeners) { listener() }
    }
}

/// 主库 owner：只持有目录、列表元数据和主库当前选择，不持有正文副本。
class PrototypeNoteLibrary {
    let documents: ArrayList<PrototypeNoteDocument>
    let sessionPath: String
    var selected: Int64 = 0
    var targetEntries: ArrayList<PrototypeTargetEntry> = ArrayList<PrototypeTargetEntry>()
    var savedTargets: ArrayList<PrototypeTargetEntry> = ArrayList<PrototypeTargetEntry>()

    init(documents: ArrayList<PrototypeNoteDocument>, sessionPath: String) {
        this.documents = documents
        this.sessionPath = sessionPath
    }

    func savePayload(): String {
        let b = StringBuilder()
        b.append("{\"schema\":\"cjgui.prototype-notes.session.v1\",\"notes\":[")
        var first = true
        for (doc in documents) {
            if (!first) { b.append(",") }
            first = false
            b.append("{\"id\":\"${prototypeJsonEscape(doc.key)}\",")
            b.append("\"title\":\"${prototypeJsonEscape(doc.appliedTitle)}\",")
            b.append("\"body\":\"${prototypeJsonEscape(doc.appliedBody)}\",")
            b.append("\"status\":\"${prototypeJsonEscape(doc.appliedStatus)}\"}")
        }
        b.append("],\"targets\":[")
        var firstTarget = true
        for (e in targetEntries) {
            if (!firstTarget) { b.append(",") }
            firstTarget = false
            b.append("{\"token\":\"${prototypeJsonEscape(e.token)}\",")
            b.append("\"version\":${e.version},")
            b.append("\"note\":\"${prototypeJsonEscape(e.note)}\",")
            b.append("\"structure\":\"${prototypeJsonEscape(e.structure)}\"}")
        }
        b.append("]}")
        return b.toString()
    }

    func select(index: Int64): Bool {
        if (index < 0 || index >= documents.size || index == selected) { return false }
        selected = index
        return true
    }

    func revision(): Int64 {
        var value: Int64 = 1
        for (document in documents) { value += document.revision }
        return value
    }
}

private func noteDocumentRoot(path: String): (ArrayList<PrototypeNoteDocument>, PrototypeNoteLibrary) {
    let filePath = if (exists(Path("${path}/notes.json"))) { "${path}/notes.json" } else { path }
    let text = String.fromUtf8(File.readFrom(Path(filePath)))
    let parsed = PrototypeJsonParser.parse(text)
    let items = match (parsed.field("notes")) {
        case Some(value) => value
        case None => throw Exception("notes:missing_notes")
    }
    let docs = ArrayList<PrototypeNoteDocument>()
    for (item in items.items) {
        docs.add(PrototypeNoteDocument(prototypeFieldText(item, "id"),
            prototypeFieldText(item, "title"), prototypeFieldText(item, "body"),
            prototypeFieldTextOr(item, "status", "draft")))
    }
    let rootDir = if (exists(Path("${path}/notes.json"))) { path } else { path }
    let sessionPath = "${rootDir}/notes-session.json"
    if (exists(Path(sessionPath))) {
        let restored = try { PrototypeJsonParser.parse(String.fromUtf8(File.readFrom(Path(sessionPath)))) }
            catch (_: Exception) { PrototypeJsonParser.parse("{\"notes\":[]}") }
        if (let Some(values) <- restored.field("notes")) {
            for (item in values.items) {
                let id = prototypeFieldText(item, "id")
                for (doc in docs) {
                    if (doc.key == id) {
                        let title = prototypeFieldText(item, "title")
                        let body = prototypeFieldText(item, "body")
                        let status = prototypeFieldTextOr(item, "status", doc.status)
                        doc.appliedTitle = title; doc.appliedBody = body; doc.appliedStatus = status
                        doc.title = title; doc.body = body; doc.status = status
                        doc.draftTitle = title; doc.draftBody = body; doc.draftStatus = status
                    }
                }
            }
        }
    }
    let resultLibrary = PrototypeNoteLibrary(docs, sessionPath)
    if (exists(Path(sessionPath))) {
        let restoredTargets = try { PrototypeJsonParser.parse(String.fromUtf8(File.readFrom(Path(sessionPath)))) }
            catch (_: Exception) { PrototypeJsonParser.parse("{\"targets\":[]}") }
        if (let Some(targetValues) <- restoredTargets.field("targets")) {
            for (item in targetValues.items) {
                let entry = PrototypeTargetEntry(prototypeFieldText(item, "token"),
                    prototypeFieldText(item, "token"), "", "")
                entry.version = prototypeFieldIntOr(item, "version", 0)
                entry.note = prototypeFieldText(item, "note")
                entry.structure = prototypeFieldText(item, "structure")
                resultLibrary.savedTargets.add(entry)
            }
        }
    }
    return (docs, resultLibrary)
}

/// 主库窗口：只读目录投影，选择在本窗口。
class PrototypeLibraryController <: CjguiComposableUiController {
    let library: PrototypeNoteLibrary
    let idBase: Int64
    var revision: Int64 = 1
    var window: ?CjguiComposableUiWindow = None
    var status: String = "主库"
    var aiNote: String = ""
    var aiVersion: Int64 = 0
    var aiStructure: String = ""
    var onClosed: ?() -> Unit = None

    init(library: PrototypeNoteLibrary, idBase: Int64) {
        this.library = library
        this.idBase = idBase
    }

    public func uiSceneVersion(): Int64 { return revision + library.revision() }

    public func buildUi(): CjguiComposableUiNode {
        let theme = prototypeNoteTheme()
        let root = cjguiComposableVertical(idBase + 1, "notes-library-root-${idBase}",
            CjguiComposableUiStyle(gap: 8, padding: 12, background: theme.body.background))
        root.add(cjguiComposableText(idBase + 2, "notes-library-title-${idBase}", "笔记库",
            CjguiComposableUiStyle(fontSize: 20.0, fontWeight: 700, textColor: theme.heading.textColor)))
        root.add(cjguiComposableText(idBase + 3, "notes-library-status-${idBase}", status,
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        root.add(cjguiComposableButton(idBase + 4, "notes-library-save-${idBase}", "保存全部",
            "NOTE_SAVE", -1, CjguiComposableUiStyle(fixedWidth: 100, fixedHeight: 30, cornerRadius: 6,
                background: theme.card.background, border: theme.card.border, textColor: theme.body.textColor)))
        var index: Int64 = 0
        for (document in library.documents) {
            let prefix = if (index == library.selected) { "● " } else { "" }
            root.add(cjguiComposableButton(idBase + 10 + index, "notes-library-${document.key}-${idBase}",
                "${prefix}${document.appliedTitle} · ${document.appliedStatus}",
                "NOTE_SELECT:${index}", index, CjguiComposableUiStyle(fixedHeight: 32, cornerRadius: 6,
                    background: if (index == library.selected) { theme.heading.textColor } else { theme.card.background },
                    border: theme.card.border,
                    textColor: if (index == library.selected) { theme.card.background } else { theme.body.textColor })))
            index += 1
        }
        let aiTexts = prototypeTextProperties(aiStructure)
        if (aiTexts.size > 0) {
            var aiIndex: Int64 = 0
            for (text in aiTexts) {
                root.add(cjguiComposableText(idBase + 30 + aiIndex, "notes-library-ai-${idBase}-${aiIndex}", text,
                    CjguiComposableUiStyle(fontSize: 11.0)))
                aiIndex += 1
            }
        } else if (aiNote.size > 0) {
            root.add(cjguiComposableText(idBase + 30, "notes-library-ai-${idBase}", aiNote,
                CjguiComposableUiStyle(fontSize: 11.0)))
        }
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == 27 && event.node.actionName == "NOTE_SAVE") {
            let text = library.savePayload()
            let file = File(Path(library.sessionPath), OpenMode.Write)
            file.write(text.toArray())
            file.close()
            status = "已保存 ${library.documents.size} 篇笔记"
            refresh()
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind == 27 && event.node.actionName.startsWith("NOTE_SELECT:")) {
            let raw = event.node.actionName[12..]
            let index = try { Int64.parse(raw) } catch (_: Exception) { -1 }
            if (index >= 0 && library.select(index)) {
                status = "已选择 ${library.documents[index].appliedTitle}"
                refresh()
            }
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(kind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (let Some(closed) <- onClosed) { closed() }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func setAiNote(text: String): Unit {
        aiStructure = text
        let texts = prototypeTextProperties(text)
        aiNote = if (texts.size > 0) { texts[0] } else { text }
        refresh()
    }

    func attach(window: CjguiComposableUiWindow): Unit {
        this.window = Some(window)
        for (document in library.documents) {
            document.listeners.add({ => refresh() })
        }
    }

    private func refresh(): Unit {
        revision += 1
        if (let Some(value) <- window) { value.requestRefresh() }
    }
}

/// 编辑器：绑定一个文档 owner。编辑窗可写，预览窗只读；同一 owner 的 applied
/// 变化会通知所有绑定窗口。
class PrototypeEditorController <: CjguiComposableUiController {
    let document: PrototypeNoteDocument
    let readOnly: Bool
    let idBase: Int64
    var revision: Int64 = 1
    var window: ?CjguiComposableUiWindow = None
    var status: String = ""
    var closeAttempted: Bool = false
    var aiNote: String = ""
    var aiVersion: Int64 = 0
    var aiStructure: String = ""
    var onClosed: ?() -> Unit = None

    init(document: PrototypeNoteDocument, readOnly: Bool, idBase: Int64) {
        this.document = document
        this.readOnly = readOnly
        this.idBase = idBase
        this.status = if (readOnly) { "预览（只读）" } else { "编辑" }
    }

    public func uiSceneVersion(): Int64 { return revision + document.revision }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(idBase + 1, "notes-editor-root-${idBase}",
            CjguiComposableUiStyle(gap: 8, padding: 12, growX: 1, growY: 1,
                background: prototypeNoteTheme().body.background))
        let theme = prototypeNoteTheme()
        root.add(cjguiComposableText(idBase + 2, "notes-editor-title-${idBase}", document.appliedTitle,
            CjguiComposableUiStyle(fontSize: 18.0, fontWeight: 700, textColor: theme.heading.textColor)))
        root.add(cjguiComposableText(idBase + 3, "notes-editor-status-${idBase}", status,
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        if (readOnly) {
            root.add(cjguiComposableText(idBase + 4, "notes-preview-body-${idBase}",
                document.appliedBody,
                CjguiComposableUiStyle(fontSize: 13.0, textMaxLines: 8, fixedHeight: 200,
                    textColor: theme.heading.textColor)))
            root.add(cjguiComposableText(idBase + 12, "notes-preview-status-${idBase}",
                "状态：${document.appliedStatus}",
                CjguiComposableUiStyle(fontSize: 11.0, textMaxLines: 2, fixedHeight: 20,
                    textColor: theme.heading.textColor)))
            let aiTexts = prototypeTextProperties(aiStructure)
            if (aiTexts.size > 0) {
                var aiIndex: Int64 = 0
                for (text in aiTexts) {
                    root.add(cjguiComposableText(idBase + 13 + aiIndex, "notes-preview-ai-${idBase}-${aiIndex}", text,
                        CjguiComposableUiStyle(fontSize: 11.0)))
                    aiIndex += 1
                }
            } else if (aiNote.size > 0) {
                root.add(cjguiComposableText(idBase + 13, "notes-preview-ai-${idBase}", aiNote,
                    CjguiComposableUiStyle(fontSize: 11.0)))
            }
            return root
        }
        root.add(cjguiComposableText(idBase + 5, "notes-editor-title-label-${idBase}", "标题",
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        root.add(cjguiComposableTextInput(idBase + 6, "notes-editor-title-input-${idBase}", "标题",
            document.draftTitle, 1, CjguiComposableUiStyle(growX: 1, fixedHeight: 32, padding: 6,
                cornerRadius: 6, background: theme.card.background, border: theme.card.border,
                textColor: theme.body.textColor)))
        root.add(cjguiComposableText(idBase + 7, "notes-editor-body-label-${idBase}", "正文",
            CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor)))
        root.add(cjguiComposableTextInput(idBase + 8, "notes-editor-body-input-${idBase}", "正文",
            document.draftBody, 6, CjguiComposableUiStyle(growX: 1, fixedHeight: 120, padding: 6,
                cornerRadius: 6, background: theme.card.background, border: theme.card.border,
                textColor: theme.body.textColor)))
        let actions = cjguiComposableVertical(idBase + 9, "notes-editor-actions-${idBase}",
            CjguiComposableUiStyle(gap: 6, fixedHeight: 70, fixedWidth: 110, growX: 0))
        actions.add(cjguiComposableButton(idBase + 10, "notes-editor-apply-${idBase}", "应用", "NOTE_APPLY", -1,
            CjguiComposableUiStyle(fixedWidth: 90, fixedHeight: 28, cornerRadius: 6,
                background: theme.card.background, border: theme.card.border, textColor: theme.body.textColor)))
        actions.add(cjguiComposableButton(idBase + 11, "notes-editor-cancel-${idBase}", "取消", "NOTE_CANCEL", -1,
            CjguiComposableUiStyle(fixedWidth: 90, fixedHeight: 28, cornerRadius: 6,
                background: theme.card.background, border: theme.card.border, textColor: theme.body.textColor)))
        root.add(actions)
        let aiTexts = prototypeTextProperties(aiStructure)
        if (aiTexts.size > 0) {
            var aiIndex: Int64 = 0
            for (text in aiTexts) {
                root.add(cjguiComposableText(idBase + 13 + aiIndex, "notes-editor-ai-${idBase}-${aiIndex}", text,
                    CjguiComposableUiStyle(fontSize: 11.0)))
                aiIndex += 1
            }
        } else if (aiNote.size > 0) {
            root.add(cjguiComposableText(idBase + 13, "notes-editor-ai-${idBase}", aiNote,
                CjguiComposableUiStyle(fontSize: 11.0)))
        }
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (readOnly) { return CjguiComposableUiDispatchResult(false) }
        if (event.eventKind == 28) {
            if (event.node.semanticId == "notes-editor-title-input-${idBase}") {
                if (document.setDraftTitle(event.text)) { refresh() }
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.semanticId == "notes-editor-body-input-${idBase}") {
                if (document.setDraftBody(event.text)) { refresh() }
                return CjguiComposableUiDispatchResult(true)
            }
        }
        if (event.eventKind == 27) {
            if (event.node.actionName == "NOTE_APPLY") {
                status = document.apply()
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.actionName == "NOTE_CANCEL") {
                document.cancel()
                status = "已取消草稿"
                refresh()
                return CjguiComposableUiDispatchResult(true)
            }
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(kind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (document.dirty() && !closeAttempted) {
            closeAttempted = true
            status = "有未应用草稿：再次关闭放弃"
            refresh()
            return CjguiComposableUiDispatchResult(true, shouldClose: false)
        }
        if (let Some(closed) <- onClosed) { closed() }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func setAiNote(text: String): Unit {
        aiStructure = text
        let texts = prototypeTextProperties(text)
        aiNote = if (texts.size > 0) { texts[0] } else { text }
        refresh()
    }

    func attach(window: CjguiComposableUiWindow): Unit {
        this.window = Some(window)
        document.listeners.add({ => refresh() })
    }

    private func refresh(): Unit {
        revision += 1
        if (let Some(value) <- window) { value.requestRefresh() }
    }
}

private class PrototypeNoteDomain <: CjguiSharedOperationDomain {
    let library: PrototypeNoteLibrary
    init(library: PrototypeNoteLibrary) { this.library = library }
    public func resourceType(): String { return "prototype-notes" }
    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        return CjguiSharedOperationContextSnapshot(library.revision(), library.documents.size.toString() + " notes",
            "prototype-notes", ArrayList<CjguiSharedOperationResource>(), streamIdentity: "notes-v1")
    }
    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let descriptors = ArrayList<CjguiSharedOperationActionDescriptor>()
        descriptors.add(CjguiSharedOperationActionDescriptor("GET_GENERATED_UI", "读取目标生成 UI",
            ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        descriptors.add(CjguiSharedOperationActionDescriptor("SUBMIT_GENERATED_UI", "提交目标生成 UI",
            ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0))
        return descriptors
    }
    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, false, 0, 0, "no_business_actions")
    }
    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, false, 0, 0, "no_business_actions")
    }
}

class PrototypeTargetEntry {
    let token: String
    let label: String
    let windowId: String
    let regionId: String
    var note: String = ""
    var version: Int64 = 0
    var candidateToken: Int64 = 0
    var structure: String = ""
    var applyNote: ?(String) -> Unit = None
    var active: Bool = true
    init(token: String, label: String, windowId: String, regionId: String) {
        this.token = token; this.label = label; this.windowId = windowId; this.regionId = regionId
    }
}

private class PrototypeTargetProvider <: CjguiSharedOperationTargetedGeneratedUiProvider {
    let entries: ArrayList<PrototypeTargetEntry>
    init(entries: ArrayList<PrototypeTargetEntry>) { this.entries = entries }
    private func entry(target: String): ?PrototypeTargetEntry {
        for (e in entries) { if (e.token == target) { return Some(e) } }
        return None
    }
    private func activeEntry(target: String): ?PrototypeTargetEntry {
        let e = match (entry(target)) { case Some(v) => v; case None => return None }
        if (!e.active) { return None }
        return Some(e)
    }
    public func uiTargetsPayload(): String {
        let b = StringBuilder()
        var first = true
        for (e in entries) {
            if (!e.active) { continue }
            if (!first) { b.append("\n") }
            first = false
            b.append("TARGET ${e.token} ${e.label} window=${e.windowId} region=${e.regionId} version=${e.version}")
        }
        return b.toString()
    }
    public func targetedCapabilitiesPayload(target: String): String {
        let e = match (activeEntry(target)) { case Some(v) => v; case None => return "" }
        return "TARGET ${e.token}\nWINDOW ${e.windowId}\nREGION ${e.regionId}\nVERSION ${e.version}"
    }
    public func targetedStructurePayload(target: String): String {
        let e = match (activeEntry(target)) { case Some(v) => v; case None => return "" }
        let noteText = if (e.note.size == 0) { "none" } else { prototypeJsonEscape(e.note) }
        if (e.structure.size > 0) {
            return "STRUCTURE ${e.version}\nTARGET ${e.token}\nNOTE ${noteText}\n${e.structure}"
        }
        return "STRUCTURE ${e.version}\nTARGET ${e.token}\nNOTE ${noteText}"
    }
    public func targetedSubmitStructure(target: String, candidatePayload: String,
        expectedVersion: Int64): CjguiSharedOperationGeneratedUiSubmit {
        let e = match (activeEntry(target)) { case Some(v) => v; case None =>
            return CjguiSharedOperationGeneratedUiSubmit(false, "unknown_target", "", 0, 0) }
        if (expectedVersion != e.version) {
            return CjguiSharedOperationGeneratedUiSubmit(false, "version_conflict", "", e.version, e.version)
        }
        e.version += 1
        e.candidateToken += 1
        e.structure = candidatePayload
        let extracted = prototypeFirstTextProperty(candidatePayload)
        e.note = if (extracted.size > 0) { extracted } else { "AI 已更新 ${e.regionId}（v${e.version}）" }
        if (let Some(apply) <- e.applyNote) { apply(e.structure) }
        return CjguiSharedOperationGeneratedUiSubmit(true, "accepted", "", e.version - 1, e.version,
            sceneAccepted: true, candidateVersion: e.version, candidateToken: e.candidateToken)
    }
    public func targetedCandidateTicketPayload(target: String, token: Int64): String {
        let e = match (activeEntry(target)) { case Some(v) => v; case None => return "" }
        if (token != e.candidateToken) { return "" }
        return "TARGET ${e.token}\nCANDIDATE_TOKEN ${token}\nSCENE_ACCEPTED true\nVERSION ${e.version}"
    }
}

private func prototypeNoteTheme(): CjguiComposableUiTheme {
    return if (getVariable("CJGUI_NOTES_DARK") == Some("1")) {
        CjguiComposableUiTheme.higDark()
    } else {
        CjguiComposableUiTheme.higLight()
    }
}

private func prototypeTextProperties(payload: String): ArrayList<String> {
    let texts = ArrayList<String>()
    for (line in payload.split("\n")) {
        if (!line.startsWith("PROPERTY ")) { continue }
        let parts = line.split(" ")
        if (parts.size >= 5 && parts[3] == "text") {
            let b = StringBuilder()
            var i: Int64 = 4
            while (i < parts.size) {
                if (i > 4) { b.append(" ") }
                b.append(parts[i])
                i += 1
            }
            texts.add(b.toString())
        }
    }
    return texts
}

private func prototypeFirstTextProperty(payload: String): String {
    for (line in payload.split("\n")) {
        if (!line.startsWith("PROPERTY ")) { continue }
        let parts = line.split(" ")
        if (parts.size >= 5 && parts[3] == "text") {
            let b = StringBuilder()
            var i: Int64 = 4
            while (i < parts.size) {
                if (i > 4) { b.append(" ") }
                b.append(parts[i])
                i += 1
            }
            return b.toString()
        }
    }
    return ""
}

@When[os == "macOS"]
func prototypeRunMultiWindow(projectPath: String): Int64 {
    let (docs, library) = noteDocumentRoot(projectPath)
    if (docs.size < 2) {
        getStdErr().writeln("multiwindow: need at least two notes")
        return 2
    }
    let app = CjguiMacosApplication()
    if (getVariable("CJGUI_NOTES_DARK") == Some("1")) {
        let _ = app.setThemePreference("dark")
    }
    let libraryController = PrototypeLibraryController(library, 1100000)
    let a = docs[0]
    let b = docs[1]
    let editorA = PrototypeEditorController(a, false, 2100000)
    let previewA = PrototypeEditorController(a, true, 3100000)
    let editorB = PrototypeEditorController(b, false, 2200000)
    let libraryOpen = app.openWindow(libraryController,
        configuration: CjguiMacosApplicationWindowConfiguration("笔记库", 520u32, 560u32))
    if (!libraryOpen.didOpen) { app.close(); return 3 }
    if (let Some(w) <- app.window(libraryOpen.identifier.getOrThrow())) { libraryController.attach(w) }
    let libraryWindow = app.window(libraryOpen.identifier.getOrThrow()).getOrThrow()
    for (_ in 0..40) {
        if (libraryWindow.windowProgress().acceptedSceneVersion > 0) { break }
        let _ = app.pumpOneTurn()
    }
    let editorOpen = app.openWindow(editorA,
        configuration: CjguiMacosApplicationWindowConfiguration("${a.appliedTitle} · 编辑", 640u32, 520u32))
    if (!editorOpen.didOpen) { app.close(); return 3 }
    if (let Some(w) <- app.window(editorOpen.identifier.getOrThrow())) { editorA.attach(w) }
    let editorWindow = app.window(editorOpen.identifier.getOrThrow()).getOrThrow()
    for (_ in 0..40) {
        if (editorWindow.windowProgress().acceptedSceneVersion > 0) { break }
        let _ = app.pumpOneTurn()
    }
    for (_ in 0..30) { let _ = app.pumpOneTurn() }
    let previewOpen = app.openWindow(previewA,
        configuration: CjguiMacosApplicationWindowConfiguration("${a.appliedTitle} · 预览", 520u32, 480u32))
    if (!previewOpen.didOpen) { app.close(); return 3 }
    if (let Some(w) <- app.window(previewOpen.identifier.getOrThrow())) { previewA.attach(w) }
    let previewWindow = app.window(previewOpen.identifier.getOrThrow()).getOrThrow()
    for (_ in 0..40) {
        if (previewWindow.windowProgress().acceptedSceneVersion > 0) { break }
        let _ = app.pumpOneTurn()
    }
    let bOpen = app.openWindow(editorB,
        configuration: CjguiMacosApplicationWindowConfiguration("${b.appliedTitle} · 编辑", 640u32, 520u32))
    if (!bOpen.didOpen) { app.close(); return 3 }
    if (let Some(w) <- app.window(bOpen.identifier.getOrThrow())) { editorB.attach(w) }
    for (_ in 0..30) { let _ = app.pumpOneTurn() }
    for (identifier in app.windowIdentifiers()) {
        if (let Some(w) <- app.window(identifier)) { w.requestRefresh() }
    }
    for (_ in 0..20) { let _ = app.pumpOneTurn() }
    let targetEntries = ArrayList<PrototypeTargetEntry>()
    let libraryTarget = PrototypeTargetEntry("win-library:region-catalog", "主库", "library", "catalog")
    let editorATarget = PrototypeTargetEntry("win-editor-a:region-editor", "A 编辑", "editor-a", "editor")
    let previewATarget = PrototypeTargetEntry("win-preview-a:region-preview", "A 预览", "preview-a", "preview")
    let editorBTarget = PrototypeTargetEntry("win-editor-b:region-editor", "B 编辑", "editor-b", "editor")
    libraryTarget.applyNote = Some({ text => libraryController.setAiNote(text) })
    editorATarget.applyNote = Some({ text => editorA.setAiNote(text) })
    previewATarget.applyNote = Some({ text => previewA.setAiNote(text) })
    editorBTarget.applyNote = Some({ text => editorB.setAiNote(text) })
    libraryTarget.active = true
    libraryController.onClosed = Some({ => libraryTarget.active = false })
    editorA.onClosed = Some({ => editorATarget.active = false })
    previewA.onClosed = Some({ => previewATarget.active = false })
    editorB.onClosed = Some({ => editorBTarget.active = false })
    targetEntries.add(libraryTarget); targetEntries.add(editorATarget)
    targetEntries.add(previewATarget); targetEntries.add(editorBTarget)
    for (saved in library.savedTargets) {
        for (e in targetEntries) {
            if (e.token == saved.token) {
                e.version = saved.version
                e.note = saved.note
                e.structure = saved.structure
            }
        }
    }
    library.targetEntries = targetEntries
    let targetProvider = PrototypeTargetProvider(targetEntries)
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    scopes.add(CjguiSharedOperationExternalActionScope("GET_CONTEXT", ArrayList<Int64>(), true))
    scopes.add(CjguiSharedOperationExternalActionScope("GET_GENERATED_UI", ArrayList<Int64>(), true))
    scopes.add(CjguiSharedOperationExternalActionScope("SUBMIT_GENERATED_UI", ArrayList<Int64>(), true))
    let authorization = CjguiSharedOperationExternalAuthorization("local-multiwindow-agent",
        "demo-only-multiwindow-capability", scopes)
    let connection = CjguiSharedOperationExternalConnection(PrototypeNoteDomain(library), authorization)
    let windowTargetsOk = connection.enableWindowProjectionTargetReads(app)
    let targetedOk = connection.enableTargetedGeneratedUiProvider(targetProvider)
    let attachOk = app.attachExternalConnection(connection)
    getStdErr().writeln("MW_CONN window_targets=${windowTargetsOk} targeted=${targetedOk} attach=${attachOk}")
    if (!windowTargetsOk || !targetedOk || !attachOk) {
        getStdErr().writeln("CJGUI_MULTIWINDOW connection failed")
        app.close()
        return 4
    }
    if (let Some(info) <- connection.connectionInfo()) {
        getStdOut().writeln("CJGUI_MULTIWINDOW_DESCRIPTOR ${info.descriptorPath}")
    }
    getStdOut().writeln("CJGUI_MULTIWINDOW_READY windows=4 documents=8")
    getStdOut().flush()
    while (app.isOpen()) {
        let _ = app.pumpUntilWork(turnBudgetMs: 16u32, timeoutMs: 1000u32)
    }
    app.close()
    return 0
}

@When[os != "macOS"]
func prototypeRunMultiWindow(projectPath: String): Int64 {
    let _ = projectPath
    getStdErr().writeln("legacy notes demo requires macOS; pass --project with a v2 workspace declaration")
    return 2
}
