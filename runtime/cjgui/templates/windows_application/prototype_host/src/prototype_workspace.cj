package __CJGUI_APP_NAME__

import cjgui.*
import std.collection.*
import std.fs.*


/// 一个工作区实体：稳定 ID + 自己的字段/记录/动作声明。业务 owner 仍由
/// 既有 `PrototypeProjectDomain` 按本实体声明构造，不引入第二套字段状态机。
class PrototypeWorkspaceEntity {
    let id: String
    let title: String
    let groups: ArrayList<PrototypeGroupDeclaration>
    let fields: ArrayList<PrototypeFieldDeclaration>
    let recordSet: PrototypeRecordSetDeclaration
    let actions: ArrayList<PrototypeActionDeclaration>

    init(id: String, title: String, groups: ArrayList<PrototypeGroupDeclaration>,
        fields: ArrayList<PrototypeFieldDeclaration>, recordSet: PrototypeRecordSetDeclaration,
        actions: ArrayList<PrototypeActionDeclaration>) {
        this.id = id
        this.title = title
        this.groups = groups
        this.fields = fields
        this.recordSet = recordSet
        this.actions = actions
    }

    func field(fieldId: String): ?PrototypeFieldDeclaration {
        for (field in fields) {
            if (field.id == fieldId) {
                return Some(field)
            }
        }
        return None
    }

    func hasRecord(key: String): Bool {
        for (record in recordSet.records) {
            if (record.key == key) {
                return true
            }
        }
        return false
    }

    /// 复用既有 `PrototypeProjectDomain` 的实体视图：同一实体声明对 owner 的投影
    /// 与旧项目单实体路径完全一致，不复制字段状态机。区域只决定 UI 文档路径。
    func asProject(workspace: PrototypeWorkspace): PrototypeProject {
        var uiPath = "${workspace.root}/ui/${id}.json"
        var sessionPath = "${workspace.root}/session-${id}.json"
        var view = "form"
        for (region in workspace.regions) {
            if (region.entityId == id) {
                uiPath = region.uiDocumentPath
                sessionPath = region.sessionPath
                view = region.viewKind
                break
            }
        }
        return PrototypeProject(workspace.root, "${workspace.id}-${id}", title, view, workspace.themeName,
            workspace.windowWidth, workspace.windowHeight, workspace.minimumWidth, groups, fields, recordSet,
            actions, uiPath, sessionPath, ArrayList<(String, String, String)>(), workspace.declarationSize)
    }
}

/// 一个命名区域：绑定一个实体、一份独立 UI 文档会话和一个布局位置。
/// 区域身份与 accepted 结构版本由各自的 `CjguiGeneratedUiWindowRegion` 持有；
/// 这里只保存声明与路径，不复制 UI 状态。
class PrototypeWorkspaceRegion {
    let id: String
    let title: String
    let entityId: String
    let viewKind: String
    let layout: String
    let uiDocumentPath: String
    let sessionPath: String
    /// 可选的记录绑定：非空时该区域固定投影本记录（同一键的编辑/预览区域
    /// 共享同一 owner），而不是跟随实体级选择。持久化只保存这个逻辑键。
    let recordKey: String
    /// 区域级业务写权限（预览等只读视图）。它只约束本区域，不改变共享 owner
    /// 在其他编辑区域中的可用性。
    let readOnly: Bool
    /// Declared composite instance keys in this region's accepted UI document.
    let instances: ArrayList<PrototypeWorkspaceInstance>

    init(id: String, title: String, entityId: String, viewKind: String, layout: String,
        uiDocumentPath: String, sessionPath: String, recordKey!: String = "",
        readOnly!: Bool = false, instances!: ArrayList<PrototypeWorkspaceInstance> =
            ArrayList<PrototypeWorkspaceInstance>()) {
        this.id = id
        this.title = title
        this.entityId = entityId
        this.viewKind = viewKind
        this.layout = layout
        this.uiDocumentPath = uiDocumentPath
        this.sessionPath = sessionPath
        this.recordKey = recordKey
        this.readOnly = readOnly
        this.instances = instances
    }
}

/// One DECLARED composite instance key bound to one stable record.
/// Persisted in the project document; the UI node with the same key names it.
class PrototypeWorkspaceInstance {
    let key: String
    let recordKey: String

    init(key: String, recordKey: String) {
        this.key = key
        this.recordKey = recordKey
    }
}

/// 稳定的跨实体引用声明：两端都是 `entity.field`，不用标题或数组下标关联。
class PrototypeWorkspaceRelation {
    let source: String
    let target: String
    let kind: String

    init(source: String, target: String, kind: String) {
        this.source = source
        this.target = target
        this.kind = kind
    }
}

/// 公开通用命令声明。命令参数、目标实体和结果由宿主命令入口统一解释；
/// 项目 JSON 只选择已存在的通用命令类型，不变成脚本语言。
class PrototypeWorkspaceCommand {
    let name: String
    let label: String
    let kind: String
    let entityId: String
    // update/archive 的可选声明式效果；create/copy 不使用。
    let field: String
    let value: String
    let activityEntity: String
    let activityField: String
    let activityMessage: String

    init(name: String, label: String, kind: String, entityId: String, field!: String = "",
        value!: String = "", activityEntity!: String = "", activityField!: String = "",
        activityMessage!: String = "") {
        this.name = name
        this.label = label
        this.kind = kind
        this.entityId = entityId
        this.field = field
        this.value = value
        this.activityEntity = activityEntity
        this.activityField = activityField
        this.activityMessage = activityMessage
    }
}

/// 一个稳定窗口声明：窗口 id/角色/标题与它承载的区域 id 集合。窗口不复制
/// 实体 owner；区域仍按已加载的 region 绑定，窗口只决定展示与局部状态归属。
class PrototypeWorkspaceWindow {
    let id: String
    let title: String
    let role: String
    let regionIds: ArrayList<String>

    init(id: String, title: String, role: String, regionIds: ArrayList<String>) {
        this.id = id
        this.title = title
        this.role = role
        this.regionIds = regionIds
    }
}

/// 多实体、多区域工作区声明。schema 为 `cjgui.prototype-workspace.v2`。
class PrototypeWorkspace {
    let root: String
    let id: String
    let title: String
    let themeName: String
    let windowWidth: Int64
    let windowHeight: Int64
    let minimumWidth: Int64
    let entities: ArrayList<PrototypeWorkspaceEntity>
    let regions: ArrayList<PrototypeWorkspaceRegion>
    let relations: ArrayList<PrototypeWorkspaceRelation>
    let commands: ArrayList<PrototypeWorkspaceCommand>
    let windows: ArrayList<PrototypeWorkspaceWindow>
    let sessionPath: String
    let declarationSize: Int64

    init(root: String, id: String, title: String, themeName: String, windowWidth: Int64,
        windowHeight: Int64, minimumWidth: Int64, entities: ArrayList<PrototypeWorkspaceEntity>,
        regions: ArrayList<PrototypeWorkspaceRegion>, relations: ArrayList<PrototypeWorkspaceRelation>,
        commands: ArrayList<PrototypeWorkspaceCommand>, sessionPath: String, declarationSize: Int64,
        windows!: ArrayList<PrototypeWorkspaceWindow> = ArrayList<PrototypeWorkspaceWindow>()) {
        this.root = root
        this.id = id
        this.title = title
        this.themeName = themeName
        this.windowWidth = windowWidth
        this.windowHeight = windowHeight
        this.minimumWidth = minimumWidth
        this.entities = entities
        this.regions = regions
        this.relations = relations
        this.commands = commands
        this.windows = windows
        this.sessionPath = sessionPath
        this.declarationSize = declarationSize
    }

    func entity(entityId: String): ?PrototypeWorkspaceEntity {
        for (entity in entities) {
            if (entity.id == entityId) {
                return Some(entity)
            }
        }
        return None
    }

    func region(regionId: String): ?PrototypeWorkspaceRegion {
        for (region in regions) {
            if (region.id == regionId) {
                return Some(region)
            }
        }
        return None
    }

    func window(windowId: String): ?PrototypeWorkspaceWindow {
        for (window in windows) {
            if (window.id == windowId) {
                return Some(window)
            }
        }
        return None
    }

    func command(commandName: String): ?PrototypeWorkspaceCommand {
        for (command in commands) {
            if (command.name == commandName) {
                return Some(command)
            }
        }
        return None
    }
}

/// 旧 v1 项目到默认实体/默认主区域的兼容映射。宿主仍可用旧项目打开；
/// 工作区侧看到的是 `default` 实体和 `main` 区域，不复制数据或另写 owner。
func prototypeWorkspaceFromLegacy(project: PrototypeProject): PrototypeWorkspace {
    let groups = ArrayList<PrototypeGroupDeclaration>(project.groups)
    let fields = ArrayList<PrototypeFieldDeclaration>(project.fields)
    let actions = ArrayList<PrototypeActionDeclaration>(project.actions)
    let entity = PrototypeWorkspaceEntity("default", project.title, groups, fields, project.recordSet, actions)
    let entities = ArrayList<PrototypeWorkspaceEntity>()
    entities.add(entity)
    let regions = ArrayList<PrototypeWorkspaceRegion>()
    regions.add(PrototypeWorkspaceRegion("main", "主区域", "default", project.viewKind, "main",
        project.uiDocumentPath, project.sessionPath))
    return PrototypeWorkspace(project.root, project.id, project.title, project.themeName,
        project.windowWidth, project.windowHeight, project.minimumWidth, entities, regions,
        ArrayList<PrototypeWorkspaceRelation>(), ArrayList<PrototypeWorkspaceCommand>(),
        project.sessionPath, project.declarationSize)
}

class PrototypeWorkspaceLoader {
    static func load(root: String): PrototypeWorkspace {
        // Windows runner passes the app-relative project fixture because the
        // 1.1.5 runtime cannot decode non-ASCII argv. The app cwd is the root
        // for this relative form; absolute paths remain accepted.
        if (root.size == 0) {
            throw Exception("prototype_workspace:absolute_path_required")
        }
        if (!exists(Path(root))) {
            throw Exception("prototype_workspace:missing_directory")
        }
        let text = prototypeReadFile("${root}/prototype.json", 2 * 1024 * 1024, "prototype_workspace")
        let json = PrototypeJsonParser.parse(text)
        if (json.kind != PrototypeJson.KIND_OBJECT) {
            throw Exception("prototype_workspace:not_an_object")
        }
        let schema = prototypeFieldText(json, "schema")
        if (schema != "cjgui.prototype-workspace.v2") {
            throw Exception("prototype_workspace:unsupported_schema")
        }
        let id = prototypeFieldText(json, "id")
        if (id.size == 0) {
            throw Exception("prototype_workspace:missing_id")
        }
        let title = prototypeFieldTextOr(json, "title", id)
        let themeName = prototypeFieldTextOr(json, "theme", "hig")
        let window = json.field("window")
        let windowWidth = window.map({ value => prototypeFieldIntOr(value, "width", 1280) }) ?? 1280
        let windowHeight = window.map({ value => prototypeFieldIntOr(value, "height", 820) }) ?? 820
        let minimumWidth = window.map({ value => prototypeFieldIntOr(value, "minimumWidth", 720) }) ?? 720
        let entities = parseEntities(root, json.field("entities"))
        let regions = parseRegions(root, json.field("regions"), entities)
        let relations = parseRelations(json.field("relations"), entities)
        let commands = parseCommands(json.field("commands"), entities)
        let sessionRelative = prototypeFieldTextOr(json, "session", "session.json")
        let windows = parseWindows(regions, text)
        return PrototypeWorkspace(root, id, title, themeName, windowWidth, windowHeight, minimumWidth,
            entities, regions, relations, commands, "${root}/${sessionRelative}", text.size,
            windows: windows)
    }

    private static func parseWindows(regions: ArrayList<PrototypeWorkspaceRegion>,
        source: String): ArrayList<PrototypeWorkspaceWindow> {
        let parsed = try { PrototypeJsonParser.parse(source) } catch (_: Exception) {
            throw Exception("prototype_workspace:window_parse")
        }
        let windows = ArrayList<PrototypeWorkspaceWindow>()
        let windowsField = parsed.field("windows")
        if (windowsField.isNone()) {
            let ids = ArrayList<String>()
            for (region in regions) {
                ids.add(region.id)
            }
            windows.add(PrototypeWorkspaceWindow("main", "工作区", "workspace", ids))
            return windows
        }
        let values = windowsField.getOrThrow()
        let seen = HashSet<String>()
        let assigned = HashSet<String>()
        for (item in values.items) {
            let wid = prototypeFieldText(item, "id")
            if (wid.size == 0 || !seen.add(wid)) {
                throw Exception("prototype_workspace:duplicate_window")
            }
            let role = prototypeFieldTextOr(item, "role", "workspace")
            let regionIds = ArrayList<String>()
            let regionValues = match (item.field("regions")) {
                case Some(value) => value
                case None => throw Exception("prototype_workspace:window_regions_missing")
            }
            for (regionValue in regionValues.items) {
                let rid = match (regionValue.asString()) {
                    case Some(value) => value
                    case None => throw Exception("prototype_workspace:window_region_invalid")
                }
                var found = false
                for (region in regions) {
                    if (region.id == rid) {
                        found = true
                    }
                }
                if (!found) {
                    throw Exception("prototype_workspace:window_unknown_region:${rid}")
                }
                if (!assigned.add(rid)) {
                    throw Exception("prototype_workspace:region_in_multiple_windows:${rid}")
                }
                regionIds.add(rid)
            }
            if (regionIds.size == 0) {
                throw Exception("prototype_workspace:window_regions_empty:${wid}")
            }
            windows.add(PrototypeWorkspaceWindow(wid,
                prototypeFieldTextOr(item, "title", wid), role, regionIds))
        }
        for (region in regions) {
            if (!assigned.contains(region.id)) {
                throw Exception("prototype_workspace:region_not_in_window:${region.id}")
            }
        }
        for (window in windows) {
            let windowLayouts = HashSet<String>()
            for (regionId in window.regionIds) {
                for (region in regions) {
                    if (region.id == regionId && !windowLayouts.add(region.layout)) {
                        throw Exception("prototype_workspace:duplicate_region_layout")
                    }
                }
            }
        }
        return windows
    }

    private static func parseEntities(root: String,
        source: ?PrototypeJson): ArrayList<PrototypeWorkspaceEntity> {
        let values = match (source) {
            case Some(found) => found
            case None => throw Exception("prototype_workspace:missing_entities")
        }
        if (values.kind != PrototypeJson.KIND_ARRAY || values.items.size == 0) {
            throw Exception("prototype_workspace:entities_not_array")
        }
        if (values.items.size > 8) {
            throw Exception("prototype_workspace:too_many_entities")
        }
        let entities = ArrayList<PrototypeWorkspaceEntity>()
        let seen = HashSet<String>()
        for (item in values.items) {
            let id = prototypeFieldText(item, "id")
            if (id.size == 0) {
                throw Exception("prototype_workspace:missing_entity_id")
            }
            if (!seen.add(id)) {
                throw Exception("prototype_workspace:duplicate_entity")
            }
            let groups = PrototypeProjectLoader.parseGroups(item.field("groups"))
            let fields = PrototypeProjectLoader.parseFields(item.field("fields"), groups)
            let recordSet = PrototypeProjectLoader.parseRecords(root, item.field("records"), fields)
            let actions = PrototypeProjectLoader.parseActions(item.field("actions"))
            entities.add(PrototypeWorkspaceEntity(id, prototypeFieldTextOr(item, "title", id), groups, fields,
                recordSet, actions))
        }
        return entities
    }

    private static func parseRegions(root: String, source: ?PrototypeJson,
        entities: ArrayList<PrototypeWorkspaceEntity>): ArrayList<PrototypeWorkspaceRegion> {
        let values = match (source) {
            case Some(found) => found
            case None => throw Exception("prototype_workspace:missing_regions")
        }
        if (values.kind != PrototypeJson.KIND_ARRAY || values.items.size == 0) {
            throw Exception("prototype_workspace:regions_not_array")
        }
        if (values.items.size > 8) {
            throw Exception("prototype_workspace:too_many_regions")
        }
        let regions = ArrayList<PrototypeWorkspaceRegion>()
        let seen = HashSet<String>()
        for (item in values.items) {
            let id = prototypeFieldText(item, "id")
            if (id.size == 0) {
                throw Exception("prototype_workspace:missing_region_id")
            }
            if (!seen.add(id)) {
                throw Exception("prototype_workspace:duplicate_region")
            }
            let entityId = prototypeFieldText(item, "entity")
            var known = false
            for (entity in entities) {
                if (entity.id == entityId) {
                    known = true
                }
            }
            if (!known) {
                throw Exception("prototype_workspace:unknown_region_entity")
            }
            let viewKind = prototypeFieldTextOr(item, "view", "form")
            if (viewKind != "form" && viewKind != "list" && viewKind != "cards") {
                throw Exception("prototype_workspace:unknown_region_view")
            }
            var layout = prototypeFieldTextOr(item, "layout", "center")
            if (layout == "main") {
                layout = "center"
            }
            if (layout != "left" && layout != "center" && layout != "right" && layout != "bottom") {
                throw Exception("prototype_workspace:unsupported_region_layout")
            }
            let recordKey = prototypeFieldText(item, "record")
            if (recordKey.size > 0) {
                var recordKnown = false
                for (entity in entities) {
                    if (entity.id == entityId && entity.hasRecord(recordKey)) {
                        recordKnown = true
                    }
                }
                if (!recordKnown) {
                    throw Exception("prototype_workspace:unknown_region_record:${recordKey}")
                }
            }
            let uiRelative = prototypeFieldTextOr(item, "ui", "ui/${id}.json")
            let sessionRelative = prototypeFieldTextOr(item, "session", "session-${id}.json")
            let readOnly = item.field("readonly").map({ value => value.asBoolOr(false) }) ?? false
            let instances = ArrayList<PrototypeWorkspaceInstance>()
            let instanceKeys = HashSet<String>()
            if (let Some(instanceValues) <- item.field("instances")) {
                if (instanceValues.kind != PrototypeJson.KIND_ARRAY) {
                    throw Exception("prototype_workspace:region_instances_not_array")
                }
                for (instanceValue in instanceValues.items) {
                    let instanceKey = prototypeFieldText(instanceValue, "key")
                    let instanceRecord = prototypeFieldText(instanceValue, "record")
                    if (instanceKey.size == 0 || instanceRecord.size == 0 ||
                        !instanceKeys.add(instanceKey)) {
                        throw Exception("prototype_workspace:region_instance_invalid")
                    }
                    var instanceRecordKnown = false
                    for (entity in entities) {
                        if (entity.id == entityId && entity.hasRecord(instanceRecord)) {
                            instanceRecordKnown = true
                        }
                    }
                    if (!instanceRecordKnown) {
                        throw Exception("prototype_workspace:region_instance_record:${instanceRecord}")
                    }
                    instances.add(PrototypeWorkspaceInstance(instanceKey, instanceRecord))
                }
            }
            regions.add(PrototypeWorkspaceRegion(id, prototypeFieldTextOr(item, "title", id), entityId,
                viewKind, layout, "${root}/${uiRelative}", "${root}/${sessionRelative}",
                recordKey: recordKey, readOnly: readOnly, instances: instances))
        }
        let actionNames = HashSet<String>()
        for (region in regions) {
            if (!actionNames.add(prototypeWorkspaceRegionActionName(region.id))) {
                throw Exception("prototype_workspace:region_action_collision")
            }
        }
        return regions
    }

    private static func parseRelations(source: ?PrototypeJson,
        entities: ArrayList<PrototypeWorkspaceEntity>): ArrayList<PrototypeWorkspaceRelation> {
        let relations = ArrayList<PrototypeWorkspaceRelation>()
        let values = match (source) {
            case Some(found) => found
            case None => return relations
        }
        if (values.kind != PrototypeJson.KIND_ARRAY) {
            throw Exception("prototype_workspace:relations_not_array")
        }
        if (values.items.size > 16) {
            throw Exception("prototype_workspace:too_many_relations")
        }
        for (item in values.items) {
            let sourceText = prototypeFieldText(item, "from")
            let targetText = prototypeFieldText(item, "to")
            guardWorkspaceField(sourceText, entities, "relation_source")
            guardWorkspaceField(targetText, entities, "relation_target")
            relations.add(PrototypeWorkspaceRelation(sourceText, targetText,
                prototypeFieldTextOr(item, "kind", "reference")))
        }
        return relations
    }

    private static func guardWorkspaceField(reference: String, entities: ArrayList<PrototypeWorkspaceEntity>,
        reason: String): Unit {
        let parts = reference.split(".")
        if (parts.size != 2) {
            throw Exception("prototype_workspace:${reason}_format")
        }
        let entity = match (findWorkspaceEntity(entities, parts[0])) {
            case Some(found) => found
            case None => throw Exception("prototype_workspace:${reason}_entity")
        }
        if (entity.field(parts[1]).isNone()) {
            throw Exception("prototype_workspace:${reason}_field")
        }
    }

    private static func findWorkspaceEntity(entities: ArrayList<PrototypeWorkspaceEntity>,
        id: String): ?PrototypeWorkspaceEntity {
        for (entity in entities) {
            if (entity.id == id) {
                return Some(entity)
            }
        }
        return None
    }

    private static func parseCommands(source: ?PrototypeJson,
        entities: ArrayList<PrototypeWorkspaceEntity>): ArrayList<PrototypeWorkspaceCommand> {
        let commands = ArrayList<PrototypeWorkspaceCommand>()
        let values = match (source) {
            case Some(found) => found
            case None => return commands
        }
        if (values.kind != PrototypeJson.KIND_ARRAY) {
            throw Exception("prototype_workspace:commands_not_array")
        }
        if (values.items.size > 16) {
            throw Exception("prototype_workspace:too_many_commands")
        }
        let seen = HashSet<String>()
        for (item in values.items) {
            let name = prototypeFieldText(item, "name")
            if (name.size == 0 || !seen.add(name)) {
                throw Exception("prototype_workspace:bad_command_name")
            }
            let kind = prototypeFieldText(item, "kind")
            if (kind != "create" && kind != "copy" && kind != "archive" && kind != "update") {
                throw Exception("prototype_workspace:unknown_command_kind")
            }
            let entityId = prototypeFieldText(item, "entity")
            var known = false
            for (entity in entities) {
                if (entity.id == entityId) {
                    known = true
                }
            }
            if (!known) {
                throw Exception("prototype_workspace:unknown_command_entity")
            }
            let field = prototypeFieldText(item, "field")
            if ((kind == "archive" || kind == "update") && field.size == 0) {
                throw Exception("prototype_workspace:command_missing_field")
            }
            let activityEntity = prototypeFieldText(item, "activityEntity")
            if (activityEntity.size > 0) {
                var activityKnown = false
                for (candidate in entities) {
                    if (candidate.id == activityEntity) {
                        activityKnown = true
                    }
                }
                if (!activityKnown) {
                    throw Exception("prototype_workspace:unknown_command_activity_entity")
                }
            }
            commands.add(PrototypeWorkspaceCommand(name, prototypeFieldTextOr(item, "label", name), kind,
                entityId, field: field, value: prototypeFieldText(item, "value"),
                activityEntity: activityEntity, activityField: prototypeFieldText(item, "activityField"),
                activityMessage: prototypeFieldText(item, "activityMessage")))
        }
        return commands
    }
}


/// 工作区运行态：每个实体一个既有 `PrototypeProjectDomain`，选择/草稿仍归该 owner。
/// 区域只是这些 owner 的投影；工作区本身不复制字段草稿或另写写入路径。
class PrototypeWorkspaceDomain {
    let workspace: PrototypeWorkspace
    private var domains: HashMap<String, PrototypeProjectDomain>
    private var entityOrder: ArrayList<String>

    init(workspace: PrototypeWorkspace) {
        this.workspace = workspace
        this.domains = HashMap<String, PrototypeProjectDomain>()
        this.entityOrder = ArrayList<String>()
        for (entity in workspace.entities) {
            domains.add(entity.id, PrototypeProjectDomain(entity.asProject(workspace)))
            entityOrder.add(entity.id)
        }
    }

    func domain(entityId: String): ?PrototypeProjectDomain {
        return domains.get(entityId)
    }

    func entityIds(): ArrayList<String> {
        return ArrayList<String>(entityOrder)
    }

    /// 选中实体的稳定字段已应用值；引用联动只读这一条事实，不用标题或数组位置。
    func selectedAppliedText(entityId: String, fieldId: String): String {
        let entity = match (domain(entityId)) {
            case Some(found) => found
            case None => return ""
        }
        if (entity.objectCount() == 0) {
            return ""
        }
        return entity.activeObject().appliedText(fieldId)
    }

    /// 按稳定关系返回源实体的匹配对象下标：`sourceField` 等于目标选中对象的
    /// `targetField` 已应用值。UI 可据此只显示当前项目的任务；不写业务状态。
    func relatedIndices(sourceEntityId: String, sourceField: String, targetEntityId: String,
        targetField: String): ArrayList<Int64> {
        let result = ArrayList<Int64>()
        let targetValue = selectedAppliedText(targetEntityId, targetField)
        let source = match (domain(sourceEntityId)) {
            case Some(found) => found
            case None => return result
        }
        if (targetValue.size == 0) {
            return result
        }
        var index: Int64 = 0
        while (index < source.objectCount()) {
            if (source.objectAt(index).appliedText(sourceField) == targetValue) {
                result.add(index)
            }
            index += 1
        }
        return result
    }

    /// 声明的 relation 是否真实存在；公开命令/区域路由据此拒绝猜 key。
    func hasRelation(sourceReference: String, targetReference: String): Bool {
        for (relation in workspace.relations) {
            if (relation.source == sourceReference && relation.target == targetReference) {
                return true
            }
        }
        return false
    }
}


/// 一个区域的运行态：稳定区域身份 + 所属实体的共享 owner + 独立生成区域/
/// UI 文档会话/workspace。多个区域投影同一实体时共享同一个 `PrototypeProjectDomain`，
/// 因此草稿与选择只有一份；结构版本和 UI 文档各自独立。
/// Declared instance key -> record binding. The adapter forwards to each
/// record's ordinary PrototypeRegionBinding; no second draft/version table.
class PrototypeWorkspaceObjectTable {
    private let bindings: HashMap<String, PrototypeRegionBinding>

    init(domain: PrototypeProjectDomain, instances: ArrayList<PrototypeWorkspaceInstance>,
        readOnlyRegion: Bool, primaryBinding: PrototypeRegionBinding, primaryRecord: String) {
        this.bindings = HashMap<String, PrototypeRegionBinding>()
        for (instance in instances) {
            if (instance.recordKey == primaryRecord) {
                // The region's own record must resolve to the SAME live binding
                // the human edits; a duplicate binding would read base data and
                // lose drafts/versions for the instance projection.
                bindings.add(instance.key, primaryBinding)
            } else {
                bindings.add(instance.key, PrototypeRegionBinding(domain,
                    recordKey: instance.recordKey, readOnlyRegion: readOnlyRegion))
            }
        }
    }

    func names(key: String): Bool {
        return bindings.contains(key)
    }

    func resolve(key: String): ?CjguiGeneratedUiObjectBinding {
        return match (bindings.get(key)) {
            case Some(value) => Some(value)
            case None => None
        }
    }

    func isDefault(key: String): Bool {
        return key.size == 0
    }
}

class PrototypeWorkspaceRegionRuntime {
    let declaration: PrototypeWorkspaceRegion
    let project: PrototypeProject
    let binding: PrototypeRegionBinding
    /// The region-facing adapter: base binding for legacy projects, or the
    /// multi-object resolver when the region declares composite instances.
    let regionBinding: CjguiGeneratedUiRegionBinding
    let catalog: CjguiGeneratedUiCapabilityCatalog
    let region: CjguiGeneratedUiWindowRegion
    let documentSession: CjguiGeneratedUiDocumentSession
    let workspace: CjguiUiDocumentWorkspace
    let listViewport: CjguiComposableUiScrollViewport
    let listState: CjguiComposableUiVirtualListState

    init(workspace: PrototypeWorkspace, declaration: PrototypeWorkspaceRegion,
        domain: PrototypeProjectDomain, theme: CjguiComposableUiTheme) {
        this.declaration = declaration
        this.project = match (findEntity(workspace, declaration.entityId)) {
            case Some(entity) => entity.asProject(workspace)
            case None => throw Exception("prototype_workspace:unknown_region_entity")
        }
        this.binding = PrototypeRegionBinding(domain, recordKey: declaration.recordKey,
            readOnlyRegion: declaration.readOnly)
        let objectTable: ?PrototypeWorkspaceObjectTable = if (declaration.instances.size > 0) {
            Some(PrototypeWorkspaceObjectTable(domain, declaration.instances, declaration.readOnly,
                this.binding, declaration.recordKey))
        } else {
            None
        }
        this.regionBinding = match (objectTable) {
            case Some(value) => CjguiGeneratedUiMultiObjectBinding(this.binding,
                { key => value.names(key) },
                { key => value.resolve(key) },
                namesDefaultInstance: { key => value.isDefault(key) })
            case None => this.binding
        }
        this.catalog = prototypeBuildCatalog(this.project, this.binding, theme)
        this.region = CjguiGeneratedUiWindowRegion(this.catalog, this.regionBinding,
            "prototype-${workspace.id}-${declaration.id}")
        this.documentSession = CjguiGeneratedUiDocumentSession(path: declaration.uiDocumentPath,
            historyPolicy: Some(CjguiUiDocumentHistoryPolicy()))
        this.workspace = CjguiUiDocumentWorkspace(
            CjguiComposableUiIdentityScope("prototype-${workspace.id}-${declaration.id}"),
            declaration.id, this.documentSession, this.region, title: declaration.title)
        this.listViewport = CjguiComposableUiScrollViewport()
        this.listState = CjguiComposableUiVirtualListState()
    }

    private static func findEntity(workspace: PrototypeWorkspace,
        id: String): ?PrototypeWorkspaceEntity {
        for (entity in workspace.entities) {
            if (entity.id == id) {
                return Some(entity)
            }
        }
        return None
    }

    func close(): Unit {
        workspace.closeHistory()
    }

    func beginStartupDocument(): Bool {
        let result = workspace.beginStartup(declaration.uiDocumentPath)
        return result.accepted
    }

    func finishStartupDocument(): Unit {
        let _ = workspace.finish()
    }
}

/// 单窗口多区域工作区会话：共享主题/实体 owner，区域各有自己的生成区域与 UI 文档。
/// 本类只负责运行态所有权；窗口组合和事件路由由 controller 消费。
class PrototypeWorkspaceSession {
    let workspace: PrototypeWorkspace
    let domain: PrototypeWorkspaceDomain
    var theme: CjguiComposableUiTheme
    let regions: ArrayList<PrototypeWorkspaceRegionRuntime>
    var dark: Bool
    var revisionValue: Int64 = 1

    init(workspace: PrototypeWorkspace, dark: Bool) {
        this.workspace = workspace
        this.dark = dark
        this.theme = if (dark) { CjguiComposableUiTheme.higDark() } else { CjguiComposableUiTheme.higLight() }
        this.domain = PrototypeWorkspaceDomain(workspace)
        this.regions = ArrayList<PrototypeWorkspaceRegionRuntime>()
        for (declaration in workspace.regions) {
            let entityDomain = match (domain.domain(declaration.entityId)) {
                case Some(found) => found
                case None => throw Exception("prototype_workspace:unknown_region_entity")
            }
            regions.add(PrototypeWorkspaceRegionRuntime(workspace, declaration, entityDomain, theme))
        }
    }

    func region(regionId: String): ?PrototypeWorkspaceRegionRuntime {
        for (runtime in regions) {
            if (runtime.declaration.id == regionId) {
                return Some(runtime)
            }
        }
        return None
    }

    func close(): Unit {
        for (runtime in regions) {
            runtime.close()
        }
    }

    func bump(): Unit {
        revisionValue += 1
    }

    func setDark(value: Bool): Unit {
        if (dark == value) {
            return
        }
        dark = value
        let next = if (dark) { CjguiComposableUiTheme.higDark() } else { CjguiComposableUiTheme.higLight() }
        theme = next
        for (runtime in regions) {
            synchronizeNamedStyles(runtime.catalog, next)
        }
        bump()
    }
}
