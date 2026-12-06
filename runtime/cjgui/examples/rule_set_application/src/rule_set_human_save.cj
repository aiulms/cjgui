package cjgui_rule_set_application

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*

/// One field/record address that blocked a human Save transaction. It is built
/// from the owner's own draft validator, so the window can focus the exact
/// input that must be corrected before Save can commit.
public class CjguiRuleSetHumanSaveIssue {
    public let recordId: Int64
    public let fieldId: String
    public let fieldResourceId: Int64
    public let fieldLabel: String
    public let code: String
    public let draftText: String

    public init(recordId: Int64, fieldId: String, fieldResourceId: Int64,
        fieldLabel: String, code: String, draftText: String) {
        this.recordId = recordId; this.fieldId = fieldId
        this.fieldResourceId = fieldResourceId; this.fieldLabel = fieldLabel
        this.code = code; this.draftText = draftText
    }

    /// Stable address for a UI focus request: record id plus declared field id.
    public func focusToken(): String { return "${recordId}:${fieldId}" }
}

/// Result of the human Save transaction. `saved == true` means one candidate
/// snapshot reached disk and was then published into applied values, history
/// and clean draft state. A false result with `conflict == true` asks the
/// caller to resync before retrying; every false result leaves the drafts and
/// the on-disk file exactly as they were.
public class CjguiRuleSetHumanSaveResult {
    public let saved: Bool
    public let conflict: Bool
    public let reason: String
    public let versionBefore: Int64
    public let versionAfter: Int64
    public let filePath: String
    public let savedRecordIds: ArrayList<Int64>
    public let issues: ArrayList<CjguiRuleSetHumanSaveIssue>
    public let focusedRecordId: Int64
    public let focusedFieldId: String
    public let focusedFieldResourceId: Int64

    public init(saved: Bool, conflict: Bool, reason: String, versionBefore: Int64,
        versionAfter: Int64, filePath: String, savedRecordIds: ArrayList<Int64>,
        issues: ArrayList<CjguiRuleSetHumanSaveIssue>, focusedRecordId: Int64,
        focusedFieldId: String, focusedFieldResourceId: Int64) {
        this.saved = saved; this.conflict = conflict; this.reason = reason
        this.versionBefore = versionBefore; this.versionAfter = versionAfter
        this.filePath = filePath
        this.savedRecordIds = ArrayList<Int64>(savedRecordIds)
        this.issues = ArrayList<CjguiRuleSetHumanSaveIssue>(issues)
        this.focusedRecordId = focusedRecordId
        this.focusedFieldId = focusedFieldId
        this.focusedFieldResourceId = focusedFieldResourceId
    }

    public func firstIssue(): ?CjguiRuleSetHumanSaveIssue {
        if (issues.size == 0) { return None }
        return Some(issues[0])
    }

    /// Compatibility projection for callers that already consume the shared
    /// operation result shape.
    public func asActionResult(): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(saved, conflict, versionBefore, versionAfter, reason)
    }
}

/// A dirty record captured while the owner lock is held. The transaction never
/// reads the mutable record except through this immutable candidate.
internal class CjguiRuleSetHumanSaveDraft {
    let recordId: Int64
    let label: String
    let enabled: Bool
    let retentionText: String
    let excludedType: String
    let notes: String
    let appliedRevision: Int64
    let baseAppliedRevision: Int64
    let draftVersion: Int64

    init(recordId: Int64, label: String, enabled: Bool, retentionText: String,
        excludedType: String, notes: String, appliedRevision: Int64,
        baseAppliedRevision: Int64, draftVersion: Int64) {
        this.recordId = recordId; this.label = label; this.enabled = enabled
        this.retentionText = retentionText; this.excludedType = excludedType
        this.notes = notes; this.appliedRevision = appliedRevision
        this.baseAppliedRevision = baseAppliedRevision; this.draftVersion = draftVersion
    }
}

/// A validated candidate value ready to be serialized and, after a successful
/// atomic write, committed into the owner's applied records.
internal class CjguiRuleSetHumanSaveApplied {
    let recordId: Int64
    let label: String
    let enabled: Bool
    let retentionCount: Int64
    let excludedType: String
    let notes: String

    init(recordId: Int64, label: String, enabled: Bool, retentionCount: Int64,
        excludedType: String, notes: String) {
        this.recordId = recordId; this.label = label; this.enabled = enabled
        this.retentionCount = retentionCount; this.excludedType = excludedType
        this.notes = notes
    }
}

/// The human-level Save transaction. Its ordering is the contract:
///   1. capture every dirty record while the owner lock is held;
///   2. validate every affected record, its fields and its base revision;
///   3. serialize one candidate snapshot WITHOUT touching applied state;
///   4. write it through the existing lease/temp/recheck/atomic-replace path;
///   5. only after the write succeeds, publish applied values, one undo entry
///      and clean drafts.
/// Any failure before step 5 returns a classified result and preserves both
/// the drafts and the original file.
internal class CjguiRuleSetHumanSaveTransaction {
    private let domain: CjguiRuleSetEditingDomain

    init(domain: CjguiRuleSetEditingDomain) { this.domain = domain }

    func run(path: String, isSaveAs: Bool): CjguiRuleSetHumanSaveResult {
        let versionBefore = this.domain.versionValue
        let drafts = ArrayList<CjguiRuleSetHumanSaveDraft>()
        for (record in this.domain.records) {
            if (this.domain.hasUnappliedDraftUnlocked(record)) {
                drafts.add(CjguiRuleSetHumanSaveDraft(
                    record.id, record.draftLabel, record.draftEnabled,
                    record.draftRetentionCount, record.draftExcludedType,
                    record.draftNotes, record.appliedRevision,
                    record.baseAppliedRevision, record.draftVersion))
            }
        }

        // No unapplied draft: keep the proven legacy save contract (idempotent
        // rewrite, lease, external-file conflict and write-failure semantics).
        if (drafts.size == 0) {
            let legacy = this.domain.saveUnlocked(path, isSaveAs)
            return CjguiRuleSetHumanSaveResult(
                legacy.applied, legacy.isVersionConflict, legacy.reason,
                legacy.versionBefore, legacy.versionAfter, this.domain.currentFilePath,
                ArrayList<Int64>(), ArrayList<CjguiRuleSetHumanSaveIssue>(), -1, "", 0)
        }

        let fieldIssues = ArrayList<CjguiRuleSetHumanSaveIssue>()
        let staleIssues = ArrayList<CjguiRuleSetHumanSaveIssue>()
        for (draft in drafts) {
            let record = match (this.domain.recordForIdUnlocked(draft.recordId)) {
                case Some(value) => value
                case None => return this.failure("unknown_record", false, versionBefore,
                    this.domain.currentFilePath, ArrayList<CjguiRuleSetHumanSaveIssue>())
            }
            let issues = this.domain.draftIssuesUnlocked(record)
            // Publish validation feedback on the draft's own fields without
            // changing the draft, draft version or applied revision.
            record.labelError = issues.label
            record.retentionError = issues.retention
            record.excludedError = issues.excludedType
            record.notesError = issues.notes
            if (issues.label.size > 0) {
                fieldIssues.add(this.issue(draft.recordId, "label", issues.label, draft.label))
            }
            if (issues.retention.size > 0) {
                fieldIssues.add(this.issue(draft.recordId, "retentionCount", issues.retention, draft.retentionText))
            }
            if (issues.excludedType.size > 0) {
                fieldIssues.add(this.issue(draft.recordId, "excludedType", issues.excludedType, draft.excludedType))
            }
            if (issues.notes.size > 0) {
                fieldIssues.add(this.issue(draft.recordId, "notes", issues.notes, draft.notes))
            }
            if (draft.baseAppliedRevision != draft.appliedRevision) {
                staleIssues.add(this.issue(draft.recordId, "baseAppliedRevision", "stale_draft", ""))
            }
        }

        let issues = ArrayList<CjguiRuleSetHumanSaveIssue>()
        issues.add(all: fieldIssues)
        issues.add(all: staleIssues)
        if (staleIssues.size > 0) {
            this.domain.status = "保存未完成：规则草稿基于旧版本；草稿与磁盘文件已保留"
            return this.result(false, true, "stale_draft", versionBefore,
                this.domain.currentFilePath, ArrayList<Int64>(), issues)
        }
        if (fieldIssues.size > 0) {
            this.domain.status = "保存未完成：存在非法规则输入；草稿与磁盘文件已保留"
            return this.result(false, false, "invalid_drafts", versionBefore,
                this.domain.currentFilePath, ArrayList<Int64>(), issues)
        }
        if (path.size == 0) {
            this.domain.status = "保存未完成：没有可保存的文件路径"
            return this.result(false, false, "no_file_path", versionBefore,
                this.domain.currentFilePath, ArrayList<Int64>(), issues)
        }

        let applied = ArrayList<CjguiRuleSetHumanSaveApplied>()
        let overrides = HashMap<Int64, CjguiRuleSetHumanSaveApplied>()
        for (draft in drafts) {
            let retention = match (Int64.tryParse(draft.retentionText)) {
                case Some(value) => value
                case None => return this.result(false, false, "invalid_drafts", versionBefore,
                    this.domain.currentFilePath, ArrayList<Int64>(), issues)
            }
            let value = CjguiRuleSetHumanSaveApplied(draft.recordId, draft.label,
                draft.enabled, retention, draft.excludedType, draft.notes)
            applied.add(value)
            let _ = overrides.add(value.recordId, value)
        }

        let targetPath = this.domain.absoluteRuleSetPath(path)
        let payload = this.domain.serializeRuleSetWithDraftValuesUnlocked(overrides)
        let failure = this.domain.persistHumanSaveSnapshotUnlocked(targetPath, isSaveAs, payload)
        if (failure.size > 0) {
            this.domain.status = humanSaveFailureStatus(failure)
            let conflict = failure == "external_file_conflict" || failure == "save_in_progress"
            return this.result(false, conflict, failure, versionBefore, targetPath,
                ArrayList<Int64>(), ArrayList<CjguiRuleSetHumanSaveIssue>())
        }

        // The snapshot is on disk. Publish exactly that snapshot and nothing
        // else: one undo entry for the whole transaction, then applied values,
        // cleared drafts/errors and the new persistence baseline.
        this.domain.recordUndoUnlocked()
        let savedIds = ArrayList<Int64>()
        for (value in applied) {
            let record = this.domain.recordForIdUnlocked(value.recordId).getOrThrow()
            record.label = value.label; record.enabled = value.enabled
            record.retentionCount = value.retentionCount
            record.excludedType = value.excludedType; record.notes = value.notes
            record.appliedRevision += 1
            record.baseAppliedRevision = record.appliedRevision
            record.activeFieldId = ""
            this.domain.clearValidationUnlocked(record)
            record.draftVersion += 1
            savedIds.add(value.recordId)
        }
        this.domain.commitContentUnlocked(savedIds, "draft_applied_on_save")
        this.domain.currentFilePath = targetPath
        this.domain.lastPersistedPayload = payload
        this.domain.versionValue += 1
        this.domain.status = "规则集已保存（已应用 ${applied.size} 条规则草稿）"
        this.domain.appendChangeUnlocked(CjguiRuleSetEditingDomain.ruleSetResourceId, "file_saved")
        return this.result(true, false, "saved", versionBefore, targetPath,
            savedIds, ArrayList<CjguiRuleSetHumanSaveIssue>())
    }

    private func issue(recordId: Int64, fieldId: String, code: String, draftText: String): CjguiRuleSetHumanSaveIssue {
        return CjguiRuleSetHumanSaveIssue(recordId, fieldId,
            humanSaveFieldResourceId(fieldId), humanSaveFieldLabel(fieldId), code, draftText)
    }

    private func result(saved: Bool, conflict: Bool, reason: String, versionBefore: Int64,
        filePath: String, savedIds: ArrayList<Int64>,
        issues: ArrayList<CjguiRuleSetHumanSaveIssue>): CjguiRuleSetHumanSaveResult {
        let focusedRecordId = if (issues.size > 0) { issues[0].recordId } else { -1 }
        let focusedFieldId = if (issues.size > 0) { issues[0].fieldId } else { "" }
        let focusedFieldResourceId = if (issues.size > 0) { issues[0].fieldResourceId } else { 0 }
        return CjguiRuleSetHumanSaveResult(saved, conflict, reason, versionBefore,
            this.domain.versionValue, filePath, savedIds, issues,
            focusedRecordId, focusedFieldId, focusedFieldResourceId)
    }

    private func failure(reason: String, conflict: Bool, versionBefore: Int64,
        filePath: String, issues: ArrayList<CjguiRuleSetHumanSaveIssue>): CjguiRuleSetHumanSaveResult {
        return this.result(false, conflict, reason, versionBefore, filePath,
            ArrayList<Int64>(), issues)
    }
}

private func humanSaveFieldResourceId(fieldId: String): Int64 {
    if (fieldId == "label") { return CjguiRuleSetEditingDomain.formLabelResourceId }
    if (fieldId == "enabled") { return CjguiRuleSetEditingDomain.formEnabledResourceId }
    if (fieldId == "retentionCount") { return CjguiRuleSetEditingDomain.formRetentionResourceId }
    if (fieldId == "excludedType") { return CjguiRuleSetEditingDomain.formExcludedTypeResourceId }
    if (fieldId == "notes") { return CjguiRuleSetEditingDomain.formNotesResourceId }
    return 0
}

private func humanSaveFieldLabel(fieldId: String): String {
    if (fieldId == "label") { return "规则名称" }
    if (fieldId == "enabled") { return "启用规则" }
    if (fieldId == "retentionCount") { return "保留天数" }
    if (fieldId == "excludedType") { return "排除类型" }
    if (fieldId == "notes") { return "备注说明" }
    if (fieldId == "baseAppliedRevision") { return "规则版本" }
    return ""
}

private func humanSaveFailureStatus(reason: String): String {
    if (reason == "external_file_conflict") {
        return "保存未完成：文件已在外部修改；草稿与磁盘文件已保留"
    }
    if (reason == "save_in_progress") {
        return "另一个规则集实例正在保存；请稍后重试"
    }
    if (reason == "save_target_exists") {
        return "保存目标已存在；请选择其他位置"
    }
    if (reason == "file_read_failed") {
        return "保存未完成：无法读取原文件；草稿已保留"
    }
    return "保存失败：无法写入规则集文件；草稿已保留"
}