package cjgui_rule_set_window_app

import cjgui.*
import cjgui_rule_set_application.*
import std.fs.*
import std.env.getVariable
import std.unittest.*
import std.unittest.testmacro.*

// Wave 14B D02: RuleSet window save transaction, unified close coordinator and
// U2 popup semantics. Every case uses the shipping controller; no test-only
// mutation of the domain/session is fabricated.

private func wave14RuleWindowFind(node: CjguiComposableUiNode,
    semanticId: String): ?CjguiComposableUiNode {
    if (node.semanticId == semanticId) { return Some(node) }
    for (child in node.children()) {
        if (let Some(found) <- wave14RuleWindowFind(child, semanticId)) { return Some(found) }
    }
    return None
}

private func wave14RuleWindowFindKey(node: CjguiComposableUiNode,
    semanticKey: String): ?CjguiComposableUiNode {
    if (node.semanticKey == semanticKey) { return Some(node) }
    for (child in node.children()) {
        if (let Some(found) <- wave14RuleWindowFindKey(child, semanticKey)) { return Some(found) }
    }
    return None
}

private func wave14RuleWindowLayout(node: CjguiComposableUiNode): CjguiComposableUiLayoutNode {
    let bounds = CjguiComposableUiRect(0, 0, 120, 30)
    return CjguiComposableUiLayoutNode(node, bounds, bounds)
}

private func wave14RuleWindowApply(controller: CjguiRuleSetComposableController,
    semanticId: String, kind: Int64, text!: String = ""): Bool {
    let node = wave14RuleWindowFind(controller.buildUi(), semanticId).getOrThrow()
    return controller.applyUiEvent(CjguiComposableUiEvent(wave14RuleWindowLayout(node), kind, text, 0, 0,
        controller.uiSceneVersion())).didApply
}

private func wave14RuleWindowApplyNode(controller: CjguiRuleSetComposableController,
    node: CjguiComposableUiNode, kind: Int64, text!: String = ""): Bool {
    return controller.applyUiEvent(CjguiComposableUiEvent(wave14RuleWindowLayout(node), kind, text, 0, 0,
        controller.uiSceneVersion())).didApply
}

private func wave14RuleWindowCommit(region: CjguiRuleSetGeneratedRegion): Unit {
    @Assert(region.beginSceneRefresh(), true)
    let _ = region.buildSection(CjguiComposableUiTheme.paperLight(), CjguiComposableUiStyle())
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
}

private func wave14RuleWindowSavedDomain(path: Path, records: Int64): CjguiRuleSetEditingDomain {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    var index: Int64 = 1
    while (index <= records) {
        @Assert(domain.createRecordFromHuman("Rule${index}", true, 7, "cache",
            "wave14-window-${index}").applied, true)
        index += 1
    }
    @Assert(domain.saveAsFromHuman(path.toString()).applied, true)
    return domain
}

private func wave14RuleWindowSeedController(domain: CjguiRuleSetEditingDomain):
    (CjguiRuleSetComposableController, String) {
    let controller = CjguiRuleSetComposableController(domain)
    let seeded = controller.ensureDefaultGeneratedDetail()
    @Assert(seeded.startsWith("submitted:"), true)
    let region = controller.generatedUiRegion()
    wave14RuleWindowCommit(region)
    let adopted = controller.settleDefaultSeedBaseline()
    @Assert(adopted.startsWith("adopted:"), true)
    return (controller, adopted)
}

// ---------------------------------------------------------------------------
// Packet 1 · blue Save transaction
// ---------------------------------------------------------------------------

@Test
func testWave14RuleWindowBlueSaveAppliesDraftsAndPersistsOneSnapshot(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(path, 1)
        let recordId = domain.selectedRecordId()
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "Rule 14B", 0, 7).applied, true)
        @Assert(domain.hasUnappliedDrafts(), true)
        let controller = CjguiRuleSetComposableController(domain)
        // ONLY the blue Save: no explicit 应用 click.
        @Assert(wave14RuleWindowApply(controller, "save", 27), true)
        @Assert(domain.hasUnappliedDrafts(), false)
        @Assert(domain.snapshot().recordById(recordId).label, "Rule 14B")
        @Assert(domain.snapshot().isSaved, true)
        let reloaded = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(reloaded.openFromHuman(path.toString()).applied, true)
        @Assert(reloaded.snapshot().recordById(recordId).label, "Rule 14B")
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowBlueSaveRefusesInvalidDraftAndFocusesRecordField(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(path, 2)
        let original = String.fromUtf8(File.readFrom(path))
        // The first issue is on the NON-selected record; the second dirty
        // record is legal and must also stay unapplied after the refusal.
        @Assert(domain.selectRecordFromHuman(1).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(2,
            CjguiRuleSetEditingDomain.formLabelResourceId, "", 0, 0).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(1,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "3", 0, 1).applied, true)
        let controller = CjguiRuleSetComposableController(domain)
        @Assert(wave14RuleWindowApply(controller, "save", 27), false)
        @Assert(controller.lastSaveFocus(), "2:label")
        @Assert(domain.selectedRecordId(), 2)
        @Assert(controller.inputNoticeText().contains("规则名称"), true)
        @Assert(controller.inputNoticeText().contains("草稿与磁盘原件保留"), true)
        @Assert(domain.formSnapshotForRecord(2).getOrThrow()
            .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "")
        @Assert(domain.formSnapshotForRecord(2).getOrThrow()
            .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).appliedValue.displayText(), "Rule2")
        @Assert(domain.formSnapshotForRecord(1).getOrThrow()
            .fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "3")
        @Assert(domain.formSnapshotForRecord(1).getOrThrow()
            .fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).appliedValue.integerValue, 7)
        @Assert(domain.snapshot().recordById(1).label, "Rule1")
        @Assert(domain.snapshot().recordById(2).label, "Rule2")
        @Assert(String.fromUtf8(File.readFrom(path)), original)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowBlueSaveWithoutPathRefusesAndSaveAsTransactionPersists(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("Draft", true, 7, "cache", "wave14-save-as").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "Draft 14B", 0, 8).applied, true)
        let controller = CjguiRuleSetComposableController(domain)
        // No current file: the blue Save refuses by name and keeps the draft.
        @Assert(wave14RuleWindowApply(controller, "save", 27), false)
        @Assert(controller.inputNoticeText().contains("还没有规则文件路径"), true)
        @Assert(domain.hasUnappliedDrafts(), true)
        // The file-path draft then the explicit 另存为 command: the same
        // transaction validates/applies the draft and writes one snapshot.
        let pathNode = CjguiComposableUiNode(390, "file-path", CJGUI_COMPOSABLE_UI_TEXT_INPUT,
            "文件路径", "", "", -1, CjguiComposableUiStyle())
        @Assert(wave14RuleWindowApplyNode(controller, pathNode, 28, text: path.toString()), true)
        let saveAsNode = CjguiComposableUiNode(403, "save-as", CJGUI_COMPOSABLE_UI_BUTTON,
            "另存为", "另存为", "SAVE_AS", CjguiRuleSetEditingDomain.ruleSetResourceId,
            CjguiComposableUiStyle())
        @Assert(wave14RuleWindowApplyNode(controller, saveAsNode, 27), true)
        @Assert(domain.hasUnappliedDrafts(), false)
        @Assert(domain.snapshot().isSaved, true)
        let reloaded = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(reloaded.openFromHuman(path.toString()).applied, true)
        @Assert(reloaded.snapshot().recordById(recordId).label, "Draft 14B")
    } finally { remove(directory, recursive: true) }
}

// ---------------------------------------------------------------------------
// Packet 1 · seed provenance and the unified close decision
// ---------------------------------------------------------------------------

@Test
func testWave14RuleWindowUntouchedSeedAdoptsCleanBaselineAndCloses(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(path, 1)
        let (controller, adopted) = wave14RuleWindowSeedController(domain)
        @Assert(adopted.startsWith("adopted:"), true)
        @Assert(controller.seedBaselineState().contains("unsaved=false"), true)
        // No fake UI-save prompt: the untouched software seed is the clean
        // starting UI and never writes an empty path.
        @Assert(controller.requestWindowClose().shouldClose, true)
        @Assert(controller.closePanelActive(), false)
        @Assert(controller.closePanelMessage(), "")
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowModifiedSeedRequiresRealUiSaveAs(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let rulesPath = directory.join("rules.cjgui-rules")
        let uiPath = directory.join("edited.ui.json")
        let domain = wave14RuleWindowSavedDomain(rulesPath, 1)
        let (controller, _) = wave14RuleWindowSeedController(domain)
        let region = controller.generatedUiRegion()
        // A REAL accepted UI edit on the pathless seed surface.
        let edited = "GENERATED_UI_STRUCTURE 1\nNODE 0 board vertical\nNODE 1 title label\n" +
            "PROPERTY 1 title text 已改界面\nEND"
        @Assert(region.submitStructure(edited, region.acceptedStructureVersion()).candidateAccepted, true)
        wave14RuleWindowCommit(region)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closePanelActive(), true)
        @Assert(controller.closePanelMessage().contains("未保存的界面变更"), true)
        @Assert(controller.closePanelMessage().contains("尚未关联界面文件"), true)
        // Empty path is refused visibly; nothing is written to "".
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-save", 27), false)
        @Assert(controller.closePanelMessage().contains("不会向空路径写入"), true)
        @Assert(wave14RuleWindowApply(controller, CJGUI_RULE_SET_CLOSE_UI_PATH_FIELD, 28,
            text: uiPath.toString()), true)
        // The panel save is a REAL Save As to the chosen path.
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-save", 27), true)
        @Assert(cjguiReadUiDocument(uiPath.toString()).ok, true)
        @Assert(cjguiReadUiDocument(uiPath.toString()).structureText.contains("已改界面"), true)
        @Assert(controller.takePendingCloseRequest(), true)
        @Assert(controller.requestWindowClose().shouldClose, true)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowBothAssetsDirtyStayIsolatedAndNoRepeatPrompt(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let rulesPath = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(rulesPath, 1)
        let recordId = domain.selectedRecordId()
        let (controller, _) = wave14RuleWindowSeedController(domain)
        let region = controller.generatedUiRegion()
        let edited = "GENERATED_UI_STRUCTURE 1\nNODE 0 board vertical\nNODE 1 title label\n" +
            "PROPERTY 1 title text 双资产\nEND"
        @Assert(region.submitStructure(edited, region.acceptedStructureVersion()).candidateAccepted, true)
        wave14RuleWindowCommit(region)
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "5", 0, 1).applied, true)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closePanelMessage().contains("界面文档和业务规则"), true)
        @Assert(wave14RuleWindowFind(controller.buildUi(), "rule-ui-close-guard-save").isSome(), true)
        @Assert(wave14RuleWindowFind(controller.buildUi(), "rule-ui-close-guard-rules-save").isSome(), true)
        // Settle ONLY the UI asset: the rules asset stays visible and dirty.
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-discard", 27), true)
        @Assert(controller.closePanelActive(), true)
        @Assert(controller.closePanelMessage().contains("业务规则"), true)
        @Assert(controller.closePanelMessage().contains("界面文档和业务规则"), false)
        @Assert(domain.hasUnsavedContent(), true)
        // An invalid rules save keeps the window open and focuses the field.
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "", 0, 0).applied, true)
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-rules-save", 27), false)
        @Assert(controller.lastSaveFocus(), "${recordId}:label")
        // A repeated close request must NOT resurrect the already-settled UI
        // asset while its fact is unchanged; only rules still asks.
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closeDecisionSummary().contains("uiBlocks=false"), true)
        @Assert(controller.closeDecisionSummary().contains("rulesBlocks=true"), true)
        // Cancel clears every disposition; the next close asks for both again.
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-cancel", 27), true)
        @Assert(controller.closePanelActive(), false)
        @Assert(controller.closeCoordinatorSummary().contains("active=false"), true)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closeDecisionSummary().contains("uiBlocks=true"), true)
        @Assert(controller.closeDecisionSummary().contains("rulesBlocks=true"), true)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowPendingUiTicketAndPreviewBlockClose(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let rulesPath = directory.join("rules.cjgui-rules")
        let uiPath = directory.join("pending.ui.json")
        let domain = wave14RuleWindowSavedDomain(rulesPath, 1)
        let text = "GENERATED_UI_STRUCTURE 1\nNODE 0 board vertical\nNODE 1 title label\n" +
            "PROPERTY 1 title text pending\nEND\n"
        let exported = cjguiExportUiDocument(text[0..text.size - 1])
        @Assert(exported.ok, true)
        File.writeTo(uiPath, exported.text.toArray())
        let controller = CjguiRuleSetComposableController(domain, uiDocument: uiPath.toString())
        let region = controller.generatedUiRegion()
        @Assert(controller.beginStartupUiDocument(uiPath.toString()).submitted, true)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closePanelMessage().contains("结算"), true)
        wave14RuleWindowCommit(region)
        controller.settleStartupDocument()
        @Assert(controller.uiDocumentLoaded(), true)
        @Assert(controller.requestWindowClose().shouldClose, true)
        // A real preview is NOT silently cancelled by close; it blocks until
        // the user explicitly confirms or cancels it.
        let probe = CjguiUiDocumentWorkspace(CjguiComposableUiIdentityScope("rule-set"),
            "ui-document", CjguiGeneratedUiDocumentSession(), controller.generatedUiRegion())
        let previewCommand = probe.commandId(CJGUI_UI_DOCUMENT_ACTION_PREVIEW)
        @Assert(controller.applyUiEvent(CjguiComposableUiEvent(CjguiComposableUiLayoutNode.missing(),
            CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, previewCommand, 0, 0, 0)).didApply, true)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closePanelMessage().contains("预览"), true)
        let cancelCommand = probe.commandId(CJGUI_UI_DOCUMENT_ACTION_CANCEL)
        @Assert(controller.applyUiEvent(CjguiComposableUiEvent(CjguiComposableUiLayoutNode.missing(),
            CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, cancelCommand, 0, 0, 0)).didApply, true)
        @Assert(controller.requestWindowClose().shouldClose, true)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowClosePanelAppliesDraftAndSaves(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let rulesPath = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(rulesPath, 1)
        let recordId = domain.selectedRecordId()
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "关闭时应用", 0, 5).applied, true)
        let controller = CjguiRuleSetComposableController(domain)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closePanelMessage().contains("未应用的规则草稿"), true)
        // The rules close action is the SAME transaction: apply + persist.
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-rules-save", 27), true)
        @Assert(domain.hasUnappliedDrafts(), false)
        @Assert(domain.snapshot().recordById(recordId).label, "关闭时应用")
        @Assert(controller.takePendingCloseRequest(), true)
        @Assert(controller.requestWindowClose().shouldClose, true)
        let reloaded = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(reloaded.openFromHuman(rulesPath.toString()).applied, true)
        @Assert(reloaded.snapshot().recordById(recordId).label, "关闭时应用")
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowLoadedUiSavesToItsAssociatedPathOnClose(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let rulesPath = directory.join("rules.cjgui-rules")
        let uiPath = directory.join("loaded.ui.json")
        let domain = wave14RuleWindowSavedDomain(rulesPath, 1)
        let text = "GENERATED_UI_STRUCTURE 1\nNODE 0 board vertical\nNODE 1 title label\n" +
            "PROPERTY 1 title text loaded\nEND\n"
        let exported = cjguiExportUiDocument(text[0..text.size - 1])
        @Assert(exported.ok, true)
        File.writeTo(uiPath, exported.text.toArray())
        let controller = CjguiRuleSetComposableController(domain, uiDocument: uiPath.toString())
        let region = controller.generatedUiRegion()
        @Assert(controller.beginStartupUiDocument(uiPath.toString()).submitted, true)
        wave14RuleWindowCommit(region)
        controller.settleStartupDocument()
        @Assert(controller.uiDocumentLoaded(), true)
        @Assert(controller.requestWindowClose().shouldClose, true)
        // A real loaded document keeps its file association: a later edit is
        // saved to that SAME path, not to a Save As prompt or an empty path.
        let edited = "GENERATED_UI_STRUCTURE 1\nNODE 0 board vertical\nNODE 1 title label\n" +
            "PROPERTY 1 title text 已改已载入\nEND"
        @Assert(region.submitStructure(edited, region.acceptedStructureVersion()).candidateAccepted, true)
        wave14RuleWindowCommit(region)
        @Assert(controller.requestWindowClose().shouldClose, false)
        @Assert(controller.closeDecisionSummary().contains("uiNeedsPath=false"), true)
        @Assert(wave14RuleWindowApply(controller, "rule-ui-close-guard-save", 27), true)
        @Assert(cjguiReadUiDocument(uiPath.toString()).structureText.contains("已改已载入"), true)
        @Assert(controller.takePendingCloseRequest(), true)
        @Assert(controller.requestWindowClose().shouldClose, true)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowCloseCoordinatorCoversEveryAssetProvenance(): Unit {
    let coordinator = CjguiRuleSetCloseCoordinator()
    @Assert(coordinator.beginAttempt(), true)
    // Untouched seeded UI: accepted digest IS the clean baseline.
    let cleanSeed = CjguiRuleSetCloseState("", "seed-sha", 1, "seed-sha", "idle", false, "none", false,
        4, false, false, "/tmp/rules")
    @Assert(coordinator.evaluate(cleanSeed).canClose, true)
    // Modified seed: pathless authored UI needs a real Save As target.
    let modifiedSeed = CjguiRuleSetCloseState("", "seed-sha", 2, "edited-sha", "idle", true, "none", false,
        4, false, false, "/tmp/rules")
    let seedDecision = coordinator.evaluate(modifiedSeed)
    @Assert(seedDecision.uiBlocks, true)
    @Assert(seedDecision.uiNeedsPath, true)
    @Assert(seedDecision.rulesBlocks, false)
    // Real loaded UI document: a path exists, so Save is offered (no Save As).
    let loadedDirty = CjguiRuleSetCloseState("/tmp/ui.json", "file-sha", 2, "edited-sha", "idle", true,
        "none", false, 4, false, false, "/tmp/rules")
    let loadedDecision = coordinator.evaluate(loadedDirty)
    @Assert(loadedDecision.uiBlocks, true)
    @Assert(loadedDecision.uiNeedsPath, false)
    // Read-only baseline changed after load: the session reports unsaved even
    // though no save path is associated; it must still block.
    let readOnlyChanged = CjguiRuleSetCloseState("", "readonly-sha", 2, "external-sha", "idle", true,
        "none", false, 4, false, false, "/tmp/rules")
    @Assert(coordinator.evaluate(readOnlyChanged).uiBlocks, true)
    // Pending acceptance / preview is a settle-first state, not a save state.
    let pending = CjguiRuleSetCloseState("/tmp/ui.json", "file-sha", 1, "file-sha", "submitted", false,
        "PENDING", true, 4, false, false, "/tmp/rules")
    let pendingDecision = coordinator.evaluate(pending)
    @Assert(pendingDecision.uiBlocks, true)
    @Assert(pendingDecision.uiPending, true)
    let preview = CjguiRuleSetCloseState("/tmp/ui.json", "file-sha", 1, "file-sha", "preview", false,
        "none", false, 4, false, false, "/tmp/rules")
    let previewDecision = coordinator.evaluate(preview)
    @Assert(previewDecision.uiBlocks, true)
    @Assert(previewDecision.uiPending, true)
    // Both assets dirty: both are named, and a UI disposition never settles
    // the independent rules fact.
    let both = CjguiRuleSetCloseState("", "seed-sha", 2, "edited-sha", "idle", true, "none", false,
        8, true, true, "")
    let bothDecision = coordinator.evaluate(both)
    @Assert(bothDecision.uiBlocks, true)
    @Assert(bothDecision.rulesBlocks, true)
    @Assert(bothDecision.message.contains("界面文档和业务规则"), true)
    coordinator.noteUiDiscarded(both)
    let afterUi = coordinator.evaluate(both)
    @Assert(afterUi.uiBlocks, false)
    @Assert(afterUi.rulesBlocks, true)
    @Assert(afterUi.canClose, false)
    // Same UI fact does not re-prompt; a NEW UI accepted version does.
    let uiChangedAgain = CjguiRuleSetCloseState("", "seed-sha", 3, "edited-sha-2", "idle", true, "none",
        false, 8, true, true, "")
    @Assert(coordinator.evaluate(uiChangedAgain).uiBlocks, true)
    // Discard the rules asset too: the unchanged UI disposition still holds,
    // so one completed disposition per asset closes without another prompt.
    coordinator.noteRulesDiscarded(both)
    @Assert(coordinator.evaluate(both).canClose, true)
    coordinator.cancelAttempt()
    @Assert(coordinator.attemptActive(), false)
    @Assert(coordinator.evaluate(both).uiBlocks, true)
    @Assert(coordinator.evaluate(both).rulesBlocks, true)
}

// ---------------------------------------------------------------------------
// Packet 2 · U2 popup semantics
// ---------------------------------------------------------------------------

@Test
func testWave14RuleWindowMoreMenuDeclaresNamedPopupSemantics(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(path, 1)
        let controller = CjguiRuleSetComposableController(domain)
        let closed = controller.buildUi()
        let closedTrigger = wave14RuleWindowFind(closed, "open-rule-set-menu").getOrThrow()
        @Assert(closedTrigger.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON)
        @Assert(closedTrigger.semanticKey, CJGUI_RULE_SET_MORE_TRIGGER_KEY)
        @Assert(closedTrigger.semanticLabel, "更多")
        @Assert(closedTrigger.semanticExpandable, true)
        @Assert(closedTrigger.semanticExpanded, false)
        @Assert(wave14RuleWindowFind(closed, "rule-set-menu").isSome(), false)
        // A genuine value selector is a POPUP_BUTTON, not a menu button.
        let selectTrigger = wave14RuleWindowFind(closed, "rule-enabled-trigger").getOrThrow()
        @Assert(selectTrigger.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_POPUP_BUTTON)
        @Assert(selectTrigger.semanticKey, "rules-enabled-select")
        @Assert(selectTrigger.semanticExpandable, true)
        @Assert(selectTrigger.semanticExpanded, false)
        @Assert(wave14RuleWindowApply(controller, "rule-enabled-trigger", 27), true)
        @Assert(wave14RuleWindowFind(controller.buildUi(), "rule-enabled-trigger")
            .getOrThrow().semanticExpanded, true)
        // Close the value popup before exercising the action menu.
        @Assert(wave14RuleWindowApply(controller, "rule-enabled-trigger", 27), true)
        @Assert(wave14RuleWindowFind(controller.buildUi(), "rule-enabled-trigger")
            .getOrThrow().semanticExpanded, false)
        @Assert(wave14RuleWindowApply(controller, "open-rule-set-menu", 27), true)
        let opened = controller.buildUi()
        let openTrigger = wave14RuleWindowFind(opened, "open-rule-set-menu").getOrThrow()
        @Assert(openTrigger.semanticExpanded, true)
        let menu = wave14RuleWindowFind(opened, "rule-set-menu").getOrThrow()
        @Assert(menu.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
        @Assert(menu.semanticKey, CJGUI_RULE_SET_MORE_MENU_KEY)
        @Assert(menu.semanticParentKey, CJGUI_RULE_SET_MORE_TRIGGER_KEY)
        @Assert(menu.semanticLabel, CJGUI_RULE_SET_MORE_MENU_LABEL)
        for (key in ["rules-more-delete", "rules-more-undo", "rules-more-redo", "rules-more-new",
            "rules-more-discard", "rules-more-editor", "rules-more-presentation", "rules-more-beacon",
            "rules-more-close"]) {
            let item = wave14RuleWindowFindKey(opened, key).getOrThrow()
            @Assert(item.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM)
            @Assert(item.semanticParentKey, CJGUI_RULE_SET_MORE_MENU_KEY)
        }
        // Nested menu inside the edit dialog: the second `更多` is another menu
        // button whose submenu names the SAME opener key.
        @Assert(wave14RuleWindowApply(controller, "open-rule-set-editor", 27), true)
        let dialog = controller.buildUi()
        let dialogTrigger = wave14RuleWindowFind(dialog, "dialog-more").getOrThrow()
        @Assert(dialogTrigger.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_BUTTON)
        @Assert(dialogTrigger.semanticKey, CJGUI_RULE_SET_DIALOG_MORE_TRIGGER_KEY)
        @Assert(dialogTrigger.semanticExpanded, false)
        @Assert(wave14RuleWindowApply(controller, "dialog-more", 27), true)
        let nested = controller.buildUi()
        @Assert(wave14RuleWindowFind(nested, "dialog-more").getOrThrow().semanticExpanded, true)
        let submenu = wave14RuleWindowFind(nested, "rule-dialog-menu").getOrThrow()
        @Assert(submenu.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU)
        @Assert(submenu.semanticKey, CJGUI_RULE_SET_DIALOG_MORE_MENU_KEY)
        @Assert(submenu.semanticParentKey, CJGUI_RULE_SET_DIALOG_MORE_TRIGGER_KEY)
        let subItem = wave14RuleWindowFindKey(nested, "rules-dialog-more-presentation").getOrThrow()
        @Assert(subItem.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_MENU_ITEM)
        @Assert(subItem.semanticParentKey, CJGUI_RULE_SET_DIALOG_MORE_MENU_KEY)
    } finally { remove(directory, recursive: true) }
}

@Test
func testWave14RuleWindowFindActionAndCommandOpenTheNamedSearchDialog(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("rules.cjgui-rules")
        let domain = wave14RuleWindowSavedDomain(path, 3)
        let controller = CjguiRuleSetComposableController(domain)
        let findButton = wave14RuleWindowFind(controller.buildUi(), "open-record-search").getOrThrow()
        @Assert(findButton.semanticRole, CJGUI_COMPOSABLE_UI_SEMANTIC_BUTTON)
        @Assert(findButton.semanticKey, CJGUI_RULE_SET_FIND_OPENER_KEY)
        @Assert(findButton.semanticLabel, CJGUI_RULE_SET_FIND_OPENER_LABEL)
        var commandFound = false
        for (command in controller.candidateSceneCommands()) {
            if (command.id == "rule-set.find-record") {
                commandFound = true
                @Assert(command.shortcut.key, "k")
                @Assert(command.shortcut.usesCommand, true)
                @Assert(command.menuGroup, "Edit")
                @Assert(command.isEnabled, true)
            }
        }
        @Assert(commandFound, true)
        // The ⌘K dispatch is an ACTIVATE on the same target with the command id
        // in `text`; it opens the panel with the declared opener key. The panel
        // owns the query focus, so no application call sets it or injects text.
        let dispatch = controller.applyUiEvent(CjguiComposableUiEvent(wave14RuleWindowLayout(findButton),
            27, "rule-set.find-record", 0, 0, controller.uiSceneVersion()))
        @Assert(dispatch.didApply, true)
        var diagnostics = controller.searchPanelDiagnostics()
        @Assert(diagnostics.contains("open=true"), true)
        @Assert(diagnostics.contains("opener=${CJGUI_RULE_SET_FIND_OPENER_KEY}"), true)
        @Assert(diagnostics.contains("role=${CJGUI_COMPOSABLE_UI_SEMANTIC_DIALOG}"), true)
        @Assert(diagnostics.contains("expanded=true"), true)
        @Assert(diagnostics.contains("state=open"), true)
        @Assert(diagnostics.contains("queryChanges=0"), true)
        // The first character lands ONCE, a duplicate notification is ignored,
        // and an IME composition is a whole-value replacement (no confirmation
        // and no fixed delay). Everything is synchronous on this turn.
        let queryNode = wave14RuleWindowFind(controller.buildUi(),
            "search-panel-rule-record-search-query").getOrThrow()
        @Assert(wave14RuleWindowApplyNode(controller, queryNode, 28, text: "a"), true)
        @Assert(controller.searchPanelDiagnostics().contains("queryChanges=1"), true)

        // Dispatch Esc, the new open command, and the first edit without a
        // delay. Native custody decides when each event can reach this owner.
        @Assert(wave14RuleWindowApply(controller, "search-panel-rule-record-search-escape", 27), true)
        @Assert(controller.searchPanelDiagnostics().contains("open=false"), true)
        @Assert(wave14RuleWindowApply(controller, "open-record-search", 27, text: "rule-set.find-record"), true)
        let reopenedQuery = wave14RuleWindowFind(controller.buildUi(),
            "search-panel-rule-record-search-query").getOrThrow()
        @Assert(reopenedQuery.value, "")
        @Assert(wave14RuleWindowApplyNode(controller, reopenedQuery, 28, text: "a"), true)
        @Assert(wave14RuleWindowApplyNode(controller, reopenedQuery, 28, text: "a"), true)
        @Assert(controller.searchPanelDiagnostics().contains("queryChanges=1"), true)
        @Assert(wave14RuleWindowApplyNode(controller, reopenedQuery, 28, text: "a中"), true)
        @Assert(wave14RuleWindowApplyNode(controller, reopenedQuery, 28, text: "a中"), true)
        @Assert(controller.searchPanelDiagnostics().contains("queryChanges=2"), true)
        @Assert(wave14RuleWindowFind(controller.buildUi(),
            "search-panel-rule-record-search-query").getOrThrow().value, "a中")

        // A pointer or AX button activation arrives without the shortcut ID.
        // It mounts the same named dialog and can edit its query immediately.
        @Assert(wave14RuleWindowApply(controller, "search-panel-rule-record-search-escape", 27), true)
        @Assert(wave14RuleWindowApply(controller, "open-record-search", 27), true)
        let directQuery = wave14RuleWindowFind(controller.buildUi(),
            "search-panel-rule-record-search-query").getOrThrow()
        @Assert(directQuery.value, "")
        @Assert(wave14RuleWindowApplyNode(controller, directQuery, 28, text: "a"), true)
        @Assert(controller.searchPanelDiagnostics().contains("queryChanges=1"), true)
    } finally { remove(directory, recursive: true) }
}

private func testRulePopupScene(controller: CjguiRuleSetComposableController,
    registry: CjguiComposableUiIdentityRegistry): CjguiComposableUiScene {
    let root = controller.buildUi()
    @Assert(registry.beginCandidate(), true)
    @Assert(registry.resolveCandidate(root), "")
    let scene = CjguiComposableUiLayoutEngine.layoutWithMetrics(root, CjguiComposableUiRect(0, 0, 1180, 800),
        controller.uiSceneVersion(), CjguiComposableUiFallbackTextMeasurer(), identityRegistry: Some(registry)).scene
    @Assert(scene.isValid(), true)
    @Assert(registry.prepareCandidate(), true)
    registry.commitCandidate()
    return scene
}

private func assertRulePopupPlacement(scene: CjguiComposableUiScene, opener: String, menu: String,
    minimumX: Int64): Unit {
    var anchor = CjguiComposableUiLayoutNode.missing()
    var popup = CjguiComposableUiLayoutNode.missing()
    for (node in scene.nodes()) {
        if (node.semanticId == opener) { anchor = node }
        if (node.semanticId == menu) { popup = node }
    }
    @Assert(anchor.nodeId >= 0 && popup.nodeId >= 0, true)
    @Assert(popup.bounds.x > minimumX, true)
    @Assert(popup.bounds.x, min(anchor.bounds.x, 1180 - popup.bounds.width))
    @Assert(popup.bounds.y >= anchor.bounds.y + anchor.bounds.height ||
        popup.bounds.y + popup.bounds.height <= anchor.bounds.y, true)
}

@Test
func testWave14RuleWindowAnchoredMenusFollowTheirAcceptedTriggers(): Unit {
    let controller = CjguiRuleSetComposableController(CjguiRuleSetEditingDomain.newUntitled())
    let registry = CjguiComposableUiIdentityRegistry()
    let _ = testRulePopupScene(controller, registry)
    @Assert(wave14RuleWindowApply(controller, "open-rule-set-menu", 27), true)
    assertRulePopupPlacement(testRulePopupScene(controller, registry), "open-rule-set-menu", "rule-set-menu", 100)
    @Assert(wave14RuleWindowApply(controller, "menu-close", 27), true)
    @Assert(wave14RuleWindowApply(controller, "open-view-menu", 27), true)
    assertRulePopupPlacement(testRulePopupScene(controller, registry), "open-view-menu", "rule-view-menu", 0)
}

@Test
func testWave14RuleWindowColumnAndNestedMenusUseTheirButtonBounds(): Unit {
    let directory = Directory.createTemp(getVariable("TMPDIR") ?? "/tmp")
    try {
        let domain = wave14RuleWindowSavedDomain(directory.join("rules.cjgui-rules"), 1)
        let controller = CjguiRuleSetComposableController(domain)
        let registry = CjguiComposableUiIdentityRegistry()
        let _ = testRulePopupScene(controller, registry)
        @Assert(wave14RuleWindowApply(controller, "toggle-view-tools", 27), true)
        @Assert(wave14RuleWindowApply(controller, "toggle-rule-view", 27), true)
        @Assert(wave14RuleWindowApply(controller, "open-column-menu", 27), true)
        assertRulePopupPlacement(testRulePopupScene(controller, registry), "open-column-menu", "rule-columns-menu", 0)
        @Assert(wave14RuleWindowApply(controller, "open-rule-set-menu", 27), true)
        @Assert(wave14RuleWindowApply(controller, "open-rule-set-editor", 27), true)
        @Assert(wave14RuleWindowApply(controller, "dialog-more", 27), true)
        assertRulePopupPlacement(testRulePopupScene(controller, registry), "dialog-more", "rule-dialog-menu", 0)
    } finally { remove(directory, recursive: true) }
}
