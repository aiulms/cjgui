package cjgui_prototype_host

import std.collection.*
import std.convert.*

let PROTOTYPE_WORKSPACE_SESSION_SCHEMA: String = "cjgui.prototype-workspace.session.v1"
let PROTOTYPE_WORKSPACE_SESSION_PAYLOAD_VERSION: Int64 = 1

class PrototypeWorkspaceRecordState {
    let key: String
    let title: String
    let image: String
    let tags: ArrayList<String>
    let status: String
    let drafts: HashMap<String, String>
    let applied: HashMap<String, String>
    let fieldVersions: HashMap<String, Int64>
    let draftVersion: Int64
    let appliedVersion: Int64

    init(key: String, title: String, image: String, tags: ArrayList<String>, status: String,
        drafts: HashMap<String, String>, applied: HashMap<String, String>,
        fieldVersions: HashMap<String, Int64>, draftVersion: Int64, appliedVersion: Int64) {
        this.key = key
        this.title = title
        this.image = image
        this.tags = tags
        this.status = status
        this.drafts = drafts
        this.applied = applied
        this.fieldVersions = fieldVersions
        this.draftVersion = draftVersion
        this.appliedVersion = appliedVersion
    }

    func snapshot(): PrototypeObjectSnapshot {
        return PrototypeObjectSnapshot(key, drafts, applied, fieldVersions, draftVersion, appliedVersion)
    }
}

class PrototypeWorkspaceEntityState {
    let id: String
    let records: ArrayList<PrototypeWorkspaceRecordState>
    let selectedKey: String
    let query: String
    let columns: Int64

    init(id: String, records: ArrayList<PrototypeWorkspaceRecordState>, selectedKey: String,
        query: String, columns: Int64) {
        this.id = id
        this.records = records
        this.selectedKey = selectedKey
        this.query = query
        this.columns = columns
    }
}

class PrototypeWorkspaceSessionState {
    let workspaceId: String
    let dark: Bool
    let entities: ArrayList<PrototypeWorkspaceEntityState>

    init(workspaceId: String, dark: Bool, entities: ArrayList<PrototypeWorkspaceEntityState>) {
        this.workspaceId = workspaceId
        this.dark = dark
        this.entities = entities
    }
}

func prototypeWorkspaceSessionValidate(text: String): Bool {
    if (text.size > 16 * 1024 * 1024) {
        return false
    }
    let parsed = try { PrototypeJsonParser.parse(text) } catch (_: Exception) { return false }
    return prototypeFieldText(parsed, "schema") == PROTOTYPE_WORKSPACE_SESSION_SCHEMA &&
        prototypeFieldIntOr(parsed, "payload_version", -1) == PROTOTYPE_WORKSPACE_SESSION_PAYLOAD_VERSION &&
        parsed.field("entities").isSome()
}

func prototypeWorkspaceSessionPayload(session: PrototypeWorkspaceSession): String {
    let builder = StringBuilder()
    builder.append("{\"schema\":\"${PROTOTYPE_WORKSPACE_SESSION_SCHEMA}\",")
    builder.append("\"payload_version\":${PROTOTYPE_WORKSPACE_SESSION_PAYLOAD_VERSION},")
    builder.append("\"workspace\":\"${prototypeJsonEscape(session.workspace.id)}\",")
    builder.append("\"dark\":${if (session.dark) { "true" } else { "false" }},")
    builder.append("\"entities\":[")
    var firstEntity = true
    for (entity in session.workspace.entities) {
        let domain = match (session.domain.domain(entity.id)) {
            case Some(value) => value
            case None => continue
        }
        if (!firstEntity) {
            builder.append(",")
        }
        firstEntity = false
        builder.append("{\"id\":\"${prototypeJsonEscape(entity.id)}\",")
        builder.append("\"selected\":\"${prototypeJsonEscape(domain.selectedKey())}\",")
        builder.append("\"query\":\"${prototypeJsonEscape(domain.queryText())}\",")
        builder.append("\"columns\":${domain.columnCount()},")
        builder.append("\"records\":[")
        var index: Int64 = 0
        while (index < domain.recordCount()) {
            if (index > 0) {
                builder.append(",")
            }
            let record = domain.recordAt(index).getOrThrow()
            let object = domain.objectAt(index)
            builder.append("{\"key\":\"${prototypeJsonEscape(record.key)}\",")
            builder.append("\"title\":\"${prototypeJsonEscape(record.title)}\",")
            builder.append("\"image\":\"${prototypeJsonEscape(record.image)}\",")
            builder.append("\"status\":\"${prototypeJsonEscape(record.status)}\",")
            builder.append("\"tags\":[")
            var firstTag = true
            for (tag in record.tags) {
                if (!firstTag) {
                    builder.append(",")
                }
                firstTag = false
                builder.append("\"${prototypeJsonEscape(tag)}\"")
            }
            builder.append("],\"drafts\":{")
            var firstField = true
            for (fieldId in object.fieldIds()) {
                if (!firstField) {
                    builder.append(",")
                }
                firstField = false
                builder.append("\"${prototypeJsonEscape(fieldId)}\":\"${prototypeJsonEscape(object.draftText(fieldId))}\"")
            }
            builder.append("},\"applied\":{")
            firstField = true
            for (fieldId in object.fieldIds()) {
                if (!firstField) {
                    builder.append(",")
                }
                firstField = false
                builder.append("\"${prototypeJsonEscape(fieldId)}\":\"${prototypeJsonEscape(object.appliedText(fieldId))}\"")
            }
            builder.append("},\"fieldVersions\":{")
            firstField = true
            for (fieldId in object.fieldIds()) {
                if (!firstField) {
                    builder.append(",")
                }
                firstField = false
                builder.append("\"${prototypeJsonEscape(fieldId)}\":${object.fieldVersion(fieldId)}")
            }
            builder.append("},\"draftVersion\":${object.draftVersionValue()},")
            builder.append("\"appliedVersion\":${object.appliedVersionValue()}}")
            index += 1
        }
        builder.append("]}")
    }
    builder.append("]}")
    return builder.toString()
}

class PrototypeWorkspaceSessionParse {
    let ok: Bool
    let reason: String
    let state: ?PrototypeWorkspaceSessionState

    init(ok: Bool, reason: String, state!: ?PrototypeWorkspaceSessionState = None) {
        this.ok = ok
        this.reason = reason
        this.state = state
    }
}

func prototypeParseWorkspaceSession(workspace: PrototypeWorkspace, text: String): PrototypeWorkspaceSessionParse {
    let parsed = try { PrototypeJsonParser.parse(text) } catch (_: Exception) {
        return PrototypeWorkspaceSessionParse(false, "session_parse_failed")
    }
    if (prototypeFieldText(parsed, "schema") != PROTOTYPE_WORKSPACE_SESSION_SCHEMA) {
        return PrototypeWorkspaceSessionParse(false, "session_schema")
    }
    if (prototypeFieldIntOr(parsed, "payload_version", -1) != PROTOTYPE_WORKSPACE_SESSION_PAYLOAD_VERSION) {
        return PrototypeWorkspaceSessionParse(false, "session_payload_version")
    }
    if (prototypeFieldText(parsed, "workspace") != workspace.id) {
        return PrototypeWorkspaceSessionParse(false, "session_workspace_mismatch")
    }
    let entityArray = match (parsed.field("entities")) {
        case Some(value) => value
        case None => return PrototypeWorkspaceSessionParse(false, "session_entities_missing")
    }
    let byId = HashMap<String, PrototypeWorkspaceEntityState>()
    for (entityJson in entityArray.items) {
        let entityId = prototypeFieldText(entityJson, "id")
        if (byId.contains(entityId)) {
            return PrototypeWorkspaceSessionParse(false, "session_duplicate_entity:${entityId}")
        }
        let entity = match (workspace.entity(entityId)) {
            case Some(value) => value
            case None => return PrototypeWorkspaceSessionParse(false, "session_unknown_entity:${entityId}")
        }
        let recordsJson = match (entityJson.field("records")) {
            case Some(value) => value
            case None => return PrototypeWorkspaceSessionParse(false, "session_records_missing:${entityId}")
        }
        let records = ArrayList<PrototypeWorkspaceRecordState>()
        let keys = HashSet<String>()
        for (recordJson in recordsJson.items) {
            let key = prototypeFieldText(recordJson, "key")
            if (key.size == 0 || !keys.add(key)) {
                return PrototypeWorkspaceSessionParse(false, "session_record_key:${entityId}")
            }
            let drafts = match (workspaceStringMap(recordJson.field("drafts"))) {
                case Some(value) => value
                case None => return PrototypeWorkspaceSessionParse(false, "session_record_drafts:${key}")
            }
            let applied = match (workspaceStringMap(recordJson.field("applied"))) {
                case Some(value) => value
                case None => return PrototypeWorkspaceSessionParse(false, "session_record_applied:${key}")
            }
            let versions = match (workspaceLongMap(recordJson.field("fieldVersions"))) {
                case Some(value) => value
                case None => return PrototypeWorkspaceSessionParse(false, "session_record_versions:${key}")
            }
            if (drafts.size != entity.fields.size || applied.size != entity.fields.size ||
                versions.size != entity.fields.size) {
                return PrototypeWorkspaceSessionParse(false, "session_record_field_count:${key}")
            }
            for (field in entity.fields) {
                if (!drafts.contains(field.id) || !applied.contains(field.id) || !versions.contains(field.id)) {
                    return PrototypeWorkspaceSessionParse(false, "session_record_field:${key}:${field.id}")
                }
            }
            let tags = match (recordJson.field("tags")) {
                case Some(value) => value.stringArray()
                case None => ArrayList<String>()
            }
            records.add(PrototypeWorkspaceRecordState(key, prototypeFieldText(recordJson, "title"),
                prototypeFieldText(recordJson, "image"), tags, prototypeFieldText(recordJson, "status"),
                drafts, applied, versions, prototypeFieldIntOr(recordJson, "draftVersion", 0),
                prototypeFieldIntOr(recordJson, "appliedVersion", 0)))
        }
        byId.add(entityId, PrototypeWorkspaceEntityState(entityId, records,
            prototypeFieldText(entityJson, "selected"), prototypeFieldText(entityJson, "query"),
            prototypeFieldIntOr(entityJson, "columns", 3)))
    }
    let states = ArrayList<PrototypeWorkspaceEntityState>()
    for (entity in workspace.entities) {
        if (!byId.contains(entity.id)) {
            return PrototypeWorkspaceSessionParse(false, "session_missing_entity:${entity.id}")
        }
        states.add(byId.get(entity.id).getOrThrow())
    }
    return PrototypeWorkspaceSessionParse(true, "none",
        state: PrototypeWorkspaceSessionState(workspace.id, prototypeFieldBoolOr(parsed, "dark", false), states))
}

private func workspaceStringMap(source: ?PrototypeJson): ?HashMap<String, String> {
    let json = match (source) {
        case Some(value) => value
        case None => return None
    }
    let result = HashMap<String, String>()
    for (entry in json.entries) {
        let text = match (entry[1].asString()) {
            case Some(value) => value
            case None => return None
        }
        result.add(entry[0], text)
    }
    return Some(result)
}

private func workspaceLongMap(source: ?PrototypeJson): ?HashMap<String, Int64> {
    let json = match (source) {
        case Some(value) => value
        case None => return None
    }
    let result = HashMap<String, Int64>()
    for (entry in json.entries) {
        let number = match (entry[1].asInteger()) {
            case Some(value) => value
            case None => return None
        }
        if (number < 0) {
            return None
        }
        result.add(entry[0], number)
    }
    return Some(result)
}


/// 两阶段整体恢复：所有实体先预检，全部通过后才逐个采用；任一失败时
/// 不改变任何实体的记录/草稿/选择/版本。返回具名失败原因。
func prototypeRestoreWorkspaceSessionState(session: PrototypeWorkspaceSession,
    state: PrototypeWorkspaceSessionState): (Bool, String) {
    for (entityState in state.entities) {
        let domain = match (session.domain.domain(entityState.id)) {
            case Some(value) => value
            case None => return (false, "session_unknown_entity:${entityState.id}")
        }
        if (!domain.canRestoreWorkspaceState(entityState)) {
            return (false, "session_entity_refused:${entityState.id}")
        }
    }
    for (entityState in state.entities) {
        let domain = session.domain.domain(entityState.id).getOrThrow()
        if (!domain.restoreWorkspaceState(entityState)) {
            // 预检已全部通过；这里失败说明内部不变量被破坏，不能宣称整体成功。
            return (false, "session_entity_restore_failed:${entityState.id}")
        }
    }
    for (runtime in session.regions) {
        runtime.binding.rebind()
    }
    session.setDark(state.dark)
    return (true, "restored")
}
