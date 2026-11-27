package cjgui_prototype_host

import std.collection.*
import std.convert.*
import std.fs.*

// ——— 新建原型项目：模板复制 + 声明改写 + 具名失败 ———
//
// 模板是随 app bundle 交付的可复制声明/数据/界面文档（`prototype-templates/<id>/`）。
// 新建项目写到用户选择的位置；目标已存在、位置不可写、模板缺失、声明非法都以具名
// 原因失败并保全已有文件。会话文件（session.json*）属于使用者状态，从不随模板复制。

class PrototypeTemplateChoice {
    let id: String
    let label: String
    let summary: String

    init(id: String, label: String, summary: String) {
        this.id = id
        this.label = label
        this.summary = summary
    }
}

/// 欢迎页可选模板清单。`blank-form` 是空白起点；其余三个由内置示例项目派生，
/// 复制后即得到可操作界面（含 ui/main.json），修改的是使用者自己的副本。
func prototypeTemplateChoices(): ArrayList<PrototypeTemplateChoice> {
    let choices = ArrayList<PrototypeTemplateChoice>()
    choices.add(PrototypeTemplateChoice("blank-form", "空白表单", "表单起点，界面由 AI 生成"))
    choices.add(PrototypeTemplateChoice("blank-list", "空白列表", "记录列表—详情起点，界面由 AI 生成"))
    choices.add(PrototypeTemplateChoice("settings-form", "示例 · 偏好设置", "表单视图 + 校验 + 分段选择"))
    choices.add(PrototypeTemplateChoice("assets-list", "示例 · 资产清单", "列表—详情工作区 + 筛选"))
    choices.add(PrototypeTemplateChoice("materials-cards", "示例 · 素材卡片", "卡片网格 + 详情面板"))
    return choices
}

/// 由项目名生成声明 id：保留 ASCII 字母/数字/下划线/连字符，其余（含中文等）折为 "-"，
/// 连续折点合并、首尾不留 "-"；完全没有可用字符时返回 "prototype"。
func prototypeSanitizeProjectId(name: String): String {
    let bytes = ArrayList<Byte>()
    var lastDash = false
    var index: Int64 = 0
    let source = name.toArray()
    while (index < source.size) {
        let byte = source[index]
        let letter = (byte >= 0x30u8 && byte <= 0x39u8) || (byte >= 0x61u8 && byte <= 0x7Au8) ||
            (byte >= 0x41u8 && byte <= 0x5Au8) || byte == 0x5Fu8 || byte == 0x2Du8
        if (letter) {
            bytes.add(byte)
            lastDash = false
        } else if (!lastDash && bytes.size > 0) {
            bytes.add(0x2Du8)
            lastDash = true
        }
        index += 1
    }
    while (bytes.size > 0 && bytes[bytes.size - 1] == 0x2Du8) {
        bytes.remove(at: bytes.size - 1)
    }
    if (bytes.size == 0) {
        return "prototype"
    }
    return String.fromUtf8(bytes.toArray())
}

/// 项目名合法性：非空、无路径分隔符、不是 "." / ".."，字节长度上限 120（约 60 个汉字）。
func prototypeValidateProjectName(name: String): String {
    if (name.size == 0) {
        return "名称不能为空"
    }
    if (name == "." || name == "..") {
        return "名称不能是 ${name}"
    }
    if (name.contains("/")) {
        return "名称不能包含 “/”"
    }
    if (name.size > 120) {
        return "名称过长"
    }
    return ""
}

class PrototypeProjectCreation {
    let ok: Bool
    let reason: String
    let projectPath: String

    init(ok: Bool, reason: String, projectPath!: String = "") {
        this.ok = ok
        this.reason = reason
        this.projectPath = projectPath
    }
}

/// 新建项目：`location/name` 必须不存在；从模板复制声明/数据/界面/资源，
/// 改写 id/title 后用正式加载器验证；失败时清理本次新建的目录并具名返回。
func prototypeCreateProject(location: String, name: String, templateId: String): PrototypeProjectCreation {
    let nameIssue = prototypeValidateProjectName(name)
    if (nameIssue.size > 0) {
        return PrototypeProjectCreation(false, nameIssue)
    }
    if (location.size == 0) {
        return PrototypeProjectCreation(false, "位置不能为空")
    }
    if (!prototypeIsExistingDirectory(location)) {
        return PrototypeProjectCreation(false, "位置不是可用目录：${location}")
    }
    let target = "${location}/${name}"
    if (exists(target)) {
        return PrototypeProjectCreation(false, "目标已存在，未覆盖：${target}")
    }
    let templatesRoot = prototypeResolveBundledDirectory("prototype-templates")
    if (templatesRoot.size == 0) {
        return PrototypeProjectCreation(false, "模板目录不可用（app 包内 prototype-templates 缺失）")
    }
    let templateRoot = "${templatesRoot}/${templateId}"
    if (!prototypeIsExistingDirectory(templateRoot)) {
        return PrototypeProjectCreation(false, "未知模板：${templateId}")
    }
    // 写权限：在目标位置创建目录本身；失败即具名拒绝（不动任何已有文件）。
    try {
        Directory.create(target, recursive: false)
    } catch (error: Exception) {
        return PrototypeProjectCreation(false, "无法在位置创建目录（${prototypeBriefError(error)}）：${target}")
    }
    var failure = ""
    // prototype.json：解析后改写 id/title，再序列化写入新项目。
    var declarationText = ""
    try {
        declarationText = prototypeReadFile("${templateRoot}/prototype.json", 4 * 1024 * 1024,
            "prototype_template_declaration")
    } catch (error: Exception) {
        failure = "模板声明读取失败（${prototypeBriefError(error)}）"
    }
    if (failure.size == 0) {
        let parsed: ?PrototypeJson = try {
            Some(PrototypeJsonParser.parse(declarationText))
        } catch (_: Exception) {
            None
        }
        if (let Some(declared) <- parsed) {
            let rewritten = PrototypeJson.objectValue(prototypeRewriteEntries(declared,
                prototypeSanitizeProjectId(name), name))
            try {
                File.writeTo(Path("${target}/prototype.json"), prototypeSerializeJsonText(rewritten).toArray())
            } catch (error: Exception) {
                failure = "声明写入失败（${prototypeBriefError(error)}）"
            }
        } else {
            failure = "模板声明不是合法 JSON"
        }
    }
    if (failure.size == 0) {
        for (entry in ["data", "ui", "assets"]) {
            let source = "${templateRoot}/${entry}"
            if (!exists(source)) {
                continue
            }
            try {
                copy(source, to: "${target}/${entry}", overwrite: false)
            } catch (error: Exception) {
                failure = "模板${entry}复制失败（${prototypeBriefError(error)}）"
                break
            }
        }
    }
    if (failure.size == 0) {
        // 正式加载器验证：非法声明（模板损坏/字段冲突）在此具名失败。
        try {
            let _ = PrototypeProjectLoader.load(target)
        } catch (error: Exception) {
            failure = "新项目声明校验失败（${error.message}）"
        }
    }
    if (failure.size > 0) {
        // 只清理本次新建、且确认属于本次目标的目录；已有文件从未被触碰。
        let removed = prototypeRemoveFreshDirectory(target)
        let suffix = if (removed) { "；已清理未完成的新建目录" } else { "；新建目录未能自动清理：${target}" }
        return PrototypeProjectCreation(false, "${failure}${suffix}，未改动其他文件")
    }
    return PrototypeProjectCreation(true, "已创建 ${target}", projectPath: target)
}

private func prototypeRewriteEntries(declared: PrototypeJson, id: String, title: String): ArrayList<(String,
    PrototypeJson)> {
    let entries = ArrayList<(String, PrototypeJson)>()
    for (entry in declared.entries) {
        if (entry[0] == "id") {
            entries.add(("id", PrototypeJson.stringValue(id)))
        } else if (entry[0] == "title") {
            entries.add(("title", PrototypeJson.stringValue(title)))
        } else {
            entries.add(entry)
        }
    }
    return entries
}

/// 删除刚新建的项目目录。调用点都在“本进程刚创建、刚失败”的路径上；
/// 不存在或删除失败时如实返回 false，由调用方把残留路径具名报告给使用者。
private func prototypeRemoveFreshDirectory(path: String): Bool {
    if (!exists(path)) {
        return true
    }
    try {
        remove(path, recursive: true)
    } catch (_: Exception) {
        return false
    }
    return !exists(path)
}

func prototypeBriefError(error: Exception): String {
    let message = error.message
    if (message.size > 80) {
        return message[..80]
    }
    return message
}

// ——— 受约束的 JSON 序列化（与 PrototypeJsonParser 同一数据模型）———

func prototypeSerializeJsonText(value: PrototypeJson): String {
    let builder = StringBuilder()
    prototypeSerializeJsonInto(value, builder, 0)
    return builder.toString()
}

private func prototypeSerializeIndent(builder: StringBuilder, depth: Int64): Unit {
    builder.append("\n")
    var count = depth
    while (count > 0) {
        builder.append("  ")
        count -= 1
    }
}

private func prototypeSerializeJsonInto(value: PrototypeJson, builder: StringBuilder, depth: Int64): Unit {
    if (value.kind == PrototypeJson.KIND_OBJECT) {
        if (value.entries.size == 0) {
            builder.append("{}")
            return
        }
        builder.append("{")
        var first = true
        for (entry in value.entries) {
            if (!first) {
                builder.append(",")
            }
            first = false
            prototypeSerializeIndent(builder, depth + 1)
            builder.append("\"${prototypeJsonEscape(entry[0])}\": ")
            prototypeSerializeJsonInto(entry[1], builder, depth + 1)
        }
        prototypeSerializeIndent(builder, depth)
        builder.append("}")
        return
    }
    if (value.kind == PrototypeJson.KIND_ARRAY) {
        if (value.items.size == 0) {
            builder.append("[]")
            return
        }
        builder.append("[")
        var first = true
        for (item in value.items) {
            if (!first) {
                builder.append(",")
            }
            first = false
            prototypeSerializeIndent(builder, depth + 1)
            prototypeSerializeJsonInto(item, builder, depth + 1)
        }
        prototypeSerializeIndent(builder, depth)
        builder.append("]")
        return
    }
    if (value.kind == PrototypeJson.KIND_STRING) {
        builder.append("\"${prototypeJsonEscape(value.text)}\"")
        return
    }
    if (value.kind == PrototypeJson.KIND_BOOLEAN) {
        builder.append(if (value.booleanValue) { "true" } else { "false" })
        return
    }
    if (value.kind == PrototypeJson.KIND_NUMBER) {
        builder.append(value.numberText)
        return
    }
    builder.append("null")
}
