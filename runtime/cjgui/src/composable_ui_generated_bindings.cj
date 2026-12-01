package cjgui

import std.collection.*
import cjgui_shared_operation_core.*

/// Experimental, immutable projection of ONE existing form-owner read. It
/// owns no editable draft, rule, queue or lifetime. Missing feedback is unknown.
public class CjguiGeneratedUiFormFeedback {
    public let snapshot: CjguiSharedFormSnapshot
    public let declarations: CjguiSharedFormBinding
    public let ownerResourceId: Int64
    private let fieldStates: HashMap<String, CjguiSharedAvailability>
    private let actionStates: HashMap<String, CjguiSharedAvailability>
    private let readOnlyTextFields: ?ArrayList<String>

    /// A view may keep known, write-blocked text fields readable and selectable.
    /// This presentation restriction leaves the owner declaration and write
    /// availability (including the app's refusal reason) intact.
    public init(snapshot: CjguiSharedFormSnapshot, declarations: CjguiSharedFormBinding, ownerResourceId: Int64,
        fieldStates: HashMap<String, CjguiSharedAvailability>, actionStates: HashMap<String, CjguiSharedAvailability>,
        readOnlyTextFields!: ?ArrayList<String> = None) {
        this.snapshot = snapshot
        this.declarations = declarations
        this.ownerResourceId = ownerResourceId
        this.fieldStates = HashMap<String, CjguiSharedAvailability>(fieldStates)
        this.actionStates = HashMap<String, CjguiSharedAvailability>(actionStates)
        this.readOnlyTextFields = readOnlyTextFields.map({ fields => ArrayList<String>(fields) })
    }

    public func fieldFor(fieldId: String): ?CjguiSharedFormFieldProjection {
        for (field in snapshot.allFields()) {
            if (field.fieldId == fieldId) { return Some(field) }
        }
        return None
    }
    public func descriptorFor(fieldId: String): ?CjguiSharedFormFieldDescriptor {
        for (field in declarations.allFields()) {
            if (field.fieldId == fieldId) { return Some(field) }
        }
        return None
    }
    public func fieldAvailability(fieldId: String): CjguiSharedAvailability {
        return fieldStates.get(fieldId) ?? CjguiSharedAvailability.unknown()
    }
    public func actionAvailability(actionName: String): CjguiSharedAvailability {
        return actionStates.get(actionName) ?? CjguiSharedAvailability.unknown()
    }
    func isTextReadOnlyInView(fieldId: String): Bool {
        return readOnlyTextFields.map({ fields => fields.contains(fieldId) }) ?? false
    }
}

/// Application-owned bindings for generated fields and actions. Implementors
/// read live business state; the generated description never stores values.
public interface CjguiGeneratedUiBindingProvider {
    /// Experimental opt-in. Values, validation and action conditions come from
    /// the SAME immutable owner snapshot. None means validation is UNKNOWN,
    /// even when a legacy producer previously emitted ERROR none.
    func formFeedback(): ?CjguiGeneratedUiFormFeedback { return None }
    /// Per-instance owner feedback for composites. All values in the returned
    /// object MUST belong to ONE snapshot of that instance's owner (draft and
    /// applied values, errors, dirty/canApply, action availability). The
    /// default answers "unknown": legacy single-owner providers keep the call
    /// above and never receive a guessed per-instance projection.
    func formFeedback(instanceKey: String): ?CjguiGeneratedUiFormFeedback {
        let _ = instanceKey
        return None
    }
    /// The shared field resource id for a field id, so a generated input
    /// references exactly the same field the handwritten form binds. Returns
    /// a negative value when the field is unknown.
    func fieldResourceId(fieldId: String): Int64
    /// The business owner target the field currently edits (for example the
    /// selected record id). A negative value means the field is not editable
    /// right now, and the generated input must not accept text.
    func fieldOperationResourceId(fieldId: String): Int64
    /// Instance-aware owner resolution for application composites. Two
    /// instances of the SAME kind can edit the same declared field while owning
    /// different business objects; the default delegates to the legacy method
    /// so existing providers keep their exact behavior.
    func fieldOperationResourceId(fieldId: String, instanceKey: String): Int64 {
        let _ = instanceKey
        return fieldOperationResourceId(fieldId)
    }
    /// Draft text for a field ("", when the field has no text value).
    func draftText(fieldId: String): String
    /// The ONE declared Select field binding (options, controller and owner
    /// commit) a generated factory may present. None means the provider did not
    /// declare select options for this field; the candidate is refused.
    func generatedSelectBinding(fieldId: String): ?CjguiSelectFieldBinding {
        let _ = fieldId
        return None
    }
    /// Instance-aware draft projection for composites. The default preserves
    /// the single-owner provider contract.
    func draftText(fieldId: String, instanceKey: String): String {
        let _ = instanceKey
        return draftText(fieldId)
    }
    /// Applied text for a field.
    func appliedText(fieldId: String): String
    /// Draft boolean value and whether the field is a boolean field.
    func draftBoolean(fieldId: String): ?Bool
    /// Instance-aware boolean draft projection for composites.
    func draftBoolean(fieldId: String, instanceKey: String): ?Bool {
        let _ = instanceKey
        return draftBoolean(fieldId)
    }
    /// Executes an application action; returns the human-readable outcome and
    /// whether the domain applied it.
    func executeAction(actionName: String, nodeKey: String): CjguiGeneratedUiActionResult
    /// Whether the action is currently executable.
    func actionAvailable(actionName: String): Bool    /// CURRENT, dynamic availability of one field's write: may it be edited
    /// right now, and if not, why. It must come from the SAME owner condition the
    /// write path enforces, so an editor's enabled state never promises a write
    /// the owner will refuse (the owner still re-checks inside its transaction).
    /// The default answers "unknown": a provider that has no evaluable condition
    /// does not claim either verdict.
    func fieldAvailability(fieldId: String): CjguiSharedAvailability {
        return CjguiSharedAvailability.unknown()
    }
    /// Instance-aware availability for a composite instance's field. The
    /// default preserves the owner-wide answer.
    func fieldAvailability(fieldId: String, instanceKey: String): CjguiSharedAvailability {
        let _ = instanceKey
        return fieldAvailability(fieldId)
    }
    /// CURRENT, dynamic availability of one action, from the same owner
    /// condition. The default answers "unknown".
    func actionAvailability(actionName: String): CjguiSharedAvailability {
        return CjguiSharedAvailability.unknown()
    }
    /// Instance-aware action availability for a composite instance. The default
    /// preserves the owner-wide answer for existing single-owner providers.
    func actionAvailability(actionName: String, instanceKey: String): CjguiSharedAvailability {
        let _ = instanceKey
        return actionAvailability(actionName)
    }
    /// The owner target an instance's action operates on, or a negative value
    /// when the provider has no targeted route. An ordinary action with a
    /// command option uses the empty instance key and requires a live target.
    func actionOperationResourceId(actionName: String, instanceKey: String): Int64 {
        let _ = actionName
        let _ = instanceKey
        return -1
    }
    /// Instance-aware action execution. The default preserves the exact
    /// single-owner behaviour; a multi-object provider routes by the accepted
    /// instance key and must refuse a target that moved.
    func executeAction(actionName: String, nodeKey: String,
        instanceKey: String): CjguiGeneratedUiActionResult {
        let _ = instanceKey
        return executeAction(actionName, nodeKey)
    }
    /// Instance action execution with the ORIGINAL accepted owner target and
    /// instance generation. The framework verifies the accepted element first;
    /// a multi-object provider must additionally refuse when its own binding no
    /// longer resolves the key to `ownerTargetResourceId` (returned as
    /// `owner_target_retired`) instead of executing on the new object.
    ///
    /// The default preserves legacy single-owner behaviour: a provider that
    /// declares no per-instance target (`actionOperationResourceId` keeps its
    /// -1 default) has nothing to prove by owner, so it keeps dispatching
    /// through the older overloads exactly as before. When the accepted
    /// element DOES carry a real owner target, the default cannot deliver that
    /// target to an older overload; silently re-resolving the instance key
    /// could act on a newer object, so it refuses by name and the caller sees
    /// no write instead of a wrong one.
    func executeAction(actionName: String, nodeKey: String, instanceKey: String,
        ownerTargetResourceId: Int64, instanceIncarnation: Int64): CjguiGeneratedUiActionResult {
        if (ownerTargetResourceId >= 0) {
            return CjguiGeneratedUiActionResult(false,
                CJGUI_GENERATED_ACTION_OWNER_TARGET_UNSUPPORTED)
        }
        let _ = instanceIncarnation
        return executeAction(actionName, nodeKey, instanceKey)
    }

    /// R3（h-source-preview-followup 2026-10-02）：生成 TEXT 字段的 owned 范围
    /// 文本会话能力探测。返回 true 的字段在编辑聚焦时由框架绑定通用范围桥
    /// （CjguiGeneratedFieldRangeSession），系统输入经会话以精确范围增量到达
    /// owner；默认 false——未实现 owner 事务文本写的 provider 不绑定，行为
    /// 与之前完全一致（无会话则整值提交被 native 降级为视觉预览）。
    func rangeTextEditSupported(fieldId: String): Bool {
        let _ = fieldId
        return false
    }
    /// Instance-aware text session probe. The default preserves the single
    /// owner contract; a multi-object provider opts in per instance.
    func rangeTextEditSupported(fieldId: String, instanceKey: String): Bool {
        let _ = instanceKey
        return rangeTextEditSupported(fieldId)
    }
    /// 该字段文本所属的 owner 版本（applyTextEdit 校验的同一版本序列）。
    /// 默认 -1 表示不可用（配合默认不支持，不参与绑定）。
    func fieldTextVersion(fieldId: String): Int64 {
        let _ = fieldId
        return -1
    }
    func fieldTextVersion(fieldId: String, instanceKey: String): Int64 {
        let _ = instanceKey
        return fieldTextVersion(fieldId)
    }
    /// owner 事务内的文本写：`newText` 是框架桥按 `expectedVersion` 版本的
    /// 现值精确重组出的**完整新值**（范围语义由桥保证）；owner 必须在事务内
    /// 校验版本后整体应用或按冲突拒绝，绝不部分写入。默认拒绝。
    func applyTextEdit(fieldId: String, expectedVersion: Int64, newText: String): CjguiRangeTextEditOutcome {
        let _ = fieldId
        let _ = expectedVersion
        let _ = newText
        return CjguiRangeTextEditOutcome.rejected(-1, "text_edit_unsupported")
    }
    func applyTextEdit(fieldId: String, expectedVersion: Int64, newText: String,
        instanceKey: String): CjguiRangeTextEditOutcome {
        let _ = instanceKey
        return applyTextEdit(fieldId, expectedVersion, newText)
    }
    /// 与写串行的版本确认（会话恢复的原子采纳用）：版本仍为 expectedVersion
    /// 时执行 action 并返回其结果，否则 false。默认 false（恢复按具名失败
    /// 走有界重试，不影响普通输入链）。
    func confirmFieldTextVersion(fieldId: String, expectedVersion: Int64, action: () -> Bool): Bool {
        let _ = fieldId
        let _ = expectedVersion
        let _ = action
        return false
    }
    func confirmFieldTextVersion(fieldId: String, expectedVersion: Int64, action: () -> Bool,
        instanceKey: String): Bool {
        let _ = instanceKey
        return confirmFieldTextVersion(fieldId, expectedVersion, action)
    }
    /// 把该字段源字节选区从 fromVersion 映射到当前版本；返回
    /// (当前版本, 新start, 新end)，无法无歧义映射时 None。默认 None
    /// （外部改版后的旧选区按不可映射具名处理，不猜偏移）。
    func rebaseFieldTextSelection(fieldId: String, fromVersion: Int64, startByte: Int64, endByte: Int64): ?(Int64,
        Int64, Int64) {
        let _ = fieldId
        let _ = fromVersion
        let _ = startByte
        let _ = endByte
        return None
    }
    func rebaseFieldTextSelection(fieldId: String, fromVersion: Int64, startByte: Int64, endByte: Int64,
        instanceKey: String): ?(Int64, Int64, Int64) {
        let _ = instanceKey
        return rebaseFieldTextSelection(fieldId, fromVersion, startByte, endByte)
    }
}

public class CjguiGeneratedUiActionResult {
    public let applied: Bool
    public let reason: String

    public init(applied: Bool, reason: String) {
        this.applied = applied
        this.reason = reason
    }
}

/// Public submission outcome. Candidate acceptance is deliberately separate
/// from scene acceptance: a candidate may be validated, rendered and prepared
/// while the window has not yet accepted the scene that contains it. The
/// accepted structure version only advances when the scene is accepted, and
/// the caller can distinguish the two states.
public class CjguiGeneratedUiSubmitResult {
    public let candidateAccepted: Bool
    public let sceneAccepted: Bool
    public let reason: String
    public let path: String
    public let structureVersionBefore: Int64
    public let structureVersionAfter: Int64
    public let candidateVersion: Int64
    /// Token of THIS submission attempt (0 only for a caller that did not go
    /// through the holder). The token, not the version, is what an external
    /// caller uses to ask about its own submission afterwards.
    public let candidateToken: Int64
    /// Stable receipt string of this attempt.
    public let receipt: String

    public init(candidateAccepted: Bool, sceneAccepted: Bool, reason: String, path: String,
        structureVersionBefore: Int64, structureVersionAfter: Int64, candidateVersion!: Int64 = 0,
        candidateToken!: Int64 = 0, receipt!: String = "") {
        this.candidateAccepted = candidateAccepted
        this.sceneAccepted = sceneAccepted
        this.reason = reason
        this.path = path
        this.structureVersionBefore = structureVersionBefore
        this.structureVersionAfter = structureVersionAfter
        this.candidateVersion = candidateVersion
        this.candidateToken = candidateToken
        this.receipt = receipt
    }
}
