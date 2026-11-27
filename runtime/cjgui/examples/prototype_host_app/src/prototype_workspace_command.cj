package cjgui_prototype_host

import std.collection.*

class PrototypeWorkspaceCommandOutcome {
    let applied: Bool
    let reason: String
    let entityId: String
    let recordKey: String

    init(applied: Bool, reason: String, entityId: String, recordKey: String) {
        this.applied = applied
        this.reason = reason
        this.entityId = entityId
        this.recordKey = recordKey
    }
}

/// 通用工作区命令执行器。业务语义只来自声明：
/// - create：在目标实体创建一条记录，并用 relation 的目标实体当前选中值填默认引用；
/// - copy：复制目标实体当前记录；
/// - archive/update：把目标记录声明字段写成声明值；可选地在 activityEntity
///   追加一条记录（引用值仍由 relation 推导）。
/// 人类按钮与外部动作都调用同一个入口。
func prototypeExecuteWorkspaceCommand(session: PrototypeWorkspaceSession,
    commandName: String): PrototypeWorkspaceCommandOutcome {
    let command = match (session.workspace.command(commandName)) {
        case Some(value) => value
        case None => return PrototypeWorkspaceCommandOutcome(false, "unknown_command:${commandName}", "", "")
    }
    return prototypeExecuteWorkspaceCommandObject(session, command)
}

/// 已解析命令对象入口：供声明加载与故障注入测试直接使用同一执行器。
func prototypeExecuteWorkspaceCommandObject(session: PrototypeWorkspaceSession,
    command: PrototypeWorkspaceCommand): PrototypeWorkspaceCommandOutcome {
    let domain = match (session.domain.domain(command.entityId)) {
        case Some(value) => value
        case None => return PrototypeWorkspaceCommandOutcome(false, "unknown_entity:${command.entityId}", "", "")
    }
    let entity = session.workspace.entity(command.entityId).getOrThrow()
    if (command.kind == "create") {
        let key = uniqueWorkspaceRecordKey(domain, entity.id)
        let values = workspaceDefaultValues(session, entity, command.entityId)
        let title = "${command.label} ${domain.recordCount() + 1}"
        let titleIndex = workspaceFieldIndex(entity, entity.recordSet.titleField)
        if (titleIndex >= 0) {
            values[titleIndex] = title
        }
        if (!domain.createRecord(key, title, values)) {
            return PrototypeWorkspaceCommandOutcome(false, "record_create_refused", entity.id, key)
        }
        return PrototypeWorkspaceCommandOutcome(true, "created:${key}", entity.id, key)
    }
    if (command.kind == "copy") {
        let key = uniqueWorkspaceRecordKey(domain, entity.id)
        if (!domain.copySelectedRecord(key)) {
            return PrototypeWorkspaceCommandOutcome(false, "record_copy_refused", entity.id, key)
        }
        return PrototypeWorkspaceCommandOutcome(true, "copied:${key}", entity.id, key)
    }
    if (command.kind == "archive" || command.kind == "update") {
        if (command.field.size == 0) {
            return PrototypeWorkspaceCommandOutcome(false, "command_missing_field", entity.id, "")
        }
        if (domain.project.fieldIndex(command.field) < 0) {
            return PrototypeWorkspaceCommandOutcome(false, "command_unknown_field:${command.field}", entity.id, "")
        }
        // 活动写入先做完整预检并先提交；主记录更新失败时删除刚建的活动，
        // 不把“主更新成功、活动缺失”报告为成功，也不手工猜旧值。
        var activityDomain: ?PrototypeProjectDomain = None
        var activityKey = ""
        var activityValues = ArrayList<String>()
        var activityPreviousSelected = ""
        if (command.activityEntity.size > 0) {
            let activityEntity = match (session.workspace.entity(command.activityEntity)) {
                case Some(value) => value
                case None => return PrototypeWorkspaceCommandOutcome(false, "unknown_activity_entity", entity.id, "")
            }
            if (command.activityField.size == 0 ||
                workspaceFieldIndex(activityEntity, command.activityField) < 0) {
                return PrototypeWorkspaceCommandOutcome(false, "activity_field_invalid", entity.id, "")
            }
            let foundDomain = match (session.domain.domain(command.activityEntity)) {
                case Some(value) => value
                case None => return PrototypeWorkspaceCommandOutcome(false, "unknown_activity_entity", entity.id, "")
            }
            activityDomain = Some(foundDomain)
            activityPreviousSelected = foundDomain.selectedKey()
            activityKey = uniqueWorkspaceRecordKey(foundDomain, command.activityEntity)
            activityValues = workspaceDefaultValues(session, activityEntity, command.activityEntity)
            let messageIndex = workspaceFieldIndex(activityEntity, command.activityField)
            if (messageIndex >= 0) {
                activityValues[messageIndex] = command.activityMessage
            }
            let titleIndex = workspaceFieldIndex(activityEntity, activityEntity.recordSet.titleField)
            if (titleIndex >= 0) {
                activityValues[titleIndex] = command.activityMessage
            }
            if (!foundDomain.canCreateRecord(activityKey, activityValues)) {
                return PrototypeWorkspaceCommandOutcome(false, "activity_create_refused", entity.id, "")
            }
            if (!foundDomain.createRecord(activityKey, command.activityMessage, activityValues)) {
                return PrototypeWorkspaceCommandOutcome(false, "activity_create_refused", entity.id, "")
            }
        }
        let (ok, reason) = domain.updateSelectedField(command.field, command.value)
        if (!ok) {
            if (let Some(activity) <- activityDomain) {
                let removed = activity.removeRecord(activityKey, activityPreviousSelected)
                if (!removed) {
                    return PrototypeWorkspaceCommandOutcome(false, "update_refused:${reason}:activity_rollback_failed",
                        entity.id, activityKey)
                }
            }
            return PrototypeWorkspaceCommandOutcome(false, "update_refused:${reason}", entity.id, "")
        }
        return PrototypeWorkspaceCommandOutcome(true, "updated:${command.field}", entity.id, activityKey)
    }
    return PrototypeWorkspaceCommandOutcome(false, "unsupported_command_kind:${command.kind}", entity.id, "")
}

private func uniqueWorkspaceRecordKey(domain: PrototypeProjectDomain, entityId: String): String {
    var index = domain.recordCount() + 1
    while (true) {
        let candidate = "${entityId}-${index}"
        var used = false
        var recordIndex: Int64 = 0
        while (recordIndex < domain.recordCount()) {
            if (let Some(record) <- domain.recordAt(recordIndex)) {
                if (record.key == candidate) {
                    used = true
                }
            }
            recordIndex += 1
        }
        if (!used) {
            return candidate
        }
        index += 1
    }
    return "${entityId}-1"
}

private func workspaceFieldIndex(entity: PrototypeWorkspaceEntity, fieldId: String): Int64 {
    var index: Int64 = 0
    while (index < entity.fields.size) {
        if (entity.fields[index].id == fieldId || entity.fields[index].propertyName() == fieldId) {
            return index
        }
        index += 1
    }
    return -1
}

/// 声明默认值 + 所有从目标实体指向其它实体的 relation 的当前选中值。
private func workspaceDefaultValues(session: PrototypeWorkspaceSession,
    entity: PrototypeWorkspaceEntity, entityId: String): ArrayList<String> {
    let values = ArrayList<String>()
    for (field in entity.fields) {
        values.add(field.defaultValue)
    }
    for (relation in session.workspace.relations) {
        let source = relation.source.split(".")
        let target = relation.target.split(".")
        if (source.size != 2 || target.size != 2 || source[0] != entityId) {
            continue
        }
        let targetValue = session.domain.selectedAppliedText(target[0], target[1])
        if (targetValue.size == 0) {
            continue
        }
        let index = workspaceFieldIndex(entity, source[1])
        if (index >= 0) {
            values[index] = targetValue
        }
    }
    return values
}
