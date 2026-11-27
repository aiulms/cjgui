package cjgui_rule_set_application

import cjgui_shared_operation_core.*
import std.collection.*
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

@Test
func recordsKeepStableIdsAndDraftsAcrossSelectionUndoAndRedo(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    var lastCreatedId: Int64 = -1
    var index: Int64 = 0
    while (index < 100) {
        let created = domain.createRecordFromHuman("规则-${index}", true, 7, "cache", "human-create-${index}")
        @Assert(created.applied, true)
        lastCreatedId = domain.selectedRecordId()
        index += 1
    }
    @Assert(domain.snapshot().records.size, 100)
    @Assert(lastCreatedId > 0, true)

    @Assert(domain.selectRecordFromHuman(lastCreatedId).applied, true)
    @Assert(domain.editSelectedLabelFromHuman("屏幕外草稿", 5, 5).applied, true)
    let draftVersion = domain.selectedDraftVersion()
    @Assert(domain.selectRecordFromHuman(1).applied, true)
    @Assert(domain.selectRecordFromHuman(lastCreatedId).applied, true)
    @Assert(domain.selectedFormSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "屏幕外草稿")
    @Assert(domain.applySelectedDraftFromHuman(draftVersion).applied, true)
    @Assert(domain.snapshot().recordById(lastCreatedId).label, "屏幕外草稿")

    @Assert(domain.undoFromHuman().applied, true)
    @Assert(domain.snapshot().recordById(lastCreatedId).label, "规则-99")
    @Assert(domain.redoFromHuman().applied, true)
    @Assert(domain.snapshot().recordById(lastCreatedId).label, "屏幕外草稿")
}

@Test
func structuredRuleTransferUsesCopyOwnerForSameDomainAndPreservesSource(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("可复制规则", true, 14, "logs", "transfer-source").applied, true)
    let sourceId = domain.selectedRecordId()
    if (let Some(offer) <- domain.selectedRecordTransferOfferFromHuman()) {
        @Assert(offer.format.identifier, CjguiRuleSetEditingDomain.transferFormatIdentifier)
        let result = domain.acceptTransferFromHuman(offer)
        @Assert(result.applied, true)
        @Assert(result.reason, "copied")
        @Assert(domain.snapshot().records.size, 2)
        @Assert(domain.snapshot().recordById(sourceId).label, "可复制规则")
        @Assert(domain.selectedRecordId() != sourceId, true)
        @Assert(domain.snapshot().recordById(domain.selectedRecordId()).retentionCount, 14)
    } else {
        @Assert(false, true)
    }
}

@Test
func structuredRuleTransferUsesCreateOwnerForForeignExternalOfferAndCas(): Unit {
    let source = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(source.createRecordFromHuman("外部导入规则", false, 21, "tmp", "transfer-foreign-source").applied, true)
    let target = CjguiRuleSetEditingDomain.newUntitled()
    let before = target.snapshot().version
    if (let Some(offer) <- source.selectedRecordTransferOfferFromHuman()) {
        let applied = target.acceptTransferFromExternal(offer, before, "transfer-request-1")
        @Assert(applied.applied, true)
        @Assert(applied.reason, "created")
        @Assert(target.snapshot().records.size, 1)
        @Assert(target.snapshot().recordById(target.selectedRecordId()).label, "外部导入规则")

        let retry = target.acceptTransferFromExternal(offer, before, "transfer-request-1")
        @Assert(retry.applied, true)
        @Assert(retry.reason, "already_applied_request")
        @Assert(target.snapshot().records.size, 1)

        let stale = target.acceptTransferFromExternal(offer, before, "transfer-request-2")
        @Assert(stale.applied, false)
        @Assert(stale.isVersionConflict, true)
        @Assert(stale.reason, "version_conflict")
        @Assert(target.snapshot().records.size, 1)
    } else {
        @Assert(false, true)
    }
}

@Test
func malformedStructuredRuleTransferDoesNotMutateOwner(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let malformed = CjguiSharedOperationTransferOffer.create(
        "COPY", "rule_record", "foreign", 1, CjguiRuleSetEditingDomain.transferFormat(),
        "CJGUI_RULE_RECORD/1\nnot-a-record")
    if (let Some(offer) <- malformed) {
        let result = domain.acceptTransferFromHuman(offer)
        @Assert(result.applied, false)
        @Assert(result.reason, "invalid_structured_payload")
        @Assert(domain.snapshot().version, 0)
        @Assert(domain.snapshot().records.size, 0)
    } else {
        @Assert(false, true)
    }
}

@Test
func queuedDetailIntentKeepsItsOriginalRecordWhenSelectionChanges(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("记录A", true, 7, "cache", "create-a").applied, true)
    let recordA = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("记录B", true, 7, "cache", "create-b").applied, true)
    let recordB = domain.selectedRecordId()
    @Assert(domain.editTextForCollectionItemFromHuman(recordA, CjguiRuleSetEditingDomain.formLabelResourceId, "A的队列草稿", 6, 6).applied, true)
    let draftA = domain.draftVersionForCollectionItem(recordA)
    let baseA = domain.baseAppliedVersionForCollectionItem(recordA)
    @Assert(domain.selectRecordFromHuman(recordB).applied, true)
    @Assert(domain.applyDraftForCollectionItemFromHuman(recordA, draftA, baseA).applied, true)
    @Assert(domain.snapshot().recordById(recordA).label, "A的队列草稿")
    @Assert(domain.snapshot().recordById(recordB).label, "记录B")
}

@Test
func saveLoadAndExternalFileConflictPreserveTheLastKnownGoodRuleSet(): Unit {
    let directory = Directory.createTemp("/tmp")
    let ruleSetPath = directory.join("rules.cjgui-rules").toString()
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("规则甲", true, 21, "logs", "create-1").applied, true)
    let stableId = domain.selectedRecordId()
    @Assert(domain.saveAsFromHuman(ruleSetPath).applied, true)
    @Assert(exists(ruleSetPath), true)

    let draftPath = directory.join("draft-rules.cjgui-rules").toString()
    let draftDomain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(draftDomain.createRecordFromHuman("待决定草稿", true, 14, "tmp", "draft-create").applied, true)
    @Assert(draftDomain.saveAsFromHuman(draftPath).applied, true)
    @Assert(draftDomain.editSelectedLabelFromHuman("本地未保存", 5, 5).applied, true)
    let requiresDraftDecision = draftDomain.saveFromHuman()
    @Assert(requiresDraftDecision.applied, false)
    @Assert(requiresDraftDecision.reason, "unapplied_drafts_require_apply_or_cancel")
    @Assert(draftDomain.applySelectedDraftFromHuman(draftDomain.selectedDraftVersion()).applied, true)
    File.writeTo(Path(draftPath), "CJGUI_RULE_SET 1\nEXTERNAL\n".toArray())
    let conflict = draftDomain.saveFromHuman()
    @Assert(conflict.applied, false)
    @Assert(conflict.reason, "external_file_conflict")
    @Assert(String.fromUtf8(File.readFrom(draftPath)), "CJGUI_RULE_SET 1\nEXTERNAL\n")

    let reopened = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(reopened.openFromHuman(ruleSetPath).applied, true)
    @Assert(reopened.snapshot().recordById(stableId).label, "规则甲")

    File.writeTo(Path(ruleSetPath), "CJGUI_RULE_SET 1\nTRUNCATED\n".toArray())
    let beforeFailure = reopened.snapshot().recordById(stableId).label
    @Assert(reopened.openFromHuman(ruleSetPath).applied, false)
    @Assert(reopened.snapshot().recordById(stableId).label, beforeFailure)

    let _ = removeIfExists(directory, recursive: true)
}

@Test
func relativePathOpenEditApplyAndSaveReadBackTheSameFile(): Unit {
    let relativeName = "cjgui-relative-ruleset-test.cjgui-rules"
    let _ = removeIfExists(Path(relativeName))
    File.writeTo(Path(relativeName),
        "CJGUI_RULE_SET 1\nNEXT_ID 2\nSELECTED 1\nRECORD 1 1 7 414243 6361636865\nEND\n".toArray())
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.openFromHuman(relativeName).applied, true)
    // The saved target is the same file, addressed absolutely from now on.
    let storedPath = domain.snapshot().filePath
    @Assert(Path(storedPath).isAbsolute(), true)
    @Assert(domain.editSelectedLabelFromHuman("相对保存", 4, 4).applied, true)
    @Assert(domain.applySelectedDraftFromHuman(domain.selectedDraftVersion()).applied, true)
    @Assert(domain.saveFromHuman().applied, true)

    let reopened = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(reopened.openFromHuman(storedPath).applied, true)
    @Assert(reopened.snapshot().recordById(1).label, "相对保存")
    let _ = removeIfExists(Path(relativeName))
    let _ = removeIfExists(Path("${storedPath}.cjgui-save-lock"), recursive: true)
}

@Test
func twoIndependentRuleSetInstancesCoordinateSaveLeaseThenDetectWinnerPayload(): Unit {
    let directory = Directory.createTemp("/tmp")
    let ruleSetPath = directory.join("two-instance.cjgui-rules").toString()
    let first = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(first.createRecordFromHuman("第一个实例", true, 14, "logs", "first-create").applied, true)
    @Assert(first.saveAsFromHuman(ruleSetPath).applied, true)

    let second = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(second.openFromHuman(ruleSetPath).applied, true)
    // This is the same atomic lease path held by a live first instance from
    // acquisition through rename. The second independently loaded domain
    // must fail closed rather than entering the former TOCTOU sequence.
    let leasePath = Path("${ruleSetPath}.cjgui-save-lock")
    Directory.create(leasePath, recursive: false)
    let blocked = second.saveFromHuman()
    @Assert(blocked.applied, false)
    @Assert(blocked.reason, "save_in_progress")
    @Assert(removeIfExists(leasePath, recursive: true), true)

    @Assert(first.createRecordFromHuman("第一实例提交", true, 21, "cache", "first-winner").applied, true)
    @Assert(first.saveFromHuman().applied, true)
    @Assert(second.createRecordFromHuman("第二实例草稿", true, 28, "tmp", "second-local").applied, true)
    let stale = second.saveFromHuman()
    @Assert(stale.applied, false)
    @Assert(stale.reason, "external_file_conflict")
    @Assert(removeIfExists(directory, recursive: true), true)
}

@Test
func externalCreateIsIdempotentAndChangesRequireResyncAfterHistoryExpires(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let initialVersion = domain.snapshot().version
    let first = domain.executeFromExternal(CjguiRuleSetInvocationFactory.create(
        initialVersion, "Agent 规则", true, 14, "tmp", "agent-request-1"
    ))
    @Assert(first.applied, true)
    @Assert(first.versionBefore, initialVersion)
    @Assert(first.versionAfter, domain.version())
    let retry = domain.executeFromExternal(CjguiRuleSetInvocationFactory.create(
        initialVersion, "Agent 规则", true, 14, "tmp", "agent-request-1"
    ))
    @Assert(retry.applied, true)
    @Assert(retry.reason, "already_applied_request")
    @Assert(retry.versionBefore, first.versionAfter)
    @Assert(retry.versionAfter, first.versionAfter)
    @Assert(domain.snapshot().records.size, 1)

    let changes = domain.changesSince(initialVersion, ArrayList<Int64>())
    @Assert(changes.requiresResync, false)
    @Assert(changes.entries.size, 1)
    @Assert(changes.entries[0].resourceId, domain.selectedRecordId())

    var index: Int64 = 0
    while (index < 80) {
        @Assert(domain.createRecordFromHuman("历史-${index}", true, 7, "cache", "history-${index}").applied, true)
        index += 1
    }
    @Assert(domain.changesSince(initialVersion, ArrayList<Int64>()).requiresResync, true)
    let laterRetry = domain.executeFromExternal(CjguiRuleSetInvocationFactory.create(
        initialVersion, "Agent 规则", true, 14, "tmp", "agent-request-1"
    ))
    @Assert(laterRetry.reason, "already_applied_request")
    @Assert(laterRetry.versionBefore, first.versionAfter)
    @Assert(laterRetry.versionAfter, first.versionAfter)
}

@Test
func rulesEditAndApplyReceiptsReportAdjacentOwnerVersions(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("原值", true, 7, "cache", "receipt-record").applied, true)
    let targets = ArrayList<Int64>([domain.selectedRecordId()])
    let beforeEdit = domain.selectedFormSnapshot()
    let editArgs = ArrayList<CjguiSharedOperationActionArgument>([
        CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string("label")),
        CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string("新值")),
        CjguiSharedOperationActionArgument("expectedDraftVersion", CjguiSharedOperationValue.integer(beforeEdit.draftVersion))
    ])
    let edit = domain.executeFromExternal(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        beforeEdit.contextVersion, targets, editArgs))
    let beforeApply = domain.selectedFormSnapshot()
    @Assert(edit.reason, "draft_updated")
    @Assert(edit.versionBefore, beforeEdit.contextVersion)
    @Assert(edit.versionAfter, beforeApply.contextVersion)
    @Assert(beforeApply.contextVersion > beforeEdit.contextVersion, true)

    let stale = domain.executeFromExternal(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        beforeEdit.contextVersion, targets, editArgs))
    @Assert(stale.applied, false)
    @Assert(stale.isVersionConflict, true)
    @Assert(stale.reason, "version_conflict")
    @Assert(stale.versionBefore, beforeApply.contextVersion)
    @Assert(stale.versionAfter, beforeApply.contextVersion)
    editArgs[2] = CjguiSharedOperationActionArgument("expectedDraftVersion",
        CjguiSharedOperationValue.integer(beforeApply.draftVersion))
    let noChange = domain.executeFromExternal(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        beforeApply.contextVersion, targets, editArgs))
    @Assert(noChange.applied, true)
    @Assert(noChange.reason, "already_at_target")
    @Assert(noChange.versionBefore, beforeApply.contextVersion)
    @Assert(noChange.versionAfter, beforeApply.contextVersion)

    let apply = domain.executeFromExternal(CjguiSharedOperationActionInvocation("APPLY_DRAFT",
        beforeApply.contextVersion, targets, ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("expectedDraftVersion",
                CjguiSharedOperationValue.integer(beforeApply.draftVersion))
        ])))
    let afterApply = domain.selectedFormSnapshot()
    @Assert(apply.reason, "draft_applied")
    @Assert(apply.versionBefore, beforeApply.contextVersion)
    @Assert(apply.versionAfter, afterApply.contextVersion)
    @Assert(afterApply.contextVersion > beforeApply.contextVersion, true)
    @Assert(domain.snapshot().recordById(targets[0]).label, "新值")
}

@Test
func invalidApplyReceiptIncludesPublishedErrorVersion(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("原值", true, 7, "cache", "rejected-receipt").applied, true)
    let recordId = domain.selectedRecordId()
    @Assert(domain.editSelectedLabelFromHuman("", 0, 0).applied, true)
    let before = domain.selectedFormSnapshot()
    let reply = domain.executeFromExternal(CjguiSharedOperationActionInvocation("APPLY_DRAFT",
        before.contextVersion, ArrayList<Int64>([recordId]), ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("expectedDraftVersion",
                CjguiSharedOperationValue.integer(before.draftVersion))
        ])))
    let after = domain.selectedFormSnapshot()
    @Assert(reply.applied, false)
    @Assert(reply.isVersionConflict, false)
    @Assert(reply.reason, "invalid_draft")
    @Assert(after.contextVersion, before.contextVersion + 1)
    @Assert(after.draftVersion, before.draftVersion + 1)
    @Assert(domain.snapshot().recordById(recordId).label, "原值")
    @Assert(reply.versionBefore, before.contextVersion)
    @Assert(reply.versionAfter, after.contextVersion)
}

@Test
func formFocusAndRenameKeepAnUnrelatedSelectedDraftOnItsAppliedRevision(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("焦点规则", true, 7, "cache", "focus-create").applied, true)
    @Assert(domain.editTextFromHuman(CjguiRuleSetEditingDomain.formRetentionResourceId, "30", 2, 2).applied, true)
    let form = domain.formSnapshot()
    @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).isFocused, false)
    @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).isFocused, true)

    let selectedId = domain.selectedRecordId()
    let renamed = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "RENAME_RECORD", domain.snapshot().version, ArrayList<Int64>([selectedId]),
        ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("label", CjguiSharedOperationValue.string("已重命名规则")),
            CjguiSharedOperationActionArgument("requestId", CjguiSharedOperationValue.string("rename-1"))
        ])
    ))
    @Assert(renamed.applied, true)
    let afterRename = domain.formSnapshot()
    @Assert(afterRename.baseAppliedConfigVersion, afterRename.appliedConfigVersion)
    @Assert(afterRename.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "30")
}

@Test
func batchEnabledPreservesAnUnrelatedHumanDraftOnTheSameRecord(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("待批改", false, 7, "cache", "human-batch-create").applied, true)
    let recordId = domain.selectedRecordId()
    @Assert(domain.editSelectedLabelFromHuman("人类尚未应用的名称", 5, 5).applied, true)

    let batch = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "BATCH_SET_ENABLED", domain.snapshot().version, ArrayList<Int64>([recordId]),
        ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("enabled", CjguiSharedOperationValue.boolean(true)),
            CjguiSharedOperationActionArgument("requestId", CjguiSharedOperationValue.string("agent-batch-enabled"))
        ])
    ))
    @Assert(batch.applied, true)
    let draft = domain.formSnapshot()
    @Assert(draft.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "人类尚未应用的名称")
    @Assert(domain.applySelectedDraftFromHuman(draft.draftVersion).applied, true)
    @Assert(domain.snapshot().recordById(recordId).label, "人类尚未应用的名称")
    @Assert(domain.snapshot().recordById(recordId).enabled, true)
}

@Test
func batchWithOneUnauthorizedTargetIsRejectedBeforeAnyRuleMutation(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("已授权规则", false, 7, "cache", "authorized-create").applied, true)
    let authorizedId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("未授权规则", false, 7, "cache", "unauthorized-create").applied, true)
    let unauthorizedId = domain.selectedRecordId()
    let beforeVersion = domain.snapshot().version
    let connection = CjguiSharedOperationExternalConnection(
        domain,
        CjguiSharedOperationExternalAuthorization(
            "批量范围验收调用者",
            "scoped-batch-capability",
            ArrayList<CjguiSharedOperationExternalActionScope>([
                CjguiSharedOperationExternalActionScope("BATCH_SET_ENABLED", ArrayList<Int64>([authorizedId]), false)
            ])
        )
    )

    let response = connection.dispatchPayload(
        "PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH scoped-batch-capability\nINVOKE ${beforeVersion} BATCH_SET_ENABLED 2 2\nID ${authorizedId}\nID ${unauthorizedId}\nARG enabled BOOLEAN 1\nARG requestId STRING 22 73636F7065642D62617463682D72657175657374"
    )
    @Assert(response.contains("ERROR unauthorized_resource"), true)
    @Assert(domain.snapshot().version, beforeVersion)
    @Assert(domain.snapshot().recordById(authorizedId).enabled, false)
    @Assert(domain.snapshot().recordById(unauthorizedId).enabled, false)
}

@Test
func fullAuthorizedContextSerializesOneThousandRulesWithinTheProtocolBound(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    var index: Int64 = 0
    while (index < 1001) {
        @Assert(domain.createRecordFromHuman("规模规则-${index}", false, 7, "scale", "large-context-${index}").applied, true)
        index += 1
    }
    let connection = CjguiSharedOperationExternalConnection(
        domain,
        CjguiSharedOperationExternalAuthorization(
            "规模上下文调用者",
            "large-context-capability",
            ArrayList<CjguiSharedOperationExternalActionScope>([
                CjguiSharedOperationExternalActionScope("GET_CONTEXT", ArrayList<Int64>(), true)
            ])
        )
    )
    let response = connection.dispatchPayload("PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH large-context-capability\nGET_CONTEXT 0")
    @Assert(response.contains("KIND SNAPSHOT"), true)
    @Assert(response.contains("RESOURCES 1002"), true)
    @Assert(response.contains("FIELD 1001 enabled BOOLEAN 0"), true)
}

@Test
func undoPreservesDraftsOnRecordsOutsideTheRestoredChange(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "undo-a").applied, true)
    let firstId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("规则乙", true, 7, "cache", "undo-b").applied, true)
    let secondId = domain.selectedRecordId()
    @Assert(domain.editSelectedLabelFromHuman("规则乙草稿", 5, 5).applied, true)

    let renamed = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "RENAME_RECORD", domain.snapshot().version, ArrayList<Int64>([firstId]),
        ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("label", CjguiSharedOperationValue.string("规则甲已改")),
            CjguiSharedOperationActionArgument("requestId", CjguiSharedOperationValue.string("undo-rename"))
        ])
    ))
    @Assert(renamed.applied, true)
    @Assert(domain.undoFromHuman().applied, true)
    @Assert(domain.selectRecordFromHuman(secondId).applied, true)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "规则乙草稿")
}

@Test
func undoNeverReusesAnObjectIdAndReportsRemovalAsAChange(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("第一条", true, 7, "cache", "identity-first").applied, true)
    let removedId = domain.selectedRecordId()
    let createdVersion = domain.snapshot().version
    @Assert(domain.undoFromHuman().applied, true)
    let removalChanges = domain.changesSince(createdVersion, ArrayList<Int64>())
    @Assert(removalChanges.entries.size, 1)
    @Assert(removalChanges.entries[0].resourceId, removedId)
    @Assert(domain.createRecordFromHuman("第二条", true, 7, "cache", "identity-second").applied, true)
    @Assert(domain.selectedRecordId() > removedId, true)
}

@Test
func anExternalRequestIdCannotBeReusedForDifferentContent(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let initialVersion = domain.snapshot().version
    @Assert(domain.executeFromExternal(CjguiRuleSetInvocationFactory.create(
        initialVersion, "请求甲", true, 7, "cache", "same-request"
    )).applied, true)
    let reused = domain.executeFromExternal(CjguiRuleSetInvocationFactory.create(
        initialVersion, "请求乙", false, 21, "logs", "same-request"
    ))
    @Assert(reused.applied, false)
    @Assert(reused.isVersionConflict, true)
    @Assert(reused.reason, "request_id_reused")
    @Assert(domain.snapshot().records.size, 1)
}

@Test
func externalUndoRequiresTheWholeRuleSetScopeAndFutureChangeCursorsResync(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("范围规则", true, 7, "cache", "scope-create").applied, true)
    let recordId = domain.selectedRecordId()
    let scopedUndo = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "UNDO", domain.snapshot().version, ArrayList<Int64>([recordId]), ArrayList<CjguiSharedOperationActionArgument>()
    ))
    @Assert(scopedUndo.applied, false)
    @Assert(scopedUndo.reason, "invalid_target")
    @Assert(domain.changesSince(domain.snapshot().version + 1, ArrayList<Int64>()).requiresResync, true)
}

@Test
func openingAnotherFileCannotDiscardUnsavedContentImplicitly(): Unit {
    let directory = Directory.createTemp("/tmp")
    let firstPath = directory.join("first.cjgui-rules").toString()
    let secondPath = directory.join("second.cjgui-rules").toString()
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("已保存", true, 7, "cache", "open-first").applied, true)
    @Assert(domain.saveAsFromHuman(firstPath).applied, true)
    @Assert(domain.createRecordFromHuman("另一个文件", true, 7, "cache", "open-second").applied, true)
    @Assert(domain.saveAsFromHuman(secondPath).applied, true)
    @Assert(domain.openFromHuman(firstPath).applied, true)
    @Assert(domain.editSelectedLabelFromHuman("尚未保存", 4, 4).applied, true)
    let blocked = domain.openFromHuman(secondPath)
    @Assert(blocked.applied, false)
    @Assert(blocked.reason, "unsaved_content_requires_save_or_discard")
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "尚未保存")
    let _ = removeIfExists(directory, recursive: true)
}

@Test
func ruleSetTargetedContextReadsOnlyNamedRecordsFromTheOwner(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let first = domain.createRecordFromHuman("目标规则", true, 7, "cache", "targeted-first")
    let second = domain.createRecordFromHuman("不应构造的规则", false, 14, "tmp", "targeted-second")
    @Assert(first.applied, true)
    @Assert(second.applied, true)
    let fullSnapshot = domain.contextSnapshot()
    @Assert(fullSnapshot.streamIdentity.size > 0, true)
    let currentChanges = domain.changesSince(
        fullSnapshot.version, ArrayList<Int64>([1]), fullSnapshot.streamIdentity
    )
    @Assert(currentChanges.streamIdentity, fullSnapshot.streamIdentity)

    if (let Some(snapshot) <- domain.contextSnapshotForExternalTargets(ArrayList<Int64>([1]))) {
        @Assert(snapshot.resources.size, 1)
        @Assert(snapshot.resources[0].id, 1)
        @Assert(snapshot.resources[0].name, "目标规则")
        @Assert(snapshot.version, fullSnapshot.version)
        @Assert(snapshot.streamIdentity, fullSnapshot.streamIdentity)
    } else {
        @Assert(false, true)
    }
    if (let Some(_) <- domain.contextSnapshotForExternalTargets(ArrayList<Int64>([999]))) {
        @Assert(false, true)
    }
}

@Test
func splitSizeUsesTheExistingRuleSetOwnerCasAndRejectsAStaleExternalWrite(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let before = domain.snapshot().version
    @Assert(domain.splitFirstSizeVersion(), 0)
    let applied = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "SET_SPLIT_SIZE", before, ArrayList<Int64>([CjguiRuleSetEditingDomain.ruleSetResourceId]),
        ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("value", CjguiSharedOperationValue.integer(420))
        ])
    ))
    @Assert(applied.applied, true)
    @Assert(applied.versionBefore, before)
    @Assert(applied.versionAfter, before + 1)
    @Assert(domain.splitFirstSizeVersion(), 1)

    let stale = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
        "SET_SPLIT_SIZE", before, ArrayList<Int64>([CjguiRuleSetEditingDomain.ruleSetResourceId]),
        ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("value", CjguiSharedOperationValue.integer(300))
        ])
    ))
    @Assert(stale.applied, false)
    @Assert(stale.isVersionConflict, true)
    @Assert(domain.splitFirstSizeVersion(), 1)

    var hasPublishedValue = false
    for (resource in domain.contextSnapshot().resources) {
        if (resource.id == CjguiRuleSetEditingDomain.ruleSetResourceId) {
            for (field in resource.fields) {
                if (field.name == "splitFirstSize" && field.value.integerValue == 420) {
                    hasPublishedValue = true
                }
            }
        }
    }
    @Assert(hasPublishedValue, true)
}

/// The declared retention boundary lives in one place: the shared field binding
/// carries it and the owner's draft validation enforces it. Configuring a
/// different boundary moves both together; a value outside it is refused with a
/// named reason and no partial write, a value inside it applies.
@Test
func declaredRetentionBoundaryDrivesBindingAndOwnerValidation(): Unit {
    let domain = CjguiRuleSetEditingDomain.newWithRetentionRange(minimum: 365, maximum: 730)
    var declaredMinimum: Int64 = -1
    var declaredMaximum: Int64 = -1
    for (descriptor in domain.formBinding().allFields()) {
        if (descriptor.resourceId == CjguiRuleSetEditingDomain.formRetentionResourceId) {
            declaredMinimum = descriptor.minimum
            declaredMaximum = descriptor.maximum
        }
    }
    @Assert(declaredMinimum, 365)
    @Assert(declaredMaximum, 730)
    @Assert(domain.createRecordFromHuman("边界规则", true, 400, "cache", "bound-create").applied, true)
    let recordId = domain.selectedRecordId()
    // Out of the declared boundary: the apply is refused with the field's own
    // reason, the applied value stays, and the draft is kept for correction.
    @Assert(domain.editTextForCollectionItemFromHuman(recordId,
        CjguiRuleSetEditingDomain.formRetentionResourceId, "100", 3, 3).applied, true)
    let refused = domain.applyDraftForCollectionItemFromHuman(recordId,
        domain.draftVersionForCollectionItem(recordId), domain.baseAppliedVersionForCollectionItem(recordId))
    @Assert(refused.applied, false)
    @Assert(refused.reason, "invalid_draft")
    @Assert(domain.snapshot().recordById(recordId).retentionCount, 400)
    let refusedField = domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId)
    @Assert(refusedField.validationError, "retention_count_out_of_range")
    @Assert(refusedField.draftText, "100")
    // Inside the declared boundary the same path applies.
    @Assert(domain.editTextForCollectionItemFromHuman(recordId,
        CjguiRuleSetEditingDomain.formRetentionResourceId, "500", 3, 3).applied, true)
    @Assert(domain.applyDraftForCollectionItemFromHuman(recordId,
        domain.draftVersionForCollectionItem(recordId), domain.baseAppliedVersionForCollectionItem(recordId)).applied, true)
    @Assert(domain.snapshot().recordById(recordId).retentionCount, 500)
}

@Test
func emptyRetentionBlocksQualificationAndStillPublishesRefusal(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("空草稿", true, 7, "cache", "empty-retention").applied, true)
    let retention = CjguiRuleSetEditingDomain.formRetentionResourceId
    @Assert(domain.editTextFromHuman(retention, "", 0, 0).applied, true)
    let empty = domain.formSnapshot()
    @Assert(empty.canApply, false)
    let (sameDraft, apply) = domain.formStateForRecord(domain.selectedRecordId()).getOrThrow()
    @Assert(sameDraft.draftVersion, empty.draftVersion)
    @Assert(apply.isAvailable, false)
    @Assert(apply.reason, "retention_count_required")
    @Assert(apply.stateVersion, empty.contextVersion)
    @Assert(empty.fieldForResourceId(retention).draftText, "")
    @Assert(empty.fieldForResourceId(retention).validationError, "")
    @Assert(domain.version(), empty.contextVersion)

    let refused = domain.applyDraftFromHuman(empty.draftVersion, empty.baseAppliedConfigVersion)
    @Assert(refused.applied, false)
    @Assert(refused.isVersionConflict, false)
    @Assert(refused.reason, "invalid_draft")
    let after = domain.formSnapshot()
    @Assert(after.draftVersion, empty.draftVersion + 1)
    @Assert(after.contextVersion, empty.contextVersion + 1)
    @Assert(after.appliedConfigVersion, empty.appliedConfigVersion)
    @Assert(after.fieldForResourceId(retention).validationError, "retention_count_required")
    @Assert(after.fieldForResourceId(retention).draftText, "")
    @Assert(after.fieldForResourceId(retention).appliedValue.integerValue, 7)

    @Assert(domain.editTextFromHuman(retention, "8", 1, 1).applied, true)
    let corrected = domain.formSnapshot()
    @Assert(corrected.canApply, true)
    @Assert(corrected.fieldForResourceId(retention).validationError, "")
    @Assert(domain.applyDraftFromHuman(corrected.draftVersion, corrected.baseAppliedConfigVersion).applied, true)
    @Assert(domain.formSnapshot().fieldForResourceId(retention).appliedValue.integerValue, 8)
}

@Test
func ownerSnapshotReadsAnotherRecordWithoutChangingTheSelection(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("A", true, 7, "cache", "snap-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("B", true, 9, "cache", "snap-b").applied, true)
    let bId = domain.selectedRecordId()
    // Human edits B; A keeps its own (different) draft.
    @Assert(domain.editTextFromHuman(CjguiRuleSetEditingDomain.formRetentionResourceId, "11", 2, 2).applied, true)
    @Assert(domain.editTextFromHuman(CjguiRuleSetEditingDomain.formLabelResourceId, "B-draft", 1, 1).applied, true)
    let bDraft = domain.formSnapshotForRecord(bId).getOrThrow()
    @Assert(bDraft.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "B-draft")
    @Assert(bDraft.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "11")
    @Assert(bDraft.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).isFocused, true)
    // Reading A is a snapshot of A's own draft; it does not move the selection,
    // the focus, or the business version.
    let versionBefore = domain.contextSnapshot().version
    let selectedBefore = domain.selectedRecordId()
    let a = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(a.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "A")
    @Assert(a.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "7")
    @Assert(a.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).isFocused, false)
    @Assert(domain.selectedRecordId(), selectedBefore)
    @Assert(domain.contextSnapshot().version, versionBefore)
    // A write to A through the normal owner route also keeps B's draft/focus.
    @Assert(domain.editTextForCollectionItemFromHuman(aId, CjguiRuleSetEditingDomain.formLabelResourceId,
        "A-draft", 1, 1).applied, true)
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "A-draft")
    let bAfter = domain.formSnapshotForRecord(bId).getOrThrow()
    @Assert(bAfter.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "B-draft")
    @Assert(bAfter.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).isFocused, true)
    // Unknown/deleted owners have no snapshot (the scoped read becomes a named
    // refusal instead of borrowing another record).
    @Assert(domain.formSnapshotForRecord(999999).isNone(), true)
}

private func ruleSetSnapshotFieldValuesMatch(before: CjguiSharedFormSnapshot,
    after: CjguiSharedFormSnapshot): Bool {
    if (before.appliedConfigVersion != after.appliedConfigVersion ||
        before.draftVersion != after.draftVersion ||
        before.baseAppliedConfigVersion != after.baseAppliedConfigVersion) {
        return false
    }
    for (field in before.allFields()) {
        let actual = after.fieldForResourceId(field.resourceId)
        if (actual.draftText != field.draftText ||
            actual.appliedValue.displayText() != field.appliedValue.displayText() ||
            actual.draftFieldVersion != field.draftFieldVersion) {
            return false
        }
    }
    return true
}

@Test
func ruleSetFieldSelectionStaysWithActiveField(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("重复规则 11", true, 2, "cache", "field-selection-a").applied, true)
    let ownerA = domain.selectedRecordId()
    let before = domain.formSnapshotForRecord(ownerA).getOrThrow()
    let versionBefore = domain.version()
    let labelId = CjguiRuleSetEditingDomain.formLabelResourceId
    let enabledId = CjguiRuleSetEditingDomain.formEnabledResourceId
    let retentionId = CjguiRuleSetEditingDomain.formRetentionResourceId
    let excludedId = CjguiRuleSetEditingDomain.formExcludedTypeResourceId
    let notesId = CjguiRuleSetEditingDomain.formNotesResourceId

    let labelText = before.fieldForResourceId(labelId).draftText
    @Assert(labelText, "重复规则 11")
    // The actual text is seven UTF-16 units; selecting its end must stay 7:7.
    @Assert(domain.editTextForCollectionItemFromHuman(ownerA, labelId, labelText, 7, 7).applied, true)
    let labelFocused = domain.formSnapshotForRecord(ownerA).getOrThrow()
    @Assert(domain.version(), versionBefore)
    @Assert(labelFocused.contextVersion, before.contextVersion)
    @Assert(ruleSetSnapshotFieldValuesMatch(before, labelFocused), true)
    @Assert(labelFocused.fieldForResourceId(labelId).isFocused, true)
    @Assert(labelFocused.fieldForResourceId(labelId).selectionStart, 7)
    @Assert(labelFocused.fieldForResourceId(labelId).selectionEnd, 7)
    @Assert(labelFocused.fieldForResourceId(enabledId).isFocused, false)
    @Assert(labelFocused.fieldForResourceId(enabledId).selectionStart, 0)
    @Assert(labelFocused.fieldForResourceId(enabledId).selectionEnd, 0)
    @Assert(labelFocused.fieldForResourceId(retentionId).isFocused, false)
    @Assert(labelFocused.fieldForResourceId(retentionId).selectionStart, 0)
    @Assert(labelFocused.fieldForResourceId(retentionId).selectionEnd, 0)
    @Assert(labelFocused.fieldForResourceId(excludedId).isFocused, false)
    @Assert(labelFocused.fieldForResourceId(excludedId).selectionStart, 0)
    @Assert(labelFocused.fieldForResourceId(excludedId).selectionEnd, 0)
    @Assert(labelFocused.fieldForResourceId(notesId).isFocused, false)
    @Assert(labelFocused.fieldForResourceId(notesId).selectionStart, 0)
    @Assert(labelFocused.fieldForResourceId(notesId).selectionEnd, 0)

    // A same-value selection update changes the active field and its valid
    // caret together, without changing any field body or owner version.
    let retentionText = labelFocused.fieldForResourceId(retentionId).draftText
    @Assert(retentionText, "2")
    @Assert(domain.editTextForCollectionItemFromHuman(ownerA, retentionId, retentionText, 1, 1).applied, true)
    let retentionFocused = domain.formSnapshotForRecord(ownerA).getOrThrow()
    @Assert(domain.version(), versionBefore)
    @Assert(retentionFocused.contextVersion, before.contextVersion)
    @Assert(ruleSetSnapshotFieldValuesMatch(before, retentionFocused), true)
    @Assert(retentionFocused.fieldForResourceId(enabledId).isFocused, false)
    @Assert(retentionFocused.fieldForResourceId(enabledId).selectionStart, 0)
    @Assert(retentionFocused.fieldForResourceId(enabledId).selectionEnd, 0)
    @Assert(retentionFocused.fieldForResourceId(labelId).isFocused, false)
    @Assert(retentionFocused.fieldForResourceId(labelId).selectionStart, 0)
    @Assert(retentionFocused.fieldForResourceId(labelId).selectionEnd, 0)
    @Assert(retentionFocused.fieldForResourceId(retentionId).isFocused, true)
    @Assert(retentionFocused.fieldForResourceId(retentionId).selectionStart, 1)
    @Assert(retentionFocused.fieldForResourceId(retentionId).selectionEnd, 1)
    @Assert(retentionFocused.fieldForResourceId(excludedId).isFocused, false)
    @Assert(retentionFocused.fieldForResourceId(excludedId).selectionStart, 0)
    @Assert(retentionFocused.fieldForResourceId(excludedId).selectionEnd, 0)
    @Assert(retentionFocused.fieldForResourceId(notesId).isFocused, false)
    @Assert(retentionFocused.fieldForResourceId(notesId).selectionStart, 0)
    @Assert(retentionFocused.fieldForResourceId(notesId).selectionEnd, 0)

    // Switching to a Boolean owner must not lend it the old text caret.
    @Assert(domain.editBooleanForCollectionItemFromHuman(ownerA, enabledId, true).applied, true)
    let enabledFocused = domain.formSnapshotForRecord(ownerA).getOrThrow()
    @Assert(domain.version(), versionBefore)
    @Assert(enabledFocused.contextVersion, before.contextVersion)
    @Assert(ruleSetSnapshotFieldValuesMatch(before, enabledFocused), true)
    @Assert(enabledFocused.fieldForResourceId(enabledId).isFocused, true)
    @Assert(enabledFocused.fieldForResourceId(enabledId).selectionStart, 0)
    @Assert(enabledFocused.fieldForResourceId(enabledId).selectionEnd, 0)
    @Assert(enabledFocused.fieldForResourceId(labelId).isFocused, false)
    @Assert(enabledFocused.fieldForResourceId(labelId).selectionStart, 0)
    @Assert(enabledFocused.fieldForResourceId(labelId).selectionEnd, 0)
    @Assert(enabledFocused.fieldForResourceId(retentionId).isFocused, false)
    @Assert(enabledFocused.fieldForResourceId(retentionId).selectionStart, 0)
    @Assert(enabledFocused.fieldForResourceId(retentionId).selectionEnd, 0)
    @Assert(enabledFocused.fieldForResourceId(excludedId).isFocused, false)
    @Assert(enabledFocused.fieldForResourceId(excludedId).selectionStart, 0)
    @Assert(enabledFocused.fieldForResourceId(excludedId).selectionEnd, 0)
    @Assert(enabledFocused.fieldForResourceId(notesId).isFocused, false)
    @Assert(enabledFocused.fieldForResourceId(notesId).selectionStart, 0)
    @Assert(enabledFocused.fieldForResourceId(notesId).selectionEnd, 0)

    // The owner-scoped read of a now non-selected record is unfocused and must
    // not publish the stale range left by its previous active field.
    @Assert(domain.createRecordFromHuman("另一条规则", false, 3, "logs", "field-selection-b").applied, true)
    let ownerAUnselected = domain.formSnapshotForRecord(ownerA).getOrThrow()
    @Assert(ruleSetSnapshotFieldValuesMatch(before, ownerAUnselected), true)
    for (field in ownerAUnselected.allFields()) {
        @Assert(field.isFocused, false)
        @Assert(field.selectionStart, 0)
        @Assert(field.selectionEnd, 0)
    }
}

@Test
func notesFieldDraftApplyPersistAndDeclaredLengthBoundary(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("备注规则", true, 7, "cache", "notes-create").applied, true)
    let id = domain.selectedRecordId()
    var declared: Int64 = -1
    for (field in domain.formBinding().allFields()) {
        if (field.fieldId == "notes") { declared = field.maximumLength }
    }
    @Assert(declared > 0, true)
    let builder = StringBuilder()
    var length: Int64 = 0
    while (length < declared) { builder.append("注"); length += 1 }
    let atLimit = builder.toString()
    @Assert(domain.editTextForCollectionItemFromHuman(id,
        CjguiRuleSetEditingDomain.formNotesResourceId, atLimit, 0, 0).applied, true)
    let firstApply = domain.applyDraftForCollectionItemFromHuman(id, domain.selectedDraftVersion(), 0)
    println("NOTES_APPLY reason=${firstApply.reason} applied=${firstApply.applied} declared=${declared}")
    @Assert(firstApply.applied, true)
    @Assert(domain.snapshot().recordById(id).notes.toRuneArray().size, declared)

    // One character over the SAME declared maximum is refused by the draft
    // rule; the applied note stays and the bad input can be cancelled.
    let overLimit = "${atLimit}注"
    @Assert(domain.editTextForCollectionItemFromHuman(id,
        CjguiRuleSetEditingDomain.formNotesResourceId, overLimit, 0, 0).applied, true)
    @Assert(domain.applyDraftForCollectionItemFromHuman(id, domain.selectedDraftVersion(), 0).applied, false)
    @Assert(domain.snapshot().recordById(id).notes.toRuneArray().size, declared)
    @Assert(domain.cancelDraftForCollectionItemFromHuman(id, domain.selectedDraftVersion(), 0).applied, true)

    let directory = Directory.createTemp("/tmp")
    let path = directory.join("notes.rules").toString()
    @Assert(domain.saveAsFromHuman(path).applied, true)
    let reopened = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(reopened.openFromHuman(path).applied, true)
    @Assert(reopened.snapshot().recordById(id).notes.toRuneArray().size, declared)
}
