package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.fs.*

/// reader 视图的正文权威基址：每个声明对象一个独立文本文档。文档 id 与表单
/// 字段/记录资源 id 分开命名空间，外部授权 target 不会与表单字段混淆。
let PROTOTYPE_READER_DOCUMENT_BASE: Int64 = 5000
let PROTOTYPE_READER_EDITOR_SEMANTIC_ID: String = "prototype-reader-editor"

private func prototypeReaderSavedDirectory(root: String): Path {
    return Path(root).join("saved")
}

private func prototypeReaderFilename(key: String): String {
    return "${key}.txt"
}

/// Check effective loader keys before any UI, session, or saved body is opened.
func prototypeValidateReaderStorage(root: String, records: ArrayList<PrototypeRecordDeclaration>): Unit {
    let seen = HashMap<String, String>()
    let filenames = ArrayList<String>()
    let labels = ArrayList<String>()
    var hasUnicode = false
    for (record in records) {
        let filename = prototypeReaderFilename(record.key)
        let bytes = filename.toArray()
        let number = labels.size + 1
        if (record.key == "." || record.key == ".." || bytes.size > 255) {
            throw Exception("prototype_declaration:reader_save_invalid_key:记录 #${number} 的 id 需要单一文件名段")
        }
        for (index in 0..bytes.size) {
            let byte = bytes[index]
            if (byte == 0x2Fu8 || byte == 0x5Cu8 || byte < 0x20u8 || byte == 0x7Fu8) {
                throw Exception("prototype_declaration:reader_save_invalid_key:记录 #${number} 的 id 需要单一文件名段")
            }
            if (byte >= 0x41u8 && byte <= 0x5Au8) {
                bytes[index] = byte + 0x20u8
            }
            hasUnicode = hasUnicode || byte >= 0x80u8
        }
        let portableName = String.fromUtf8(bytes)
        let label = "#${number}「${record.key}」"
        // Publications may move to a case-insensitive volume. Apply ASCII case
        // folding consistently, including when opening an existing project.
        if (let Some(previous) <- seen.get(portableName)) {
            throw Exception("prototype_declaration:reader_save_path_conflict:记录 ${previous} 与 ${label} 使用同一正文保存路径")
        }
        seen[portableName] = label
        filenames.add(filename)
        labels.add(label)
    }
    if (!hasUnicode || filenames.size < 2) {
        return
    }

    // Unicode filesystem equality depends on the storage volume. Ask it about
    // the real filenames in a private directory, leaving existing files alone.
    let saved = prototypeReaderSavedDirectory(root)
    let parent = if (exists(saved)) { saved } else { Path(root) }
    let probe = try {
        Directory.createTemp(parent)
    } catch (_: Exception) {
        throw Exception("prototype_declaration:reader_save_storage_unavailable:无法检查 ${parent.toString()} 中的正文文件名")
    }
    try {
        for (index in 0..filenames.size) {
            let marker = probe.join(filenames[index])
            let label = labels[index]
            if (exists(marker)) {
                let previous = String.fromUtf8(File.readFrom(marker))
                throw Exception("prototype_declaration:reader_save_path_conflict:记录 ${previous} 与 ${label} 使用同一正文保存路径")
            }
            try {
                File.writeTo(marker, label.toArray())
            } catch (_: Exception) {
                throw Exception("prototype_declaration:reader_save_key_unusable:记录 ${label} 的正文文件名不可用")
            }
        }
    } finally {
        let _ = removeIfExists(probe, recursive: true)
    }
}

/// 打开 reader 工作区：每个声明记录一个独立文本文档，正文权威唯一。
/// 已保存文件优先于声明正文（重开读回真实落盘内容，而不是重新播种）；
/// 未保存时用声明 body 播种，首次保存才落盘。返回工作区与按记录顺序的文档 id。
func prototypeReaderOpenWorkspace(project: PrototypeProject): (CjguiTextDocumentWorkspace, ArrayList<Int64>) {
    let savedDir = prototypeReaderSavedDirectory(project.root)
    try { let _ = Directory.create(savedDir, recursive: true) } catch (_) {}
    let documents = ArrayList<CjguiTextDocument>()
    let ids = ArrayList<Int64>()
    let bindings = ArrayList<CjguiTextDocumentFileBinding>()
    let paths = ArrayList<String>()
    var index: Int64 = 0
    while (index < project.recordSet.records.size) {
        let record = project.recordSet.records[index]
        let documentId = PROTOTYPE_READER_DOCUMENT_BASE + index
        let savePath = savedDir.join(prototypeReaderFilename(record.key)).toString()
        let binding = CjguiTextDocumentFileBinding()
        let document = if (exists(savePath)) {
            match (binding.openFromHuman(documentId, record.title, savePath).document) {
                case Some(opened) => opened
                case None => CjguiTextDocument(documentId, record.title, record.body)
            }
        } else {
            CjguiTextDocument(documentId, record.title, record.body)
        }
        documents.add(document)
        ids.add(documentId)
        bindings.add(binding)
        paths.add(savePath)
        index += 1
    }
    if (documents.size == 0) {
        // 无记录仍须一个合法工作区；合成空文档占位，reader 据此呈现空态。
        documents.add(CjguiTextDocument(PROTOTYPE_READER_DOCUMENT_BASE, "空阅读区", ""))
        ids.add(PROTOTYPE_READER_DOCUMENT_BASE)
        bindings.add(CjguiTextDocumentFileBinding())
        paths.add("")
    }
    let workspace = CjguiTextDocumentWorkspace(documents)
    var attachIndex: Int64 = 0
    while (attachIndex < ids.size) {
        if (paths[attachIndex].size > 0) {
            let _ = workspace.attachFileBindingFromHuman(ids[attachIndex], bindings[attachIndex], paths[attachIndex])
        }
        attachIndex += 1
    }
    return (workspace, ids)
}

/// 当前选中对象的文档快照；无选中或文档不可用返回 None。
func prototypeReaderSnapshot(session: PrototypeSession): ?CjguiTextDocumentSnapshot {
    if (let Some(workspace) <- session.readerWorkspace) {
        let documentId = session.readerSelectedDocumentId()
        if (documentId >= 0) {
            return workspace.documentSnapshot(documentId)
        }
    }
    return None
}

/// 版本/脏态投影：供工具栏状态行与外部诊断消费，不复制正文到 chrome。
func prototypeReaderStatus(session: PrototypeSession): String {
    if (let Some(workspace) <- session.readerWorkspace) {
        let documentId = session.readerSelectedDocumentId()
        if (documentId < 0) {
            return "没有选中的阅读对象"
        }
        if (let Some(snapshot) <- workspace.documentSnapshot(documentId)) {
            var dirty = "已保存"
            if (let Some(binding) <- workspace.fileBindingForDocument(documentId)) {
                let state = binding.persistedState(snapshot, workspace.filePathForDocument(documentId))
                if (state == "dirty" || state == "unbound") {
                    dirty = "未保存"
                }
            }
            return "${snapshot.title} · 版本 ${snapshot.version} · ${dirty} · ${snapshot.content.toArray().size} 字节"
        }
        return "文档不可用"
    }
    return "reader 未启用"
}

/// 任一阅读对象存在未保存正文（含未选中对象）时为 true。窗口关闭与应用
/// 退出共用这一判据：正文权威与文件基线都在共享工作区，chrome 不另存草稿。
func prototypeReaderHasUnsavedDocuments(session: PrototypeSession): Bool {
    if (let Some(workspace) <- session.readerWorkspace) {
        for (documentId in session.readerDocumentIds) {
            if (let Some(snapshot) <- workspace.documentSnapshot(documentId)) {
                if (let Some(binding) <- workspace.fileBindingForDocument(documentId)) {
                    let state = binding.persistedState(snapshot, workspace.filePathForDocument(documentId))
                    if (state == "dirty" || state == "unbound") {
                        return true
                    }
                }
            }
        }
    }
    return false
}

/// 保存当前选中对象：复用共享文件绑定的基线/冲突检查与原子发布。
/// 拒绝时保留旧文件与旧版本，不隐式丢失或应用其它对象的草稿。
func prototypeReaderSave(session: PrototypeSession): String {
    if (let Some(workspace) <- session.readerWorkspace) {
        let documentId = session.readerSelectedDocumentId()
        if (documentId < 0) {
            return "没有选中的阅读对象"
        }
        if (let Some(snapshot) <- workspace.documentSnapshot(documentId)) {
            if (let Some(binding) <- workspace.fileBindingForDocument(documentId)) {
                let path = workspace.filePathForDocument(documentId)
                let state = binding.persistedState(snapshot, path)
                if (state == "no_file_path" || state == "different_document" || state == "different_path") {
                    return "保存被拒绝：${state}"
                }
                let result = binding.saveFromHuman(snapshot, path)
                if (result.applied) {
                    return "已保存 ${snapshot.title}（版本 ${snapshot.version}）"
                }
                return "保存被拒绝：${result.reason}"
            }
            return "文档没有保存绑定"
        }
        return "文档不可用"
    }
    return "reader 未启用"
}

func prototypeReaderButton(nodeId: Int64, semanticId: String, label: String, actionName: String,
    resourceId: Int64, theme: CjguiComposableUiTheme, primary!: Bool = false,
    enabled!: Bool = true): CjguiComposableUiNode {
    let bound = theme.actionStyle(primary: primary).boundStyle()
    return cjguiComposableButton(nodeId, semanticId, label, actionName, resourceId, bound.style,
        enabled: enabled, interactionStyle: bound.interaction, semanticHelp: label)
}

/// reader 主体：对象侧栏 + 主列（工具栏 + 多行正文 + 可折叠对象详情区域）。
/// 正文编辑区 growY 自行消耗剩余高度，工具栏固定高度，详情区域固定高度，
/// 三者纵向排布不叠放——宽窗与 720 窄窗都不会让动作区盖住阅读正文。
/// region 由控制器传入并始终挂载，保证外部生成式候选仍有场景事务可提交。
func prototypeReaderBuildBody(session: PrototypeSession, region: CjguiComposableUiNode,
    narrow: Bool): CjguiComposableUiNode {
    let theme = session.theme
    let body = cjguiComposableHorizontal(7000, "prototype-reader-body",
        CjguiComposableUiStyle(gap: 10, growX: 1, growY: 1, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
    let sidebarWidth: Int64 = if (narrow) { 160 } else { 220 }
    let sidebar = cjguiComposableVertical(7001, "prototype-reader-sidebar",
        CjguiComposableUiStyle(background: theme.card.background, border: theme.card.border,
            fixedWidth: sidebarWidth, growY: 1, padding: 10, gap: 6, cornerRadius: 8,
            alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH, clipsContent: true))
    sidebar.add(cjguiComposableText(7002, "prototype-reader-sidebar-title", "阅读对象",
        CjguiComposableUiStyle(fontSize: 12.0, fontWeight: 600, textColor: theme.heading.textColor)))
    var index: Int64 = 0
    while (index < session.readerDocumentIds.size && index < session.project.recordSet.records.size) {
        let record = session.project.recordSet.records[index]
        let selected = index == session.readerSelectedIndex
        let rowStyle = if (selected) {
            theme.actionStyle(primary: true).boundStyle().style
        } else {
            theme.actionStyle(quiet: true).boundStyle().style
        }
        sidebar.add(cjguiComposableButton(7010 + index, "prototype-reader-object-${record.key}",
            record.title, "SELECT_OBJECT", index, rowStyle,
            ownerInteractionState: if (selected) {
                CjguiComposableUiInteractionState.SELECTED
            } else {
                CjguiComposableUiInteractionState.NONE
            },
            semanticHelp: "打开阅读对象 ${record.title}"))
        index += 1
    }
    body.add(sidebar)

    let column = cjguiComposableVertical(7100, "prototype-reader-column",
        CjguiComposableUiStyle(growX: 1, growY: 1, gap: 8, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
    let toolbar = cjguiComposableHorizontal(7110, "prototype-reader-toolbar",
        CjguiComposableUiStyle(gap: 8, growX: 1, fixedHeight: 40, alignY: CJGUI_COMPOSABLE_UI_ALIGN_CENTER))
    toolbar.add(prototypeReaderButton(7111, "prototype-reader-save", "保存", "PROTOTYPE_READER_SAVE", -1,
        theme, primary: true))
    toolbar.add(prototypeReaderButton(7112, "prototype-reader-undo", "撤销", "PROTOTYPE_READER_UNDO", -1, theme))
    toolbar.add(prototypeReaderButton(7113, "prototype-reader-redo", "重做", "PROTOTYPE_READER_REDO", -1, theme))
    toolbar.add(prototypeReaderButton(7114, "prototype-reader-toggle-detail",
        if (session.readerRegionVisible) { "收起详情" } else { "展开详情" },
        "PROTOTYPE_READER_TOGGLE_DETAIL", -1, theme))
    toolbar.add(cjguiComposableSpacer(7115, "prototype-reader-toolbar-spacer"))
    toolbar.add(cjguiComposableText(7116, "prototype-reader-status", prototypeReaderStatus(session),
        CjguiComposableUiStyle(fontSize: 11.0, textColor: theme.body.textColor, textMaxLines: 1,
            textOverflow: "ellipsis")))
    column.add(toolbar)

    let documentId = session.readerSelectedDocumentId()
    let value = match (prototypeReaderSnapshot(session)) {
        case Some(snapshot) => snapshot.content
        case None => ""
    }
    let editorStyle = CjguiComposableUiStyle(background: theme.input.background, border: theme.input.border,
        textColor: theme.input.textColor, growX: 1, growY: 1, minHeight: 160, padding: 10, fontSize: 15.0,
        cornerRadius: 6, alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH, clipsContent: true)
    column.add(cjguiComposableMultilineTextInput(7120, PROTOTYPE_READER_EDITOR_SEMANTIC_ID, "正文", value,
        documentId, editorStyle, fieldId: "documentContent", operationActionName: "REPLACE_RANGE",
        operationResourceId: documentId, displayValueRole: "document"))

    let detailHeight: Int64 = if (session.readerRegionVisible) { 240 } else { 48 }
    let detail = cjguiComposableVertical(7130, "prototype-reader-detail",
        CjguiComposableUiStyle(growX: 1, fixedHeight: detailHeight, gap: 4,
            alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH, clipsContent: true))
    detail.add(region)
    column.add(detail)
    body.add(column)
    return body
}

/// reader 事件：只认领阅读相关输入/动作，其余（主题切换、项目切换等）交回
/// 控制器既有处理。返回 None 表示非 reader 事件。正文提交进入唯一文档权威，
/// 选区按 UTF-16 在边界一次性换算，不在 chrome 维护第二份正文。
func prototypeReaderApplyEvent(session: PrototypeSession, event: CjguiComposableUiEvent): ?CjguiComposableUiDispatchResult {
    if (let Some(workspace) <- session.readerWorkspace) {
        if (event.eventKind == 28 && event.node.semanticId == PROTOTYPE_READER_EDITOR_SEMANTIC_ID) {
            let documentId = event.node.resourceId
            let result = workspace.replaceProjectionTextFromHuman(documentId, event.text)
            let _ = workspace.setSelectionFromNativeUtf16(documentId, event.selectionStart, event.selectionEnd)
            session.readerStatus = prototypeReaderStatus(session)
            return Some(CjguiComposableUiDispatchResult(result.applied))
        }
        if (event.eventKind == 33 && event.node.semanticId == PROTOTYPE_READER_EDITOR_SEMANTIC_ID) {
            let _ = workspace.setSelectionFromNativeUtf16(event.node.resourceId, event.selectionStart,
                event.selectionEnd)
            return Some(CjguiComposableUiDispatchResult(true))
        }
        if (event.eventKind == 27) {
            let action = event.node.actionName
            if (action == "SELECT_OBJECT") {
                let index = event.node.resourceId
                if (index >= 0 && index < session.readerDocumentIds.size) {
                    session.readerSelectedIndex = index
                    let _ = session.domain.selectRecordIndex(index)
                    session.binding.rebind()
                    let _ = workspace.selectDocumentFromHuman(session.readerDocumentIds[index])
                    session.readerStatus = prototypeReaderStatus(session)
                    return Some(CjguiComposableUiDispatchResult(true))
                }
                return Some(CjguiComposableUiDispatchResult(false))
            }
            if (action == "PROTOTYPE_READER_SAVE") {
                session.readerStatus = prototypeReaderSave(session)
                return Some(CjguiComposableUiDispatchResult(true))
            }
            if (action == "PROTOTYPE_READER_UNDO") {
                let documentId = session.readerSelectedDocumentId()
                let result = workspace.undoDocumentFromHuman(documentId)
                session.readerStatus = prototypeReaderStatus(session)
                return Some(CjguiComposableUiDispatchResult(result.applied))
            }
            if (action == "PROTOTYPE_READER_REDO") {
                let documentId = session.readerSelectedDocumentId()
                let result = workspace.redoDocumentFromHuman(documentId)
                session.readerStatus = prototypeReaderStatus(session)
                return Some(CjguiComposableUiDispatchResult(result.applied))
            }
            if (action == "PROTOTYPE_READER_TOGGLE_DETAIL") {
                session.readerRegionVisible = !session.readerRegionVisible
                return Some(CjguiComposableUiDispatchResult(true))
            }
        }
    }
    return None
}
