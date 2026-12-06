// Wave 14B / D01: human Save transaction for the RuleSet business domain.
//
// The blue `保存` route must not reject a valid unapplied draft. These tests pin
// the transaction contract implemented in `rule_set_human_save.cj`:
//   * one or many dirty records are validated, persisted through one atomic
//     snapshot and only then published as applied values with one undo entry;
//   * invalid input reports record + field focus and preserves drafts/file;
//   * stale drafts, external modification and read-only/write failure preserve
//     drafts and the original file;
//   * the legacy explicit Apply/Cancel, legacy Save and external SAVE_RULE_SET
//     contracts remain unchanged.
package cjgui_rule_set_application

import cjgui_shared_operation_core.*
import std.collection.*
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

private func Wave14RuleSaveIssueFor(issues: ArrayList<CjguiRuleSetHumanSaveIssue>,
    recordId: Int64, fieldId: String): ?CjguiRuleSetHumanSaveIssue {
    for (issue in issues) {
        if (issue.recordId == recordId && issue.fieldId == fieldId) { return Some(issue) }
    }
    return None
}

private func Wave14RuleSaveContains(ids: ArrayList<Int64>, id: Int64): Bool {
    for (candidate in ids) { if (candidate == id) { return true } }
    return false
}

private func Wave14RuleSaveReopened(path: String): CjguiRuleSetEditingDomain {
    let reopened = CjguiRuleSetEditingDomain.newUntitled()
    if (!reopened.openFromHuman(path).applied) {
        throw IllegalArgumentException("wave14_reopen_failed")
    }
    return reopened
}

@Test
func Wave14RuleSaveSingleDraftPersistsAtomicallyAndPublishesHistory(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("single.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "w14-single-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "规则甲-未应用保存", 11, 11).applied, true)
        @Assert(domain.hasUnappliedDrafts(), true)
        let versionBefore = domain.version()
        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, true)
        @Assert(result.reason, "saved")
        @Assert(result.conflict, false)
        @Assert(result.versionBefore, versionBefore)
        @Assert(result.versionAfter, domain.version())
        @Assert(result.issues.size, 0)
        @Assert(result.savedRecordIds.size, 1)
        @Assert(result.savedRecordIds[0], recordId)
        @Assert(result.filePath.size > 0, true)
        @Assert(Path(result.filePath).isAbsolute(), true)

        @Assert(domain.snapshot().recordById(recordId).label, "规则甲-未应用保存")
        @Assert(domain.snapshot().isSaved, true)
        @Assert(domain.hasUnsavedContent(), false)
        @Assert(domain.hasUnappliedDrafts(), false)
        let labelField = domain.formSnapshot().fieldForResourceId(
            CjguiRuleSetEditingDomain.formLabelResourceId)
        @Assert(labelField.draftText, "规则甲-未应用保存")
        @Assert(labelField.validationError, "")
        @Assert(String.fromUtf8(File.readFrom(path)) != beforeBytes, true)

        let reopened = Wave14RuleSaveReopened(path)
        @Assert(reopened.snapshot().recordById(recordId).label, "规则甲-未应用保存")

        // One transaction records ONE undo entry against the pre-Save applied
        // snapshot, even though the draft itself was applied by the transaction.
        @Assert(domain.undoFromHuman().applied, true)
        @Assert(domain.snapshot().recordById(recordId).label, "规则甲")
        @Assert(domain.snapshot().isSaved, false)
        @Assert(domain.redoFromHuman().applied, true)
        @Assert(domain.snapshot().recordById(recordId).label, "规则甲-未应用保存")
        @Assert(domain.snapshot().isSaved, true)
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveMultipleDraftsPersistOneSnapshotAndOneUndoEntry(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("multiple.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则A", true, 7, "cache", "w14-multi-a").applied, true)
        let idA = domain.selectedRecordId()
        @Assert(domain.createRecordFromHuman("规则B", true, 7, "logs", "w14-multi-b").applied, true)
        let idB = domain.selectedRecordId()
        @Assert(domain.createRecordFromHuman("规则C", true, 7, "tmp", "w14-multi-c").applied, true)
        let idC = domain.selectedRecordId()
        @Assert(domain.createRecordFromHuman("规则D", true, 7, "cache", "w14-multi-d").applied, true)
        let idD = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)

        @Assert(domain.editTextForCollectionItemFromHuman(idA,
            CjguiRuleSetEditingDomain.formLabelResourceId, "规则A-已改", 5, 5).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(idB,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "21", 2, 2).applied, true)
        @Assert(domain.editBooleanForCollectionItemFromHuman(idC,
            CjguiRuleSetEditingDomain.formEnabledResourceId, false).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(idD,
            CjguiRuleSetEditingDomain.formNotesResourceId, "备注-已保存", 6, 6).applied, true)
        @Assert(domain.hasUnappliedDrafts(), true)

        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, true)
        @Assert(result.reason, "saved")
        @Assert(result.savedRecordIds.size, 4)
        @Assert(Wave14RuleSaveContains(result.savedRecordIds, idA), true)
        @Assert(Wave14RuleSaveContains(result.savedRecordIds, idB), true)
        @Assert(Wave14RuleSaveContains(result.savedRecordIds, idC), true)
        @Assert(Wave14RuleSaveContains(result.savedRecordIds, idD), true)
        @Assert(domain.hasUnsavedContent(), false)
        @Assert(domain.hasUnappliedDrafts(), false)

        @Assert(domain.snapshot().recordById(idA).label, "规则A-已改")
        @Assert(domain.snapshot().recordById(idB).retentionCount, 21)
        @Assert(domain.snapshot().recordById(idC).enabled, false)
        @Assert(domain.snapshot().recordById(idD).notes, "备注-已保存")
        for (id in [idA, idB, idC, idD]) {
            if (let Some(form) <- domain.formSnapshotForRecord(id)) {
                @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).validationError, "")
            } else {
                @Assert(false, true)
            }
        }

        let reopened = Wave14RuleSaveReopened(path)
        @Assert(reopened.snapshot().recordById(idA).label, "规则A-已改")
        @Assert(reopened.snapshot().recordById(idB).retentionCount, 21)
        @Assert(reopened.snapshot().recordById(idC).enabled, false)
        @Assert(reopened.snapshot().recordById(idD).notes, "备注-已保存")

        @Assert(domain.undoFromHuman().applied, true)
        @Assert(domain.snapshot().recordById(idA).label, "规则A")
        @Assert(domain.snapshot().recordById(idB).retentionCount, 7)
        @Assert(domain.snapshot().recordById(idC).enabled, true)
        @Assert(domain.snapshot().recordById(idD).notes, "")
        @Assert(domain.redoFromHuman().applied, true)
        @Assert(domain.snapshot().recordById(idA).label, "规则A-已改")
        @Assert(domain.snapshot().recordById(idD).notes, "备注-已保存")
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveInvalidDraftsReturnFocusAndKeepDraftAndFile(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("invalid.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则A", true, 7, "cache", "w14-invalid-a").applied, true)
        let idA = domain.selectedRecordId()
        @Assert(domain.createRecordFromHuman("规则B", true, 7, "logs", "w14-invalid-b").applied, true)
        let idB = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))

        @Assert(domain.editTextForCollectionItemFromHuman(idA,
            CjguiRuleSetEditingDomain.formLabelResourceId, "", 0, 0).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(idB,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "999", 3, 3).applied, true)
        let versionBefore = domain.version()
        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, false)
        @Assert(result.reason, "invalid_drafts")
        @Assert(result.conflict, false)
        @Assert(result.savedRecordIds.size, 0)
        @Assert(result.issues.size, 2)
        @Assert(result.focusedRecordId, idA)
        @Assert(result.focusedFieldId, "label")
        @Assert(result.focusedFieldResourceId, CjguiRuleSetEditingDomain.formLabelResourceId)

        if (let Some(issue) <- Wave14RuleSaveIssueFor(result.issues, idA, "label")) {
            @Assert(issue.code, "rule_label_required")
            @Assert(issue.fieldLabel, "规则名称")
            @Assert(issue.draftText, "")
        } else {
            @Assert(false, true)
        }
        if (let Some(issue) <- Wave14RuleSaveIssueFor(result.issues, idB, "retentionCount")) {
            @Assert(issue.code, "retention_count_out_of_range")
            @Assert(issue.fieldLabel, "保留天数")
            @Assert(issue.draftText, "999")
        } else {
            @Assert(false, true)
        }

        // No applied value, version, draft or disk byte moved.
        @Assert(domain.version(), versionBefore)
        @Assert(domain.snapshot().recordById(idA).label, "规则A")
        @Assert(domain.snapshot().recordById(idB).retentionCount, 7)
        @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)
        @Assert(domain.hasUnsavedContent(), true)
        @Assert(domain.hasUnappliedDrafts(), true)
        if (let Some(formA) <- domain.formSnapshotForRecord(idA)) {
            @Assert(formA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "")
            @Assert(formA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).validationError,
                "rule_label_required")
        } else {
            @Assert(false, true)
        }
        if (let Some(formB) <- domain.formSnapshotForRecord(idB)) {
            @Assert(formB.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "999")
            @Assert(formB.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).validationError,
                "retention_count_out_of_range")
        } else {
            @Assert(false, true)
        }

        // Correcting both fields lets the same entry complete atomically.
        @Assert(domain.editTextForCollectionItemFromHuman(idA,
            CjguiRuleSetEditingDomain.formLabelResourceId, "规则A-修复", 6, 6).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(idB,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "14", 2, 2).applied, true)
        let corrected = domain.saveFromHumanTransaction()
        @Assert(corrected.saved, true)
        @Assert(corrected.reason, "saved")
        @Assert(domain.snapshot().recordById(idA).label, "规则A-修复")
        @Assert(domain.snapshot().recordById(idB).retentionCount, 14)
        let reopened = Wave14RuleSaveReopened(path)
        @Assert(reopened.snapshot().recordById(idA).label, "规则A-修复")
        @Assert(reopened.snapshot().recordById(idB).retentionCount, 14)
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveStaleDraftIsRefusedWithoutMutation(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("stale.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "w14-stale-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "旧基线草稿", 5, 5).applied, true)

        // Simulate a draft whose base applied revision no longer matches the
        // record (the defensive stale branch public mutations keep unreachable).
        var markedStale = false
        for (record in domain.records) {
            if (record.id == recordId) {
                record.baseAppliedRevision = record.appliedRevision - 1
                markedStale = true
            }
        }
        @Assert(markedStale, true)
        let versionBefore = domain.version()
        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, false)
        @Assert(result.reason, "stale_draft")
        @Assert(result.conflict, true)
        @Assert(result.issues.size, 1)
        @Assert(result.focusedRecordId, recordId)
        @Assert(result.focusedFieldId, "baseAppliedRevision")
        if (let Some(issue) <- Wave14RuleSaveIssueFor(result.issues, recordId, "baseAppliedRevision")) {
            @Assert(issue.code, "stale_draft")
            @Assert(issue.fieldLabel, "规则版本")
        } else {
            @Assert(false, true)
        }
        @Assert(domain.version(), versionBefore)
        @Assert(domain.snapshot().recordById(recordId).label, "规则甲")
        @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)
        @Assert(domain.hasUnappliedDrafts(), true)
        if (let Some(form) <- domain.formSnapshotForRecord(recordId)) {
            @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "旧基线草稿")
        } else {
            @Assert(false, true)
        }
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveExternalModificationKeepsDraftAndDisk(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("external.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "w14-external-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "冲突草稿", 4, 4).applied, true)
        let externalPayload = "CJGUI_RULE_SET 1\nEXTERNAL W14\n"
        File.writeTo(Path(path), externalPayload.toArray())
        let versionBefore = domain.version()

        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, false)
        @Assert(result.reason, "external_file_conflict")
        @Assert(result.conflict, true)
        @Assert(result.savedRecordIds.size, 0)
        @Assert(result.issues.size, 0)
        @Assert(domain.version(), versionBefore)
        @Assert(domain.snapshot().recordById(recordId).label, "规则甲")
        @Assert(String.fromUtf8(File.readFrom(path)), externalPayload)
        @Assert(domain.hasUnappliedDrafts(), true)
        if (let Some(form) <- domain.formSnapshotForRecord(recordId)) {
            @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "冲突草稿")
        } else {
            @Assert(false, true)
        }
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveReadOnlyDestinationKeepsDraft(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("readonly.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "w14-readonly-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "只读失败草稿", 6, 6).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))
        let versionBefore = domain.version()
        let _ = FileInfo(Path(directory.toString())).setWritable(false)
        try {
            let result = domain.saveFromHumanTransaction()
            @Assert(result.saved, false)
            @Assert(result.reason, "file_write_failed")
            @Assert(result.conflict, false)
            @Assert(result.savedRecordIds.size, 0)
            @Assert(domain.version(), versionBefore)
            @Assert(domain.snapshot().recordById(recordId).label, "规则甲")
            @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)
            @Assert(domain.hasUnappliedDrafts(), true)
            if (let Some(form) <- domain.formSnapshotForRecord(recordId)) {
                @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
                    "只读失败草稿")
            } else {
                @Assert(false, true)
            }
        } finally {
            let _ = FileInfo(Path(directory.toString())).setWritable(true)
        }
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveAsWithDraftsPersistsAndNoChangeSaveIsIdempotent(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("save-as.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("未命名规则", true, 7, "cache", "w14-saveas-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "另存为草稿", 5, 5).applied, true)
        @Assert(domain.hasUnappliedDrafts(), true)

        let savedAs = domain.saveAsFromHumanTransaction(path)
        @Assert(savedAs.saved, true)
        @Assert(savedAs.reason, "saved")
        @Assert(savedAs.savedRecordIds.size, 1)
        @Assert(savedAs.savedRecordIds[0], recordId)
        @Assert(exists(path), true)
        @Assert(domain.snapshot().recordById(recordId).label, "另存为草稿")
        @Assert(domain.hasUnsavedContent(), false)
        @Assert(domain.hasUnappliedDrafts(), false)
        let reopened = Wave14RuleSaveReopened(path)
        @Assert(reopened.snapshot().recordById(recordId).label, "另存为草稿")

        // No draft and no applied change: the legacy save semantics remain a
        // successful, idempotent rewrite of the same file content.
        let bytesAfterSaveAs = String.fromUtf8(File.readFrom(path))
        let versionAfterSaveAs = domain.version()
        let second = domain.saveFromHumanTransaction()
        @Assert(second.saved, true)
        @Assert(second.reason, "saved")
        @Assert(second.savedRecordIds.size, 0)
        @Assert(second.versionAfter > versionAfterSaveAs, true)
        @Assert(String.fromUtf8(File.readFrom(path)), bytesAfterSaveAs)
        @Assert(domain.snapshot().isSaved, true)

        // Applied content changed with no draft: the transaction delegates to
        // the legacy save path and persists the new applied record.
        @Assert(domain.createRecordFromHuman("无草稿新增", true, 9, "cache", "w14-applied-only").applied, true)
        let appliedOnlyId = domain.selectedRecordId()
        let appliedOnly = domain.saveFromHumanTransaction()
        @Assert(appliedOnly.saved, true)
        @Assert(appliedOnly.reason, "saved")
        @Assert(appliedOnly.savedRecordIds.size, 0)
        @Assert(domain.hasUnappliedDrafts(), false)
        let reopenedApplied = Wave14RuleSaveReopened(path)
        @Assert(reopenedApplied.snapshot().recordById(appliedOnlyId).label, "无草稿新增")

        // An existing Save As target is refused before any draft is published.
        let occupied = directory.join("occupied.cjgui-rules").toString()
        File.writeTo(Path(occupied), "OCCUPIED\n".toArray())
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "目标已存在草稿", 7, 7).applied, true)
        let occupiedResult = domain.saveAsFromHumanTransaction(occupied)
        @Assert(occupiedResult.saved, false)
        @Assert(occupiedResult.reason, "save_target_exists")
        @Assert(occupiedResult.savedRecordIds.size, 0)
        @Assert(String.fromUtf8(File.readFrom(occupied)), "OCCUPIED\n")
        @Assert(domain.snapshot().recordById(recordId).label, "另存为草稿")
        @Assert(domain.hasUnappliedDrafts(), true)

        // A pathless Save reports the missing path and keeps the draft.
        let untitled = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(untitled.createRecordFromHuman("无路径规则", true, 7, "cache", "w14-nopath-create").applied, true)
        let untitledId = untitled.selectedRecordId()
        @Assert(untitled.editTextForCollectionItemFromHuman(untitledId,
            CjguiRuleSetEditingDomain.formLabelResourceId, "无路径草稿", 5, 5).applied, true)
        let noPath = untitled.saveFromHumanTransaction()
        @Assert(noPath.saved, false)
        @Assert(noPath.reason, "no_file_path")
        @Assert(untitled.hasUnappliedDrafts(), true)
        if (let Some(form) <- untitled.formSnapshotForRecord(untitledId)) {
            @Assert(form.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "无路径草稿")
        } else {
            @Assert(false, true)
        }
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveKeepsLegacyApplyCancelAndExternalSaveContracts(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("legacy.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newUntitled()
        @Assert(domain.createRecordFromHuman("规则甲", true, 7, "cache", "w14-legacy-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))

        // Explicit Apply still publishes immediately and remains independent.
        @Assert(domain.editSelectedLabelFromHuman("显式应用值", 5, 5).applied, true)
        @Assert(domain.applySelectedDraftFromHuman(domain.selectedDraftVersion()).applied, true)
        @Assert(domain.snapshot().recordById(recordId).label, "显式应用值")
        @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)

        // Explicit Cancel still restores the applied value.
        @Assert(domain.editSelectedLabelFromHuman("取消草稿", 4, 4).applied, true)
        @Assert(domain.cancelDraftFromHuman(domain.selectedDraftVersion(),
            domain.baseAppliedVersionForCollectionItem(recordId)).applied, true)
        @Assert(domain.formSnapshot().fieldForResourceId(
            CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "显式应用值")

        // The legacy human Save and external SAVE_RULE_SET still refuse an
        // unapplied draft exactly as before, leaving the file untouched.
        @Assert(domain.editSelectedLabelFromHuman("旧契约草稿", 5, 5).applied, true)
        let legacy = domain.saveFromHuman()
        @Assert(legacy.applied, false)
        @Assert(legacy.reason, "unapplied_drafts_require_apply_or_cancel")
        let external = domain.executeFromExternal(CjguiSharedOperationActionInvocation(
            "SAVE_RULE_SET", domain.version(),
            ArrayList<Int64>([CjguiRuleSetEditingDomain.ruleSetResourceId]),
            ArrayList<CjguiSharedOperationActionArgument>()))
        @Assert(external.applied, false)
        @Assert(external.reason, "unapplied_drafts_require_apply_or_cancel")
        @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)

        // The new transaction is the only route that persists this draft.
        let result = domain.saveFromHumanTransaction()
        @Assert(result.saved, true)
        @Assert(domain.snapshot().recordById(recordId).label, "旧契约草稿")
        let reopened = Wave14RuleSaveReopened(path)
        @Assert(reopened.snapshot().recordById(recordId).label, "旧契约草稿")
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}

@Test
func Wave14RuleSaveUsesTheDeclaredRetentionBoundary(): Unit {
    let directory = Directory.createTemp("/tmp")
    try {
        let path = directory.join("declared.cjgui-rules").toString()
        let domain = CjguiRuleSetEditingDomain.newWithRetentionRange(minimum: 365, maximum: 730)
        @Assert(domain.createRecordFromHuman("边界规则", true, 400, "cache", "w14-declared-create").applied, true)
        let recordId = domain.selectedRecordId()
        @Assert(domain.saveAsFromHuman(path).applied, true)
        let beforeBytes = String.fromUtf8(File.readFrom(path))
        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "100", 3, 3).applied, true)
        let versionBefore = domain.version()
        let refused = domain.saveFromHumanTransaction()
        @Assert(refused.saved, false)
        @Assert(refused.reason, "invalid_drafts")
        @Assert(refused.focusedRecordId, recordId)
        @Assert(refused.focusedFieldId, "retentionCount")
        @Assert(refused.focusedFieldResourceId, CjguiRuleSetEditingDomain.formRetentionResourceId)
        if (let Some(issue) <- Wave14RuleSaveIssueFor(refused.issues, recordId, "retentionCount")) {
            @Assert(issue.code, "retention_count_out_of_range")
        } else {
            @Assert(false, true)
        }
        @Assert(domain.version(), versionBefore)
        @Assert(domain.snapshot().recordById(recordId).retentionCount, 400)
        @Assert(String.fromUtf8(File.readFrom(path)), beforeBytes)

        @Assert(domain.editTextForCollectionItemFromHuman(recordId,
            CjguiRuleSetEditingDomain.formRetentionResourceId, "500", 3, 3).applied, true)
        let accepted = domain.saveFromHumanTransaction()
        @Assert(accepted.saved, true)
        @Assert(domain.snapshot().recordById(recordId).retentionCount, 500)
        let reopened = CjguiRuleSetEditingDomain.newWithRetentionRange(minimum: 365, maximum: 730)
        @Assert(reopened.openFromHuman(path).applied, true)
        @Assert(reopened.snapshot().recordById(recordId).retentionCount, 500)
    } finally {
        let _ = removeIfExists(directory, recursive: true)
    }
}