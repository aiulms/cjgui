package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.unicode.*

/// 公开集合目录的只读资源身份。与项目 owner 2000、记录表单 owner 3000+index、
/// reader 文档 5000+n 都不重叠：目录不是项目本身，也不是任何一条记录的表单。
let PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID: Int64 = 2001
let PROTOTYPE_RECORD_COLLECTION_ID = "prototype-record-list"

/// 原型 owner 的共享版本钟。同一项目的所有对象用同一个 context version 做 CAS，
/// 一个对象自己的 draft/applied 版本不冒充别的字段或别的对象的版本。
class PrototypeRevisionClock {
    private var value: Int64 = 1

    func version(): Int64 {
        return value
    }

    func advance(): Unit {
        value += 1
    }
}

/// 一个原型对象（设置表单本体 / 一条记录 / 一张卡片的可编辑侧）。
///
/// 字段声明只有一份（项目声明），草稿与已应用值、字段版本和校验都在这里；
/// 手写投影、生成式表单绑定、外部读回都读同一个对象，没有第二份草稿。
class PrototypeObject <: CjguiSharedEditableFormDomain {
    let ownerId: Int64
    let key: String
    private var project: PrototypeProject
    private var declarations: CjguiSharedFormBinding
    private let clock: PrototypeRevisionClock
    private var applied: ArrayList<CjguiSharedOperationValue>
    private var draft: ArrayList<String>
    private var fieldVersions: ArrayList<Int64>
    private var draftVersion: Int64 = 0
    private var appliedVersion: Int64 = 0
    private var revisionValue: Int64 = 0
    private var notice: String = ""

    init(project: PrototypeProject, key: String, ownerId: Int64, clock: PrototypeRevisionClock,
        initialValues: ArrayList<String>) {
        this.project = project
        this.key = key
        this.ownerId = ownerId
        this.clock = clock
        this.declarations = prototypeFormBinding(project)
        this.applied = ArrayList<CjguiSharedOperationValue>()
        this.draft = ArrayList<String>()
        this.fieldVersions = ArrayList<Int64>()
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let descriptor = declarations.fieldAtControlIndex(index)
            let text = if (index < initialValues.size) {
                initialValues[index]
            } else {
                ""
            }
            let value = prototypeValueFor(descriptor, text)
            applied.add(value)
            draft.add(value.displayText())
            fieldVersions.add(0)
            index += 1
        }
    }

    func bindingDeclarations(): CjguiSharedFormBinding {
        return declarations
    }

    func projectDeclaration(): PrototypeProject {
        return project
    }

    func claimRevision(): Int64 {
        revisionValue += 1
        clock.advance()
        return revisionValue
    }

    func isDirty(): Bool {
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            if (draft[index] != applied[index].displayText()) {
                return true
            }
            index += 1
        }
        return false
    }

    func clearNotice(): Unit {
        notice = ""
    }

    func statusText(): String {
        if (notice.size > 0) {
            return notice
        }
        return if (isDirty()) {
            "有未应用的草稿"
        } else {
            "草稿已应用"
        }
    }

    func validationOf(fieldId: String): String {
        let index = indexOfField(fieldId)
        if (index < 0) {
            return "未知字段 ${fieldId}"
        }
        let field = project.fields[index]
        let text = draft[index]
        if (field.required && text.trim().size == 0) {
            return if (field.errorText.size > 0) {
                field.errorText
            } else {
                "${field.label}不能为空"
            }
        }
        if (field.isInteger() && text.trim().size > 0) {
            var value: ?Int64 = None
            try {
                value = Some(Int64.parse(text.trim()))
            } catch (_: Exception) {
                value = None
            }
            match (value) {
                case Some(number) =>
                    if (number < field.minimum || (field.maximum > 0 && number > field.maximum)) {
                        return if (field.errorText.size > 0) {
                            field.errorText
                        } else {
                            "${field.label}需在 ${field.minimum}–${field.maximum} 之间"
                        }
                    }
                case None => return if (field.errorText.size > 0) {
                    field.errorText
                } else {
                    "${field.label}需为整数"
                }
            }
        }
        if (field.editorKind() == "TEXT" && field.maximumLength > 0 && prototypeScalarCount(text) > field.maximumLength) {
            return if (field.errorText.size > 0) {
                field.errorText
            } else {
                "${field.label}最多 ${field.maximumLength} 个字符"
            }
        }
        return ""
    }

    func firstError(): String {
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let error = validationOf(declarations.fieldAtControlIndex(index).fieldId)
            if (error.size > 0) {
                return error
            }
            index += 1
        }
        return ""
    }

    func draftText(fieldId: String): String {
        let index = indexOfField(fieldId)
        return if (index < 0) {
            ""
        } else {
            draft[index]
        }
    }

    func appliedText(fieldId: String): String {
        let index = indexOfField(fieldId)
        return if (index < 0) {
            ""
        } else {
            applied[index].displayText()
        }
    }

    func draftBooleanValue(fieldId: String): ?Bool {
        let index = indexOfField(fieldId)
        if (index < 0 || !project.fields[index].isBoolean()) {
            return None
        }
        return Some(draft[index] == "true")
    }

    func appliedBooleanValue(fieldId: String): ?Bool {
        let index = indexOfField(fieldId)
        if (index < 0 || !project.fields[index].isBoolean()) {
            return None
        }
        return Some(applied[index].booleanValue)
    }

    func fieldVersion(fieldId: String): Int64 {
        let index = indexOfField(fieldId)
        return if (index < 0) {
            0
        } else {
            fieldVersions[index]
        }
    }

    /// 一个字段的当前写入可用性。真正不可写的条件（未知字段）由 owner 给出同一原因。
    func availabilityOf(fieldId: String): CjguiSharedAvailability {
        if (indexOfField(fieldId) < 0) {
            return CjguiSharedAvailability.blocked("未知字段 ${fieldId}", ownerId, clock.version())
        }
        return CjguiSharedAvailability.allowed(ownerId, clock.version())
    }

    func actionAvailabilityOf(actionName: String): CjguiSharedAvailability {
        if (actionName == "APPLY_DRAFT") {
            let error = firstError()
            if (error.size > 0) {
                return CjguiSharedAvailability.blocked(error, ownerId, clock.version())
            }
            return CjguiSharedAvailability.allowed(ownerId, clock.version())
        }
        if (actionName == "CANCEL_DRAFT" || actionName == "RESTORE_DEFAULTS") {
            return CjguiSharedAvailability.allowed(ownerId, clock.version())
        }
        return CjguiSharedAvailability.unknown()
    }

    func setText(fieldId: String, text: String): Bool {
        let index = indexOfField(fieldId)
        if (index < 0 || project.fields[index].isBoolean()) {
            return false
        }
        if (draft[index] == text) {
            return true
        }
        draft[index] = text
        fieldVersions[index] += 1
        draftVersion += 1
        notice = ""
        claimRevision()
        return true
    }

    func setSelectValue(fieldId: String, value: String): Bool {
        let index = indexOfField(fieldId)
        if (index < 0 || !project.fields[index].isSelect()) {
            return false
        }
        return setText(fieldId, value)
    }

    func setBoolean(fieldId: String, value: Bool): Bool {
        let index = indexOfField(fieldId)
        if (index < 0 || !project.fields[index].isBoolean()) {
            return false
        }
        let text = if (value) {
            "true"
        } else {
            "false"
        }
        if (draft[index] == text) {
            return true
        }
        draft[index] = text
        fieldVersions[index] += 1
        draftVersion += 1
        notice = ""
        claimRevision()
        return true
    }

    func applyDraft(): (Bool, String) {
        let error = firstError()
        if (error.size > 0) {
            notice = error
            claimRevision()
            return (false, error)
        }
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let descriptor = declarations.fieldAtControlIndex(index)
            applied[index] = prototypeValueFor(descriptor, draft[index])
            index += 1
        }
        appliedVersion = draftVersion
        notice = "已应用草稿"
        claimRevision()
        return (true, "none")
    }

    func cancelDraft(): (Bool, String) {
        var index: Int64 = 0
        var changed = false
        while (index < declarations.fieldCount()) {
            let restored = applied[index].displayText()
            if (draft[index] != restored) {
                draft[index] = restored
                fieldVersions[index] += 1
                changed = true
            }
            index += 1
        }
        if (changed) {
            draftVersion += 1
        }
        appliedVersion = draftVersion
        notice = "已取消草稿"
        claimRevision()
        return (true, "none")
    }

    /// 恢复声明里的默认值（`RESTORE_DEFAULTS`）。默认值来自项目声明，不是宿主常量。
    func restoreDefaults(): (Bool, String) {
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let field = project.fields[index]
            if (draft[index] != field.defaultValue) {
                draft[index] = field.defaultValue
                fieldVersions[index] += 1
            }
            applied[index] = prototypeValueFor(declarations.fieldAtControlIndex(index), field.defaultValue)
            index += 1
        }
        draftVersion += 1
        appliedVersion = draftVersion
        notice = "已恢复项目默认值"
        claimRevision()
        return (true, "none")
    }

    func fieldIds(): ArrayList<String> {
        let ids = ArrayList<String>()
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            ids.add(declarations.fieldAtControlIndex(index).fieldId)
            index += 1
        }
        return ids
    }

    func draftVersionValue(): Int64 {
        return draftVersion
    }

    func appliedVersionValue(): Int64 {
        return appliedVersion
    }

    // An empty list's fallback form is promoted into its first real record.
    // The new owner has a new resource identity and inherits the same field state.
    func carrySessionFieldsTo(next: PrototypeObject): Unit {
        next.applied = ArrayList<CjguiSharedOperationValue>(applied)
        next.draft = ArrayList<String>(draft)
        next.fieldVersions = ArrayList<Int64>(fieldVersions)
        next.draftVersion = draftVersion
        next.appliedVersion = appliedVersion
    }

    /// 项目声明新增字段时，把同一 owner 的声明与草稿数组按**稳定字段 ID**扩展：
    /// 同 id 同类型的字段保留 draft/applied/fieldVersion，新字段用声明默认值初始化。
    /// 全部新数组先在本地构建，成功后才整体替换；类型/身份不兼容时返回 false 且不改动。
    func adoptDeclaration(next: PrototypeProject, nextDeclarations: CjguiSharedFormBinding): Bool {
        let oldIndexById = HashMap<String, Int64>()
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            oldIndexById.add(declarations.fieldAtControlIndex(index).fieldId, index)
            index += 1
        }
        let newDraft = ArrayList<String>()
        let newApplied = ArrayList<CjguiSharedOperationValue>()
        let newVersions = ArrayList<Int64>()
        index = 0
        while (index < nextDeclarations.fieldCount()) {
            let descriptor = nextDeclarations.fieldAtControlIndex(index)
            let oldIndex = oldIndexById.get(descriptor.fieldId) ?? -1
            if (oldIndex >= 0) {
                let oldDescriptor = declarations.fieldAtControlIndex(oldIndex)
                if (oldDescriptor.editorKind != descriptor.editorKind) {
                    return false
                }
                newDraft.add(draft[oldIndex])
                newApplied.add(applied[oldIndex])
                newVersions.add(fieldVersions[oldIndex])
            } else {
                let field = match (next.field(descriptor.fieldId)) {
                    case Some(value) => value
                    case None => return false
                }
                newDraft.add(field.defaultValue)
                newApplied.add(prototypeValueFor(descriptor, field.defaultValue))
                newVersions.add(0)
            }
            index += 1
        }
        if (newDraft.size != nextDeclarations.fieldCount()) {
            return false
        }
        this.project = next
        this.declarations = nextDeclarations
        this.draft = newDraft
        this.applied = newApplied
        this.fieldVersions = newVersions
        claimRevision()
        return true
    }

    /// 会话恢复的纯检查：字段身份与值集合完整、版本自洽。不改动任何状态。
    func canRestoreSessionState(state: PrototypeObjectSnapshot): Bool {
        if (state.drafts.size != declarations.fieldCount() || state.applied.size != declarations.fieldCount() ||
            state.fieldVersions.size != declarations.fieldCount() || state.draftVersion < 0 || state.appliedVersion < 0 ||
            state.appliedVersion > state.draftVersion) {
            return false
        }
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let fieldId = declarations.fieldAtControlIndex(index).fieldId
            if (!state.drafts.contains(fieldId) || !state.applied.contains(fieldId) ||
                !state.fieldVersions.contains(fieldId)) {
                return false
            }
            if ((state.fieldVersions.get(fieldId) ?? 0) > state.draftVersion) {
                return false
            }
            index += 1
        }
        return true
    }

    /// 已通过 `canRestoreSessionState` 的载荷按字段 ID 整体写入（不再失败）。
    func restoreSessionState(state: PrototypeObjectSnapshot): Bool {
        if (!canRestoreSessionState(state)) {
            return false
        }
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let descriptor = declarations.fieldAtControlIndex(index)
            draft[index] = state.drafts.get(descriptor.fieldId) ?? ""
            applied[index] = prototypeValueFor(descriptor, state.applied.get(descriptor.fieldId) ?? "")
            fieldVersions[index] = state.fieldVersions.get(descriptor.fieldId) ?? 0
            index += 1
        }
        draftVersion = state.draftVersion
        appliedVersion = state.appliedVersion
        notice = "已恢复原型会话"
        claimRevision()
        return true
    }

    private func indexOfField(fieldId: String): Int64 {
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            if (declarations.fieldAtControlIndex(index).fieldId == fieldId) {
                return index
            }
            index += 1
        }
        return -1
    }

    func snapshot(contextVersion: Int64): CjguiSharedFormSnapshot {
        let fields = ArrayList<CjguiSharedFormFieldProjection>()
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            let descriptor = declarations.fieldAtControlIndex(index)
            fields.add(
                CjguiSharedFormFieldProjection(descriptor.resourceId, descriptor.fieldId, applied[index], draft[index],
                    validationOf(descriptor.fieldId), fieldVersions[index], false, 0, 0))
            index += 1
        }
        let error = firstError()
        return CjguiSharedFormSnapshot(contextVersion, appliedVersion, draftVersion, appliedVersion, fields,
            error.size == 0, if (error.size == 0) {
                statusText()
            } else {
                error
            })
    }

    // ——— CjguiSharedEditableFormDomain ———

    public func formBinding(): CjguiSharedFormBinding {
        return declarations
    }

    public func formSnapshot(): CjguiSharedFormSnapshot {
        return snapshot(clock.version())
    }

    public func editTextFromHuman(resourceId: Int64, text: String, selectionStart: Int64, selectionEnd: Int64): CjguiSharedOperationActionResult {
        let _ = selectionStart
        let _ = selectionEnd
        let before = clock.version()
        let index = indexOfFieldResource(resourceId)
        if (index < 0) {
            return CjguiSharedOperationActionResult(false, false, before, before, "未知字段资源 ${resourceId}")
        }
        let field = project.fields[index]
        // B: the DECLARED read-only fact is enforced by the owner, not only by
        // the editor's grey state. Human, generated and replay paths all reach
        // this one write entry, so none can bypass it.
        if (field.readonly) {
            return CjguiSharedOperationActionResult(false, false, before, before, "field_read_only")
        }
        let appliedBefore = appliedVersion
        let ok = setText(field.id, text)
        if (!ok) {
            return CjguiSharedOperationActionResult(false, false, before, clock.version(), "字段拒绝写入")
        }
        let _ = appliedBefore
        return CjguiSharedOperationActionResult(true, false, before, clock.version(), "none")
    }

    public func editBooleanFromHuman(resourceId: Int64, value: Bool): CjguiSharedOperationActionResult {
        let before = clock.version()
        let index = indexOfFieldResource(resourceId)
        if (index < 0) {
            return CjguiSharedOperationActionResult(false, false, before, before, "未知字段资源 ${resourceId}")
        }
        let field = project.fields[index]
        if (field.readonly) {
            return CjguiSharedOperationActionResult(false, false, before, before, "field_read_only")
        }
        let ok = setBoolean(field.id, value)
        if (!ok) {
            return CjguiSharedOperationActionResult(false, false, before, clock.version(), "字段拒绝写入")
        }
        return CjguiSharedOperationActionResult(true, false, before, clock.version(), "none")
    }

    public func applyDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedConfigVersion: Int64): CjguiSharedOperationActionResult {
        let before = clock.version()
        let _ = expectedBaseAppliedConfigVersion
        if (expectedDraftVersion >= 0 && expectedDraftVersion != draftVersion) {
            return CjguiSharedOperationActionResult(false, true, before, before, "草稿版本已变化")
        }
        let (ok, reason) = applyDraft()
        return CjguiSharedOperationActionResult(ok, false, before, clock.version(), reason)
    }

    public func cancelDraftFromHuman(expectedDraftVersion: Int64, expectedBaseAppliedConfigVersion: Int64): CjguiSharedOperationActionResult {
        let before = clock.version()
        let _ = expectedBaseAppliedConfigVersion
        if (expectedDraftVersion >= 0 && expectedDraftVersion != draftVersion) {
            return CjguiSharedOperationActionResult(false, true, before, before, "草稿版本已变化")
        }
        let (ok, reason) = cancelDraft()
        return CjguiSharedOperationActionResult(ok, false, before, clock.version(), reason)
    }

    // ——— CjguiSharedOperationDomain ———

    public func resourceType(): String {
        return "prototype-object"
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let resources = ArrayList<CjguiSharedOperationResource>()
        resources.add(CjguiSharedOperationResource(ownerId, key, ArrayList<CjguiSharedOperationField>()))
        return CjguiSharedOperationContextSnapshot(clock.version(), "prototype-object", "prototype-object", resources,
            ownerState: statusText())
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let descriptors = ArrayList<CjguiSharedOperationActionDescriptor>()
        let noParameters = ArrayList<CjguiSharedOperationParameterDescriptor>()
        for (name in ["APPLY_DRAFT", "CANCEL_DRAFT", "RESTORE_DEFAULTS"]) {
            descriptors.add(CjguiSharedOperationActionDescriptor(name, name, noParameters, 0, 0))
        }
        return descriptors
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return executeAction(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return executeAction(invocation)
    }

    private func executeAction(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = clock.version()
        if (invocation.expectedVersion >= 0 && invocation.expectedVersion != before) {
            return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
        }
        if (invocation.actionName == "APPLY_DRAFT") {
            let (ok, reason) = applyDraft()
            return CjguiSharedOperationActionResult(ok, false, before, clock.version(), reason)
        }
        if (invocation.actionName == "CANCEL_DRAFT") {
            let (ok, reason) = cancelDraft()
            return CjguiSharedOperationActionResult(ok, false, before, clock.version(), reason)
        }
        if (invocation.actionName == "RESTORE_DEFAULTS") {
            let (ok, reason) = restoreDefaults()
            return CjguiSharedOperationActionResult(ok, false, before, clock.version(), reason)
        }
        return CjguiSharedOperationActionResult(false, false, before, before, "unknown_action")
    }

    private func indexOfFieldResource(resourceId: Int64): Int64 {
        var index: Int64 = 0
        while (index < declarations.fieldCount()) {
            if (declarations.fieldAtControlIndex(index).resourceId == resourceId) {
                return index
            }
            index += 1
        }
        return -1
    }
}

func prototypeFormBinding(project: PrototypeProject): CjguiSharedFormBinding {
    let descriptors = ArrayList<CjguiSharedFormFieldDescriptor>()
    for (field in project.fields) {
        let editorKind = field.editorKind()
        descriptors.add(
            CjguiSharedFormFieldDescriptor(field.resourceId, field.id, field.label, editorKind, required: field.required,
                minimum: field.minimum, maximum: field.maximum, maximumLength: field.maximumLength,
                readOnly: field.readonly))
    }
    return CjguiSharedFormBinding(descriptors)
}

func prototypeValueFor(descriptor: CjguiSharedFormFieldDescriptor, text: String): CjguiSharedOperationValue {
    if (descriptor.editorKind == "BOOLEAN") {
        return CjguiSharedOperationValue.boolean(text == "true")
    }
    if (descriptor.editorKind == "INTEGER") {
        try {
            return CjguiSharedOperationValue.integer(Int64.parse(text.trim()))
        } catch (_: Exception) {
            return CjguiSharedOperationValue.integer(0)
        }
    }
    return CjguiSharedOperationValue.string(text)
}

/// 字符（Unicode 标量）计数，用于 TEXT 的最大长度校验。按 UTF-8 首字节分组，
/// 和公共字段规则一致，不把字节数当字符数。
func prototypeScalarCount(text: String): Int64 {
    let bytes = text.toArray()
    var count: Int64 = 0
    var index: Int64 = 0
    while (index < bytes.size) {
        let byte = bytes[index]
        if ((byte & 0xC0u8) != 0x80u8) {
            count += 1
        }
        index += 1
    }
    return count
}

/// 一个原型项目的运行期 owner 集合。列表里的记录/卡片分别有自己的对象；
/// 选择、筛选与列数是**项目级**状态（宿主 chrome 与生成式详情共用一份）。
let PROTOTYPE_PROJECT_RESOURCE_ID: Int64 = 2000
let PROTOTYPE_CREATE_RECORD = "CREATE_RECORD"

func prototypeCreateRecordDescriptor(): CjguiSharedOperationActionDescriptor {
    let key = ArrayList<CjguiSharedOperationParameterDescriptor>([
        CjguiSharedOperationParameterDescriptor("key", "STRING", false)])
    return CjguiSharedOperationActionDescriptor(PROTOTYPE_CREATE_RECORD, "新增记录", key, 1, 1)
}

private func prototypeDefaultRecordValues(project: PrototypeProject): ArrayList<String> {
    let values = ArrayList<String>()
    for (field in project.fields) { values.add(field.defaultValue) }
    return values
}

class PrototypeProjectDomain <: CjguiSharedOperationDomain {
    var project: PrototypeProject
    let clock: PrototypeRevisionClock
    private var objects: ArrayList<PrototypeObject>
    private var selection: Int64 = 0
    private var query: String = ""
    private var visible: ArrayList<Int64> = ArrayList<Int64>()
    private var visibleRevision: Int64 = -1
    // 运行期记录身份与静态声明分离：create/copy 只扩展本 owner 的记录表，
    // project.recordSet 保留打开时的声明身份。UI/action 使用本表。
    private var recordsValue: ArrayList<PrototypeRecordDeclaration>
    private var columnsValue: Int64 = 3
    private var revisionValue: Int64 = 1

    init(project: PrototypeProject) {
        this.project = project
        this.clock = PrototypeRevisionClock()
        this.objects = ArrayList<PrototypeObject>()
        this.recordsValue = ArrayList<PrototypeRecordDeclaration>(project.recordSet.records)
        let hasRecords = recordsValue.size > 0
        if (!hasRecords) {
            objects.add(PrototypeObject(project, "active", PROTOTYPE_PROJECT_RESOURCE_ID, clock,
                prototypeDefaultRecordValues(project)))
        } else {
            var index: Int64 = 0
            for (record in recordsValue) {
                objects.add(PrototypeObject(project, record.key, 3000 + index, clock, record.values))
                index += 1
            }
        }
        rebuildVisible()
    }

    func objectCount(): Int64 {
        return objects.size
    }

    func objectAt(index: Int64): PrototypeObject {
        return objects[index]
    }

    func activeIndex(): Int64 {
        return selection
    }

    func activeObject(): PrototypeObject {
        return objects[selection]
    }

    /// 稳定记录键到对象的解析；区域按记录绑定时用它固定 owner，而不是
    /// 跟随实体级选择。不存在返回 -1，调用方须具名拒绝。
    func objectIndexForKey(key: String): Int64 {
        var index: Int64 = 0
        while (index < recordsValue.size && index < objects.size) {
            if (recordsValue[index].key == key) {
                return index
            }
            index += 1
        }
        return -1
    }

    func objectForKey(key: String): ?PrototypeObject {
        let index = objectIndexForKey(key)
        if (index < 0) {
            return None
        }
        return Some(objects[index])
    }

    func recordCount(): Int64 {
        return recordsValue.size
    }

    func recordAt(index: Int64): ?PrototypeRecordDeclaration {
        if (index < 0 || index >= recordsValue.size) {
            return None
        }
        return Some(recordsValue[index])
    }

    /// 创建一条记录并立即选中。key 必须唯一；失败时 owner 与选择均不变。
    func createRecord(key: String, title: String, values: ArrayList<String>): Bool {
        if (key.size == 0) {
            return false
        }
        for (record in recordsValue) {
            if (record.key == key) {
                return false
            }
        }
        let replacesFallback = project.recordSet.allowCreate && recordsValue.isEmpty() && objects.size == 1
        let index = if (replacesFallback) { 0 } else { objects.size }
        let record = PrototypeRecordDeclaration(key, title, values, "", ArrayList<String>(), "")
        let object = PrototypeObject(project, key, 5000 + index, clock, values)
        if (replacesFallback) {
            objects[0].carrySessionFieldsTo(object)
            objects.clear()
        }
        recordsValue.add(record)
        objects.add(object)
        selection = objects.size - 1
        rebuildVisible()
        revisionValue += 1
        clock.advance()
        return true
    }

    /// 命令预检：key 唯一且值数匹配，不改变任何状态。
    func canCreateRecord(key: String, values: ArrayList<String>): Bool {
        if (key.size == 0 || values.size != project.fields.size) {
            return false
        }
        for (record in recordsValue) {
            if (record.key == key) {
                return false
            }
        }
        return true
    }

    func createdRecordKeys(): ArrayList<String> {
        let keys = ArrayList<String>()
        if (project.recordSet.allowCreate) {
            for (index in project.recordSet.records.size..recordsValue.size) { keys.add(recordsValue[index].key) }
        }
        return keys
    }

    private func createAuthorRecord(invocation: CjguiSharedOperationActionInvocation, before: Int64):
        CjguiSharedOperationActionResult {
        var reason = ""
        if (!project.recordSet.allowCreate) {
            reason = "record_creation_unavailable"
        } else if (invocation.targetResourceIds.size != 1 ||
            invocation.targetResourceIds[0] != PROTOTYPE_PROJECT_RESOURCE_ID) {
            reason = "unexpected_target"
        } else if (recordsValue.size >= PROTOTYPE_RECORD_LIMIT) {
            reason = "record_capacity"
        }
        if (!reason.isEmpty()) { return CjguiSharedOperationActionResult(false, false, before, before, reason) }
        var key = ""
        for (argument in invocation.arguments) {
            // 显式键按调用方原样采用，但首尾空白会让键在输入框里无法辨认，因此一并拒绝。
            if (argument.name != "key" || argument.value.valueType != "STRING" ||
                argument.value.stringValue.trim().isEmpty() ||
                argument.value.stringValue != argument.value.stringValue.trim() || !key.isEmpty()) {
                return CjguiSharedOperationActionResult(false, false, before, before, "invalid_record_key")
            }
            key = argument.value.stringValue
        }
        if (key.isEmpty()) {
            var suffix = recordsValue.size + 1
            key = "record-${suffix}"
            while (objectIndexForKey(key) >= 0) {
                suffix += 1
                key = "record-${suffix}"
            }
        }
        let values = prototypeDefaultRecordValues(project)
        if (!canCreateRecord(key, values) || !createRecord(key, key, values)) {
            return CjguiSharedOperationActionResult(false, false, before, before, "record_key_duplicate")
        }
        let _ = setQuery("")
        return CjguiSharedOperationActionResult(true, false, before, revision(), "created:${key}")
    }

    /// 活动写入失败时的回滚：只删除本命令刚创建、尚未被外部引用的记录。
    /// 选择回到调用方给定的已有 key；不存在时按边界夹取。
    func removeRecord(key: String, restoreSelectedKey: String): Bool {
        var index: Int64 = -1
        var cursor: Int64 = 0
        while (cursor < recordsValue.size) {
            if (recordsValue[cursor].key == key) {
                index = cursor
            }
            cursor += 1
        }
        if (index < 0) {
            return false
        }
        recordsValue.remove(at: index)
        objects.remove(at: index)
        selection = 0
        let _ = selectKey(restoreSelectedKey)
        rebuildVisible()
        revisionValue += 1
        clock.advance()
        return true
    }

    /// 复制当前选中记录的 applied 值到同实体新记录，并立即选中。
    func copySelectedRecord(key: String): Bool {
        if (selection < 0 || selection >= objects.size || selection >= recordsValue.size) {
            return false
        }
        let source = recordsValue[selection]
        let values = ArrayList<String>()
        var titleIndex: Int64 = -1
        var appliedTitle = source.title
        var index: Int64 = 0
        for (field in project.fields) {
            let applied = activeObject().appliedText(field.id)
            values.add(applied)
            if (field.id == project.recordSet.titleField || field.propertyName() == project.recordSet.titleField) {
                titleIndex = index
                appliedTitle = applied
            }
            index += 1
        }
        let title = "${appliedTitle} 副本"
        if (titleIndex >= 0 && titleIndex < values.size) {
            values[titleIndex] = title
        }
        if (!createRecord(key, title, values)) {
            return false
        }
        return true
    }

    /// 通用 update/archive 命令：对当前记录写入声明字段并 Apply。
    func updateSelectedField(fieldId: String, text: String): (Bool, String) {
        if (selection < 0 || selection >= objects.size) {
            return (false, "no_selected_record")
        }
        if (project.fieldIndex(fieldId) < 0) {
            return (false, "unknown_field:${fieldId}")
        }
        if (!activeObject().setText(fieldId, text)) {
            return (false, "field_write_refused")
        }
        let (ok, reason) = activeObject().applyDraft()
        if (ok) {
            revisionValue += 1
            clock.advance()
        }
        return (ok, reason)
    }

    func activeRecord(): ?PrototypeRecordDeclaration {
        if (recordsValue.size == 0) {
            return None
        }
        if (selection < 0 || selection >= recordsValue.size) {
            return None
        }
        return Some(recordsValue[selection])
    }

    func visibleIndices(): ArrayList<Int64> {
        rebuildVisibleIfNeeded()
        return visible
    }

    func queryText(): String {
        return query
    }

    func setQuery(value: String): Bool {
        if (query == value) {
            return false
        }
        query = value
        rebuildVisible()
        revisionValue += 1
        clock.advance()
        return true
    }

    func columnCount(): Int64 {
        return columnsValue
    }

    func setColumnCount(value: Int64): Bool {
        let clamped = if (value < 2) {
            2
        } else if (value > 4) {
            4
        } else {
            value
        }
        if (columnsValue == clamped) {
            return false
        }
        columnsValue = clamped
        revisionValue += 1
        clock.advance()
        return true
    }

    /// 选择三态：-1 key 不存在；0 key 存在且已是当前选中（无变化，不推进
    /// 版本）；1 完成选择并推进版本。存在性以 recordsValue 真实命中为准：
    /// 无记录时承载字段的 fallback owner 不是一条记录，不得用 objects.size
    /// 推断存在（空记录集会把“未命中”误判成“已选中”）。UI 点击与恢复
    /// 路径继续用 selectKey 的布尔语义；公开动作据此区分“不存在”与
    /// “已选中”，不再把重复选择误报成 record_not_found。
    func selectKeyState(key: String): Int64 {
        var index: Int64 = 0
        var found = false
        for (record in recordsValue) {
            if (record.key == key) {
                found = true
                break
            }
            index += 1
        }
        if (!found) {
            return -1
        }
        if (selection == index) {
            return 0
        }
        selection = index
        revisionValue += 1
        clock.advance()
        return 1
    }

    func selectKey(key: String): Bool {
        return selectKeyState(key) > 0
    }

    func selectRecordIndex(recordIndex: Int64): Bool {
        if (recordIndex < 0 || recordIndex >= objects.size) {
            return false
        }
        if (selection == recordIndex) {
            return false
        }
        selection = recordIndex
        revisionValue += 1
        clock.advance()
        return true
    }

    func selectedKey(): String {
        if (selection < 0 || selection >= recordsValue.size) {
            return ""
        }
        return recordsValue[selection].key
    }

    func selectPosition(position: Int64): Bool {
        rebuildVisibleIfNeeded()
        if (position < 0 || position >= visible.size) {
            return false
        }
        let index = visible[position]
        if (selection == index) {
            return false
        }
        selection = index
        revisionValue += 1
        clock.advance()
        return true
    }

    /// 选中项是否仍在筛选结果内。无记录集（表单项目的合成 active 对象）恒真；
    /// 有记录集时选中项被筛掉为 false——详情据此以具名不可用呈现，不把旧详情当当前项。
    func selectionVisible(): Bool {
        if (recordsValue.size == 0) {
            return true
        }
        rebuildVisibleIfNeeded()
        for (index in visible) {
            if (index == selection) {
                return true
            }
        }
        return false
    }

    /// 项目内任一记录（不只当前选中的 active 对象）有未应用草稿。切换项目与
    /// 关闭窗口必须以此为准，否则编辑 A、切换到干净的 B 后草稿会被静默丢弃。
    func hasAnyDraftChanges(): Bool {
        for (object in objects) {
            if (object.isDirty()) {
                return true
            }
        }
        return false
    }

    func selectedRecordTitle(): String {
        if (!selectionVisible()) {
            return ""
        }
        return recordTitle(selection)
    }

    /// 列表/卡片/筛选/状态统一消费 owner 的 applied 值。字段映射来自声明
    /// titleField/filterField，不硬编码字段名；运行期 create/copy 的记录按
    /// 本 owner 的记录表投影，草稿不进入这些展示。
    func recordKey(index: Int64): String {
        if (index < 0 || index >= recordsValue.size) {
            return ""
        }
        return recordsValue[index].key
    }

    func recordTitle(index: Int64): String {
        if (index < 0 || index >= recordsValue.size) {
            return ""
        }
        return match (appliedFieldText(index, project.recordSet.titleField)) {
            case Some(text) => if (text.isEmpty() && project.recordSet.allowCreate) { recordsValue[index].title } else { text }
            case None => recordsValue[index].title
        }
    }

    func recordFilterText(index: Int64): String {
        return match (appliedFieldText(index, project.recordSet.filterField)) {
            case Some(text) => text
            case None => recordTitle(index)
        }
    }

    func recordSummary(index: Int64): String {
        if (index < 0 || index >= recordsValue.size || index >= objects.size) {
            return ""
        }
        // summaryField is a validated field id. A different field may use the
        // same string as its seed property name.
        return objects[index].appliedText(project.recordSet.summaryField)
    }

    func recordMeta(index: Int64): String {
        if (index < 0 || index >= recordsValue.size) {
            return ""
        }
        let record = recordsValue[index]
        let values = ArrayList<String>()
        var fieldIndex: Int64 = 0
        for (field in project.fields) {
            let applied = appliedFieldText(index, field.id)
            values.add(match (applied) {
                case Some(text) => text
                case None =>
                    if (fieldIndex < record.values.size) {
                        record.values[fieldIndex]
                    } else {
                        ""
                    }
            })
            fieldIndex += 1
        }
        return prototypeRecordRowMeta(project, record.key, values)
    }

    /// 卡片图片与次行同样按声明属性（imageProperty/tagsProperty/statusProperty）
    /// 映射到 owner applied 值；声明没有对应字段时才用静态属性。
    func recordImage(index: Int64): String {
        let record = match (recordAt(index)) {
            case Some(value) => value
            case None => return ""
        }
        if (let Some(text) <- appliedFieldText(index, project.recordSet.imageProperty)) {
            return text
        }
        return record.image
    }

    func recordCardMeta(index: Int64): String {
        let record = match (recordAt(index)) {
            case Some(value) => value
            case None => return ""
        }
        var meta = ""
        if (let Some(text) <- appliedFieldText(index, project.recordSet.tagsProperty)) {
            meta = text
        } else {
            for (tag in record.tags) {
                meta += "#${tag} "
            }
        }
        var status = record.status
        if (let Some(text) <- appliedFieldText(index, project.recordSet.statusProperty)) {
            status = text
        }
        if (status.size > 0) {
            meta += "· ${status}"
        }
        return meta
    }

    private func appliedFieldText(index: Int64, fieldId: String): ?String {
        if (index < 0 || index >= objects.size || fieldId.size == 0) {
            return None
        }
        for (field in project.fields) {
            if (field.id == fieldId || field.propertyName() == fieldId) {
                return Some(objects[index].appliedText(field.id))
            }
        }
        return None
    }

    private func rebuildVisible(): Unit {
        visible = ArrayList<Int64>()
        let keyword = query.trim()
        var index: Int64 = 0
        for (record in recordsValue) {
            let text = recordFilterText(index)
            if (keyword.size == 0 || text.contains(keyword)) {
                visible.add(index)
            }
            index += 1
        }
        visibleRevision = revision()
    }

    /// applied 值、记录集合或筛选词变化后必须重建：只按“列表为空”判断会让
    /// Apply 后的标题/筛选结果停留在打开项目时的声明值。
    private func rebuildVisibleIfNeeded(): Unit {
        if (visibleRevision != revision()) {
            rebuildVisible()
        }
    }

    func revision(): Int64 {
        return revisionValue + clock.version()
    }

    /// 声明新增字段：所有对象先检查可扩展，再一起替换声明与草稿存储。
    /// 失败时返回 false 且不改变任何对象或项目字段。
    func adoptDeclaration(next: PrototypeProject, nextDeclarations: CjguiSharedFormBinding): Bool {
        for (object in objects) {
            if (!object.adoptDeclaration(next, nextDeclarations)) {
                // 兼容字段类型都已经在调用方校验；这里出现失败说明声明不兼容，
                // 因为前面的对象可能已更新，调用方必须丢弃整个会话而不是继续使用。
                return false
            }
        }
        project = next
        revisionValue += 1
        clock.advance()
        return true
    }

    /// 会话恢复：先整体检查（对象集合/字段身份/版本），全部通过后再写入。
    /// 工作区会话恢复：记录集合和对象都可能包含运行期 create/copy 产生的记录，
    /// 因此先按载荷重建全部记录/对象并整体校验，再一次性替换，不按静态声明截断。
    /// 工作区恢复预检：构造临时对象验证字段身份/版本/选择 key，不改变 owner。
    func canRestoreWorkspaceState(state: PrototypeWorkspaceEntityState): Bool {
        if (state.columns < 2 || state.columns > 4) {
            return false
        }
        let keys = HashSet<String>()
        var index: Int64 = 0
        while (index < state.records.size) {
            let recordState = state.records[index]
            if (recordState.key.size == 0 || !keys.add(recordState.key)) {
                return false
            }
            let values = ArrayList<String>()
            for (field in project.fields) {
                values.add(recordState.applied.get(field.id) ?? field.defaultValue)
            }
            let object = PrototypeObject(project, recordState.key, 3000 + index, clock, values)
            if (!object.canRestoreSessionState(recordState.snapshot())) {
                return false
            }
            index += 1
        }
        if (state.selectedKey.size > 0 && !keys.contains(state.selectedKey)) {
            return false
        }
        return true
    }

    func restoreWorkspaceState(state: PrototypeWorkspaceEntityState): Bool {
        return restoreRecords(state, -1)
    }

    private func restoreRecords(state: PrototypeWorkspaceEntityState, createdStart: Int64): Bool {
        if (!canRestoreWorkspaceState(state)) {
            return false
        }
        let nextRecords = ArrayList<PrototypeRecordDeclaration>()
        let nextObjects = ArrayList<PrototypeObject>()
        var index: Int64 = 0
        while (index < state.records.size) {
            let recordState = state.records[index]
            let values = ArrayList<String>()
            for (field in project.fields) {
                values.add(recordState.applied.get(field.id) ?? field.defaultValue)
            }
            let record = PrototypeRecordDeclaration(recordState.key, recordState.title, values, recordState.image,
                recordState.tags, recordState.status)
            let owner = if (createdStart >= 0 && index >= createdStart) { 5000 + index } else { 3000 + index }
            let object = PrototypeObject(project, recordState.key, owner, clock, values)
            if (!object.canRestoreSessionState(recordState.snapshot())) {
                return false
            }
            nextRecords.add(record)
            nextObjects.add(object)
            index += 1
        }
        index = 0
        while (index < state.records.size) {
            if (!nextObjects[index].restoreSessionState(state.records[index].snapshot())) {
                return false
            }
            index += 1
        }
        recordsValue = nextRecords
        objects = nextObjects
        selection = 0
        let _ = setQuery(state.query)
        let _ = setColumnCount(state.columns)
        let _ = selectKey(state.selectedKey)
        revisionValue += 1
        clock.advance()
        return true
    }

    func restoreSessionState(payload: PrototypeSessionPayload): Bool {
        if (!payload.createdKeys.isEmpty()) {
            return restoreAuthorRecords(payload)
        }
        if (payload.objects.size != objects.size) {
            return false
        }
        let byKey = HashMap<String, PrototypeObjectSnapshot>()
        for (state in payload.objects) {
            if (byKey.contains(state.key)) {
                return false
            }
            byKey.add(state.key, state)
        }
        var index: Int64 = 0
        while (index < objects.size) {
            let object = objects[index]
            let state = match (byKey.get(object.key)) {
                case Some(value) => value
                case None => return false
            }
            if (!object.canRestoreSessionState(state)) {
                return false
            }
            index += 1
        }
        index = 0
        while (index < objects.size) {
            let object = objects[index]
            let state = byKey.get(object.key).getOrThrow()
            if (!object.restoreSessionState(state)) {
                return false
            }
            index += 1
        }
        let _ = setQuery(payload.query)
        let _ = setColumnCount(payload.columns)
        let _ = selectKey(payload.selectedKey)
        revisionValue += 1
        return true
    }

    private func restoreAuthorRecords(payload: PrototypeSessionPayload): Bool {
        let seeds = project.recordSet.records
        let count = seeds.size + payload.createdKeys.size
        if (!project.recordSet.allowCreate || count != payload.objects.size || count > PROTOTYPE_RECORD_LIMIT) {
            return false
        }
        let byKey = HashMap<String, PrototypeObjectSnapshot>()
        for (entry in payload.objects) {
            if (byKey.contains(entry.key)) { return false }
            byKey.add(entry.key, entry)
        }
        let planned = ArrayList<PrototypeWorkspaceRecordState>()
        for (index in 0..count) {
            let seed: ?PrototypeRecordDeclaration = if (index < seeds.size) { Some(seeds[index]) } else { None }
            let key = if (let Some(record) <- seed) { record.key } else { payload.createdKeys[index - seeds.size] }
            let snapshot = match (byKey.get(key)) {
                case Some(entry) => entry
                case None => return false
            }
            planned.add(PrototypeWorkspaceRecordState(key, seed.map({record => record.title}) ?? key,
                seed.map({record => record.image}) ?? "", seed.map({record => record.tags}) ?? ArrayList<String>(),
                seed.map({record => record.status}) ?? "", snapshot.drafts, snapshot.applied,
                snapshot.fieldVersions, snapshot.draftVersion, snapshot.appliedVersion))
        }
        return restoreRecords(PrototypeWorkspaceEntityState(project.id, planned, payload.selectedKey, payload.query,
            payload.columns), seeds.size)
    }

    /// 项目声明的动作：目前语义是「把当前对象的草稿/已应用值恢复到声明默认值」。
    /// 动作名来自项目声明；宿主不硬编码某个案例名。
    func performDeclaredAction(actionName: String): (Bool, String) {
        return performDeclaredActionFor(activeObject(), actionName)
    }

    /// 记录绑定区域对指定 owner 执行声明动作，不改变实体级选择。
    func performDeclaredActionFor(object: PrototypeObject, actionName: String): (Bool, String) {
        for (declared in project.actions) {
            if (declared.name == actionName) {
                let result = object.restoreDefaults()
                revisionValue += 1
                return result
            }
        }
        return (false, "unknown_action:${actionName}")
    }

    /// 选中对象的显示名：标题只负责显示，选中状态由稳定身份表达；标题为空
    /// 时回退到稳定 key，不把已选对象说成“未选择记录”。
    func selectionDisplayName(): String {
        let selected = selectedRecordTitle()
        if (selected.size > 0) {
            return selected
        }
        return recordKey(selection)
    }

    func statusLine(): String {
        if (recordsValue.size == 0) {
            return activeObject().statusText()
        }
        let total = recordsValue.size
        let shown = visibleIndices().size
        // 选中项被筛掉仍是有选中，与详情具名不可用同口径，不写成"未选择"。
        let title = if (!selectionVisible()) {
            "选中记录被筛掉"
        } else {
            let selected = selectionDisplayName()
            if (selected.size > 0) {
                "已选 ${selected}"
            } else {
                "未选择记录"
            }
        }
        return "共 ${total} 条 · 当前显示 ${shown} 条 · ${title}"
    }

    // ——— 公开集合目录（只读投影） ———

    /// 与窗口投影 WINDOW_COLLECTION 同一个语义 id：公开目录和画面上的集合
    /// 是同一个对象，不是第二份列表。
    func collectionSemanticId(): String {
        return PROTOTYPE_RECORD_COLLECTION_ID
    }

    /// 目录行按当前筛选后的可见顺序投影，key/名称取自 owner 的 applied 值，
    /// association 是该记录的表单 owner 资源 id（字段读写的目标身份）。
    /// 只读逻辑记录，不构造任何 UI 行，也不改选择/草稿/滚动。
    func collectionIndexRows(): ArrayList<CjguiComposableUiCollectionIndexRow> {
        let rows = ArrayList<CjguiComposableUiCollectionIndexRow>()
        for (index in visibleIndices()) {
            let key = recordKey(index)
            if (key.size == 0) {
                continue
            }
            rows.add(CjguiComposableUiCollectionIndexRow(key, recordTitle(index), "${objectAt(index).ownerId}"))
        }
        return rows
    }

    /// version 由桥按会话版本带发布后传入，客户端可原样用作 READ_RANGE 的
    /// expectedVersion；materialized 区间来自同一个虚拟列表状态。
    func collectionIndexText(version: Int64, materializedStart: Int64, materializedEnd: Int64,
        semanticId!: String = PROTOTYPE_RECORD_COLLECTION_ID, focusedKey!: ?String = None): String {
        let selected = ArrayList<String>()
        let key = selectedKey()
        if (key.size > 0) {
            selected.add(key)
        }
        let facts = CjguiComposableUiCollectionIndexFacts(semanticId, recordCount(),
            visibleIndices().size, materializedStart, materializedEnd, selected, focusedKey ?? key, version)
        return cjguiComposableUiCollectionIndexText(facts, collectionIndexRows())
    }

    // ——— CjguiSharedOperationDomain（项目级动作/读回） ———

    public func resourceType(): String {
        return "prototype-project"
    }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let resources = ArrayList<CjguiSharedOperationResource>()
        resources.add(CjguiSharedOperationResource(PROTOTYPE_PROJECT_RESOURCE_ID, project.id,
            ArrayList<CjguiSharedOperationField>()))
        return CjguiSharedOperationContextSnapshot(revision(), project.id, "prototype-project", resources,
            ownerState: "view=${project.viewKind};visible=${visibleIndices().size};selected=${selection}")
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        let descriptors = ArrayList<CjguiSharedOperationActionDescriptor>()
        let withKey = ArrayList<CjguiSharedOperationParameterDescriptor>()
        withKey.add(CjguiSharedOperationParameterDescriptor("key", "STRING", true))
        descriptors.add(CjguiSharedOperationActionDescriptor("SELECT_RECORD", "选择记录", withKey, 0, 0))
        let withQuery = ArrayList<CjguiSharedOperationParameterDescriptor>()
        withQuery.add(CjguiSharedOperationParameterDescriptor("query", "STRING", true))
        descriptors.add(CjguiSharedOperationActionDescriptor("FILTER_RECORDS", "筛选记录", withQuery, 0, 0))
        if (project.recordSet.allowCreate) {
            descriptors.add(prototypeCreateRecordDescriptor())
        }
        for (declared in project.actions) {
            let parameters = ArrayList<CjguiSharedOperationParameterDescriptor>()
            descriptors.add(CjguiSharedOperationActionDescriptor(declared.name, declared.label, parameters, 0, 0))
        }
        return descriptors
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return executeAction(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return executeAction(invocation)
    }

    private func executeAction(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = revision()
        // 公开动作在产生任何修改、选择换绑或刷新副作用之前，先按既有契约
        // 核对归一化后的业务 expectedVersion：陈旧（旧观察）与未来版本一律
        // 具名拒绝且状态保旧，与表单动作同一结果形态。负版本按既有约定表示
        // “不校验版本”，界面内部路径不受影响。
        if (invocation.expectedVersion >= 0 && invocation.expectedVersion != before) {
            return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
        }
        if (invocation.actionName == PROTOTYPE_CREATE_RECORD) {
            return createAuthorRecord(invocation, before)
        }
        if (invocation.actionName == "SELECT_RECORD") {
            let key = prototypeArgument(invocation, "key")
            let state = selectKeyState(key)
            if (state < 0) {
                return CjguiSharedOperationActionResult(false, false, before, revision(), "record_not_found")
            }
            // 已选中的重复选择是成功无变化：版本与状态不变，不谎报不存在。
            return CjguiSharedOperationActionResult(true, false, before, revision(),
                if (state == 0) {
                    "already_selected"
                } else {
                    "none"
                })
        }
        if (invocation.actionName == "FILTER_RECORDS") {
            let ok = setQuery(prototypeArgument(invocation, "query"))
            return CjguiSharedOperationActionResult(true, false, before, revision(), "none")
        }
        for (declared in project.actions) {
            if (declared.name == invocation.actionName) {
                let (ok, reason) = activeObject().restoreDefaults()
                return CjguiSharedOperationActionResult(ok, false, before, revision(), reason)
            }
        }
        return CjguiSharedOperationActionResult(false, false, before, before, "unknown_action")
    }
}

func prototypeArgument(invocation: CjguiSharedOperationActionInvocation, name: String): String {
    for (argument in invocation.arguments) {
        if (argument.name == name) {
            return argument.value.displayText()
        }
    }
    return ""
}

/// 列表次行文本：只用声明/数据里已有的稳定 id、数量与启用状态，不引入第二套派生数据。
/// values 由调用方按 owner applied 值提供，顺序与 project.fields 一致。
func prototypeRecordRowMeta(project: PrototypeProject, key: String, values: ArrayList<String>): String {
    var quantity = ""
    var quantityLabel = "数量"
    var enabled = ""
    var enabledLabel = "启用"
    var index: Int64 = 0
    while (index < project.fields.size) {
        let field = project.fields[index]
        if (index < values.size) {
            if (field.editorKind() == "INTEGER") {
                quantity = values[index]
                // 行次列的措辞跟随声明字段标签（如“字数”），不把所有整数都叫“数量”。
                quantityLabel = field.label
            } else if (field.editorKind() == "BOOLEAN") {
                enabled = if (values[index] == "true") {
                    "是"
                } else {
                    "否"
                }
                enabledLabel = field.label
            }
        }
        index += 1
    }
    var meta = key
    if (quantity.size > 0) {
        meta += " · ${quantityLabel} ${quantity}"
    }
    if (enabled.size > 0) {
        meta += " · ${enabledLabel} ${enabled}"
    }
    return meta
}
