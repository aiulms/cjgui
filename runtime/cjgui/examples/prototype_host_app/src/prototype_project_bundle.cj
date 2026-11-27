package cjgui_prototype_host

import std.collection.*
import std.convert.*
import std.fs.*

// ——— 通用原型项目包（公开导入/导出）———
//
// 项目仍是既有目录格式：prototype.json / data/*.json / ui/*.json /
// session.json / assets/*。包只是这些文件的 UTF-8/hex 投影，导入仍走
// PrototypeWorkspaceLoader，导出仍读同一批文件；不从包直接改业务 owner。

let PROTOTYPE_PROJECT_BUNDLE_FORMAT: String = "cjgui.prototype-project-bundle"
let PROTOTYPE_PROJECT_BUNDLE_VERSION: Int64 = 1
let PROTOTYPE_PROJECT_BUNDLE_MAX_BYTES: Int64 = 48 * 1024

class PrototypeProjectBundleResult {
    let ok: Bool
    let reason: String
    let root: String
    let text: String

    init(ok: Bool, reason: String, root!: String = "", text!: String = "") {
        this.ok = ok
        this.reason = reason
        this.root = root
        this.text = text
    }
}

private func prototypeBundleEscape(text: String): String {
    let builder = StringBuilder()
    for (rune in text.runes()) {
        let scalar = UInt32(rune)
        if (scalar == 0x22u32) {
            builder.append("\\\"")
        } else if (scalar == 0x5Cu32) {
            builder.append("\\\\")
        } else if (scalar == 0x0Au32) {
            builder.append("\\n")
        } else if (scalar == 0x0Du32) {
            builder.append("\\r")
        } else if (scalar == 0x09u32) {
            builder.append("\\t")
        } else {
            builder.append(rune)
        }
    }
    return builder.toString()
}

private func prototypeBundleSerialize(value: PrototypeJson): String {
    if (value.kind == PrototypeJson.KIND_NULL) { return "null" }
    if (value.kind == PrototypeJson.KIND_BOOLEAN) { return if (value.booleanValue) { "true" } else { "false" } }
    if (value.kind == PrototypeJson.KIND_NUMBER) { return value.numberText }
    if (value.kind == PrototypeJson.KIND_STRING) { return "\"${prototypeBundleEscape(value.text)}\"" }
    if (value.kind == PrototypeJson.KIND_ARRAY) {
        let items = ArrayList<String>()
        for (item in value.items) { items.add(prototypeBundleSerialize(item)) }
        return "[${String.join(items.toArray(), delimiter: ",")}]"
    }
    let entries = ArrayList<String>()
    for (entry in value.entries) {
        entries.add("\"${prototypeBundleEscape(entry[0])}\":${prototypeBundleSerialize(entry[1])}")
    }
    return "{${String.join(entries.toArray(), delimiter: ",")}}"
}

private func prototypeBundleFieldString(value: PrototypeJson, name: String, fallback: String): String {
    return match (value.field(name)) {
        case Some(field) => field.asStringOr(fallback)
        case None => fallback
    }
}

private func prototypeBundleFieldInteger(value: PrototypeJson, name: String, fallback: Int64): Int64 {
    return match (value.field(name)) {
        case Some(field) => field.asIntegerOr(fallback)
        case None => fallback
    }
}

func prototypeBundleHex(bytes: Array<Byte>): String {
    let digits = "0123456789abcdef"
    let output = Array<Byte>(bytes.size * 2, repeat: 0)
    var index: Int64 = 0
    for (byte in bytes) {
        output[index] = digits[Int64(byte >> 4u8)]
        output[index + 1] = digits[Int64(byte & 0x0Fu8)]
        index += 2
    }
    return String.fromUtf8(output)
}

func prototypeBundleHexByte(text: String, index: Int64): Int64 {
    let ch = text[index]
    if (ch >= 0x30u8 && ch <= 0x39u8) { return Int64(ch - 0x30u8) }
    if (ch >= 0x61u8 && ch <= 0x66u8) { return Int64(ch - 0x61u8) + 10 }
    if (ch >= 0x41u8 && ch <= 0x46u8) { return Int64(ch - 0x41u8) + 10 }
    return -1
}

private func prototypeBundleDecodeHex(text: String): ?Array<Byte> {
    if (text.size % 2 != 0) { return None }
    let bytes = Array<Byte>(text.size / 2, repeat: 0)
    var index: Int64 = 0
    while (index < text.size) {
        let high = prototypeBundleHexByte(text, index)
        let low = prototypeBundleHexByte(text, index + 1)
        if (high < 0 || low < 0) { return None }
        bytes[index / 2] = UInt8(high * 16 + low)
        index += 2
    }
    return Some(bytes)
}

private func prototypeBundleRelativeSafe(path: String): Bool {
    if (path.size == 0 || path.startsWith("/") || path.contains("\\")) { return false }
    for (part in path.split("/")) {
        if (part.size == 0 || part == "." || part == "..") { return false }
    }
    return true
}

private func prototypeBundleCollect(root: Path, prefix: String, files: ArrayList<PrototypeJson>,
    total: Int64): Int64 {
    let entries = try { Directory.readFrom(root) } catch (_: Exception) { return total }
    var currentTotal = total
    for (entry in entries) {
        let name = entry.name
        let relative = if (prefix.size == 0) { name } else { "${prefix}/${name}" }
        let full = root.join(name)
        if (entry.isDirectory()) {
            let nested = prototypeBundleCollect(full, relative, files, currentTotal)
            if (nested < 0) { return nested }
            currentTotal = nested
            continue
        }
        let bytes = try { File.readFrom(full) } catch (_: Exception) { return -1 }
        let next = currentTotal + bytes.size
        if (next > PROTOTYPE_PROJECT_BUNDLE_MAX_BYTES) { return -1 }
        var encoding = "hex"
        var data = prototypeBundleHex(bytes)
        try {
            data = String.fromUtf8(bytes)
            encoding = "utf8"
        } catch (_: Exception) {}
        let fields = ArrayList<(String, PrototypeJson)>()
        fields.add(("path", PrototypeJson.stringValue(relative)))
        fields.add(("encoding", PrototypeJson.stringValue(encoding)))
        fields.add(("data", PrototypeJson.stringValue(data)))
        files.add(PrototypeJson.objectValue(fields))
        currentTotal = next
    }
    return currentTotal
}

func prototypeProjectBundleExport(root: String, name: String): PrototypeProjectBundleResult {
    if (!prototypeIsExistingDirectory(root)) {
        return PrototypeProjectBundleResult(false, "项目目录不可用：${root}")
    }
    let files = ArrayList<PrototypeJson>()
    let total = prototypeBundleCollect(Path(root), "", files, 0)
    if (total < 0) {
        return PrototypeProjectBundleResult(false,
            "项目包超过 ${PROTOTYPE_PROJECT_BUNDLE_MAX_BYTES} 字节上限")
    }
    let fields = ArrayList<(String, PrototypeJson)>()
    fields.add(("format", PrototypeJson.stringValue(PROTOTYPE_PROJECT_BUNDLE_FORMAT)))
    fields.add(("format_version", PrototypeJson(PrototypeJson.KIND_NUMBER, numberText: "${PROTOTYPE_PROJECT_BUNDLE_VERSION}")))
    fields.add(("name", PrototypeJson.stringValue(name)))
    fields.add(("files", PrototypeJson.arrayValue(files)))
    return PrototypeProjectBundleResult(true, "exported", root: root,
        text: prototypeBundleSerialize(PrototypeJson.objectValue(fields)))
}

private func prototypeBundleWriteBytes(root: Path, relative: String, bytes: Array<Byte>): Bool {
    var parent = root
    let parts = relative.split("/")
    var index: Int64 = 0
    while (index + 1 < parts.size) {
        parent = parent.join(parts[index])
        index += 1
    }
    try {
        if (!exists(parent)) { Directory.create(parent, recursive: true) }
        File.writeTo(root.join(relative), bytes)
        return true
    } catch (_: Exception) {
        return false
    }
}

func prototypeBundleSanitizeId(name: String): String {
    let bytes = ArrayList<Byte>()
    var lastDash = false
    for (byte in name.toArray()) {
        let allowed = (byte >= 0x30u8 && byte <= 0x39u8) || (byte >= 0x61u8 && byte <= 0x7Au8) ||
            (byte >= 0x41u8 && byte <= 0x5Au8) || byte == 0x5Fu8 || byte == 0x2Du8
        if (allowed) {
            bytes.add(byte)
            lastDash = false
        } else if (!lastDash && bytes.size > 0) {
            bytes.add(0x2Du8)
            lastDash = true
        }
    }
    while (bytes.size > 0 && bytes[bytes.size - 1] == 0x2Du8) {
        bytes.remove(at: bytes.size - 1)
    }
    return if (bytes.size == 0) { "project" } else { String.fromUtf8(bytes.toArray()) }
}

private func prototypeBundleValidateName(name: String): String {
    if (name.size == 0) { return "名称不能为空" }
    if (name == "." || name == "..") { return "名称不能是 ${name}" }
    if (name.contains("/")) { return "名称不能包含 “/”" }
    if (name.size > 120) { return "名称过长" }
    return ""
}

func prototypeProjectBundleImport(filesDir: String, bundle: String, name: String): PrototypeProjectBundleResult {
    let nameIssue = prototypeBundleValidateName(name)
    if (nameIssue.size > 0) {
        return PrototypeProjectBundleResult(false, nameIssue)
    }
    let projectId = prototypeBundleSanitizeId(name)
    if (projectId.size == 0 || projectId == "workspace" || projectId == "second") {
        return PrototypeProjectBundleResult(false, "项目名与保留项目冲突：${name}")
    }
    let parsed = try { PrototypeJsonParser.parse(bundle) } catch (_: Exception) {
        return PrototypeProjectBundleResult(false, "项目包不是合法 JSON")
    }
    if (prototypeBundleFieldString(parsed, "format", "") != PROTOTYPE_PROJECT_BUNDLE_FORMAT) {
        return PrototypeProjectBundleResult(false, "项目包格式不受支持")
    }
    if (prototypeBundleFieldInteger(parsed, "format_version", 0) != PROTOTYPE_PROJECT_BUNDLE_VERSION) {
        return PrototypeProjectBundleResult(false, "项目包版本不受支持")
    }
    let filesJson = match (parsed.field("files")) {
        case Some(value) => value
        case None => return PrototypeProjectBundleResult(false, "项目包缺少 files")
    }
    if (filesJson.items.size == 0) {
        return PrototypeProjectBundleResult(false, "项目包为空")
    }
    let projectsDir = Path("${filesDir}/projects")
    try {
        if (!exists(projectsDir)) { Directory.create(projectsDir, recursive: true) }
    } catch (_: Exception) {
        return PrototypeProjectBundleResult(false, "项目目录不可写")
    }
    let target = projectsDir.join(projectId)
    if (exists(target)) {
        return PrototypeProjectBundleResult(false, "目标项目已存在，未覆盖：${projectId}")
    }
    let staging = try { Directory.createTemp(projectsDir) } catch (_: Exception) {
        return PrototypeProjectBundleResult(false, "无法创建导入暂存目录")
    }
    var hasDeclaration = false
    for (entry in filesJson.items) {
        let relative = prototypeBundleFieldString(entry, "path", "")
        if (!prototypeBundleRelativeSafe(relative)) {
            let _ = removeIfExists(staging, recursive: true)
            return PrototypeProjectBundleResult(false, "项目包含非法路径：${relative}")
        }
        let encoding = prototypeBundleFieldString(entry, "encoding", "utf8")
        let data = prototypeBundleFieldString(entry, "data", "")
        let bytes = if (encoding == "utf8") {
            data.toArray()
        } else if (encoding == "hex") {
            match (prototypeBundleDecodeHex(data)) {
                case Some(value) => value
                case None =>
                    let _ = removeIfExists(staging, recursive: true)
                    return PrototypeProjectBundleResult(false, "项目包 hex 数据非法：${relative}")
            }
        } else {
            let _ = removeIfExists(staging, recursive: true)
            return PrototypeProjectBundleResult(false, "项目包编码不受支持：${encoding}")
        }
        if (relative == "prototype.json") {
            hasDeclaration = true
        }
        if (!prototypeBundleWriteBytes(staging, relative, bytes)) {
            let _ = removeIfExists(staging, recursive: true)
            return PrototypeProjectBundleResult(false, "无法写入项目文件：${relative}")
        }
    }
    if (!hasDeclaration) {
        let _ = removeIfExists(staging, recursive: true)
        return PrototypeProjectBundleResult(false, "项目包缺少 prototype.json")
    }
    let loaded: ?PrototypeWorkspace = try {
        let workspace = PrototypeWorkspaceLoader.load(staging.toString())
        Some(workspace)
    } catch (_: Exception) {
        None
    }
    if (loaded.isNone() || loaded.getOrThrow().regions.size == 0) {
        let _ = removeIfExists(staging, recursive: true)
        return PrototypeProjectBundleResult(false, "项目声明或数据无法载入")
    }
    try {
        rename(staging, to: target, overwrite: false)
    } catch (_: Exception) {
        let _ = removeIfExists(staging, recursive: true)
        return PrototypeProjectBundleResult(false, "无法提交导入项目：${projectId}")
    }
    return PrototypeProjectBundleResult(true, "imported:${projectId}", root: target.toString())
}