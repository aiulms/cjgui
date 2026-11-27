package cjgui_prototype_host

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.convert.*
import std.fs.*
import std.unittest.*
import std.unittest.testmacro.*

// R1 的针对性反例：两个项目使用相同字段、相同数值版本（都还是 0），
// 切换后把切换前取得的请求投给桥。
// - RED 条件：新 region 本身会接受同版本 + 兼容字段的旧候选（版本/字段检查无法隔离）；
// - GREEN：桥按“会话版本带”拒绝旧请求——客户端读不读新会话都不能让它通过；
// - 基于新会话读取创建的合法请求落在新版本带内，正常完成。
// 旧实现（observedGeneration 门）在“读一次新会话后同一旧候选被接受”，已被否定。

private func prototypeBridgeTestProject(suffix: String, title: String): (String, PrototypeSession) {
    let declaration = "{\"schema\":\"cjgui.prototype-project.v1\",\"id\":\"bridge-project-" + suffix +
        "\",\"title\":\"" + title + "\",\"fields\":[" +
        "{\"id\":\"alpha\",\"label\":\"甲\",\"kind\":\"text\",\"value\":\"a0\"}," +
        "{\"id\":\"beta\",\"label\":\"乙\",\"kind\":\"integer\",\"minimum\":1,\"maximum\":9,\"value\":2}]}"
    let root = prototypeTestTempProject(declaration)
    return (root, PrototypeSession(PrototypeProjectLoader.load(root), false))
}

private let prototypeBridgeCandidate: String = """
GENERATED_UI_STRUCTURE 1
NODE 0 bridge-root vertical
NODE 1 bridge-label label
PROPERTY 1 bridge-label text candidate
END
"""

@Test
func prototypeBridgeNewRegionAloneWouldAcceptOldStyleCandidate(): Unit {
    // RED 证据：不经桥时，同字段、同数值版本 0 足以让新 region 接受请求——
    // 版本与字段兼容检查本身无法区分两个会话。
    let (_, sessionA) = prototypeBridgeTestProject("a", "项目甲")
    let (_, sessionB) = prototypeBridgeTestProject("b", "项目乙")
    @Assert(sessionA.region.acceptedStructureVersion(), 0)
    @Assert(sessionB.region.acceptedStructureVersion(), 0)
    let direct = sessionB.region.submitStructure(prototypeBridgeCandidate, 0)
    @Assert(direct.candidateAccepted, true)
    // 提交被接收（场景接受前的候选版本已就位）；场景提交是另一回事。
    @Assert(sessionB.region.candidateStructureVersion() >= 1, true)
}

@Test
func prototypeBridgeRejectsCrossSessionCandidateEvenAfterReads(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("c", "项目丙")
    let (_, sessionB) = prototypeBridgeTestProject("d", "项目丁")
    let bridge = PrototypeHostBridge(session: sessionA)
    // 会话甲期间客户端读到的版本是原始值 0。
    @Assert(bridge.acceptedStructureVersion(), 0)
    bridge.adopt(sessionB)
    @Assert(bridge.currentSession().project.id, "bridge-project-d")
    // 切换后：同一或另一客户端读取新会话（版本带基址抬升）。
    let bandedVersion = bridge.acceptedStructureVersion()
    @Assert(bandedVersion > 0, true)
    let _ = bridge.capabilitiesPayload()
    let _ = bridge.acceptedStructurePayload()
    // 旧请求（会话甲带的版本 0）在读取新会话之后仍然被拒绝，且 B 的界面/owner 不变。
    let stale = bridge.submitStructure(prototypeBridgeCandidate, 0)
    @Assert(stale.accepted, false)
    @Assert(stale.reason, "stale_session_generation")
    @Assert(sessionB.region.acceptedStructureVersion(), 0)
    // 基于新会话读取创建的合法请求（版本 = 新带发布值）正常完成。
    let accepted = bridge.submitStructure(prototypeBridgeCandidate, bandedVersion)
    @Assert(accepted.candidateAccepted, true)
    @Assert(sessionB.region.candidateStructureVersion() >= 1, true)
}

@Test
func prototypeBridgeBandsAdvanceAcrossMultipleSwitches(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("e", "项目戊")
    let (_, sessionB) = prototypeBridgeTestProject("f", "项目己")
    let (_, sessionC) = prototypeBridgeTestProject("g", "项目庚")
    let bridge = PrototypeHostBridge(session: sessionA)
    let aVersion = bridge.acceptedStructureVersion()
    bridge.adopt(sessionB)
    let bVersion = bridge.acceptedStructureVersion()
    @Assert(bVersion > aVersion, true)
    // 在会话乙上完成一次真实结构提交，推进其发布版本（候选接收即发布候选版本）。
    @Assert(bridge.submitStructure(prototypeBridgeCandidate, bVersion).candidateAccepted, true)
    let bVersionAfter = bridge.candidateStructureVersion()
    bridge.adopt(sessionC)
    let cVersion = bridge.acceptedStructureVersion()
    // 新会话版本带严格高于此前发布过的所有版本（含会话乙推进后的值）。
    @Assert(cVersion > bVersionAfter, true)
    // 会话乙时代的请求（bVersion / bVersionAfter）对会话丙永久失效。
    @Assert(bridge.submitStructure(prototypeBridgeCandidate, bVersion).reason, "stale_session_generation")
    @Assert(bridge.submitStructure(prototypeBridgeCandidate, bVersionAfter).reason, "stale_session_generation")
    @Assert(sessionC.region.acceptedStructureVersion(), 0)
    // 基于会话丙读取的新请求正常完成。
    @Assert(bridge.submitStructure(prototypeBridgeCandidate, cVersion).accepted, true)
}

@Test
func prototypeBridgeRejectsCrossSessionBusinessCallByVersionBand(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("h", "项目辛")
    let (_, sessionB) = prototypeBridgeTestProject("i", "项目壬")
    let bridge = PrototypeHostBridge(session: sessionA)
    // 会话甲期间读到的业务上下文版本。
    let aContextVersion = bridge.contextSnapshot().version
    bridge.adopt(sessionB)
    // 旧业务写入（会话甲带的版本）永久拒绝。
    let stale = bridge.executeFromExternal(CjguiSharedOperationActionInvocation("RESTORE_DEFAULTS",
        aContextVersion, ArrayList<Int64>(), ArrayList<CjguiSharedOperationActionArgument>()))
    @Assert(stale.applied, false)
    @Assert(stale.reason, "stale_session_generation")
    // 基于新会话读取的合法调用正常到达当前 owner（业务结果可能是成功或
    // 字段级拒绝，但不再是 stale 门）。
    let bContextVersion = bridge.contextSnapshot().version
    @Assert(bContextVersion > aContextVersion, true)
    let routed = bridge.executeFromExternal(CjguiSharedOperationActionInvocation("RESTORE_DEFAULTS",
        bContextVersion, ArrayList<Int64>(), ArrayList<CjguiSharedOperationActionArgument>()))
    @Assert(routed.reason != "stale_session_generation", true)
    // 读取不能替旧请求补上新身份：再读一次后旧版本调用仍被拒绝。
    let _ = bridge.contextSnapshot()
    let stillStale = bridge.executeFromExternal(CjguiSharedOperationActionInvocation("RESTORE_DEFAULTS",
        aContextVersion, ArrayList<Int64>(), ArrayList<CjguiSharedOperationActionArgument>()))
    @Assert(stillStale.reason, "stale_session_generation")
}

// R1：界面历史写请求的身份由文档会话每会话唯一的 surface/epoch 承担。
// 会话甲读取的历史基线（surface/epoch/版本）在切换后投递，不得写进会话乙。
@Test
func prototypeBridgeRejectsCrossSessionHistoryRequestBySessionIdentity(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("j", "项目癸")
    let (_, sessionB) = prototypeBridgeTestProject("k", "项目子")
    let bridge = PrototypeHostBridge(session: sessionA)
    // 会话甲期间客户端读到历史基线（无论支持与否，读回的是甲的表面身份）。
    let payloadA = bridge.uiDocumentHistoryPayload()
    @Assert(payloadA.size >= 0, true)
    bridge.adopt(sessionB)
    // 读取新会话（不能替旧历史请求补身份）。
    let payloadB = bridge.uiDocumentHistoryPayload()
    let _ = payloadB
    // 旧会话的历史提交（携带甲时代的 surface=0/epoch=0 兜底值）在乙上必须被拒。
    let staleHistory = bridge.submitUiDocumentHistory("UI_DOC_UNDO", 0, "digest", 0, 0)
    @Assert(staleHistory.accepted, false)
    @Assert(sessionB.region.acceptedStructureVersion(), 0)
}

// ——— A/R1：结构版本带必须与正常公开编辑同时成立 ———

@Test
func prototypeBridgeSnapshotCarriesBandedStructureVersionAndKeepsEditing(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("s1", "项目一")
    let (_, sessionB) = prototypeBridgeTestProject("s2", "项目二")
    let bridge = PrototypeHostBridge(session: sessionA)
    // First session band starts at 0, so the published snapshot version is raw.
    let snapshotA = bridge.snapshotPayload()
    @Assert(snapshotA.contains("ACCEPTED_STRUCTURE_VERSION 0"), true)
    bridge.adopt(sessionB)
    // Second session band starts above every published version (1).
    let snapshotB = bridge.snapshotPayload()
    @Assert(snapshotB.contains("ACCEPTED_STRUCTURE_VERSION 1"), true)
    @Assert(bridge.acceptedStructureVersion(), 1)
    // A request created from A's snapshot (base 0) must not edit B, even
    // after the client has read B.
    let stale = bridge.submitStructure(prototypeBridgeCandidate, 0)
    @Assert(stale.accepted, false)
    @Assert(stale.reason, "stale_session_generation")
    // A request built from B's OWN snapshot base is the normal documented path.
    let accepted = bridge.submitStructure(prototypeBridgeCandidate, 1)
    @Assert(accepted.accepted, true)
    @Assert(accepted.versionBefore >= 1, true)
    @Assert(accepted.versionAfter >= accepted.versionBefore, true)
}

@Test
func prototypeBridgeRejectsIdentityFreeBusinessWriteAfterSwitch(): Unit {
    let (_, sessionA) = prototypeBridgeTestProject("b1", "项目甲")
    let (_, sessionB) = prototypeBridgeTestProject("b2", "项目乙")
    let bridge = PrototypeHostBridge(session: sessionA)
    let unversioned = CjguiSharedOperationActionInvocation("RESTORE_DEFAULTS", -1, ArrayList<Int64>(),
        ArrayList<CjguiSharedOperationActionArgument>())
    // Before any switch, the historical negative-version path is unchanged
    // (the domain's own answer applies; identity is not the reason).
    @Assert(bridge.executeFromExternal(unversioned).reason != "session_identity_required", true)
    bridge.adopt(sessionB)
    let _ = bridge.contextSnapshot()
    // After a switch an identity-free write cannot be attributed to the new
    // session and is refused by name instead of being forwarded to B's owner.
    let refused = bridge.executeFromExternal(unversioned)
    @Assert(refused.applied, false)
    @Assert(refused.reason, "session_identity_required")
    // A versioned write in B's own band works and is read back from B's owner.
    let filterArguments = ArrayList<CjguiSharedOperationActionArgument>()
    filterArguments.add(CjguiSharedOperationActionArgument("query",
        CjguiSharedOperationValue.string("versioned-query")))
    let version = bridge.contextSnapshot().version
    let versioned = CjguiSharedOperationActionInvocation("FILTER_RECORDS", version,
        ArrayList<Int64>(), filterArguments)
    let versionedResult = bridge.executeFromExternal(versioned)
    @Assert(versionedResult.reason, "none")
    @Assert(sessionB.domain.queryText(), "versioned-query")
}

// ——— §13.3(3)：公开选择/写入与画面消费同一个 owner ———

private func prototypeBridgeRecordSession(): PrototypeSession {
    let declaration = """
{ "schema": "cjgui.prototype-project.v1", "id": "select-project", "title": "选择链",
  "view": "list",
  "fields": [ { "id": "name", "label": "名称", "kind": "text", "sourceField": "title", "value": "" } ],
  "records": { "file": "data/records.json", "titleField": "title" } }
"""
    let data = """
{ "records": [ { "id": "r1", "title": "记录一" }, { "id": "r2", "title": "记录二" },
               { "id": "r3", "title": "记录三" } ] }
"""
    let root = prototypeTestTempProject(declaration, dataFileName: "data/records.json", dataContent: data)
    return PrototypeSession(PrototypeProjectLoader.load(root), false)
}

private func prototypeKeyedInvocation(action: String, version: Int64, argumentName: String,
    argumentValue: String): CjguiSharedOperationActionInvocation {
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument(argumentName,
        CjguiSharedOperationValue.string(argumentValue)))
    return CjguiSharedOperationActionInvocation(action, version, ArrayList<Int64>(), arguments)
}

private func prototypeEditInvocation(bridge: PrototypeHostBridge, target: Int64,
    text: String): CjguiSharedOperationActionInvocation {
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("field", CjguiSharedOperationValue.string("name")))
    arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string(text)))
    return CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT", bridge.contextSnapshot().version,
        ArrayList<Int64>([target]), arguments)
}

private func prototypeFormInvocation(bridge: PrototypeHostBridge, action: String,
    target: Int64): CjguiSharedOperationActionInvocation {
    return CjguiSharedOperationActionInvocation(action, bridge.contextSnapshot().version,
        ArrayList<Int64>([target]), ArrayList<CjguiSharedOperationActionArgument>())
}

private func prototypeCatalogField(snapshot: CjguiSharedOperationContextSnapshot,
    name: String): CjguiSharedOperationValue {
    for (resource in snapshot.resources) {
        if (resource.id != PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID) {
            continue
        }
        for (field in resource.fields) {
            if (field.name == name) {
                return field.value
            }
        }
    }
    return CjguiSharedOperationValue.integer(-1)
}

// 只走公开读取入口：长度与目录版本取自概览声明的目录资源字段，正文取自
// READ_RANGE。目录版本由共同投影跟踪器发布（r17 R2 起），只作 READ_RANGE
// 的 expectedVersion，不等于业务上下文版本；客户端 read_collection_index
// 同样以声明字段 version 为准。
private func prototypeReadCatalog(bridge: PrototypeHostBridge): String {
    let snapshot = bridge.contextSnapshot()
    let bytes = prototypeCatalogField(snapshot, "indexBytes").integerValue
    let catalogVersion = prototypeCatalogField(snapshot, "version").integerValue
    let read = bridge.readRangeFromExternal(PROTOTYPE_COLLECTION_INDEX_RESOURCE_ID, 0, bytes,
        catalogVersion)
    if (!read.isAvailable) {
        return ""
    }
    return read.content
}

private func prototypeCatalogRow(catalog: String, rowIndex: Int64): ArrayList<String> {
    let result = ArrayList<String>()
    for (line in catalog.split("\n")) {
        let parts = line.split("\t")
        if (parts.size == 4 && parts[0] == "ROW ${rowIndex}") {
            for (part in parts) {
                result.add(part)
            }
            return result
        }
    }
    return result
}

@Test
func prototypeBridgePublicSelectionBindsCatalogAssociationOwner(): Unit {
    let session = prototypeBridgeRecordSession()
    let bridge = PrototypeHostBridge(session: session)
    @Assert(session.binding.currentOwner(), 3000)
    // 当前对象留下未应用草稿：选择别的记录既不能隐式 Apply，也不能丢草稿。
    @Assert(bridge.executeFromExternal(prototypeEditInvocation(bridge, 3000, "未应用的旧草稿")).applied, true)

    let catalog = prototypeReadCatalog(bridge)
    @Assert(catalog.endsWith("END"), true)
    let row = prototypeCatalogRow(catalog, 2)
    @Assert(row.size, 4)
    @Assert(row[1], "r3")
    let association = try { Int64.parse(row[2]) } catch (_: Exception) { -1 }

    let selected = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", row[1]))
    @Assert(selected.applied, true)
    @Assert(selected.reason, "none")
    // RED（换绑前）：owner 仍停在 3000，公开目录给出的 association 写不进去。
    @Assert(session.binding.currentOwner(), association)
    @Assert(session.domain.selectedKey(), "r3")

    let edit = bridge.executeFromExternal(prototypeEditInvocation(bridge, association, "公开选择后的草稿"))
    @Assert(edit.applied, true)
    @Assert(edit.reason, "none")
    @Assert(session.binding.draftText("name"), "公开选择后的草稿")
    // 旧 target 不得写进新选中的对象。
    let staleTarget = bridge.executeFromExternal(prototypeEditInvocation(bridge, 3000, "越权写入"))
    @Assert(staleTarget.applied, false)
    @Assert(staleTarget.reason, "unknown_target")
    @Assert(session.domain.objectAt(0).draftText("name"), "未应用的旧草稿")
    @Assert(session.domain.objectAt(0).appliedText("name"), "记录一")

    @Assert(bridge.executeFromExternal(prototypeFormInvocation(bridge, "APPLY_DRAFT", association)).applied, true)
    @Assert(session.binding.appliedText("name"), "公开选择后的草稿")
    // Apply 之后继续编辑再 Cancel：草稿回到已应用值，已应用值不变。
    @Assert(bridge.executeFromExternal(prototypeEditInvocation(bridge, association, "待取消")).applied, true)
    @Assert(bridge.executeFromExternal(prototypeFormInvocation(bridge, "CANCEL_DRAFT", association)).applied, true)
    @Assert(session.binding.draftText("name"), "公开选择后的草稿")
    @Assert(session.binding.appliedText("name"), "公开选择后的草稿")
    // 前一个对象的未应用草稿仍在，且没有被这次 Apply 带走。
    @Assert(session.domain.objectAt(0).draftText("name"), "未应用的旧草稿")
    @Assert(session.domain.objectAt(0).appliedText("name"), "记录一")
}

@Test
func prototypeBridgeHumanSelectionAndUnknownKeyKeepOwnerConsistent(): Unit {
    let session = prototypeBridgeRecordSession()
    let bridge = PrototypeHostBridge(session: session)
    let refused = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", "r9"))
    @Assert(refused.applied, false)
    @Assert(refused.reason, "record_not_found")
    @Assert(session.binding.currentOwner(), 3000)

    let human = bridge.executeFromHuman(prototypeKeyedInvocation("SELECT_RECORD", -1, "key", "r2"))
    @Assert(human.applied, true)
    @Assert(session.binding.currentOwner(), 3001)
    let edit = bridge.executeFromExternal(prototypeEditInvocation(bridge, 3001, "人侧选择后的草稿"))
    @Assert(edit.applied, true)
    @Assert(session.binding.draftText("name"), "人侧选择后的草稿")
    @Assert(session.domain.objectAt(0).draftText("name"), "记录一")
}

// ——— §18 P1/P2：项目动作版本保护与选择语义 ———
// 责任入口：PrototypeProjectDomain.executeAction 在副作用前核对归一化业务版本；
// selectKey/状态行按稳定选择身份表达，不把已选说成不存在或未选择。
// RED 原件：guidance-review-20261115/public-collection-r17/public-action-freshness-red.json。

private func prototypeBridgeFreshnessSession(): PrototypeSession {
    let declaration = """
{ "schema": "cjgui.prototype-project.v1", "id": "freshness-project", "title": "动作新鲜度",
  "view": "list",
  "fields": [
    { "id": "title", "label": "标题", "kind": "text", "required": true, "maximumLength": 60,
      "sourceField": "title" },
    { "id": "quantity", "label": "数量", "kind": "integer", "minimum": 1, "maximum": 999,
      "sourceField": "quantity" },
    { "id": "enabled", "label": "启用", "kind": "boolean", "sourceField": "enabled" },
    { "id": "note", "label": "备注", "kind": "text", "maximumLength": 120, "sourceField": "note" } ],
  "records": { "file": "data/records.json", "titleField": "title", "filterField": "title" },
  "actions": [ { "name": "RESTORE_DEFAULTS", "label": "恢复该记录默认值" } ] }
"""
    let data = """
{ "records": [
  { "id": "r1", "title": "记录一", "quantity": 5, "enabled": true, "note": "备一" },
  { "id": "r2", "title": "记录二", "quantity": 6, "enabled": false, "note": "备二" } ] }
"""
    let root = prototypeTestTempProject(declaration, dataFileName: "data/records.json", dataContent: data)
    return PrototypeSession(PrototypeProjectLoader.load(root), false)
}

private func prototypeRestoreInvocation(version: Int64): CjguiSharedOperationActionInvocation {
    return CjguiSharedOperationActionInvocation("RESTORE_DEFAULTS", version, ArrayList<Int64>(),
        ArrayList<CjguiSharedOperationActionArgument>())
}

@Test
func prototypeBridgeStaleProjectActionsRefuseBeforeSideEffects(): Unit {
    let session = prototypeBridgeFreshnessSession()
    let bridge = PrototypeHostBridge(session: session)
    let observed = bridge.contextSnapshot().version
    // 当前版本合法选择 r2：选择生效并换绑 owner。
    let select = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD", observed, "key", "r2"))
    @Assert(select.applied, true)
    @Assert(session.binding.currentOwner(), 3001)
    let current = bridge.contextSnapshot().version
    @Assert(current > observed, true)
    // 陈旧版本 SELECT_RECORD 指向 r3：副作用前具名拒绝，选择/owner/版本保旧。
    let staleSelect = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD", observed, "key", "r3"))
    @Assert(staleSelect.applied, false)
    @Assert(staleSelect.isVersionConflict, true)
    @Assert(staleSelect.reason, "version_conflict")
    @Assert(staleSelect.versionAfter, staleSelect.versionBefore)
    @Assert(session.domain.selectedKey(), "r2")
    @Assert(bridge.contextSnapshot().version, current)
    // 未来版本同样拒绝。
    let future = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD", current + 50, "key", "r3"))
    @Assert(future.applied, false)
    @Assert(future.reason, "version_conflict")
    @Assert(session.domain.selectedKey(), "r2")
    // 陈旧 RESTORE_DEFAULTS：拒绝且当前记录 applied 值逐字段保旧。
    let titleBefore = session.binding.appliedText("title")
    let quantityBefore = session.binding.appliedText("quantity")
    let noteBefore = session.binding.appliedText("note")
    let staleRestore = bridge.executeFromExternal(prototypeRestoreInvocation(observed))
    @Assert(staleRestore.applied, false)
    @Assert(staleRestore.reason, "version_conflict")
    @Assert(session.binding.appliedText("title"), titleBefore)
    @Assert(session.binding.appliedText("quantity"), quantityBefore)
    @Assert(session.binding.appliedText("note"), noteBefore)
    @Assert(bridge.contextSnapshot().version, current)
    // 当前版本合法恢复默认继续工作（既有约定：立即应用默认值）。
    let restore = bridge.executeFromExternal(prototypeRestoreInvocation(bridge.contextSnapshot().version))
    @Assert(restore.applied, true)
    @Assert(session.binding.appliedText("title"), "")
    @Assert(session.binding.appliedText("note"), "")
}

@Test
func prototypeBridgeStaleFilterRefusesAndUnversionedHumanPathStillWorks(): Unit {
    let session = prototypeBridgeFreshnessSession()
    let bridge = PrototypeHostBridge(session: session)
    // 陈旧版本的 FILTER_RECORDS：拒绝且筛选词/版本保旧（RED 时无版本校验）。
    let staleFilter = bridge.executeFromExternal(prototypeKeyedInvocation("FILTER_RECORDS", 0, "query", "记录二"))
    @Assert(staleFilter.applied, false)
    @Assert(staleFilter.reason, "version_conflict")
    @Assert(session.domain.queryText(), "")
    // 当前版本合法筛选生效。
    let filter = bridge.executeFromExternal(prototypeKeyedInvocation("FILTER_RECORDS",
        bridge.contextSnapshot().version, "query", "记录二"))
    @Assert(filter.applied, true)
    @Assert(session.domain.queryText(), "记录二")
    // 无版本（-1）的人侧/界面路径不受版本门影响。
    let human = bridge.executeFromHuman(prototypeKeyedInvocation("SELECT_RECORD", -1, "key", "r2"))
    @Assert(human.applied, true)
    @Assert(session.binding.currentOwner(), 3001)
}

@Test
func prototypeBridgeReselectExistingKeyReportsNoChangeWithoutVersionBump(): Unit {
    let session = prototypeBridgeFreshnessSession()
    let bridge = PrototypeHostBridge(session: session)
    let first = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", "r2"))
    @Assert(first.applied, true)
    let afterFirst = bridge.contextSnapshot().version
    // 已选中重复选择：成功无变化，版本/owner 不变，不再误报 record_not_found。
    let again = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", "r2"))
    @Assert(again.applied, true)
    @Assert(again.reason, "already_selected")
    @Assert(again.versionBefore, afterFirst)
    @Assert(again.versionAfter, afterFirst)
    @Assert(session.binding.currentOwner(), 3001)
    // 不存在的 key 仍具名拒绝且状态保旧。
    let missing = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", "r9"))
    @Assert(missing.applied, false)
    @Assert(missing.reason, "record_not_found")
    @Assert(session.domain.selectedKey(), "r2")
    @Assert(bridge.contextSnapshot().version, afterFirst)
}

@Test
func prototypeBridgeStatusLineKeepsSelectionIdentityWhenTitleEmpty(): Unit {
    let session = prototypeBridgeFreshnessSession()
    let bridge = PrototypeHostBridge(session: session)
    let _ = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        bridge.contextSnapshot().version, "key", "r2"))
    @Assert(session.domain.statusLine().contains("已选 记录二"), true)
    // 沿既有合法恢复默认路径取得空标题：状态行按稳定 key 表达已选，不误报未选择。
    let restore = bridge.executeFromExternal(prototypeRestoreInvocation(bridge.contextSnapshot().version))
    @Assert(restore.applied, true)
    @Assert(session.binding.appliedText("title"), "")
    let status = session.domain.statusLine()
    @Assert(status.contains("已选 r2"), true)
    @Assert(status.contains("未选择记录"), false)
    // 选中项被筛掉的既有产品策略保持。
    let filter = bridge.executeFromExternal(prototypeKeyedInvocation("FILTER_RECORDS",
        bridge.contextSnapshot().version, "query", "记录一"))
    @Assert(filter.applied, true)
    @Assert(session.domain.statusLine().contains("选中记录被筛掉"), true)
}

// ——— §21：记录存在性以 recordsValue 真实命中为准 ——//
// 复核反例（guidance-review-20261115/public-actions-r18/empty-selection-counterexample.json）：
// 空记录集把 fallback 表单 owner 当成已选记录，公开 SELECT 不存在 key 返回
// already_selected。存在性不得用 objects.size 替代真实命中。

private func prototypeBridgeEmptyRecordsSession(): PrototypeSession {
    let declaration = """
{ "schema": "cjgui.prototype-project.v1", "id": "empty-records-project", "title": "空记录集",
  "view": "list",
  "fields": [
    { "id": "title", "label": "标题", "kind": "text", "required": true, "maximumLength": 60,
      "sourceField": "title" } ],
  "records": { "file": "data/records.json", "titleField": "title" } }
"""
    let root = prototypeTestTempProject(declaration,
        dataFileName: "data/records.json", dataContent: "{ \"records\": [] }")
    return PrototypeSession(PrototypeProjectLoader.load(root), false)
}

@Test
func prototypeBridgeEmptyRecordSetRefusesAbsentKeySelection(): Unit {
    let session = prototypeBridgeEmptyRecordsSession()
    let bridge = PrototypeHostBridge(session: session)
    let before = bridge.contextSnapshot().version
    let ownerBefore = session.binding.currentOwner()
    // 空记录集公开选择不存在 key：具名拒绝、版本/owner 保旧，不得 already_selected。
    let refused = bridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        before, "key", "review-absent-record"))
    @Assert(refused.applied, false)
    @Assert(refused.reason, "record_not_found")
    @Assert(refused.versionBefore, before)
    @Assert(refused.versionAfter, before)
    @Assert(bridge.contextSnapshot().version, before)
    @Assert(session.binding.currentOwner(), ownerBefore)
    // 纯表单项目（无 records 声明）同样：fallback owner 不是一条记录。
    let (_, formSession) = prototypeBridgeTestProject("empty", "纯表单")
    let formBridge = PrototypeHostBridge(session: formSession)
    let formBefore = formBridge.contextSnapshot().version
    let formRefused = formBridge.executeFromExternal(prototypeKeyedInvocation("SELECT_RECORD",
        formBefore, "key", "any-key"))
    @Assert(formRefused.applied, false)
    @Assert(formRefused.reason, "record_not_found")
    @Assert(formBridge.contextSnapshot().version, formBefore)
}
