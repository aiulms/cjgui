package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

// r75：运行期新增记录、含新增记录的会话往返、公开新增入口与桥授权。
// 用例全部在系统临时目录内，不启动窗口、不写用户文件。

private let PROTOTYPE_R75_PROJECT_ID = "r75-record-creation"

private func prototypeR75Declaration(allowCreate: Bool, view!: String = "list", allowText!: String = ""): String {
    let allow = if (allowCreate) {
        "\"allowCreate\":true,"
    } else if (allowText.size > 0) {
        "\"allowCreate\":" + allowText + ","
    } else {
        ""
    }
    return "{\"schema\":\"cjgui.prototype-project.v1\",\"id\":\"" + PROTOTYPE_R75_PROJECT_ID + "\"," +
        "\"title\":\"r75 新增\",\"view\":\"" + view + "\"," +
        "\"fields\":[" +
        "{\"id\":\"title\",\"label\":\"标题\",\"kind\":\"text\",\"sourceField\":\"title\"}," +
        "{\"id\":\"note\",\"label\":\"备注\",\"kind\":\"text\",\"sourceField\":\"note\",\"value\":\"默认备注\"}" +
        "]," +
        "\"records\":{\"file\":\"data/records.json\",\"titleField\":\"title\"," + allow +
        "\"filterField\":\"title\"}}"
}

private func prototypeR75Keys(count: Int64): ArrayList<String> {
    let keys = ArrayList<String>()
    var index: Int64 = 1
    while (index <= count) {
        keys.add("record-${index}")
        index += 1
    }
    return keys
}

private func prototypeR75Data(keys: ArrayList<String>): String {
    var text = "{\"records\":["
    var first = true
    for (key in keys) {
        if (!first) {
            text += ","
        }
        first = false
        text += "{\"id\":\"" + key + "\",\"title\":\"标题-" + key + "\"}"
    }
    text += "]}"
    return text
}

private func prototypeR75Root(keys: ArrayList<String>, allowCreate: Bool): String {
    return prototypeTestTempProject(prototypeR75Declaration(allowCreate),
        dataFileName: "data/records.json", dataContent: prototypeR75Data(keys))
}

private func prototypeR75Session(keys: ArrayList<String>, allowCreate: Bool): (String, PrototypeSession) {
    let root = prototypeR75Root(keys, allowCreate)
    return (root, PrototypeSession(PrototypeProjectLoader.load(root), false))
}

private func prototypeR75CreateInvocation(version: Int64, target: Int64): CjguiSharedOperationActionInvocation {
    return CjguiSharedOperationActionInvocation(PROTOTYPE_CREATE_RECORD, version,
        ArrayList<Int64>([target]), ArrayList<CjguiSharedOperationActionArgument>())
}

private func prototypeR75CreateWithKey(version: Int64, target: Int64, key: String):
    CjguiSharedOperationActionInvocation {
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("key", CjguiSharedOperationValue.string(key)))
    return CjguiSharedOperationActionInvocation(PROTOTYPE_CREATE_RECORD, version,
        ArrayList<Int64>([target]), arguments)
}

private func prototypeR75HasAction(descriptors: ArrayList<CjguiSharedOperationActionDescriptor>,
    name: String): Bool {
    for (descriptor in descriptors) {
        if (descriptor.name == name) {
            return true
        }
    }
    return false
}

private func prototypeR75DraftTexts(domain: PrototypeProjectDomain, fieldId: String): ArrayList<String> {
    let texts = ArrayList<String>()
    var index: Int64 = 0
    while (index < domain.objectCount()) {
        texts.add(domain.objectAt(index).draftText(fieldId))
        index += 1
    }
    return texts
}

private func prototypeR75SameTexts(left: ArrayList<String>, right: ArrayList<String>): Bool {
    if (left.size != right.size) {
        return false
    }
    var index: Int64 = 0
    while (index < left.size) {
        if (left[index] != right[index]) {
            return false
        }
        index += 1
    }
    return true
}

// ——— A 声明 ———

@Test
func prototypeR75DeclarationAllowsCreateInListView(): Unit {
    let root = prototypeR75Root(prototypeR75Keys(2), true)
    let project = PrototypeProjectLoader.load(root)
    @Assert(project.viewKind, "list")
    @Assert(project.recordSet.allowCreate, true)
    @Assert(project.recordSet.records.size, 2)
    let domain = PrototypeProjectDomain(project)
    @Assert(prototypeR75HasAction(domain.actionDescriptors(), PROTOTYPE_CREATE_RECORD), true)
    remove(root, recursive: true)
}

@Test
func prototypeR75DeclarationWithoutAllowCreateDefaultsFalse(): Unit {
    let root = prototypeR75Root(prototypeR75Keys(2), false)
    let project = PrototypeProjectLoader.load(root)
    @Assert(project.recordSet.allowCreate, false)
    let domain = PrototypeProjectDomain(project)
    @Assert(prototypeR75HasAction(domain.actionDescriptors(), PROTOTYPE_CREATE_RECORD), false)
    remove(root, recursive: true)
}

@Test
func prototypeR75DeclarationRejectsAllowCreateOutsideListViewAndNonBoolean(): Unit {
    // 非 list 视图声明 allowCreate：加载必须具名拒绝，而不是静默忽略。
    let nonListRoot = prototypeTestTempProject(prototypeR75Declaration(true, view: "form"),
        dataFileName: "data/records.json", dataContent: prototypeR75Data(prototypeR75Keys(1)))
    var nonListRejected = false
    try {
        let _ = PrototypeProjectLoader.load(nonListRoot)
    } catch (error: Exception) {
        nonListRejected = error.message.contains("allow_create_requires_list_view")
    }
    @Assert(nonListRejected, true)
    // 值不是布尔：具名拒绝，不按“非空即真”解释。
    let nonBooleanRoot = prototypeTestTempProject(prototypeR75Declaration(false, allowText: "\"yes\""),
        dataFileName: "data/records.json", dataContent: prototypeR75Data(prototypeR75Keys(1)))
    var nonBooleanRejected = false
    try {
        let _ = PrototypeProjectLoader.load(nonBooleanRoot)
    } catch (error: Exception) {
        nonBooleanRejected = error.message.contains("allow_create_requires_boolean")
    }
    @Assert(nonBooleanRejected, true)
    remove(nonListRoot, recursive: true)
    remove(nonBooleanRoot, recursive: true)
}

@Test
func prototypeR75DeclarationRejectsDuplicateSeedKeysWhenCreateDeclared(): Unit {
    // 新增要按稳定 key 校验唯一性，种子自身重复时不能加载。
    let root = prototypeTestTempProject(prototypeR75Declaration(true),
        dataFileName: "data/records.json",
        dataContent: "{\"records\":[{\"id\":\"dup\",\"title\":\"一\"},{\"id\":\"dup\",\"title\":\"二\"}]}")
    var rejected = false
    try {
        let _ = PrototypeProjectLoader.load(root)
    } catch (error: Exception) {
        rejected = error.message.contains("duplicate_summary_record_key")
    }
    @Assert(rejected, true)
    remove(root, recursive: true)
}

// ——— B 新增记录 ———

@Test
func prototypeR75CreateAssignsNextAutomaticKeyAndSelectsIt(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        @Assert(session.domain.selectedKey(), "record-1")
        let result = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(result.applied, true)
        @Assert(result.reason, "created:record-4")
        @Assert(session.domain.recordCount(), 4)
        @Assert(session.domain.objectCount(), 4)
        @Assert(session.domain.selectedKey(), "record-4")
        @Assert(session.domain.activeObject().ownerId, 5003)
        let created = session.domain.createdRecordKeys()
        @Assert(created.size, 1)
        @Assert(created[0], "record-4")
        // 新记录用声明默认值起步，不复制任何种子数据。
        @Assert(session.domain.activeObject().draftText("title"), "")
        @Assert(session.domain.activeObject().draftText("note"), "默认备注")
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateAutomaticKeySkipsExistingSeedKey(): Unit {
    let keys = ArrayList<String>(["record-1", "record-2", "record-4"])
    let (root, session) = prototypeR75Session(keys, true)
    try {
        let result = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(result.applied, true)
        @Assert(result.reason, "created:record-5")
        @Assert(session.domain.selectedKey(), "record-5")
        @Assert(session.domain.createdRecordKeys()[0], "record-5")
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateAdoptsExplicitKey(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        let result = session.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, "inspection-second"))
        @Assert(result.applied, true)
        @Assert(result.reason, "created:inspection-second")
        @Assert(session.domain.selectedKey(), "inspection-second")
        @Assert(session.domain.objectIndexForKey("inspection-second"), 3)
        @Assert(session.domain.activeObject().ownerId, 5003)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateDuplicateKeyIsRefusedWithoutSideEffects(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        @Assert(session.domain.objectAt(0).setText("note", "种子草稿一"), true)
        let draftsBefore = prototypeR75DraftTexts(session.domain, "note")
        let payloadBefore = prototypeSessionPayload(session)
        let result = session.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, "record-2"))
        @Assert(result.applied, false)
        @Assert(result.reason, "record_key_duplicate")
        @Assert(session.domain.recordCount(), 3)
        @Assert(session.domain.objectCount(), 3)
        @Assert(session.domain.selectedKey(), "record-1")
        @Assert(prototypeR75SameTexts(prototypeR75DraftTexts(session.domain, "note"), draftsBefore), true)
        @Assert(prototypeSessionPayload(session), payloadBefore)
        @Assert(session.domain.createdRecordKeys().isEmpty(), true)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateEmptyOrBlankKeyIsInvalid(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        let empty = session.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, ""))
        @Assert(empty.applied, false)
        @Assert(empty.reason, "invalid_record_key")
        let blank = session.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, "   "))
        @Assert(blank.applied, false)
        @Assert(blank.reason, "invalid_record_key")
        // 首尾带空白的内容键同样不能当自动键：键要在输入框里肉眼可见，不做自动去空白。
        let padded = session.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, "  padded  "))
        @Assert(padded.applied, false)
        @Assert(padded.reason, "invalid_record_key")
        @Assert(session.domain.recordCount(), 3)
        @Assert(session.domain.objectCount(), 3)
        @Assert(session.domain.selectedKey(), "record-1")
        @Assert(session.domain.createdRecordKeys().isEmpty(), true)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateRejectsUnexpectedTarget(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        let wrong = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, 3000))
        @Assert(wrong.applied, false)
        @Assert(wrong.reason, "unexpected_target")
        let empty = session.domain.executeFromExternal(CjguiSharedOperationActionInvocation(
            PROTOTYPE_CREATE_RECORD, -1, ArrayList<Int64>(), ArrayList<CjguiSharedOperationActionArgument>()))
        @Assert(empty.applied, false)
        @Assert(empty.reason, "unexpected_target")
        @Assert(session.domain.recordCount(), 3)
        @Assert(session.domain.selectedKey(), "record-1")
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateWithoutDeclarationIsUnavailable(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), false)
    try {
        let result = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(result.applied, false)
        @Assert(result.reason, "record_creation_unavailable")
        @Assert(session.domain.recordCount(), 3)
        @Assert(session.domain.createdRecordKeys().isEmpty(), true)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreatePromotesEmptyFallbackAndCarriesFields(): Unit {
    let (root, session) = prototypeR75Session(ArrayList<String>(), true)
    try {
        @Assert(session.domain.objectCount(), 1)
        @Assert(session.domain.recordCount(), 0)
        @Assert(session.domain.activeObject().key, "active")
        @Assert(session.domain.activeObject().ownerId, 2000)
        @Assert(session.domain.activeObject().setText("note", "占位已应用"), true)
        let (applied, _) = session.domain.activeObject().applyDraft()
        @Assert(applied, true)
        @Assert(session.domain.activeObject().setText("title", "占位草稿"), true)
        let result = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(result.applied, true)
        @Assert(result.reason, "created:record-1")
        // 占位对象被替换而不是并存：对象数保持 1，新 owner 重新起算。
        @Assert(session.domain.objectCount(), 1)
        @Assert(session.domain.recordCount(), 1)
        @Assert(session.domain.activeObject().key, "record-1")
        @Assert(session.domain.activeObject().ownerId, 5000)
        @Assert(session.domain.activeObject().draftText("title"), "占位草稿")
        @Assert(session.domain.activeObject().appliedText("note"), "占位已应用")
        let payload = prototypeSessionPayload(session)
        @Assert(payload.contains("\"key\":\"active\""), false)
        @Assert(payload.contains("\"createdKeys\":[\"record-1\"]"), true)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75CreateClearsFilterAndKeepsOtherDrafts(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        @Assert(session.domain.objectAt(1).setText("note", "其他记录草稿"), true)
        @Assert(session.domain.setQuery("记录二"), true)
        @Assert(session.domain.queryText(), "记录二")
        let result = session.domain.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(result.applied, true)
        @Assert(session.domain.queryText(), "")
        @Assert(session.domain.objectAt(1).draftText("note"), "其他记录草稿")
        @Assert(session.domain.recordCount(), 4)
        @Assert(session.domain.visibleIndices().size, 4)
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

// ——— C 会话保存与恢复 ———

@Test
func prototypeR75SessionRoundTripsCreatedRecords(): Unit {
    let keys = prototypeR75Keys(64)
    let root = prototypeR75Root(keys, true)
    let project = PrototypeProjectLoader.load(root)
    let original = PrototypeSession(project, false)
    let restored = PrototypeSession(project, true)
    try {
        let first = original.domain.executeFromExternal(
            prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(first.applied, true)
        @Assert(first.reason, "created:record-65")
        @Assert(original.domain.activeObject().ownerId, 5064)
        @Assert(original.domain.activeObject().setText("title", "第一条已应用"), true)
        let (firstApplied, _) = original.domain.activeObject().applyDraft()
        @Assert(firstApplied, true)
        @Assert(original.domain.activeObject().setText("title", "第一条草稿"), true)
        let second = original.domain.executeFromExternal(
            prototypeR75CreateWithKey(-1, PROTOTYPE_PROJECT_RESOURCE_ID, "inspection-second"))
        @Assert(second.applied, true)
        @Assert(original.domain.activeObject().ownerId, 5065)
        @Assert(original.domain.activeObject().setText("title", "第二条已应用"), true)
        let (secondApplied, _) = original.domain.activeObject().applyDraft()
        @Assert(secondApplied, true)
        @Assert(original.domain.activeObject().setText("note", "第二条备注草稿"), true)

        let payload = prototypeSessionPayload(original)
        @Assert(payload.contains("\"createdKeys\":[\"record-65\",\"inspection-second\"]"), true)
        @Assert(prototypeRestoreSessionPayload(restored.domain, payload, restored), true)
        @Assert(restored.domain.objectCount(), 66)
        @Assert(restored.domain.recordCount(), 66)
        @Assert(restored.domain.objectForKey("record-65").getOrThrow().ownerId, 5064)
        @Assert(restored.domain.objectForKey("inspection-second").getOrThrow().ownerId, 5065)
        @Assert(restored.domain.selectedKey(), "inspection-second")
        @Assert(restored.domain.objectForKey("record-65").getOrThrow().draftText("title"), "第一条草稿")
        @Assert(restored.domain.objectForKey("record-65").getOrThrow().appliedText("title"), "第一条已应用")
        @Assert(restored.domain.objectForKey("inspection-second").getOrThrow().draftText("note"),
            "第二条备注草稿")
        @Assert(restored.domain.objectForKey("inspection-second").getOrThrow().appliedText("title"), "第二条已应用")
        @Assert(restored.domain.objectForKey("record-1").getOrThrow().draftText("title"), "标题-record-1")
        let created = restored.domain.createdRecordKeys()
        @Assert(created.size, 2)
        @Assert(created[0], "record-65")
        @Assert(created[1], "inspection-second")
        // 恢复后再序列化必须逐字一致：没有隐式 Apply、没有版本漂移。
        @Assert(prototypeSessionPayload(restored), payload)
    } finally {
        restored.close()
        original.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75SessionRefusesCorruptCreatedRecordsWithoutPartialWrite(): Unit {
    let (noCreateRoot, noCreateSession) = prototypeR75Session(prototypeR75Keys(2), false)
    let createdRoot = prototypeR75Root(prototypeR75Keys(2), true)
    let createdProject = PrototypeProjectLoader.load(createdRoot)
    let created = PrototypeSession(createdProject, false)
    let current = PrototypeSession(createdProject, false)
    try {
        @Assert(created.domain.executeFromExternal(
            prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID)).applied, true)
        @Assert(created.domain.selectedKey(), "record-3")
        let base = prototypeSessionPayload(created)
        @Assert(base.contains("\"createdKeys\":[\"record-3\"]"), true)

        @Assert(prototypeR75RestoreTargetDraft(current), true)
        let before = prototypeSessionPayload(current)

        // 未声明 allowCreate 的项目收到 createdKeys：拒绝。
        let noCreateBefore = prototypeSessionPayload(noCreateSession)
        @Assert(prototypeRestoreSessionPayload(noCreateSession.domain, base, noCreateSession), false)
        @Assert(prototypeSessionPayload(noCreateSession), noCreateBefore)

        // 每种情况只改 payload 一处；恢复必须整体失败且目标会话逐字不变。
        let fromTexts = ArrayList<String>()
        let toTexts = ArrayList<String>()
        let expectedReasons = ArrayList<String>()
        fromTexts.add("\"createdKeys\":[\"record-3\"]")
        toTexts.add("\"createdKeys\":[\"record-3\",\"record-3\"]")
        expectedReasons.add("session_created_key_invalid:record-3")
        fromTexts.add("\"createdKeys\":[\"record-3\"]")
        toTexts.add("\"createdKeys\":[\"record-1\"]")
        expectedReasons.add("session_created_key_invalid:record-1")
        fromTexts.add("\"createdKeys\":[\"record-3\"]")
        toTexts.add("\"createdKeys\":[\"   \"]")
        expectedReasons.add("session_created_key_invalid:   ")
        fromTexts.add("\"key\":\"record-3\"")
        toTexts.add("\"key\":\"ghost\"")
        expectedReasons.add("session_object_key_mismatch:ghost")
        fromTexts.add("\"key\":\"record-3\"")
        toTexts.add("\"key\":\"record-2\"")
        expectedReasons.add("session_object_key_mismatch:record-2")
        fromTexts.add("\"selected\":\"record-3\"")
        toTexts.add("\"selected\":\"ghost\"")
        expectedReasons.add("session_selected_key_invalid")
        fromTexts.add("\"columns\":3")
        toTexts.add("\"columns\":5")
        expectedReasons.add("session_columns_invalid")
        fromTexts.add("\"createdKeys\":[\"record-3\"]")
        toTexts.add("\"createdKeys\":[]")
        expectedReasons.add("session_object_set_mismatch")
        var index: Int64 = 0
        while (index < fromTexts.size) {
            let corrupt = base.replace(fromTexts[index], toTexts[index])
            @Assert(corrupt != base, true)
            // 原因逐字比对：左边是被测解析器给出的原因，右边是这一处改坏应得的
            // 具名拒绝。同一对象出现两次时只可能在去重处被拒（见 F2 反向验证）。
            @Assert(prototypeSessionRestoreReason(current.domain, corrupt), expectedReasons[index])
            @Assert(prototypeRestoreSessionPayload(current.domain, corrupt, current), false)
            @Assert(prototypeSessionPayload(current), before)
            index += 1
        }
    } finally {
        current.close()
        created.close()
        noCreateSession.close()
        remove(createdRoot, recursive: true)
        remove(noCreateRoot, recursive: true)
    }
}

private func prototypeR75RestoreTargetDraft(session: PrototypeSession): Bool {
    // 先给目标会话留一份可核对的非默认状态，确保“失败不部分写入”有区分力。
    return session.domain.activeObject().setText("title", "目标会话保留值")
}

@Test
func prototypeR75SessionLegacyPayloadWithoutCreatedKeysRestores(): Unit {
    let (root, original) = prototypeR75Session(prototypeR75Keys(3), false)
    let restored = PrototypeSession(PrototypeProjectLoader.load(root), false)
    try {
        @Assert(original.domain.objectAt(1).setText("title", "旧格式草稿"), true)
        @Assert(original.domain.selectKey("record-2"), true)
        let payload = prototypeSessionPayload(original)
        @Assert(payload.contains("createdKeys"), false)
        @Assert(prototypeRestoreSessionPayload(restored.domain, payload, restored), true)
        @Assert(restored.domain.selectedKey(), "record-2")
        @Assert(restored.domain.objectAt(1).draftText("title"), "旧格式草稿")
        @Assert(prototypeSessionPayload(restored), payload)
    } finally {
        restored.close()
        original.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75SessionEmptySeedFallbackIsReplacedByCreatedRecord(): Unit {
    let root = prototypeR75Root(ArrayList<String>(), true)
    let project = PrototypeProjectLoader.load(root)
    let original = PrototypeSession(project, false)
    let restored = PrototypeSession(project, false)
    try {
        // 新增之前：会话里的对象就是占位表单 active。
        let initial = prototypeSessionPayload(original)
        @Assert(initial.contains("\"key\":\"active\""), true)
        @Assert(initial.contains("createdKeys"), false)
        @Assert(original.domain.executeFromExternal(
            prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID)).applied, true)
        let payload = prototypeSessionPayload(original)
        @Assert(payload.contains("\"key\":\"active\""), false)
        @Assert(payload.contains("\"createdKeys\":[\"record-1\"]"), true)
        @Assert(prototypeRestoreSessionPayload(restored.domain, payload, restored), true)
        @Assert(restored.domain.objectCount(), 1)
        @Assert(restored.domain.recordCount(), 1)
        @Assert(restored.domain.activeObject().ownerId, 5000)
        @Assert(restored.domain.objectForKey("active").isNone(), true)
        let created = restored.domain.createdRecordKeys()
        @Assert(created.size, 1)
        @Assert(created[0], "record-1")
    } finally {
        restored.close()
        original.close()
        remove(root, recursive: true)
    }
}

@Test
func prototypeR75SessionRejectedRestoreKeepsSeedsCreatedAndSelection(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        @Assert(session.domain.executeFromExternal(
            prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID)).applied, true)
        @Assert(session.domain.objectAt(0).setText("note", "种子草稿"), true)
        @Assert(session.domain.activeObject().setText("note", "新增草稿"), true)
        @Assert(session.domain.selectKey("record-2"), true)
        let before = prototypeSessionPayload(session)
        let draftsBefore = prototypeR75DraftTexts(session.domain, "note")
        let corrupt = before.replace("\"key\":\"record-4\"", "\"key\":\"ghost\"")
        @Assert(corrupt != before, true)
        @Assert(prototypeRestoreSessionPayload(session.domain, corrupt, session), false)
        @Assert(prototypeSessionPayload(session), before)
        @Assert(session.domain.selectedKey(), "record-2")
        @Assert(session.domain.objectCount(), 4)
        @Assert(session.domain.recordCount(), 4)
        @Assert(session.domain.createdRecordKeys()[0], "record-4")
        @Assert(prototypeR75SameTexts(prototypeR75DraftTexts(session.domain, "note"), draftsBefore), true)
        @Assert(session.domain.objectAt(0).draftText("note"), "种子草稿")
        @Assert(session.domain.objectForKey("record-4").getOrThrow().draftText("note"), "新增草稿")
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}

// ——— D 桥 ———

@Test
func prototypeR75BridgeAllowsRecordCreationFollowsDeclaration(): Unit {
    let (allowRoot, allowSession) = prototypeR75Session(prototypeR75Keys(3), true)
    let (plainRoot, plainSession) = prototypeR75Session(prototypeR75Keys(3), false)
    try {
        let allowBridge = PrototypeHostBridge(session: allowSession)
        @Assert(allowBridge.allowsRecordCreation(), true)
        let plainBridge = PrototypeHostBridge(session: plainSession)
        @Assert(plainBridge.allowsRecordCreation(), false)
    } finally {
        allowSession.close()
        plainSession.close()
        remove(allowRoot, recursive: true)
        remove(plainRoot, recursive: true)
    }
}

@Test
func prototypeR75BridgePublishesCreateDescriptorOnlyWhenDeclared(): Unit {
    let (allowRoot, allowSession) = prototypeR75Session(prototypeR75Keys(3), true)
    let (plainRoot, plainSession) = prototypeR75Session(prototypeR75Keys(3), false)
    try {
        let allowBridge = PrototypeHostBridge(session: allowSession)
        @Assert(prototypeR75HasAction(allowBridge.actionDescriptors(), PROTOTYPE_CREATE_RECORD), true)
        let plainBridge = PrototypeHostBridge(session: plainSession)
        @Assert(prototypeR75HasAction(plainBridge.actionDescriptors(), PROTOTYPE_CREATE_RECORD), false)
    } finally {
        allowSession.close()
        plainSession.close()
        remove(allowRoot, recursive: true)
        remove(plainRoot, recursive: true)
    }
}

private func prototypeR75EditInvocation(bridge: PrototypeHostBridge, target: Int64, fieldId: String,
    text: String): CjguiSharedOperationActionInvocation {
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("field", CjguiSharedOperationValue.string(fieldId)))
    arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string(text)))
    return CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT", bridge.contextSnapshot().version,
        ArrayList<Int64>([target]), arguments)
}

private func prototypeR75FormInvocation(bridge: PrototypeHostBridge, action: String,
    target: Int64): CjguiSharedOperationActionInvocation {
    return CjguiSharedOperationActionInvocation(action, bridge.contextSnapshot().version,
        ArrayList<Int64>([target]), ArrayList<CjguiSharedOperationActionArgument>())
}

@Test
func prototypeR75BridgeExternalCreateGrantsNewOwnerFormActions(): Unit {
    let (root, session) = prototypeR75Session(prototypeR75Keys(3), true)
    try {
        let bridge = PrototypeHostBridge(session: session)
        let authorization = prototypeLocalAuthorization(allowCreate: true)
        @Assert(authorization.permitsResource(PROTOTYPE_CREATE_RECORD, PROTOTYPE_PROJECT_RESOURCE_ID), true)
        // 新增前 5003 不在既有表单授权目标里：授权变化只能来自新增这一步。
        @Assert(authorization.permitsResource("EDIT_DRAFT_TEXT", 5003), false)
        bridge.attachRecordCreationAuthorization(authorization)
        let created = bridge.executeFromExternal(prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
        @Assert(created.applied, true)
        @Assert(created.reason, "created:record-4")
        let newOwner = session.domain.activeObject().ownerId
        @Assert(newOwner, 5003)
        @Assert(session.domain.selectedKey(), "record-4")
        @Assert(session.binding.currentOwner(), newOwner)
        @Assert(authorization.permitsResource("EDIT_DRAFT_TEXT", newOwner), true)
        @Assert(authorization.permitsResource("APPLY_DRAFT", newOwner), true)
        let edit = bridge.executeFromExternal(prototypeR75EditInvocation(bridge, newOwner, "title", "公开新增后的草稿"))
        @Assert(edit.applied, true)
        @Assert(edit.reason, "none")
        @Assert(session.binding.draftText("title"), "公开新增后的草稿")
        @Assert(bridge.executeFromExternal(prototypeR75FormInvocation(bridge, "APPLY_DRAFT", newOwner)).applied, true)
        @Assert(session.binding.appliedText("title"), "公开新增后的草稿")
        // 旧种子 owner 的表单草稿不受影响。
        @Assert(session.domain.objectAt(0).draftText("title"), "标题-record-1")

        // 操作前从未授权过的新会话中，外部新增按同一具名原因拒绝。
        let (plainRoot, plainSession) = prototypeR75Session(prototypeR75Keys(3), false)
        try {
            let plainBridge = PrototypeHostBridge(session: plainSession)
            let refused = plainBridge.executeFromExternal(
                prototypeR75CreateInvocation(-1, PROTOTYPE_PROJECT_RESOURCE_ID))
            @Assert(refused.applied, false)
            @Assert(refused.reason, "record_creation_unavailable")
            @Assert(plainSession.domain.recordCount(), 3)
        } finally {
            plainSession.close()
            remove(plainRoot, recursive: true)
        }
    } finally {
        session.close()
        remove(root, recursive: true)
    }
}
