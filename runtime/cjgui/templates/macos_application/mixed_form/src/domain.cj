package cjgui_mixed_form_starter

import cjgui.CjguiTextSessionCompositionRecoveryReceiver
import cjgui.CjguiTextSessionCompositionRecoveryReservation
import cjgui.CjguiTextSessionRecoveryDraft
import cjgui.CJGUI_TEXT_SESSION_MAX_RECOVERY_DRAFTS
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.unicode.*

/// A narrow presentation callback for the application's one manual collection
/// mount. It can request a keyed viewport reveal, but cannot select a card or
/// mutate any card/form owner.
public interface CjguiPrintPresetCollectionViewportActionHost {
    func revealCardKey(key: String): Bool
}

/// Application-owned, in-memory print preset. Replace this business class and
/// its declarations for a real app; the GUI/transport do not own another draft.
class PrintPresetDomain <: CjguiSharedEditableFormDomain & CjguiSharedOperationTargetedContextDomain {
    public static let ownerId: Int64 = 6200
    let compositionRecovery = PresetCompositionRecovery()
    private let binding = CjguiSharedFormBinding(
        ArrayList<CjguiSharedFormFieldDescriptor>(
            [
                CjguiSharedFormFieldDescriptor(6201, "jobName", "打印任务", "TEXT", required: true, maximumLength: 24),
                CjguiSharedFormFieldDescriptor(6202, "copies", "份数", "INTEGER", required: true, minimum: 1,
                    maximum: 24),
                CjguiSharedFormFieldDescriptor(6203, "duplex", "双面打印", "BOOLEAN")
            ]
        )
    )
    private var applied = ArrayList<CjguiSharedOperationValue>(
        [
            CjguiSharedOperationValue.string("资料"),
            CjguiSharedOperationValue.integer(4),
            CjguiSharedOperationValue.boolean(true)
        ]
    )
    private var draft = ArrayList<String>()
    // A field's text basis is independent of the form transaction version.
    // Editing copies/duplex must not invalidate jobName's installed selection.
    private var fieldVersions = ArrayList<Int64>()
    private var version: Int64 = 0
    private var draftVersion: Int64 = 0
    private var appliedVersion: Int64 = 0
    private var baseVersion: Int64 = 0
    private var status: String = "编辑打印预设，提交后更新已应用值"
    private var collectionViewportActionHost: ?CjguiPrintPresetCollectionViewportActionHost = None
    private var cardIndex: ?PresetCardIndex = None
    /// Two live cards over the SAME declarations. The shared action protocol
    /// reaches them through their own owner ids; no second domain is created.
    public let cards: PresetCardCollection
    /// The handwritten preset's own lock. While set, its writes are refused by
    /// THIS reason and the provider publishes the same reason, so the handwritten
    /// and generated views agree without a second switch.
    private var locked: Bool = false

    public init() {
        this.cards = PresetCardCollection(binding)
        this.cards.contextVersionReader = Some({ => this.version })
        // Direct generated actions and range input commit in the same card owner.
        this.cards.observeCardWrites({ => this.version += 1 })
        this.cards.defaultLockReason = { => this.lockReason() }
        if (binding.fieldCount() != applied.size) {
            throw IllegalArgumentException("preset defaults do not match fields")
        }
        for (value in applied) {
            draft.add(value.displayText())
            fieldVersions.add(0)
        }
    }

    /// The controller owns the accepted UI and supplies only this view action.
    /// Reattachment replaces the callback; no viewport or selection state is
    /// copied into the business domain.
    public func attachCollectionViewportActionHost(
        host: CjguiPrintPresetCollectionViewportActionHost): Unit {
        collectionViewportActionHost = Some(host)
    }

    func attachCollectionIndex(index: PresetCardIndex): Unit {
        cardIndex = Some(index)
    }

    private func collectionIndexResource(): ?CjguiSharedOperationResource {
        if (let Some(index) <- cardIndex) { return index.resource() }
        return None
    }

    public func lockReason(): String {
        return if (locked) { "预设已锁定，暂不可编辑" } else { "" }
    }

    public func setLocked(value: Bool): Unit {
        if (locked != value) {
            locked = value
            version += 1
        }
    }

    public func resourceType(): String {
        return "print_preset"
    }
    public func formBinding(): CjguiSharedFormBinding {
        return binding
    }

    private func validation(index: Int64): String {
        let field = binding.fieldAtControlIndex(index)
        let text = draft[index]
        if (field.required && text.trim().isEmpty()) {
            return "${field.label}不能为空"
        }
        if (field.editorKind == "TEXT" && field.maximumLength > 0 && CjguiSharedFieldRule.scalarCount(text) > field
            .maximumLength) {
            return "${field.label}最多 ${field.maximumLength} 个字符"
        }
        if (field.editorKind == "INTEGER") {
            try {
                let value = Int64.parse(text)
                if (value < field.minimum || value > field.maximum) {
                    return "${field.label}需在 ${field.minimum}–${field.maximum} 之间"
                }
            } catch (_: Exception) {
                return "${field.label}需为整数"
            }
        }
        return ""
    }
    private func validationReason(): String {
        for (index in 0..binding.fieldCount()) {
            let error = validation(index)
            if (!error.isEmpty()) {
                return error
            }
        }
        return ""
    }
    public func formSnapshot(): CjguiSharedFormSnapshot {
        let fields = ArrayList<CjguiSharedFormFieldProjection>()
        for (index in 0..binding.fieldCount()) {
            let field = binding.fieldAtControlIndex(index)
            let error = validation(index)
            fields.add(
                CjguiSharedFormFieldProjection(field.resourceId, field.fieldId, applied[index], draft[index],
                    error, fieldVersions[index], false, 0, 0, evaluatedValidationError: Some(error)))
        }
        let reason = lockReason()
        let error = if (reason.isEmpty()) { validationReason() } else { reason }
        return CjguiSharedFormSnapshot(version, appliedVersion, draftVersion, baseVersion, fields,
            error.isEmpty() && baseVersion == appliedVersion, if (error.isEmpty()) {
                status
            } else {
                error
            })
    }

    func compositionRecoveryReceiver(windowId: Int64, target: Int64,
        fieldId: String): ?CjguiTextSessionCompositionRecoveryReceiver {
        let card = cards.card(cards.keyForOwner(target))
        if (target != ownerId && card.isNone()) { return None }
        for (field in binding.allFields()) {
            if (field.fieldId == fieldId && field.editorKind == "TEXT") {
                let label = match (card) {
                    case Some(owner) => owner.title
                    case None => "打印预设"
                }
                return Some(PresetCompositionRecoveryReceiver(compositionRecovery, windowId, target, label,
                    field, card, { => this.version += 1 }))
            }
        }
        return None
    }

    private func compositionRecoverySnapshot(draft: PresetCompositionRecoveryDraft): ?CjguiSharedFormSnapshot {
        if (draft.ownerId == ownerId) { return Some(formSnapshot()) }
        let origin = match (draft.card) { case Some(card) => card; case None => return None }
        let live = match (cards.card(cards.keyForOwner(draft.ownerId))) {
            case Some(card) => card
            case None => return None
        }
        return if (refEq(origin, live)) { Some(live.snapshot(version)) } else { None }
    }

    func compositionRecoveryFacts(draft: PresetCompositionRecoveryDraft): (Int64, Int64, String) {
        let snapshot = match (compositionRecoverySnapshot(draft)) {
            case Some(value) => value
            case None => return (-1, -1, "recovery_owner_unavailable")
        }
        let reason = match (draft.card) {
            case Some(card) => card.lockedReason()
            case None => lockReason()
        }
        let field = snapshot.fieldForResourceId(draft.field.resourceId)
        return (snapshot.draftVersion, field.draftText.toArray().size, reason)
    }

    private func compositionRecoveryResource(): CjguiSharedOperationResource {
        return compositionRecovery.resource({ draft => compositionRecoveryFacts(draft) })
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let resources = ArrayList<CjguiSharedOperationResource>([contextResource(ownerId, "打印预设", formSnapshot())])
        if (let Some(index) <- collectionIndexResource()) { resources.add(index) }
        resources.add(compositionRecoveryResource())
        return CjguiSharedOperationContextSnapshot(version, "打印预设", resourceType(), resources)
    }

    public func contextSnapshotForExternalTargets(targets: ArrayList<Int64>):
        ?CjguiSharedOperationContextSnapshot {
        let resources = ArrayList<CjguiSharedOperationResource>()
        for (target in targets) {
            if (target == ownerId) {
                resources.add(contextResource(ownerId, "打印预设", formSnapshot()))
                continue
            }
            if (target == PresetCompositionRecovery.resourceId) {
                resources.add(compositionRecoveryResource())
                continue
            }
            if (target == PresetCardIndex.resourceId) {
                if (let Some(index) <- collectionIndexResource()) {
                    resources.add(index)
                    continue
                }
                return None
            }
            let key = cards.keyForOwner(target)
            if (let Some(card) <- cards.card(key)) {
                resources.add(contextResource(card.ownerId, card.title, card.snapshot(version), cardKey: key))
            } else {
                return None
            }
        }
        return Some(CjguiSharedOperationContextSnapshot(version, "打印预设", resourceType(), resources))
    }

    private func contextResource(id: Int64, name: String, snapshot: CjguiSharedFormSnapshot,
        cardKey!: String = ""): CjguiSharedOperationResource {
        let fields = ArrayList<CjguiSharedOperationField>()
        for (field in snapshot.allFields()) {
            fields.add(CjguiSharedOperationField(field.fieldId, field.appliedValue))
            fields.add(CjguiSharedOperationField("draft_${field.fieldId}",
                CjguiSharedOperationValue.string(field.draftText)))
        }
        fields.add(CjguiSharedOperationField("draftVersion", CjguiSharedOperationValue.integer(snapshot.draftVersion)))
        fields.add(CjguiSharedOperationField("appliedVersion",
            CjguiSharedOperationValue.integer(snapshot.appliedConfigVersion)))
        if (!cardKey.isEmpty()) {
            fields.add(CjguiSharedOperationField("cardKey", CjguiSharedOperationValue.string(cardKey)))
        }
        return CjguiSharedOperationResource(id, name, fields)
    }
    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let result = ArrayList<CjguiSharedOperationActionDescriptor>()
        for (action in ["EDIT_DRAFT_TEXT", "EDIT_DRAFT_BOOLEAN"]) {
            let boolean = action == "EDIT_DRAFT_BOOLEAN"
            result.add(
                CjguiSharedOperationActionDescriptor(
                    action,
                    "编辑预设草稿",
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [
                            CjguiSharedOperationParameterDescriptor("fieldId", "STRING", true),
                            CjguiSharedOperationParameterDescriptor(if (boolean) {
                                "value"
                            } else {
                                "text"
                            }, if (boolean) {
                                "BOOLEAN"
                            } else {
                                "STRING"
                            }, true),
                            CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)
                        ]
                    ),
                    1,
                    1
                )
            )
        }
        result.add(
            CjguiSharedOperationActionDescriptor("SET_LOCK", "锁定或解锁预设",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("locked", "BOOLEAN", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("SELECT_CARD", "选择预设卡片",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("cardKey", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("REVEAL_CARD_KEY", "显示预设卡片",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("cardKey", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("ADD_CARD", "新增预设卡片",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("title", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("DELETE_CARD", "删除预设卡片",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("cardKey", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("SORT_CARDS", "排序预设集合",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("column", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("FILTER_CARDS", "筛选预设集合",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [CjguiSharedOperationParameterDescriptor("query", "STRING", true)]
                ), 1, 1))
        result.add(
            CjguiSharedOperationActionDescriptor("REBIND_CARD", "换绑预设卡片",
                ArrayList<CjguiSharedOperationParameterDescriptor>(
                    [
                        CjguiSharedOperationParameterDescriptor("cardKey", "STRING", true),
                        CjguiSharedOperationParameterDescriptor("newOwner", "INTEGER", true)
                    ]
                ), 1, 1))
        for (action in ["APPLY_DRAFT", "CANCEL_DRAFT"]) {
            result.add(
                CjguiSharedOperationActionDescriptor(action, if (action == "APPLY_DRAFT") {
                    "提交打印预设"
                } else {
                    "还原草稿"
                },
                    ArrayList<CjguiSharedOperationParameterDescriptor>(
                        [CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true)]), 1, 1))
        }
        for (action in [PresetCompositionRecovery.retrieve, PresetCompositionRecovery.discard]) {
            let retrieve = action == PresetCompositionRecovery.retrieve
            let parameters = ArrayList<CjguiSharedOperationParameterDescriptor>([
                CjguiSharedOperationParameterDescriptor("fieldId", "STRING", true),
                CjguiSharedOperationParameterDescriptor("recoveryKey", "STRING", true)
            ])
            if (retrieve) {
                parameters.add(CjguiSharedOperationParameterDescriptor("expectedDraftVersion", "INTEGER", true))
            }
            result.add(CjguiSharedOperationActionDescriptor(action, if (retrieve) {
                "取回组字到原字段草稿末尾"
            } else { "放弃指定组字草稿" }, parameters, 1, 1))
        }
        return result
    }
    private func argument(call: CjguiSharedOperationActionInvocation, name: String): ?CjguiSharedOperationValue {
        for (arg in call.arguments) {
            if (arg.name == name) {
                return Some(arg.value)
            }
        }
        return None
    }
    private func result(applied: Bool, reason: String, before: Int64, conflict!: Bool = false): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(applied, conflict, before, version, reason)
    }
    private func stringArgument(call: CjguiSharedOperationActionInvocation, name: String): ?String {
        let value = argument(call, name)
        if (value.isNone() || value.getOrThrow().valueType != "STRING") {
            return None
        }
        return Some(value.getOrThrow().stringValue)
    }

    /// The object COLLECTION's own transactions. They change which ordinary
    /// objects exist / which is selected / which are visible, never a draft of a
    /// different object, and they are the same public vocabulary an external
    /// client uses (no UI-only side channel).
    private func executeCollection(call: CjguiSharedOperationActionInvocation,
        before: Int64): CjguiSharedOperationActionResult {
        if (call.actionName == "REVEAL_CARD_KEY") {
            let key = stringArgument(call, "cardKey")
            if (key.isNone() || key.getOrThrow().isEmpty()) {
                return result(false, "unknown_argument", before)
            }
            let cardKey = key.getOrThrow()
            if (!cards.containsKey(cardKey)) {
                return result(false, "unknown_target", before)
            }
            if (let Some(host) <- collectionViewportActionHost) {
                let accepted = host.revealCardKey(cardKey)
                return result(accepted,
                    if (accepted) {
                        "reveal_requested_${cardKey}_view_data_${cardKey}_viewport_preset-business-collection"
                    } else {
                        "reveal_refused_${cardKey}_view_data_${cardKey}_viewport_preset-business-collection"
                    }, before)
            }
            return result(false, "collection_view_unavailable", before)
        }
        if (call.actionName == "SELECT_CARD") {
            let key = stringArgument(call, "cardKey")
            if (key.isNone()) {
                return result(false, "unknown_argument", before)
            }
            let wanted = key.getOrThrow()
            // A key that names no live object must be REFUSED by name: the old
            // selection, version and drafts stay untouched. (selectKey's false
            // also means "already selected", so existence is checked first.)
            if (!cards.containsKey(wanted)) {
                return result(false, "unknown_target", before)
            }
            let changed = cards.selectKey(wanted)
            if (changed) { version += 1 }
            return result(true, "none", before)
        }
        if (call.actionName == "ADD_CARD") {
            let title = stringArgument(call, "title")
            if (title.isNone() || title.getOrThrow().isEmpty()) {
                return result(false, "unknown_argument", before)
            }
            let key = cards.addCard(title.getOrThrow(), ArrayList<CjguiSharedOperationValue>([
                CjguiSharedOperationValue.string("新对象"),
                CjguiSharedOperationValue.integer(1),
                CjguiSharedOperationValue.boolean(false)
            ]))
            if (key.isNone()) {
                return result(false, "collection_full", before)
            }
            version += 1
            return result(true, "none", before)
        }
        if (call.actionName == "DELETE_CARD") {
            let key = stringArgument(call, "cardKey")
            if (key.isNone()) {
                return result(false, "unknown_argument", before)
            }
            let removed = cards.deleteCard(key.getOrThrow())
            if (!removed) {
                return result(false, "unknown_target", before)
            }
            version += 1
            return result(true, "none", before)
        }
        if (call.actionName == "SORT_CARDS") {
            let column = stringArgument(call, "column")
            if (column.isNone()) {
                return result(false, "unknown_argument", before)
            }
            let changed = cards.toggleSort(column.getOrThrow())
            if (!changed) {
                return result(false, "unknown_argument", before)
            }
            version += 1
            return result(true, "none", before)
        }
        let query = stringArgument(call, "query")
        if (query.isNone()) {
            return result(false, "unknown_argument", before)
        }
        let changed = cards.setFilterText(query.getOrThrow())
        if (changed) { version += 1 }
        return result(true, "none", before)
    }

    private func isDraftAction(name: String): Bool {
        return name == "EDIT_DRAFT_TEXT" || name == "EDIT_DRAFT_BOOLEAN" ||
            name == "APPLY_DRAFT" || name == "CANCEL_DRAFT"
    }

    private func executeCompositionRecovery(call: CjguiSharedOperationActionInvocation,
        before: Int64): CjguiSharedOperationActionResult {
        let key = match (stringArgument(call, "recoveryKey")) {
            case Some(value) => value
            case None => return result(false, "recovery_identity_required", before)
        }
        let draft = match (compositionRecovery.find(key)) {
            case Some(value) => value
            case None => return result(false, "recovery_draft_not_found", before)
        }
        if (call.targetResourceIds.size != 1 || call.targetResourceIds[0] != draft.ownerId ||
            (stringArgument(call, "fieldId") ?? "") != draft.field.fieldId) {
            return result(false, "recovery_identity_mismatch", before)
        }
        if (call.actionName == PresetCompositionRecovery.discard) {
            compositionRecovery.finish(draft, "已放弃「${draft.ownerLabel} · ${draft.field.label}」的未提交组字")
            version += 1
            return result(true, "none", before)
        }
        let snapshot = match (compositionRecoverySnapshot(draft)) {
            case Some(value) => value
            case None => return result(false, "recovery_owner_unavailable", before)
        }
        let expected = argument(call, "expectedDraftVersion")
        if (expected.isNone() || expected.getOrThrow().valueType != "INTEGER" ||
            expected.getOrThrow().integerValue != snapshot.draftVersion) {
            return result(false, "stale_draft", before, conflict: true)
        }
        // The action explicitly appends at the end of this version of the
        // live draft. The stored byte range describes the interrupted input.
        let current = snapshot.fieldForResourceId(draft.field.resourceId).draftText
        let edited = execute(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT", before,
            ArrayList<Int64>([draft.ownerId]), ArrayList<CjguiSharedOperationActionArgument>([
                CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string(draft.field.fieldId)),
                CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string(current + draft.source.content)),
                CjguiSharedOperationActionArgument("expectedDraftVersion",
                    CjguiSharedOperationValue.integer(snapshot.draftVersion))
            ])))
        // The writer and retirement share this serial turn. A refused edit
        // keeps the same record. A successful edit retires its identity once.
        if (edited.applied) {
            compositionRecovery.finish(draft, "已取回到「${draft.ownerLabel} · ${draft.field.label}」草稿末尾")
        }
        return edited
    }

    private func execute(call: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = version
        if (call.expectedVersion != version) {
            return result(false, "stale_version", before, conflict: true)
        }
        if (call.actionName == PresetCompositionRecovery.retrieve || call.actionName == PresetCompositionRecovery.discard) {
            return executeCompositionRecovery(call, before)
        }
        if (call.targetResourceIds.size == 1 && call.targetResourceIds[0] == ownerId &&
            (call.actionName == "REVEAL_CARD_KEY" || call.actionName == "SELECT_CARD" || call.actionName == "ADD_CARD" ||
             call.actionName == "DELETE_CARD" || call.actionName == "FILTER_CARDS" ||
             call.actionName == "SORT_CARDS")) {
            return executeCollection(call, before)
        }
        if (call.targetResourceIds.size == 1 && cards.ownerFor(cards.keyForOwner(call.targetResourceIds[0])) ==
            call.targetResourceIds[0]) {
            return executeCard(call, before)
        }
        if (call.targetResourceIds.size != 1 || call.targetResourceIds[0] != ownerId) {
            return result(false, "unknown_target", before)
        }
        if (call.actionName == "SET_LOCK") {
            let value = argument(call, "locked")
            if (value.isNone() || value.getOrThrow().valueType != "BOOLEAN") {
                return result(false, "unknown_argument", before)
            }
            setLocked(value.getOrThrow().booleanValue)
            return result(true, "none", before)
        }
        let expected = argument(call, "expectedDraftVersion")
        if (expected.isNone() || expected.getOrThrow().valueType != "INTEGER" || expected.getOrThrow().integerValue !=
            draftVersion) {
            return result(false, "stale_draft", before, conflict: true)
        }
        if (call.actionName == "REBIND_CARD") {
            return executeRebind(call, before)
        }
        let lock = lockReason()
        if (!lock.isEmpty() && isDraftAction(call.actionName)) {
            return result(false, lock, before)
        }
        if (call.actionName == "EDIT_DRAFT_TEXT" || call.actionName == "EDIT_DRAFT_BOOLEAN") {
            let field = argument(call, "fieldId")
            if (field.isNone() || field.getOrThrow().valueType != "STRING") {
                return result(false, "unknown_field", before)
            }
            var index: Int64 = -1
            for (i in 0..binding.fieldCount()) {
                if (binding.fieldAtControlIndex(i).fieldId == field.getOrThrow().stringValue) {
                    index = i
                }
            }
            if (index < 0) {
                return result(false, "unknown_field", before)
            }
            let boolean = binding.fieldAtControlIndex(index).editorKind == "BOOLEAN"
            let value = argument(call, if (boolean) {
                "value"
            } else {
                "text"
            })
            if (value.isNone() || value.getOrThrow().valueType != (if (boolean) {
                "BOOLEAN"
            } else {
                "STRING"
            }) || call.actionName != (if (boolean) {
                "EDIT_DRAFT_BOOLEAN"
            } else {
                "EDIT_DRAFT_TEXT"
            })) {
                return result(false, "wrong_editor_type", before)
            }
            // Invalid intermediate drafts remain editable; only Apply commits.
            draft[index] = value.getOrThrow().displayText()
            fieldVersions[index] += 1
        } else if (call.actionName == "APPLY_DRAFT") {
            let error = validationReason()
            if (!error.isEmpty()) {
                return result(false, error, before)
            }
            if (baseVersion != appliedVersion) {
                return result(false, "stale_base", before, conflict: true)
            }
            for (i in 0..binding.fieldCount()) {
                let kind = binding.fieldAtControlIndex(i).editorKind
                applied[i] = if (kind == "BOOLEAN") {
                    CjguiSharedOperationValue.boolean(draft[i] == "true")
                } else if (kind == "INTEGER") {
                    CjguiSharedOperationValue.integer(Int64.parse(draft[i]))
                } else {
                    CjguiSharedOperationValue.string(draft[i])
                }
            }
            appliedVersion += 1
            baseVersion = appliedVersion
            status = "打印预设已提交"
        } else if (call.actionName == "CANCEL_DRAFT") {
            for (i in 0..binding.fieldCount()) {
                let restored = applied[i].displayText()
                if (draft[i] != restored) {
                    draft[i] = restored
                    fieldVersions[i] += 1
                }
            }
            baseVersion = appliedVersion
            status = "草稿已还原"
        } else {
            return result(false, "unknown_action", before)
        }
        draftVersion += 1
        version += 1
        return result(true, "none", before)
    }
    public func executeFromHuman(call: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(call)
    }
    public func executeFromExternal(call: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(call)
    }

    private func executeRebind(call: CjguiSharedOperationActionInvocation,
        before: Int64): CjguiSharedOperationActionResult {
        let key = argument(call, "cardKey")
        let newOwner = argument(call, "newOwner")
        if (key.isNone() || key.getOrThrow().valueType != "STRING" || newOwner.isNone() ||
            newOwner.getOrThrow().valueType != "INTEGER") {
            return result(false, "unknown_argument", before)
        }
        let cardKey = key.getOrThrow().stringValue
        let resourceId = newOwner.getOrThrow().integerValue
        if (cards.resourceIdInUse(resourceId)) {
            return result(false, "owner_in_use", before)
        }
        let updated = cards.rebind(cardKey, resourceId,
            "卡片 ${cardKey}", ArrayList<CjguiSharedOperationValue>([
                CjguiSharedOperationValue.string("新对象"),
                CjguiSharedOperationValue.integer(3),
                CjguiSharedOperationValue.boolean(false)
            ]))
        if (updated) { version += 1 }
        return result(updated, if (updated) { "none" } else { "unknown_target" }, before)
    }
    /// One accepted card's action transaction. It is the SAME declared
    /// vocabulary (EDIT_DRAFT_*/APPLY_DRAFT/CANCEL_DRAFT) with the card's own
    /// expectedDraftVersion and owner target; it never writes another object.
    private func executeCard(call: CjguiSharedOperationActionInvocation,
        before: Int64): CjguiSharedOperationActionResult {
        let key = cards.keyForOwner(call.targetResourceIds[0])
        let card = match (cards.card(key)) {
            case Some(value) => value
            case None => return result(false, "unknown_target", before)
        }
        if (call.actionName == "SET_LOCK") {
            let value = argument(call, "locked")
            if (value.isNone() || value.getOrThrow().valueType != "BOOLEAN") {
                return result(false, "unknown_argument", before)
            }
            card.setLocked(value.getOrThrow().booleanValue)
            // A successful unchanged lock request still advances the public transaction version.
            if (version == before) { version += 1 }
            return result(true, "none", before)
        }
        if (call.actionName == "REBIND_CARD") {
            return executeRebind(call, before)
        }
        let expected = argument(call, "expectedDraftVersion")
        if (expected.isNone() || expected.getOrThrow().valueType != "INTEGER" ||
            expected.getOrThrow().integerValue != card.draftVersionValue()) {
            return result(false, "stale_draft", before, conflict: true)
        }
        let lock = card.lockedReason()
        if (!lock.isEmpty() && isDraftAction(call.actionName)) {
            return result(false, lock, before)
        }
        if (call.actionName == "EDIT_DRAFT_TEXT" || call.actionName == "EDIT_DRAFT_BOOLEAN") {
            let field = argument(call, "fieldId")
            if (field.isNone() || field.getOrThrow().valueType != "STRING") {
                return result(false, "unknown_field", before)
            }
            let fieldId = field.getOrThrow().stringValue
            var index: Int64 = -1
            for (i in 0..binding.fieldCount()) {
                if (binding.fieldAtControlIndex(i).fieldId == fieldId) {
                    index = i
                }
            }
            if (index < 0) {
                return result(false, "unknown_field", before)
            }
            let boolean = binding.fieldAtControlIndex(index).editorKind == "BOOLEAN"
            let value = argument(call, if (boolean) { "value" } else { "text" })
            if (value.isNone() || value.getOrThrow().valueType != (if (boolean) { "BOOLEAN" } else { "STRING" }) ||
                call.actionName != (if (boolean) { "EDIT_DRAFT_BOOLEAN" } else { "EDIT_DRAFT_TEXT" })) {
                return result(false, "wrong_editor_type", before)
            }
            let applied = if (boolean) {
                card.setBoolean(fieldId, value.getOrThrow().booleanValue)
            } else {
                card.setText(fieldId, value.getOrThrow().stringValue)
            }
            if (applied && version == before) { version += 1 }
            return result(applied, if (applied) { "none" } else { "unknown_field" }, before)
        }
        if (call.actionName == "APPLY_DRAFT") {
            let outcome = card.apply()
            return result(outcome[0], outcome[1], before)
        }
        if (call.actionName == "CANCEL_DRAFT") {
            let outcome = card.cancel()
            return result(outcome[0], outcome[1], before)
        }
        return result(false, "unknown_action", before)
    }

    private func invoke(action: String, arguments: ArrayList<CjguiSharedOperationActionArgument>): CjguiSharedOperationActionResult {
        arguments.add(
            CjguiSharedOperationActionArgument("expectedDraftVersion", CjguiSharedOperationValue.integer(draftVersion)))
        return executeFromHuman(
            CjguiSharedOperationActionInvocation(action, version, ArrayList<Int64>([ownerId]), arguments))
    }
    public func editTextFromHuman(resourceId: Int64, text: String, selectionStart: Int64, selectionEnd: Int64): CjguiSharedOperationActionResult {
        let _ = selectionStart;
        let _ = selectionEnd
        let index = binding.controlIndexForResourceId(resourceId)
        if (index < 0) {
            return result(false, "unknown_field", version)
        }
        return invoke("EDIT_DRAFT_TEXT",
            ArrayList<CjguiSharedOperationActionArgument>(
                [CjguiSharedOperationActionArgument("fieldId",
                    CjguiSharedOperationValue.string(binding.fieldAtControlIndex(index).fieldId)),
                    CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string(text))]))
    }
    public func editBooleanFromHuman(resourceId: Int64, value: Bool): CjguiSharedOperationActionResult {
        let index = binding.controlIndexForResourceId(resourceId)
        if (index < 0) {
            return result(false, "unknown_field", version)
        }
        return invoke("EDIT_DRAFT_BOOLEAN",
            ArrayList<CjguiSharedOperationActionArgument>(
                [CjguiSharedOperationActionArgument("fieldId",
                    CjguiSharedOperationValue.string(binding.fieldAtControlIndex(index).fieldId)),
                    CjguiSharedOperationActionArgument("value", CjguiSharedOperationValue.boolean(value))]))
    }
    private func finish(action: String, expectedDraftVersion: Int64, expectedBaseAppliedConfigVersion: Int64): CjguiSharedOperationActionResult {
        if (expectedDraftVersion != draftVersion || expectedBaseAppliedConfigVersion != baseVersion) {
            return result(false, "stale_draft", version, conflict: true)
        }
        return invoke(action, ArrayList<CjguiSharedOperationActionArgument>())
    }
    public func applyDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedConfigVersion: Int64): CjguiSharedOperationActionResult {
        return finish("APPLY_DRAFT", expectedDraftVersion, expectedBaseAppliedConfigVersion)
    }
    public func cancelDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedConfigVersion: Int64): CjguiSharedOperationActionResult {
        return finish("CANCEL_DRAFT", expectedDraftVersion, expectedBaseAppliedConfigVersion)
    }
}

class PresetCompositionRecoveryDraft {
    public let presentationId: Int64
    public let key: String
    public let windowId: Int64
    public let ownerId: Int64
    public let ownerLabel: String
    public let field: CjguiSharedFormFieldDescriptor
    public let card: ?PresetCard
    public let source: CjguiTextSessionRecoveryDraft

    init(presentationId: Int64, windowId: Int64, ownerId: Int64, ownerLabel: String, field: CjguiSharedFormFieldDescriptor,
        card: ?PresetCard, source: CjguiTextSessionRecoveryDraft) {
        this.presentationId = presentationId
        this.windowId = windowId
        this.ownerId = ownerId
        this.ownerLabel = ownerLabel
        this.field = field
        this.card = card
        this.source = source
        this.key = "${windowId}/${presentationId}/${source.bindingIdentity}/${source.contextEpoch}/${source.draftId}/${ownerId}/${field.fieldId}"
    }
}

class PresetCompositionRecoveryReceiver <: CjguiTextSessionCompositionRecoveryReceiver {
    private let pending: PresetCompositionRecovery
    private let windowId: Int64
    private let ownerId: Int64
    private let ownerLabel: String
    private let field: CjguiSharedFormFieldDescriptor
    private let card: ?PresetCard
    private let didAdopt: () -> Unit

    init(pending: PresetCompositionRecovery, windowId: Int64, ownerId: Int64, ownerLabel: String,
        field: CjguiSharedFormFieldDescriptor, card: ?PresetCard, didAdopt: () -> Unit) {
        this.pending = pending
        this.windowId = windowId
        this.ownerId = ownerId
        this.ownerLabel = ownerLabel
        this.field = field
        this.card = card
        this.didAdopt = didAdopt
    }

    public func reserveCompositionRecovery(): ?CjguiTextSessionCompositionRecoveryReservation {
        if (!pending.reserve(windowId)) { return None }
        return Some(CjguiTextSessionCompositionRecoveryReservation({ draft =>
            pending.settleReservation(windowId, ownerId, ownerLabel, field, card, draft)
            if (draft.isSome()) { didAdopt() }
        }))
    }
}

/// The owner turn is the only writer. Each window shares two slots for active
/// reservations and pending drafts across its field bindings.
class PresetCompositionRecovery {
    static let resourceId: Int64 = 6291
    static let retrieve = "RETRIEVE_COMPOSITION_DRAFT"
    static let discard = "DISCARD_COMPOSITION_DRAFT"

    private let drafts = ArrayList<PresetCompositionRecoveryDraft>()
    private let reserved = HashMap<Int64, Int64>()
    private var nextWindow: Int64 = 0
    private var nextPresentation: Int64 = 0
    private var revisionValue: Int64 = 0
    private var noticeWindow: Int64 = -1
    private var notice: String = ""

    func newWindow(): Int64 {
        nextWindow += 1
        return nextWindow
    }

    func forWindow(windowId: Int64): ArrayList<PresetCompositionRecoveryDraft> {
        let result = ArrayList<PresetCompositionRecoveryDraft>()
        for (draft in drafts) {
            if (draft.windowId == windowId) { result.add(draft) }
        }
        return result
    }

    func reservedCount(windowId: Int64): Int64 { return reserved.get(windowId) ?? 0 }

    func reserve(windowId: Int64): Bool {
        let current = reservedCount(windowId)
        if (current + forWindow(windowId).size >= CJGUI_TEXT_SESSION_MAX_RECOVERY_DRAFTS) { return false }
        reserved.add(windowId, current + 1)
        return true
    }

    func settleReservation(windowId: Int64, ownerId: Int64, ownerLabel: String, field: CjguiSharedFormFieldDescriptor,
        card: ?PresetCard, outcome: ?CjguiTextSessionRecoveryDraft): Unit {
        let current = reserved.get(windowId).getOrThrow()
        if (current == 1) { let _ = reserved.remove(windowId) }
        else { reserved.add(windowId, current - 1) }
        let source = match (outcome) { case Some(draft) => draft; case None => return }
        nextPresentation += 1
        let draft = PresetCompositionRecoveryDraft(nextPresentation, windowId, ownerId, ownerLabel,
            field, card, source)
        drafts.add(draft)
        if (noticeWindow == draft.windowId) { notice = "" }
        revisionValue += 1
    }

    func find(key: String): ?PresetCompositionRecoveryDraft {
        for (draft in drafts) {
            if (draft.key == key) { return Some(draft) }
        }
        return None
    }

    func finish(draft: PresetCompositionRecoveryDraft, message: String): Unit {
        for (index in 0..drafts.size) {
            if (refEq(drafts[index], draft)) {
                drafts.remove(at: index)
                noticeWindow = draft.windowId
                notice = message
                revisionValue += 1
                return
            }
        }
    }

    func noticeFor(windowId: Int64): String {
        return if (noticeWindow == windowId) { notice } else { "" }
    }

    func resource(facts: (PresetCompositionRecoveryDraft) -> (Int64, Int64, String)):
        CjguiSharedOperationResource {
        let fields = ArrayList<CjguiSharedOperationField>([
            CjguiSharedOperationField("pendingCount", CjguiSharedOperationValue.integer(drafts.size)),
            CjguiSharedOperationField("revision", CjguiSharedOperationValue.integer(revisionValue)),
            CjguiSharedOperationField("retrieveAction", CjguiSharedOperationValue.string(retrieve)),
            CjguiSharedOperationField("discardAction", CjguiSharedOperationValue.string(discard)),
            CjguiSharedOperationField("selectionPolicy", CjguiSharedOperationValue.string("append_current_draft"))
        ])
        for (index in 0..drafts.size) {
            let item = drafts[index]
            let prefix = "recovery_${index}_"
            let (currentDraftVersion, currentEndByte, reason) = facts(item)
            for ((name, value) in [
                ("key", item.key), ("text", item.source.content),
                ("ownerLabel", item.ownerLabel), ("fieldId", item.field.fieldId), ("fieldLabel", item.field.label),
                ("binding", item.source.bindingIdentity), ("reason", item.source.reason), ("cause", item.source.cause),
                ("retrieveReason", reason)
            ]) {
                fields.add(CjguiSharedOperationField(prefix + name, CjguiSharedOperationValue.string(value)))
            }
            for ((name, value) in [
                ("windowId", item.windowId), ("ownerId", item.ownerId), ("draftId", item.source.draftId),
                ("contextEpoch", item.source.contextEpoch), ("compositionId", item.source.compositionId),
                ("sourceVersion", item.source.sourceVersion), ("sourceStartByte", item.source.sourceStartByte),
                ("sourceEndByte", item.source.sourceEndByte), ("token", item.source.token),
                ("surface", item.source.surface), ("currentDraftVersion", currentDraftVersion),
                ("currentEndByte", currentEndByte)
            ]) {
                fields.add(CjguiSharedOperationField(prefix + name, CjguiSharedOperationValue.integer(value)))
            }
            fields.add(CjguiSharedOperationField(prefix + "canRetrieve",
                CjguiSharedOperationValue.boolean(reason.isEmpty())))
            fields.add(CjguiSharedOperationField(prefix + "canDiscard", CjguiSharedOperationValue.boolean(true)))
        }
        return CjguiSharedOperationResource(resourceId, "输入法恢复草稿", fields)
    }
}
