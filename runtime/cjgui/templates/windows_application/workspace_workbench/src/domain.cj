// Business owner shared by both generated regions and the handwritten controls of
// the workspace template: one declaration set, one draft
// state machine and one action set shared by the handwritten area, the runtime
// generated region and the public client. It lives in the application package
// so the consumer edits business fields and rules here, not in the SDK.
package __CJGUI_APP_NAME__

import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.random.*

/// Shared notification-threshold truth used by both the headless public-core
/// consumer and the normal composable window. It deliberately has no renderer
/// dependency and no backup-rule fields.
public class CjguiWorkspaceNoteSnapshot {
    public let version: Int64
    public let channel: String
    public let threshold: Int64
    public let enabled: Bool
    /// 应用侧新增的业务字段：备注，最长 8 个字符，随草稿一起应用。
    public let note: String
    public init(version: Int64, channel: String, threshold: Int64, enabled: Bool, note: String) {
        this.version = version
        this.channel = channel
        this.threshold = threshold
        this.enabled = enabled
        this.note = note
    }
}

public class CjguiWorkspaceNoteDomain <: CjguiSharedEditableFormDomain & CjguiSharedOperationChangeDomain {
    public static let resourceId: Int64 = 9200
    /// One business owner per generated region FORM; the owner resource id is
    /// declared by the application and never derived from a window/region.
    public let ownerResourceId: Int64
    /// Per-instance field resource base. Two ordinary workbench objects use the
    /// same field rules but cannot share numeric field ids or public targets.
    private let fieldBaseValue: Int64
    /// Stable application-owned object key shown in context/diagnostics.
    public let objectKey: String
    private var selectedObjectValue: String = ""
    public static let thresholdMinimum: Int64 = 1
    public static let thresholdMaximum: Int64 = 100
    private static let channelMaximumBytes: Int64 = 32
    private static let noteMaximumBytes: Int64 = 8
    private var versionValue: Int64
    private var channel: String
    private var threshold: Int64
    private var enabled: Bool
    private var note: String
    private var appliedVersion: Int64
    private var draftChannel: String
    private var draftThreshold: String
    private var draftEnabled: Bool
    private var draftNote: String
    private var draftVersion: Int64
    private var baseAppliedVersion: Int64
    private let streamIdentity: String
    private let changeLog: ArrayList<CjguiSharedOperationChangeEntry>

    public init(ownerResourceId!: Int64 = CjguiWorkspaceNoteDomain.resourceId,
        fieldBase!: Int64 = 9100, objectKey!: String = "A") {
        this.ownerResourceId = ownerResourceId
        this.fieldBaseValue = fieldBase
        this.objectKey = objectKey
        this.selectedObjectValue = objectKey
        this.versionValue = 0
        this.channel = "邮件"
        this.threshold = 70
        this.enabled = false
        this.note = ""
        this.appliedVersion = 0
        this.draftChannel = channel
        this.draftThreshold = threshold.toString()
        this.draftEnabled = enabled
        this.draftNote = note
        this.draftVersion = 0
        this.baseAppliedVersion = 0
        // The descriptor instance has a fresh capability per launch; retaining
        // its identity in the stream name prevents callers from treating a
        // restarted domain's numeric version as the same cursor.
        this.streamIdentity = "workspace_note_stream_${Random().nextUInt64()}"
        this.changeLog = ArrayList<CjguiSharedOperationChangeEntry>()
    }
    public func resourceType(): String {
        return "workspace_note"
    }
    public func formBinding(): CjguiSharedFormBinding {
        return CjguiSharedFormBinding(
            ArrayList<CjguiSharedFormFieldDescriptor>(
                [
                    CjguiSharedFormFieldDescriptor(this.fieldBaseValue + 1, "deliveryChannel", "通道", "TEXT", required: true),
                    CjguiSharedFormFieldDescriptor(this.fieldBaseValue + 2, "triggerThreshold",
                        "阈值（${thresholdMinimum}–${thresholdMaximum}）", "INTEGER", required: true,
                        minimum: thresholdMinimum, maximum: thresholdMaximum),
                    CjguiSharedFormFieldDescriptor(this.fieldBaseValue + 3, "isEnabled", "启用异常提醒", "BOOLEAN"),
                    CjguiSharedFormFieldDescriptor(this.fieldBaseValue + 4, "deliveryNote", "备注（≤8 字节）", "TEXT")
                ]
            )
        )
    }
    public func formSnapshot(): CjguiSharedFormSnapshot {
        return draftSnapshot()
    }
    public func editTextFromHuman(resourceId: Int64, text: String, selectionStart: Int64, selectionEnd: Int64): CjguiSharedOperationActionResult {
        let _ = selectionStart;
        let _ = selectionEnd
        let binding = formBinding();
        let index = binding.controlIndexForResourceId(resourceId)
        if (index < 0 || binding.fieldAtControlIndex(index).editorKind == "BOOLEAN") {
            return rejected(false, "unknown_draft_field")
        }
        return editDraftText(binding.fieldAtControlIndex(index).fieldId, text, draftVersion)
    }
    public func editBooleanFromHuman(resourceId: Int64, value: Bool): CjguiSharedOperationActionResult {
        let binding = formBinding();
        let index = binding.controlIndexForResourceId(resourceId)
        if (index < 0 || binding.fieldAtControlIndex(index).editorKind != "BOOLEAN") {
            return rejected(false, "unknown_draft_field")
        }
        return editDraftBoolean(binding.fieldAtControlIndex(index).fieldId, value, draftVersion)
    }
    public func notificationSnapshot(): CjguiWorkspaceNoteSnapshot {
        return CjguiWorkspaceNoteSnapshot(versionValue, channel, threshold, enabled, note)
    }
    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        return CjguiSharedOperationContextSnapshot(
            versionValue,
            "通知阈值",
            resourceType(),
            ArrayList<CjguiSharedOperationResource>(
                [
                    CjguiSharedOperationResource(
                        this.ownerResourceId,
                        "异常提醒",
                        ArrayList<CjguiSharedOperationField>(
                            [
                                CjguiSharedOperationField("deliveryChannel", CjguiSharedOperationValue.string(channel)),
                                CjguiSharedOperationField("triggerThreshold",
                                    CjguiSharedOperationValue.integer(threshold)),
                                CjguiSharedOperationField("isEnabled", CjguiSharedOperationValue.boolean(enabled)),
                                CjguiSharedOperationField("deliveryNote", CjguiSharedOperationValue.string(note)),
                                CjguiSharedOperationField("draftChannel", CjguiSharedOperationValue.string(draftChannel)),
                                CjguiSharedOperationField("draftThreshold",
                                    CjguiSharedOperationValue.string(draftThreshold)),
                                CjguiSharedOperationField("draftEnabled",
                                    CjguiSharedOperationValue.boolean(draftEnabled)),
                                CjguiSharedOperationField("draftNote", CjguiSharedOperationValue.string(draftNote)),
                                CjguiSharedOperationField("draftVersion",
                                    CjguiSharedOperationValue.integer(draftVersion)),
                                CjguiSharedOperationField("baseAppliedVersion",
                                    CjguiSharedOperationValue.integer(baseAppliedVersion)),
                                CjguiSharedOperationField("objectKey",
                                    CjguiSharedOperationValue.string(objectKey)),
                                CjguiSharedOperationField("selectedObject",
                                    CjguiSharedOperationValue.string(selectedObjectValue))
                            ]
                        )
                    )
                ]
            )
        )
    }
    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        return ArrayList<CjguiSharedOperationActionDescriptor>(
            [
                CjguiSharedOperationActionDescriptor(
                    "EDIT_DRAFT_TEXT",
                    "编辑通知草稿文本",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [
                            CjguiSharedOperationParameterDescriptor("fieldId", "STRING", true),
                            CjguiSharedOperationParameterDescriptor("text", "STRING", true),
                            CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)
                        ]
                    ),
                    1,
                    1
                ),
                CjguiSharedOperationActionDescriptor(
                    "EDIT_DRAFT_BOOLEAN",
                    "编辑通知草稿开关",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [
                            CjguiSharedOperationParameterDescriptor("fieldId", "STRING", true),
                            CjguiSharedOperationParameterDescriptor("value", "BOOLEAN", true),
                            CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)
                        ]
                    ),
                    1,
                    1
                ),
                CjguiSharedOperationActionDescriptor("APPLY_DRAFT", "应用通知草稿",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)]), 1, 1),
                CjguiSharedOperationActionDescriptor("CANCEL_DRAFT", "取消通知草稿",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)]), 1, 1),
                CjguiSharedOperationActionDescriptor(
                    "CONFIGURE_NOTIFICATION_THRESHOLD",
                    "配置通知阈值",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [
                            CjguiSharedOperationParameterDescriptor("channel", "STRING", true),
                            CjguiSharedOperationParameterDescriptor("threshold", "INTEGER", true),
                            CjguiSharedOperationParameterDescriptor("enabled", "BOOLEAN", true)
                        ]
                    ),
                    1,
                    1
                )
            ]
        )
    }
    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }
    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }
    public func draftSnapshot(): CjguiSharedFormSnapshot {
        return CjguiSharedFormSnapshot(
            versionValue,
            appliedVersion,
            draftVersion,
            baseAppliedVersion,
            ArrayList<CjguiSharedFormFieldProjection>(
                [
                    CjguiSharedFormFieldProjection(this.fieldBaseValue + 1, "deliveryChannel", CjguiSharedOperationValue.string(channel),
                        draftChannel, "", draftVersion, false, 0, 0),
                    CjguiSharedFormFieldProjection(this.fieldBaseValue + 2, "triggerThreshold",
                        CjguiSharedOperationValue.integer(threshold), draftThreshold, "", draftVersion, false, 0, 0),
                    CjguiSharedFormFieldProjection(this.fieldBaseValue + 3, "isEnabled", CjguiSharedOperationValue.boolean(enabled),
                        if (draftEnabled) {
                            "true"
                        } else {
                            "false"
                        }, "", draftVersion, false, 0, 0),
                    CjguiSharedFormFieldProjection(this.fieldBaseValue + 4, "deliveryNote", CjguiSharedOperationValue.string(note),
                        draftNote, "", draftVersion, false, 0, 0)
                ]
            ),
            baseAppliedVersion == appliedVersion && draftValidationReason().isEmpty(),
            if (draftValidationReason().isEmpty()) {
                "通知草稿"
            } else {
                draftValidationReason()
            }
        )
    }
    public func editDraftTextFromHuman(fieldId: String, text: String, expectedDraftVersion: Int64): CjguiSharedOperationActionResult {
        return editDraftText(fieldId, text, expectedDraftVersion)
    }
    public func editDraftBooleanFromHuman(fieldId: String, value: Bool, expectedDraftVersion: Int64): CjguiSharedOperationActionResult {
        return editDraftBoolean(fieldId, value, expectedDraftVersion)
    }
    public func applyDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedVersion: Int64): CjguiSharedOperationActionResult {
        return applyDraft(expectedDraftVersion, expectedBaseAppliedVersion)
    }
    public func cancelDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedVersion: Int64): CjguiSharedOperationActionResult {
        if (expectedDraftVersion != draftVersion || expectedBaseAppliedVersion != baseAppliedVersion) {
            return rejected(true, "stale_draft")
        }
        resetDraft();
        draftVersion += 1
        versionValue += 1
        recordChange("draft_cancelled");
        return accepted("draft_cancelled")
    }
    public func configureFromHuman(nextChannel: String, nextThreshold: Int64, nextEnabled: Bool): CjguiSharedOperationActionResult {
        return execute(
            CjguiSharedOperationActionInvocation(
                "CONFIGURE_NOTIFICATION_THRESHOLD",
                versionValue,
                ArrayList<Int64>([this.ownerResourceId]),
                ArrayList<CjguiSharedOperationActionArgument>(
                    [
                        CjguiSharedOperationActionArgument("channel", CjguiSharedOperationValue.string(nextChannel)),
                        CjguiSharedOperationActionArgument("threshold", CjguiSharedOperationValue.integer(nextThreshold)),
                        CjguiSharedOperationActionArgument("enabled", CjguiSharedOperationValue.boolean(nextEnabled))
                    ]
                )
            )
        )
    }
    public func changesSince(sinceVersion: Int64, resourceFilter: ArrayList<Int64>, expectedStreamIdentity: String): CjguiSharedOperationChanges {
        if ((expectedStreamIdentity.size > 0 && expectedStreamIdentity != streamIdentity) || sinceVersion < 0 ||
            sinceVersion > versionValue) {
            return CjguiSharedOperationChanges(sinceVersion, versionValue, streamIdentity, true,
                ArrayList<CjguiSharedOperationChangeEntry>())
        }
        let changes = ArrayList<CjguiSharedOperationChangeEntry>()
        for (entry in changeLog) {
            if (entry.version > sinceVersion && (resourceFilter.size == 0 || resourceFilter[0] == this.ownerResourceId)) {
                changes.add(entry)
            }
        }
        return CjguiSharedOperationChanges(sinceVersion, versionValue, streamIdentity, false, changes)
    }
    private func execute(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = versionValue
        if (invocation.targetResourceIds.size != 1 || invocation.targetResourceIds[0] != this.ownerResourceId) {
            return CjguiSharedOperationActionResult(false, false, before, before, "invalid_target")
        }
        if (invocation.expectedVersion != versionValue) {
            return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
        }
        if (invocation.actionName == "EDIT_DRAFT_TEXT") {
            if (let Some(fieldId) <- stringArgument(invocation, "fieldId")) {
                if (let Some(text) <- stringArgument(invocation, "text")) {
                    if (let Some(expected) <- integerArgument(invocation, "expectedDraftVersion")) {
                        return editDraftText(fieldId, text, expected)
                    }
                }
            }
            return rejected(false, "invalid_parameters")
        }
        if (invocation.actionName == "EDIT_DRAFT_BOOLEAN") {
            if (let Some(fieldId) <- stringArgument(invocation, "fieldId")) {
                if (let Some(value) <- booleanArgument(invocation, "value")) {
                    if (let Some(expected) <- integerArgument(invocation, "expectedDraftVersion")) {
                        return editDraftBoolean(fieldId, value, expected)
                    }
                }
            }
            return rejected(false, "invalid_parameters")
        }
        if (invocation.actionName == "APPLY_DRAFT") {
            if (let Some(expected) <- integerArgument(invocation, "expectedDraftVersion")) {
                return applyDraft(expected, baseAppliedVersion)
            }
            return rejected(false, "invalid_parameters")
        }
        if (invocation.actionName == "CANCEL_DRAFT") {
            if (let Some(expected) <- integerArgument(invocation, "expectedDraftVersion")) {
                return cancelDraftFromHuman(expected, baseAppliedVersion)
            }
            return rejected(false, "invalid_parameters")
        }
        if (invocation.actionName != "CONFIGURE_NOTIFICATION_THRESHOLD") {
            return rejected(false, "invalid_action")
        }
        if (let Some(nextChannel) <- stringArgument(invocation, "channel")) {
            if (let Some(nextThreshold) <- integerArgument(invocation, "threshold")) {
                if (let Some(nextEnabled) <- booleanArgument(invocation, "enabled")) {
                    if (nextChannel.size == 0 || nextChannel.size > channelMaximumBytes) {
                        return CjguiSharedOperationActionResult(false, false, before, before, "invalid_channel")
                    }
                    if (nextThreshold < thresholdMinimum || nextThreshold > thresholdMaximum) {
                        return CjguiSharedOperationActionResult(false, false, before, before, "threshold_out_of_range")
                    }
                    let hadDraft = hasUnappliedDraft()
                    channel = nextChannel
                    threshold = nextThreshold
                    enabled = nextEnabled
                    appliedVersion += 1
                    versionValue += 1
                    if (!hadDraft) {
                        resetDraft()
                    }
                    recordChange("notification_configured")
                    return CjguiSharedOperationActionResult(true, false, before, versionValue, "notification_configured")
                }
            }
        }
        return CjguiSharedOperationActionResult(false, false, before, before, "invalid_parameters")
    }
    private func stringArgument(invocation: CjguiSharedOperationActionInvocation, name: String): ?String {
        for (argument in invocation.arguments) {
            if (argument.name == name && argument.value.valueType == "STRING") {
                return Some(argument.value.stringValue)
            }
        }
        return None
    }
    private func integerArgument(invocation: CjguiSharedOperationActionInvocation, name: String): ?Int64 {
        for (argument in invocation.arguments) {
            if (argument.name == name && argument.value.valueType == "INTEGER") {
                return Some(argument.value.integerValue)
            }
        }
        return None
    }
    private func booleanArgument(invocation: CjguiSharedOperationActionInvocation, name: String): ?Bool {
        for (argument in invocation.arguments) {
            if (argument.name == name && argument.value.valueType == "BOOLEAN") {
                return Some(argument.value.booleanValue)
            }
        }
        return None
    }
    private func editDraftText(fieldId: String, text: String, expectedDraftVersion: Int64): CjguiSharedOperationActionResult {
        if (expectedDraftVersion != draftVersion) {
            return rejected(true, "draft_version_conflict")
        }
        if (fieldId == "deliveryChannel") {
            draftChannel = text
        } else if (fieldId == "triggerThreshold") {
            draftThreshold = text
        } else if (fieldId == "deliveryNote") {
            draftNote = text
        } else {
            return rejected(false, "unknown_draft_field")
        }
        draftVersion += 1
        versionValue += 1
        recordChange("draft_updated");
        return accepted("draft_updated")
    }
    private func editDraftBoolean(fieldId: String, value: Bool, expectedDraftVersion: Int64): CjguiSharedOperationActionResult {
        if (expectedDraftVersion != draftVersion) {
            return rejected(true, "draft_version_conflict")
        }
        if (fieldId != "isEnabled") {
            return rejected(false, "unknown_draft_field")
        }
        draftEnabled = value
        draftVersion += 1
        versionValue += 1
        recordChange("draft_updated");
        return accepted("draft_updated")
    }
    private func applyDraft(expectedDraftVersion: Int64, expectedBaseAppliedVersion: Int64): CjguiSharedOperationActionResult {
        if (expectedDraftVersion != draftVersion || expectedBaseAppliedVersion != appliedVersion) {
            return rejected(true, "stale_draft")
        }
        let reason = draftValidationReason()
        if (!reason.isEmpty()) {
            return rejected(false, reason)
        }
        if (let Some(value) <- Int64.tryParse(draftThreshold)) {
            if (value >= thresholdMinimum && value <= thresholdMaximum) {
                let before = versionValue;
                channel = draftChannel
                threshold = value
                enabled = draftEnabled
                note = draftNote
                appliedVersion += 1
                versionValue += 1
                resetDraft();
                draftVersion += 1
                recordChange("draft_applied")
                return CjguiSharedOperationActionResult(true, false, before, versionValue, "draft_applied")
            }
        }
        return rejected(false, "threshold_out_of_range")
    }
    /// Optional UI-document hooks are supplied by the window controller that
    /// owns the mounted CjguiUiDocumentWorkspace. The business domain stays
    /// the single action declaration point; history/file work remains in the
    /// existing UI-document workspace, not in a second stack.
    /// App-level list selection is shared by all objects so a public context
    /// read can name the currently selected business object without adding a
    /// second selection owner in the framework.
    public func setSelectedObject(key: String): Unit {
        selectedObjectValue = key
    }
    public func selectedObject(): String { return selectedObjectValue }

    /// 与标签、catalog 同一单位的可读校验提示；规则本身仍只在
    /// `draftValidationReason` 一处（备注按 UTF-8 字节限制 8）。
    public func draftValidationMessage(): String {
        let reason = draftValidationReason()
        return if (reason.isEmpty()) { "" } else { workspaceRejectText(reason) }
    }
    private func draftValidationReason(): String {
        if (draftNote.size > noteMaximumBytes) {
            return "note_too_long"
        }
        // Preserve the existing 32 UTF-8-byte business bound; do not publish it
        // as the form descriptor's different Unicode-scalar length unit.
        if (draftChannel.size == 0 || draftChannel.size > channelMaximumBytes) {
            return "invalid_channel"
        }
        if (let Some(value) <- Int64.tryParse(draftThreshold)) {
            if (value >= thresholdMinimum && value <= thresholdMaximum) {
                return ""
            }
        }
        return "threshold_out_of_range"
    }
    private func hasUnappliedDraft(): Bool {
        return draftChannel != channel || draftThreshold != threshold.toString() ||
            draftEnabled != enabled || draftNote != note
    }
    private func resetDraft() {
        draftChannel = channel
        draftThreshold = threshold.toString()
        draftEnabled = enabled
        draftNote = note
        baseAppliedVersion = appliedVersion
    }
    private func recordChange(kind: String) {
        changeLog.add(CjguiSharedOperationChangeEntry(versionValue, this.ownerResourceId, kind))
    }
    private func accepted(reason: String): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(true, false, versionValue, versionValue, reason)
    }
    private func rejected(conflict: Bool, reason: String): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, conflict, versionValue, versionValue, reason)
    }
}

/// Translate shared owner refusal tokens into the same unit words the labels
/// use. The rules stay in the shared owner; this is presentation only.
func workspaceRejectText(reason: String): String {
    return match (reason) {
        case "note_too_long" => "备注最多 8 字节（note_too_long）"
        case "invalid_channel" => "通道不能为空且最多 32 字节（invalid_channel）"
        case "threshold_out_of_range" => "阈值需在 1–100 之间（threshold_out_of_range）"
        case _ => reason
    }
}
