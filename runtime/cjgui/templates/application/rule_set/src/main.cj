// Single-window rule-set consumer for the Linux development-preview SDK.
//
// The rules, drafts, undo/redo history and file binding all belong to one
// CjguiRuleSetEditingDomain (shared with the macOS app). This window only
// projects a snapshot and routes human intents; it never keeps a second copy
// of a rule.
package cjgui_linux_rule_set

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.env.*
import std.fs.*

const NODE_TITLE = 1
const NODE_PATH = 2
const NODE_OPEN = 3
const NODE_SAVE = 4
const NODE_LIST = 5
const NODE_EDITOR = 6
const NODE_LABEL = 20
const NODE_ENABLED = 21
const NODE_RETENTION = 22
const NODE_EXCLUDED = 23
const NODE_NOTES = 24
const NODE_STATUS = 30
const NODE_NEW = 31
const NODE_APPLY = 32
const NODE_UNDO = 33
const NODE_REDO = 34
const NODE_CLOSE = 35
const NODE_MORE = 36
const NODE_MENU_FIND = 37
const NODE_MENU_CLOSE = 38
const NODE_LAYER_HOST = 39
const NODE_MENU_LAYER = 40
const NODE_FIND = 60
const RULE_ROW_BASE = 1000
const MORE_MENU_LAYER = "rule-set-more-menu"

func ruleSetStyle(): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(fontSize: 14.0, padding: 10, gap: 8,
        background: CjguiComposableUiColor(0.94, 0.95, 0.97, 1.0),
        textColor: CjguiComposableUiColor(0.10, 0.12, 0.16, 1.0))
}

func ruleSetFieldStyle(): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 30, padding: 6,
        background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
        textColor: CjguiComposableUiColor(0.10, 0.12, 0.16, 1.0),
        border: CjguiComposableUiColor(0.55, 0.58, 0.62, 1.0), borderWidth: 1)
}

func ruleSetButtonStyle(primary: Bool): CjguiComposableUiStyle {
    return CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 30, padding: 8,
        background: if (primary) {
            CjguiComposableUiColor(0.13, 0.36, 0.62, 1.0)
        } else {
            CjguiComposableUiColor(0.22, 0.24, 0.28, 1.0)
        },
        textColor: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0))
}

/// Fixed-row virtual list over the rule set. Only visible rows are materialized,
/// so 1,000 rules cost the same node count as 30.
class RuleListSource <: CjguiComposableUiVirtualListSource {
    private let domain: CjguiRuleSetEditingDomain

    init(domain: CjguiRuleSetEditingDomain) {
        this.domain = domain
    }

    // O(1) per item: a snapshot() materializes every record, which made a
    // 1,000-row layout cost ~100 ms. The collection projections are the
    // domain's own indexed read.
    public func itemCount(): Int64 {
        return this.domain.collectionRangeSnapshot().totalCount
    }

    public func itemAt(index: Int64): CjguiComposableUiVirtualListItem {
        let item = this.domain.collectionItemAt(index)
        if (item.resourceId < 0) { return CjguiComposableUiVirtualListItem("", -1, "") }
        return CjguiComposableUiVirtualListItem("rule-${item.resourceId}", item.resourceId, item.title)
    }

    public func indexForKey(key: String): Int64 {
        if (!key.startsWith("rule-")) { return -1 }
        var id: Int64 = -1
        try {
            id = Int64.parse(key[5..key.size])
        } catch (_) {
            return -1
        }
        return this.domain.collectionIndexForResourceId(id)
    }

    public func buildRow(item: CjguiComposableUiVirtualListItem, isSelected: Bool,
        isFocused: Bool): CjguiComposableUiNode {
        let index = this.indexForKey(item.key)
        let title = "${item.title} · #${item.resourceId}${if (isSelected) { " ✓" } else { "" }}"
        return cjguiComposableButton(RULE_ROW_BASE + index, "rule-row-${item.resourceId}", title,
            "SELECT", item.resourceId, if (isSelected) { ruleSetButtonStyle(true) } else { ruleSetButtonStyle(false) })
    }
}

/// The same declared vocabulary the copy of CjguiRuleSetEditingDomain exposes.
/// A local example capability carried by the private descriptor; the domain
/// still re-checks every target, version and lock.
func ruleSetLocalAuthorization(): CjguiSharedOperationExternalAuthorization {
    let scopes = ArrayList<CjguiSharedOperationExternalActionScope>()
    let ruleSet = CjguiRuleSetEditingDomain.ruleSetResourceId
    for (action in ["GET_CONTEXT", "GET_CHANGES"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>([ruleSet]), false))
    }
    // Record-scoped actions address the record's own resource id (the same id
    // the collection publishes); the domain still refuses unknown/deleted ids.
    for (action in ["SELECT_RECORD", "EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN", "STEP_RETENTION_DOWN",
                    "STEP_RETENTION_UP", "APPLY_DRAFT", "CANCEL_DRAFT", "BATCH_SET_ENABLED"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>(), true))
    }
    for (action in ["CREATE_RECORD", "COPY_RECORD", "RENAME_RECORD", "DELETE_RECORD",
                    "UNDO", "REDO", "SAVE_RULE_SET"]) {
        scopes.add(CjguiSharedOperationExternalActionScope(action, ArrayList<Int64>([ruleSet]), false))
    }
    return CjguiSharedOperationExternalAuthorization("rule-set-local-client", "rule-set-demo-capability", scopes)
}

class RuleSetController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    let domain: CjguiRuleSetEditingDomain
    private var pathInput: String
    private var status: String
    private var localRevision: Int64 = 1
    private var windowValue: Option<CjguiComposableUiWindow> = None
    private var createSequence: Int64 = 0
    private let listSource: RuleListSource
    private let listState = CjguiComposableUiVirtualListState()
    private let listViewport = CjguiComposableUiScrollViewport()
    // U2 surface: the "更多" anchored menu and the same searchable-record
    // dialog the macOS app presents. The panel owns presentation only; the
    // rule domain below stays the single writer.
    private let searchPanel = CjguiSearchableSelectionPanel("rule-record-search")
    private var moreMenuOpen = false
    // Surface transitions are applied on the next owner turn, after the
    // input turn that asked for them has settled. Opening the menu from the
    // same activation that created it raced the click's candidate
    // cancellation and could leave the layer unaccepted.
    private var pendingSurface = ""
    private var panelWasOpen = false
    private var lastQueryChanges: Int64 = 0
    private var originalRecordVersion: Int64 = -1
    private var originalSelectedLabel = ""

    init(domain: CjguiRuleSetEditingDomain, path: String, status: String) {
        this.listSource = RuleListSource(domain)
        this.domain = domain
        this.pathInput = path
        this.status = status
    }

    public func bindWindow(window: CjguiComposableUiWindow): Unit {
        this.windowValue = Some(window)
    }

    public func uiSceneVersion(): Int64 {
        return this.domain.version() + this.domain.selectedDraftVersion() + this.localRevision +
            this.searchPanel.revision() + (if (this.moreMenuOpen) { 991 } else { 0 })
    }

    public func beginSceneRefresh(): Bool {
        return true
    }

    public func prepareSceneRefresh(): Bool {
        return true
    }

    public func commitSceneRefresh(): Unit {}

    public func rollbackSceneRefresh(): Unit {}

    /// The reusable search panel contributes its scoped arrow/enter/escape
    /// keys while open; the application contributes the one Ctrl+K (⌘K on
    /// macOS) entry that opens it, plus the menu's own Escape dismissal.
    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        let commands = this.searchPanel.commands()
        if (this.searchPanel.isOpen()) {
            return commands
        }
        // The entry targets the always-present base "查找" button, whose own
        // activation opens the dialog. The same command is valid whether or
        // not the "更多" menu is open; the menu never owns the shortcut.
        commands.add(CjguiComposableUiCommand("rule-set.find-record",
            CjguiComposableUiNodeReference.manual(NODE_FIND), "查找规则",
            CjguiComposableUiShortcut("k"), "Edit", 2, true, false))
        return commands
    }

    // ---- projection -----------------------------------------------------

    public func buildUi(): CjguiComposableUiNode {
        let selected = this.domain.selectedRecordId()
        this.listState.setSelectedKey(if (selected >= 0) { "rule-${selected}" } else { "" })
        let root = cjguiComposableVertical(0, "rule-set-root",
            CjguiComposableUiStyle(padding: 18, gap: 12, growX: 1, growY: 1,
                background: CjguiComposableUiColor(0.97, 0.98, 0.99, 1.0)))
        root.add(cjguiComposableText(NODE_TITLE, "rule-set-title", "CJGUI Linux 规则集",
            CjguiComposableUiStyle(fontSize: 24.0, fontWeight: 700,
                textColor: CjguiComposableUiColor(0.08, 0.10, 0.14, 1.0))))
        root.add(cjguiComposableText(7, "rule-set-caption",
            "同一 CjguiRuleSetEditingDomain：新建、编辑、应用、撤销/重做、原子保存与从磁盘重开。",
            CjguiComposableUiStyle(fontSize: 12.0,
                textColor: CjguiComposableUiColor(0.30, 0.33, 0.38, 1.0))))
        root.add(this.buildPathRow())
        let content = cjguiComposableHorizontal(8, "rule-set-content",
            CjguiComposableUiStyle(gap: 14, growX: 1, growY: 1,
                alignY: CJGUI_COMPOSABLE_UI_ALIGN_STRETCH))
        content.add(this.buildRuleList())
        content.add(this.buildEditor())
        root.add(content)
        root.add(this.buildActions())
        root.add(cjguiComposableText(NODE_STATUS, "rule-set-status", this.statusLine(),
            CjguiComposableUiStyle(fontSize: 12.0, fixedHeight: 22,
                textColor: CjguiComposableUiColor(0.25, 0.28, 0.33, 1.0))))
        let host = cjguiComposableLayerHost(NODE_LAYER_HOST, "rule-set-layer-host",
            CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(root)
        if (this.moreMenuOpen) {
            let menu = cjguiComposableAnchoredLayer(NODE_MENU_LAYER, "rule-set-more-menu-view",
                MORE_MENU_LAYER, "menu", "rule-set-more", NODE_MORE,
                CjguiComposableUiStyle(fixedWidth: 220, padding: 6, gap: 4,
                    background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
                    border: CjguiComposableUiColor(0.55, 0.58, 0.62, 1.0), borderWidth: 1))
            menu.add(cjguiComposableButton(NODE_MENU_FIND, "rule-set-menu-find",
                "查找规则  Ctrl+K", "MENU_FIND", -1, ruleSetButtonStyle(false)))
            menu.add(cjguiComposableButton(NODE_MENU_CLOSE, "rule-set-menu-close",
                "关闭菜单  Esc", "MENU_CLOSE", -1, ruleSetButtonStyle(false)))
            host.add(menu)
        }
        return this.searchPanel.attachTo(host, CjguiComposableUiTheme.beaconDark())
    }

    private func buildPathRow(): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(9, "rule-set-path-row", CjguiComposableUiStyle(gap: 8))
        row.add(cjguiComposableTextInput(NODE_PATH, "rule-set-path", "规则文件",
            this.pathInput, -1,
            CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 30, growX: 1, padding: 6,
                background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0),
                textColor: CjguiComposableUiColor(0.10, 0.12, 0.16, 1.0),
                border: CjguiComposableUiColor(0.55, 0.58, 0.62, 1.0), borderWidth: 1)))
        row.add(cjguiComposableButton(NODE_OPEN, "rule-set-open", "打开", "OPEN", -1,
            ruleSetButtonStyle(false)))
        row.add(cjguiComposableButton(NODE_SAVE, "rule-set-save", "保存", "SAVE", -1,
            ruleSetButtonStyle(true)))
        return row
    }

    private func buildRuleList(): CjguiComposableUiNode {
        // Virtualized: 1,000 rules still materialize only the visible rows, so
        // the scene stays far below the 1,024-node cap and the list scrolls.
        let column = cjguiComposableVertical(NODE_LIST, "rule-set-list",
            CjguiComposableUiStyle(fixedWidth: 300, gap: 6, padding: 10, growY: 1,
                background: CjguiComposableUiColor(0.90, 0.92, 0.95, 1.0)))
        let count = this.domain.snapshot().records.size
        let title = if (count == 0) { "规则（点击选择）" } else { "规则（点击选择，共 ${count} 条）" }
        column.add(cjguiComposableText(10, "rule-set-list-title", title,
            CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 22,
                textColor: CjguiComposableUiColor(0.20, 0.23, 0.28, 1.0))))
        if (count == 0) {
            column.add(cjguiComposableText(11, "rule-set-empty", "还没有规则，点新增创建一条",
                CjguiComposableUiStyle(fontSize: 12.0, fixedHeight: 24,
                    textColor: CjguiComposableUiColor(0.40, 0.43, 0.48, 1.0))))
            return column
        }
        // The virtual list shares its viewport with the scrollbar so a wheel
        // gesture, the bar and a key reveal all move the same accepted offset.
        let row = cjguiComposableHorizontal(43, "rule-set-list-row",
            CjguiComposableUiStyle(gap: 4, fixedHeight: 470, growX: 1))
        row.add(cjguiComposableVirtualList(41, "rule-set-list-view", 42,
            this.listViewport, this.listSource, this.listState, 30, 6, 4,
            CjguiComposableUiStyle(growX: 1, fixedHeight: 470)))
        row.add(cjguiComposableScrollBar(44, "rule-set-list-scrollbar", this.listViewport, 10))
        column.add(row)
        return column
    }
    private func buildEditor(): CjguiComposableUiNode {
        let editor = cjguiComposableVertical(NODE_EDITOR, "rule-set-editor",
            CjguiComposableUiStyle(gap: 8, padding: 12, growX: 1, growY: 1,
                background: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)))
        let selected = this.domain.selectedRecordId()
        if (selected < 0) {
            editor.add(cjguiComposableText(12, "rule-set-editor-empty", "选择左侧的一条规则以编辑草稿",
                CjguiComposableUiStyle(fontSize: 13.0, fixedHeight: 26,
                    textColor: CjguiComposableUiColor(0.40, 0.43, 0.48, 1.0))))
            return editor
        }
        let form = this.domain.formSnapshot()
        let draft = if (form.draftVersion > 0) { "草稿 v${form.draftVersion}" } else { "无未应用草稿" }
        editor.add(cjguiComposableText(13, "rule-set-editor-title", "编辑规则 #${selected} · ${draft}",
            CjguiComposableUiStyle(fontSize: 15.0, fontWeight: 600, fixedHeight: 24,
                textColor: CjguiComposableUiColor(0.10, 0.12, 0.16, 1.0))))
        for (field in form.allFields()) {
            let fieldLabel = if (field.fieldId == "label") {
                "规则名称"
            } else if (field.fieldId == "enabled") {
                "启用规则"
            } else if (field.fieldId == "retentionCount") {
                "保留天数"
            } else if (field.fieldId == "excludedType") {
                "排除类型"
            } else if (field.fieldId == "notes") {
                "备注说明"
            } else {
                field.fieldId
            }
            let label = fieldLabel + (if (field.validationError.size > 0) {
                " · ${field.validationError}"
            } else { "" })
            if (field.fieldId == "enabled") {
                editor.add(cjguiComposableBooleanInput(NODE_ENABLED, "rule-field-enabled", label,
                    field.draftText == "true", field.resourceId, ruleSetFieldStyle()))
            } else if (field.fieldId == "retentionCount") {
                editor.add(cjguiComposableIntegerInput(NODE_RETENTION, "rule-field-retention", label,
                    field.draftText, field.resourceId, ruleSetFieldStyle()))
            } else {
                let nodeId = if (field.fieldId == "label") {
                    NODE_LABEL
                } else if (field.fieldId == "excludedType") {
                    NODE_EXCLUDED
                } else {
                    NODE_NOTES
                }
                editor.add(cjguiComposableTextInput(nodeId, "rule-field-${field.fieldId}", label,
                    field.draftText, field.resourceId, ruleSetFieldStyle()))
            }
        }
        return editor
    }

    private func buildActions(): CjguiComposableUiNode {
        let row = cjguiComposableHorizontal(14, "rule-set-actions", CjguiComposableUiStyle(gap: 8))
        row.add(cjguiComposableButton(NODE_NEW, "rule-set-new", "新增", "NEW", -1, ruleSetButtonStyle(true)))
        row.add(cjguiComposableButton(NODE_APPLY, "rule-set-apply", "应用草稿", "APPLY", -1,
            ruleSetButtonStyle(true), enabled: this.domain.selectedRecordId() >= 0))
        row.add(cjguiComposableButton(NODE_UNDO, "rule-set-undo", "撤销", "UNDO", -1, ruleSetButtonStyle(false)))
        row.add(cjguiComposableButton(NODE_REDO, "rule-set-redo", "重做", "REDO", -1, ruleSetButtonStyle(false)))
        row.add(cjguiComposableButton(NODE_FIND, "rule-set-find", "查找", "FIND", -1, ruleSetButtonStyle(false)))
        row.add(cjguiComposableButton(NODE_MORE, "rule-set-more", "更多", "MORE", -1, ruleSetButtonStyle(false)))
        row.add(cjguiComposableButton(NODE_CLOSE, "rule-set-close", "关闭", "CLOSE", -1, ruleSetButtonStyle(false)))
        return row
    }

    // ---- U2 surfaces: menu, search dialog, focus return ------------------

    private func closeMoreMenu(reason: String): Unit {
        if (!this.moreMenuOpen) {
            return
        }
        this.moreMenuOpen = false
        this.localRevision += 1
        println("RULE_SET_MENU_CLOSED reason=${reason}")
        getStdOut().flush()
    }

    private func openMoreMenu(): Unit {
        if (this.moreMenuOpen) {
            return
        }
        this.moreMenuOpen = true
        this.localRevision += 1
        println("RULE_SET_MENU_OPEN anchor=rule-set-more layer=${MORE_MENU_LAYER}")
        getStdOut().flush()
    }

    /// Apply one requested surface transition after the input turn settled.
    /// The next refresh then sees a stable accepted scene (no click/candidate
    /// cancellation racing the opening layer).
    private func applyPendingSurface(window: CjguiComposableUiWindow): Unit {
        let pending = this.pendingSurface
        if (pending.size == 0) {
            return
        }
        this.pendingSurface = ""
        if (pending == "menu-open") {
            this.openMoreMenu()
        } else if (pending == "menu-close") {
            this.closeMoreMenu("menu-row")
        } else if (pending == "find") {
            this.openSearchPanel()
        }
        window.requestRefresh()
    }

    private func openSearchPanel(): Unit {
        let items = ArrayList<CjguiSearchableSelectionItem>()
        let snapshot = this.domain.snapshot()
        for (record in snapshot.records) {
            let enabledLabel = if (record.enabled) { "已启用" } else { "已停用" }
            items.add(CjguiSearchableSelectionItem("${record.id}", record.label,
                detail: "保留 ${record.retentionCount} 天 · ${enabledLabel} · 排除 ${record.excludedType}",
                keywords: record.excludedType))
        }
        if (items.size == 0) {
            this.status = "没有可查找的规则；请先新增"
            this.localRevision += 1
            return
        }
        this.originalRecordVersion = this.domain.version()
        this.originalSelectedLabel = this.selectedRecordLabel()
        this.lastQueryChanges = 0
        // Opening from the menu dismisses the menu in the same candidate, so
        // the durable return bookmark is the base "更多" anchor, not the menu
        // row that is about to disappear.
        let returnTarget = if (this.moreMenuOpen) {
            CjguiComposableUiNodeReference.manual(NODE_MORE)
        } else {
            match (this.windowValue) {
                case Some(window) => window.editingFocusReference() ?? window.focusedNodeReference() ??
                    CjguiComposableUiNodeReference.manual(NODE_MORE)
                case None => CjguiComposableUiNodeReference.manual(NODE_MORE)
            }
        }
        this.searchPanel.open("查找规则", items, returnTarget,
            hint: "输入名称筛选；↑ ↓ 选择，Enter 定位，Esc 取消")
        this.moreMenuOpen = false
        this.localRevision += 1
        println("RULE_SET_SEARCH_OPENED opener=${this.searchPanel.openerKey()} records=${items.size} " +
            "version=${this.domain.version()}")
        getStdOut().flush()
    }

    /// Called after each normal window turn. A confirmed record is selected
    /// only after the modal layer closed AND focus restoration finished;
    /// cancellation consumes no business action and returns focus to the
    /// control that opened the panel.
    public func finishPanelAction(window: CjguiComposableUiWindow): Unit {
        this.applyPendingSurface(window)
        if (let Some(item) <- this.searchPanel.takeConfirmed(window)) {
            match (Int64.tryParse(item.key)) {
                case Some(recordId) =>
                    let result = this.domain.selectRecordFromHuman(recordId)
                    this.status = if (result.applied) {
                        "已定位规则：${item.title}"
                    } else {
                        "定位未应用：${result.reason}"
                    }
                case None =>
                    this.status = "定位未应用：记录标识无效"
            }
            this.localRevision += 1
            println("RULE_SET_SEARCH_CONFIRMED key=${item.key} focus=${window.windowProgress().focusedControlId}")
            getStdOut().flush()
            window.requestRefresh()
        }
        let failure = this.searchPanel.takeConfirmationFailure()
        if (failure.size > 0) {
            this.status = "焦点恢复失败，未执行查找操作：${failure}"
            this.localRevision += 1
            println("RULE_SET_SEARCH_RETURN_FAILED state=${failure}")
            getStdOut().flush()
            window.requestRefresh()
        }
        if (this.panelWasOpen && !this.searchPanel.isOpen()) {
            println("RULE_SET_SEARCH_CLOSED reason=${this.searchPanel.closeReason()} " +
                "query=[${this.searchPanel.query()}] query_changes=${this.searchPanel.queryChangeCount()} " +
                "focus=${window.windowProgress().focusedControlId} " +
                "records=${this.domain.snapshot().records.size} version=${this.domain.version()}")
            getStdOut().flush()
        }
        this.panelWasOpen = this.searchPanel.isOpen()
    }

    private func statusLine(): String {
        return "${this.status}｜${this.domain.status}｜v${this.domain.version()} 已应用 v${this.domain.appliedCollectionRevision()}"
    }

    private func selectedRecordLabel(): String {
        let selected = this.domain.selectedRecordId()
        if (selected < 0) {
            return ""
        }
        let index = this.domain.collectionIndexForResourceId(selected)
        if (index < 0) {
            return ""
        }
        return this.domain.collectionItemAt(index).title
    }

    // ---- intents --------------------------------------------------------

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (getVariable("CJGUI_U2_TRACE").isSome()) {
            println("RULE_SET_EVENT kind=${event.eventKind} node=${event.node.nodeId} " +
                "action=[${event.node.actionName}] text=[${event.text}] menu=${this.moreMenuOpen} " +
                "panel=${this.searchPanel.isOpen()}")
            getStdOut().flush()
        }
        // Linux routes Escape to the focused layer node as DISMISS_LAYER (36)
        // when no shortcut declaration matched; treat it as the panel/menu
        // Escape and keep the same dismissal and focus-return path.
        if (event.eventKind == 36 && event.text.startsWith("escape")) {
            if (this.searchPanel.isOpen()) {
                this.searchPanel.cancel()
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            if (this.moreMenuOpen) {
                this.closeMoreMenu("escape_dismiss_layer")
                return CjguiComposableUiDispatchResult(true)
            }
        }
        // An open searchable-record layer owns its own query/keys/pointer.
        if (let Some(panelResult) <- this.searchPanel.applyUiEvent(event)) {
            if (this.searchPanel.queryChangeCount() > this.lastQueryChanges) {
                this.lastQueryChanges = this.searchPanel.queryChangeCount()
                let selectedLabel = this.selectedRecordLabel()
                println("RULE_SET_SEARCH_QUERY count=${this.lastQueryChanges} " +
                    "query=[${this.searchPanel.query()}] results=${this.searchPanel.resultCount()} " +
                    "records=${this.domain.snapshot().records.size} version=${this.domain.version()} " +
                    "original_version=${this.originalRecordVersion} original_label=[${this.originalSelectedLabel}] " +
                    "selected_label=[${selectedLabel}]")
                getStdOut().flush()
            }
            this.localRevision += 1
            return panelResult
        }
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED) {
            let nodeId = event.node.nodeId
            if (nodeId == NODE_PATH) {
                this.pathInput = event.text
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(true)
            }
            let resourceId = if (nodeId == NODE_LABEL) {
                CjguiRuleSetEditingDomain.formLabelResourceId
            } else if (nodeId == NODE_RETENTION) {
                CjguiRuleSetEditingDomain.formRetentionResourceId
            } else if (nodeId == NODE_EXCLUDED) {
                CjguiRuleSetEditingDomain.formExcludedTypeResourceId
            } else if (nodeId == NODE_NOTES) {
                CjguiRuleSetEditingDomain.formNotesResourceId
            } else if (nodeId == NODE_ENABLED) {
                CjguiRuleSetEditingDomain.formEnabledResourceId
            } else {
                -1
            }
            if (resourceId < 0) {
                return CjguiComposableUiDispatchResult(false)
            }
            if (nodeId == NODE_ENABLED) {
                let result = this.domain.editBooleanFromHuman(resourceId, event.text == "true")
                this.status = if (result.applied) { "启用状态已更新" } else { "启用状态未更新：${result.reason}" }
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(result.applied)
            }
            let result = this.domain.editTextFromHuman(resourceId, event.text, event.selectionStart,
                event.selectionEnd)
            this.status = if (result.applied) { "草稿已更新" } else { "草稿未更新：${result.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (event.eventKind == 35 && event.text == "escape" && this.moreMenuOpen) {
            this.closeMoreMenu("escape")
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind != CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE) {
            return CjguiComposableUiDispatchResult(false)
        }
        let nodeId = event.node.nodeId
        let action = event.node.actionName
        // Scoped command entries arrive as activations on their declared
        // target; the menu/view buttons arrive with their own action names.
        if (action == "FIND" || action == "MENU_FIND" || action == "rule-set.find-record" ||
            action == "rule-set.menu-find" || nodeId == NODE_FIND || nodeId == NODE_MENU_FIND) {
            this.pendingSurface = "find"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        if (action == "MENU_CLOSE" || action == "rule-set.close-more-menu" ||
            nodeId == NODE_MENU_CLOSE) {
            this.pendingSurface = "menu-close"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        if (action == "MORE" || nodeId == NODE_MORE) {
            this.pendingSurface = "menu-open"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(true)
        }
        if (nodeId >= RULE_ROW_BASE && nodeId < RULE_ROW_BASE + 1000) {
            let selected = this.domain.selectRecordFromHuman(event.node.resourceId)
            this.status = if (selected.applied) { "已选择规则 #${event.node.resourceId}" } else { "选择未生效：${selected.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(selected.applied)
        }
        if (nodeId == NODE_ENABLED) {
            let current = this.domain.formSnapshot().fieldForResourceId(
                CjguiRuleSetEditingDomain.formEnabledResourceId).draftText == "true"
            let result = this.domain.editBooleanFromHuman(CjguiRuleSetEditingDomain.formEnabledResourceId, !current)
            this.status = if (result.applied) { "启用状态已更新" } else { "启用状态未更新：${result.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (nodeId == NODE_NEW) {
            this.createSequence += 1
            let label = "新规则 ${this.createSequence}"
            let created = this.domain.createRecordFromHuman(label, true, 30, "临时文件",
                "rule-set-human-${this.createSequence}")
            this.status = if (created.applied) { "已新增：${label}" } else { "新增未生效：${created.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(created.applied)
        }
        if (nodeId == NODE_APPLY) {
            let result = this.domain.applySelectedDraftFromHuman(this.domain.selectedDraftVersion())
            this.status = if (result.applied) { "草稿已应用 v${this.domain.version()}" } else { "应用未生效：${result.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (nodeId == NODE_UNDO || nodeId == NODE_REDO) {
            let result = if (nodeId == NODE_UNDO) { this.domain.undoFromHuman() } else { this.domain.redoFromHuman() }
            this.status = if (result.applied) {
                if (nodeId == NODE_UNDO) { "已撤销" } else { "已重做" }
            } else {
                "无${if (nodeId == NODE_UNDO) { "可撤销" } else { "可重做" }}操作"
            }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(result.applied)
        }
        if (nodeId == NODE_SAVE) {
            if (this.pathInput.size == 0) {
                this.status = "保存需要先在路径栏填写规则文件"
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(false)
            }
            let saved = this.domain.saveAsFromHuman(this.pathInput)
            this.status = if (saved.applied) { "已保存：${this.pathInput}" } else { "保存未生效：${saved.reason}" }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(saved.applied)
        }
        if (nodeId == NODE_OPEN) {
            if (this.pathInput.size == 0) {
                this.status = "打开需要先在路径栏填写规则文件"
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(false)
            }
            let opened = this.domain.openFromHuman(this.pathInput)
            this.status = if (opened.applied) {
                "已打开：${this.pathInput}（${this.domain.snapshot().records.size} 条规则）"
            } else {
                "打开未生效：${opened.reason}"
            }
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(opened.applied)
        }
        if (nodeId == NODE_CLOSE) {
            if (this.domain.hasUnsavedContent() && this.pathInput.size == 0) {
                this.status = "有未保存内容；先填写路径并保存，或继续编辑"
                this.localRevision += 1
                return CjguiComposableUiDispatchResult(false)
            }
            return CjguiComposableUiDispatchResult(true, shouldClose: true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        if (eventKind == 35 && this.moreMenuOpen) {
            this.closeMoreMenu("escape_fallback")
            return CjguiComposableUiDispatchResult(true)
        }
        // An ordinary button click reports a legal pointer-begin reject; it is
        // not a stale text target and must not overwrite the status line.
        if (eventKind == 27 || eventKind == 31) {
            return CjguiComposableUiDispatchResult(false)
        }
        this.status = "输入目标已失效（node=${nodeId}）；请重新选择规则"
        this.localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        if (this.domain.hasUnsavedContent() && this.pathInput.size == 0) {
            this.status = "关闭被拒绝：有未保存内容且没有保存路径"
            this.localRevision += 1
            return CjguiComposableUiDispatchResult(false)
        }
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

main(args: Array<String>): Int64 {
    var path = ""
    var index: Int64 = 0
    while (index < args.size) {
        let arg = args[index]
        if (arg == "--rules" && index + 1 < args.size && path.size == 0 && args[index + 1].startsWith("/")) {
            index += 1
            path = args[index]
        } else {
            getStdErr().writeln("用法：./run.sh run -- [--rules 绝对路径]")
            return 2
        }
        index += 1
    }
    let domain = CjguiRuleSetEditingDomain()
    var status = "新建规则集；点“新增”创建第一条规则"
    if (path.size > 0 && exists(path)) {
        let opened = domain.openFromHuman(path)
        status = if (opened.applied) {
            "已从磁盘打开：${path}（${domain.snapshot().records.size} 条规则）"
        } else {
            "打开失败：${opened.reason}"
        }
    } else if (path.size > 0) {
        status = "新规则集（文件尚不存在：${path}）；点“新增”创建第一条规则"
    }
    let controller = RuleSetController(domain, path, status)
    let host = cjguiCreatePlatformApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Linux 规则集", 1000u32, 760u32))
    let window = host.window()
    controller.bindWindow(window)
    // Public descriptor: an authorized client reads the same rule set and may
    // invoke the declared actions; the human keeps the same window.
    let connection = CjguiSharedOperationExternalConnection(domain, ruleSetLocalAuthorization(), domain, window)
    if (!connection.enableTargetedContextReads(domain) ||
        !host.attachExternalConnection(connection) || !host.start()) {
        host.close()
        return 1
    }
    println("CJGUI_RULE_SET_READY records=${domain.snapshot().records.size} path=${path}")
    if (let Some(info) <- connection.connectionInfo()) {
        println("CJGUI_RULE_SET_DESCRIPTOR ${info.descriptorPath}")
        println("CJGUI_RULE_SET_PROTOCOL ${info.protocol}")
        if (let Some(descriptorFile) <- getVariable("CJGUI_DESCRIPTOR_FILE")) {
            try {
                File.writeTo(Path(descriptorFile), "${info.descriptorPath}\n".toArray())
            } catch (_) {
                println("CJGUI_DESCRIPTOR_FILE_FAILED")
            }
        }
    } else {
        println("CJGUI_RULE_SET_DESCRIPTOR unavailable")
    }
    getStdOut().flush()
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
        if (host.isOpen()) {
            controller.finishPanelAction(window)
        }
    }
    println("CJGUI_RULE_SET_CLOSED version=${domain.version()} records=${domain.snapshot().records.size}")
    getStdOut().flush()
    host.close()
    return 0
}
