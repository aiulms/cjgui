package cjgui

import std.collection.*

private func sortStrings(values: ArrayList<String>): Unit {
    for (index in 1..values.size) {
        let value = values[index]
        var position = index
        while (position > 0 && values[position - 1] > value) {
            values[position] = values[position - 1]
            position -= 1
        }
        values[position] = value
    }
}

private func uiDocUtf8Continuation(byte: UInt8): Bool {
    return (byte & 0xC0u8) == 0x80u8
}

/// Largest byte index <= limit that does not split a UTF-8 scalar.
private func uiDocUtf8PrefixEnd(bytes: Array<UInt8>, limit: Int64): Int64 {
    if (limit >= bytes.size) {
        return bytes.size
    }
    var end = if (limit < 0) {
        0
    } else {
        limit
    }
    while (end > 0 && uiDocUtf8Continuation(bytes[end])) {
        end -= 1
    }
    return end
}

/// Smallest byte index >= start that begins a UTF-8 scalar.
private func uiDocUtf8Start(bytes: Array<UInt8>, start: Int64): Int64 {
    var position = if (start < 0) {
        0
    } else {
        start
    }
    while (position < bytes.size && uiDocUtf8Continuation(bytes[position])) {
        position += 1
    }
    return position
}

private func uiDocUtf8Prefix(bytes: Array<UInt8>, limit: Int64): String {
    let end = uiDocUtf8PrefixEnd(bytes, limit)
    if (end <= 0) {
        return ""
    }
    return String.fromUtf8(bytes.slice(0, end))
}

private func uiDocUtf8Window(bytes: Array<UInt8>, start: Int64, limit: Int64): String {
    if (limit <= 0) {
        return ""
    }
    let first = uiDocUtf8Start(bytes, start)
    if (first >= bytes.size) {
        return ""
    }
    let end = uiDocUtf8PrefixEnd(bytes, first + limit)
    if (end <= first) {
        return ""
    }
    return String.fromUtf8(bytes.slice(first, end - first))
}

/// Stable DISPLAY-ONLY fingerprint used to distinguish long values whose
/// bounded excerpts happen to coincide. It never feeds a signature or equality.
private func uiDocDisplayFingerprint(bytes: Array<UInt8>): String {
    var hash: Int64 = 2166136261
    for (byte in bytes) {
        hash = ((hash ^ Int64(byte)) * 16777619) & 0xFFFFFFFF
    }
    let digits = "0123456789abcdef"
    var result = ""
    var shift: Int64 = 28
    while (shift >= 0) {
        result += String.fromUtf8([digits.toArray()[(hash >> shift) & 0xF]])
        shift -= 4
    }
    return result
}

/// Machine digests are ASCII; non-ASCII input is clamped at a legal boundary so
/// callers can never throw just by rendering an identifier.
func uiDocShort(value: String): String {
    if (value.size <= 12) {
        return value
    }
    let bytes = value.toArray()
    return uiDocUtf8Prefix(bytes, 12) + "…"
}

/// DISPLAY ONLY. An empty string is rendered visibly distinct from any literal
/// text the same field could carry (including the literal "空"). This function
/// must never feed a signature or an equality decision; machine facts use
/// `uiDocFactValue`.
private func uiDocDisplayValue(value: String): String {
    if (value.size == 0) {
        return "<空字符串>"
    }
    let bytes = value.toArray()
    if (bytes.size <= 24) {
        return value
    }
    let head = uiDocUtf8Prefix(bytes, 12)
    let middle = uiDocUtf8Window(bytes, bytes.size / 2, 8)
    let tailStart = bytes.size - 8
    let tail = uiDocUtf8Window(bytes, tailStart, 8)
    return "${head}…${middle}…${tail}（共${bytes.size}字节 #${uiDocDisplayFingerprint(bytes)}）"
}

/// DISPLAY ONLY for a changed pair. When a value is long, show the first
/// differing window (after the common prefix) on both sides, so a long shared
/// prefix cannot make two different values render as the same string.
private func uiDocDisplayPair(before: String, after: String): (String, String) {
    if (before.size <= 24 && after.size <= 24) {
        return (uiDocDisplayValue(before), uiDocDisplayValue(after))
    }
    let a = before.toArray()
    let b = after.toArray()
    var common: Int64 = 0
    while (common < a.size && common < b.size && a[common] == b[common]) {
        common += 1
    }
    let boundary = uiDocUtf8PrefixEnd(a, common)
    let prefix = uiDocUtf8Prefix(a, if (boundary < 12) {
        boundary
    } else {
        12
    })
    // Include a little context BEFORE the first difference: showing only the
    // differing scalar is legal but not understandable when the tail still
    // shares most of its text.
    let contextStart = uiDocUtf8Start(a, if (boundary > 8) {
        boundary - 8
    } else {
        0
    })
    let beforeWindow = uiDocUtf8Window(a, contextStart, 16)
    let afterContextStart = uiDocUtf8Start(b, if (boundary > 8) {
        boundary - 8
    } else {
        0
    })
    let afterWindow = uiDocUtf8Window(b, afterContextStart, 16)
    return ("${prefix}…${beforeWindow}…（共${a.size}字节）", "${prefix}…${afterWindow}…（共${b.size}字节）")
}

/// LOSSLESS machine fact for ONE string field. The byte-length prefix is
/// self-delimiting, so distinct values always encode distinctly: "" / "空" /
/// "none" / values carrying separators or Chinese text can never collide
/// inside a concatenated signature, whatever separators the signature uses.
private func uiDocFactValue(value: String): String {
    return "${value.size}:${value}"
}

// --- complete semantic facts ------------------------------------------------

private func uiDocParameterFact(parameter: CjguiCompositionParameter): String {
    return "name=${uiDocFactValue(parameter.name)} type=${uiDocFactValue(parameter.valueType)} " +
        "required=${parameter.required} " +
        "min=${parameter.minimum} max=${parameter.maximum} maxLength=${parameter.maxLength} " +
        "default=${uiDocFactValue(parameter.defaultValue)}"
}

private func uiDocElementFact(element: CjguiCompositeElementSpec): String {
    return "key=${uiDocFactValue(element.elementKey)} role=${uiDocFactValue(element.role)} " +
        "field=${uiDocFactValue(element.fieldId)} " +
        "argument=${uiDocFactValue(element.argumentName)} preset=${uiDocFactValue(element.presetValue)} " +
        "action=${uiDocFactValue(element.actionName)} source=${uiDocFactValue(element.source)} " +
        "label=${uiDocFactValue(element.label)}"
}

private func uiDocTemplateFact(node: CjguiCompositionTemplateNode): String {
    return "key=${uiDocFactValue(node.key)} kind=${uiDocFactValue(node.kind)} " +
        "element=${uiDocFactValue(node.elementKey)} " +
        "presentation=${uiDocFactValue(node.presentation)} text=${uiDocFactValue(node.text)} " +
        "style=${uiDocFactValue(node.styleName)} gap=${node.gap} padding=${node.padding} " +
        "fixedHeight=${node.fixedHeight} growX=${node.growX} axis=${uiDocFactValue(node.axis)} " +
        "firstSize=${node.firstSize} minFirst=${node.minFirst} minSecond=${node.minSecond}"
}

private func uiDocDiffField(lines: ArrayList<String>, indent: String, label: String, before: String, after: String): Unit {
    if (before != after) {
        let (beforeText, afterText) = uiDocDisplayPair(before, after)
        lines.add("${indent}${label}: ${beforeText} -> ${afterText}")
    }
}

private func uiDocTemplateChildren(node: CjguiCompositionTemplateNode): HashMap<String, CjguiCompositionTemplateNode> {
    let result = HashMap<String, CjguiCompositionTemplateNode>()
    for (child in node.children) {
        result.add(child.key, child)
    }
    return result
}

private func uiDocDiffTemplate(lines: ArrayList<String>, indent: String, before: CjguiCompositionTemplateNode,
    after: CjguiCompositionTemplateNode): Unit {
    uiDocDiffField(lines, indent, "模板 ${after.key} 种类", before.kind, after.kind)
    uiDocDiffField(lines, indent, "模板 ${after.key} 元素", before.elementKey, after.elementKey)
    uiDocDiffField(lines, indent, "模板 ${after.key} 呈现", before.presentation, after.presentation)
    uiDocDiffField(lines, indent, "模板 ${after.key} 文本", before.text, after.text)
    uiDocDiffField(lines, indent, "模板 ${after.key} 样式", before.styleName, after.styleName)
    uiDocDiffField(lines, indent, "模板 ${after.key} gap", "${before.gap}", "${after.gap}")
    uiDocDiffField(lines, indent, "模板 ${after.key} padding", "${before.padding}", "${after.padding}")
    uiDocDiffField(lines, indent, "模板 ${after.key} fixedHeight", "${before.fixedHeight}", "${after.fixedHeight}")
    uiDocDiffField(lines, indent, "模板 ${after.key} growX", "${before.growX}", "${after.growX}")
    uiDocDiffField(lines, indent, "模板 ${after.key} axis", before.axis, after.axis)
    uiDocDiffField(lines, indent, "模板 ${after.key} firstSize", "${before.firstSize}", "${after.firstSize}")
    uiDocDiffField(lines, indent, "模板 ${after.key} minFirst", "${before.minFirst}", "${after.minFirst}")
    uiDocDiffField(lines, indent, "模板 ${after.key} minSecond", "${before.minSecond}", "${after.minSecond}")
    let beforeChildren = uiDocTemplateChildren(before)
    let afterChildren = uiDocTemplateChildren(after)
    for (child in after.children) {
        if (let Some(old) <- beforeChildren.get(child.key)) {
            uiDocDiffTemplate(lines, indent + "  ", old, child)
        } else {
            lines.add("${indent}添加模板 ${child.key}: ${uiDocTemplateFact(child)}")
        }
    }
    for (child in before.children) {
        if (!afterChildren.contains(child.key)) {
            lines.add("${indent}移除模板 ${child.key}: ${uiDocTemplateFact(child)}")
        }
    }
    let shared = if (before.children.size < after.children.size) {
        before.children.size
    } else {
        after.children.size
    }
    var index: Int64 = 0
    while (index < shared) {
        if (before.children[index].key != after.children[index].key) {
            lines.add("${indent}模板顺序 ${index}: ${before.children[index].key} -> " + "${after.children[index].key}")
        }
        index += 1
    }
}

private func uiDocDiffDefinition(lines: ArrayList<String>, before: CjguiRuntimeCompositionDefinition,
    after: CjguiRuntimeCompositionDefinition): Unit {
    lines.add("修改定义 ${after.name}")
    let beforeParameters = HashMap<String, CjguiCompositionParameter>()
    for (parameter in before.parameters) {
        beforeParameters.add(parameter.name, parameter)
    }
    let afterParameters = HashMap<String, CjguiCompositionParameter>()
    for (parameter in after.parameters) {
        afterParameters.add(parameter.name, parameter)
    }
    for (parameter in after.parameters) {
        if (let Some(old) <- beforeParameters.get(parameter.name)) {
            uiDocDiffField(lines, "  ", "参数 ${parameter.name} 类型", old.valueType, parameter.valueType)
            uiDocDiffField(lines, "  ", "参数 ${parameter.name} 必填", "${old.required}", "${parameter.required}")
            uiDocDiffField(lines, "  ", "参数 ${parameter.name} 范围", "${old.minimum}..${old.maximum}",
                "${parameter.minimum}..${parameter.maximum}")
            uiDocDiffField(lines, "  ", "参数 ${parameter.name} 最大长度", "${old.maxLength}", "${parameter.maxLength}")
            uiDocDiffField(lines, "  ", "参数 ${parameter.name} 默认值", old.defaultValue, parameter.defaultValue)
        } else {
            lines.add("  添加参数 ${uiDocParameterFact(parameter)}")
        }
    }
    for (parameter in before.parameters) {
        if (!afterParameters.contains(parameter.name)) {
            lines.add("  移除参数 ${uiDocParameterFact(parameter)}")
        }
    }
    let beforeElements = HashMap<String, CjguiCompositeElementSpec>()
    for (element in before.elements) {
        beforeElements.add(element.elementKey, element)
    }
    let afterElements = HashMap<String, CjguiCompositeElementSpec>()
    for (element in after.elements) {
        afterElements.add(element.elementKey, element)
    }
    for (element in after.elements) {
        if (let Some(old) <- beforeElements.get(element.elementKey)) {
            let oldFact = uiDocElementFact(old)
            let newFact = uiDocElementFact(element)
            if (oldFact != newFact) {
                lines.add("  元素 ${element.elementKey}: ${oldFact} -> ${newFact}")
            }
        } else {
            lines.add("  添加元素 ${uiDocElementFact(element)}")
        }
    }
    for (element in before.elements) {
        if (!afterElements.contains(element.elementKey)) {
            lines.add("  移除元素 ${uiDocElementFact(element)}")
        }
    }
    let sameTemplate = uiDocTemplateFact(before.template) == uiDocTemplateFact(after.template) &&
        uiDocTemplateSignature(before.template) == uiDocTemplateSignature(after.template)
    if (!sameTemplate) {
        uiDocDiffTemplate(lines, "  ", before.template, after.template)
    }
    uiDocDiffField(lines, "  ", "定义 ${after.name} 节点上限", "${before.expandedNodeLimit}",
        "${after.expandedNodeLimit}")
    uiDocDiffField(lines, "  ", "定义 ${after.name} 深度上限", "${before.expandedDepthLimit}",
        "${after.expandedDepthLimit}")
}

private func uiDocTemplateSignature(node: CjguiCompositionTemplateNode): String {
    let builder = StringBuilder()
    builder.append("[${uiDocTemplateFact(node)}")
    for (child in node.children) {
        builder.append(uiDocTemplateSignature(child))
    }
    builder.append("]")
    return builder.toString()
}

private class CjguiUiDocumentNodeFact {
    let key: String
    let parent: String
    let index: Int64
    let kind: String
    let fieldId: String
    let actionName: String
    let properties: HashMap<String, String>

    init(key: String, parent: String, index: Int64, kind: String, fieldId: String, actionName: String,
        properties: HashMap<String, String>) {
        this.key = key
        this.parent = parent
        this.index = index
        this.kind = kind
        this.fieldId = fieldId
        this.actionName = actionName
        this.properties = properties
    }
}

private func uiDocCollectNode(node: CjguiGeneratedUiNodeSpec, parent: String, index: Int64,
    facts: HashMap<String, CjguiUiDocumentNodeFact>, order: ArrayList<String>): Unit {
    // Copy: the decoded tree is immutable here, but the fact set must not share
    // a mutable map with a later decode.
    let properties = HashMap<String, String>()
    for ((name, value) in node.properties) {
        properties.add(name, value)
    }
    facts.add(node.key, CjguiUiDocumentNodeFact(node.key, parent, index, node.kind, node.fieldId, node.actionName,
        properties))
    order.add(node.key)
    var childIndex: Int64 = 0
    for (child in node.children) {
        uiDocCollectNode(child, node.key, childIndex, facts, order)
        childIndex += 1
    }
}

/// Human-readable, complete preview of what a file would change. It is a
/// derived view, never an authority: confirm rebuilds this SAME semantic plan
/// from the current accepted document and file before submitting.
public func cjguiUiDocumentDiffLines(acceptedText: String, fileText: String): ArrayList<String> {
    let lines = ArrayList<String>()
    let accepted = CjguiGeneratedUiEncoding.decode(acceptedText)
    let incoming = CjguiGeneratedUiEncoding.decode(fileText)
    if (!accepted.ok || !incoming.ok) {
        lines.add("结构无法解析：accepted=${accepted.reason} file=${incoming.reason}")
        return lines
    }
    let acceptedDefinitions = HashMap<String, CjguiRuntimeCompositionDefinition>()
    let acceptedDefinitionOrder = ArrayList<String>()
    for (payload in accepted.definitions) {
        acceptedDefinitions.add(payload.definition.name, payload.definition)
        acceptedDefinitionOrder.add(payload.definition.name)
    }
    let incomingDefinitions = HashMap<String, CjguiRuntimeCompositionDefinition>()
    let incomingDefinitionOrder = ArrayList<String>()
    for (payload in incoming.definitions) {
        incomingDefinitions.add(payload.definition.name, payload.definition)
        incomingDefinitionOrder.add(payload.definition.name)
    }
    for (name in incomingDefinitionOrder) {
        if (let Some(old) <- acceptedDefinitions.get(name)) {
            let next = incomingDefinitions.get(name).getOrThrow()
            if (uiDocDefinitionSignature(old) != uiDocDefinitionSignature(next)) {
                uiDocDiffDefinition(lines, old, next)
            } else {
                lines.add("保留定义 ${name}")
            }
        } else {
            lines.add("添加定义 ${name}")
        }
    }
    for (name in acceptedDefinitionOrder) {
        if (!incomingDefinitions.contains(name)) {
            lines.add("移除定义 ${name}")
        }
    }

    let acceptedNodes = HashMap<String, CjguiUiDocumentNodeFact>()
    let acceptedOrder = ArrayList<String>()
    if (let Some(root) <- accepted.root) {
        uiDocCollectNode(root, "$root", 0, acceptedNodes, acceptedOrder)
    }
    let incomingNodes = HashMap<String, CjguiUiDocumentNodeFact>()
    let incomingOrder = ArrayList<String>()
    if (let Some(root) <- incoming.root) {
        uiDocCollectNode(root, "$root", 0, incomingNodes, incomingOrder)
    }
    for (key in incomingOrder) {
        let next = incomingNodes.get(key).getOrThrow()
        if (let Some(old) <- acceptedNodes.get(key)) {
            if (old.parent != next.parent) {
                lines.add("移动节点 ${key}：${old.parent} -> ${next.parent}")
            } else if (old.index != next.index) {
                lines.add("重排节点 ${key}：${old.index} -> ${next.index}")
            }
            uiDocDiffField(lines, "  ", "节点 ${key} 种类", old.kind, next.kind)
            uiDocDiffField(lines, "  ", "节点 ${key} 字段", old.fieldId, next.fieldId)
            uiDocDiffField(lines, "  ", "节点 ${key} 动作", old.actionName, next.actionName)
            let names = ArrayList<String>()
            for (name in old.properties.keys()) {
                names.add(name)
            }
            for (name in next.properties.keys()) {
                if (!old.properties.contains(name)) {
                    names.add(name)
                }
            }
            sortStrings(names)
            for (name in names) {
                let before = match (old.properties.get(name)) {
                    case Some(value) => value
                    case None => ""
                }
                let after = match (next.properties.get(name)) {
                    case Some(value) => value
                    case None => ""
                }
                if (!old.properties.contains(name)) {
                    lines.add("  节点 ${key} 新增属性 ${name}=${uiDocDisplayValue(after)}")
                } else if (!next.properties.contains(name)) {
                    lines.add("  节点 ${key} 移除属性 ${name}（原 ${uiDocDisplayValue(before)}）")
                } else if (before != after) {
                    let (beforeText, afterText) = uiDocDisplayPair(before, after)
                    lines.add("  节点 ${key} 属性 ${name}：${beforeText} -> " + "${afterText}")
                }
            }
        } else {
            lines.add("添加节点 ${key}（父 ${next.parent}，位置 ${next.index}，${next.kind}）")
        }
    }
    for (key in acceptedOrder) {
        if (!incomingNodes.contains(key)) {
            let old = acceptedNodes.get(key).getOrThrow()
            lines.add("移除节点 ${key}（父 ${old.parent}）")
        }
    }
    // Same key/same parent but a different sibling ORDER is a real scene
    // change even when every node fact is equal.
    for (key in acceptedOrder) {
        if (!incomingNodes.contains(key)) {
            continue
        }
        let old = acceptedNodes.get(key).getOrThrow()
        let next = incomingNodes.get(key).getOrThrow()
        if (old.parent == next.parent && old.index != next.index) {
            // Already reported above; this loop exists to make the rule explicit
            // for a reorder where no other fact changed.
        }
    }
    lines.add("节点数 ${acceptedOrder.size} -> ${incomingOrder.size}")
    if (!uiDocDiffHasChanges(lines)) {
        // No semantic change: keep the fact list empty. Display text is a
        // presentation concern; callers must never infer change from it.
        lines.clear()
    }
    return lines
}

internal func uiDocDiffHasChanges(lines: ArrayList<String>): Bool {
    for (line in lines) {
        if (!line.startsWith("节点数 ") && !line.startsWith("保留定义 ")) {
            return true
        }
    }
    return false
}

private func uiDocDefinitionSignature(definition: CjguiRuntimeCompositionDefinition): String {
    let builder = StringBuilder()
    builder.append(
        "${uiDocFactValue(definition.name)}|${definition.expandedNodeLimit}|" + "${definition.expandedDepthLimit}")
    for (parameter in definition.parameters) {
        builder.append("|${uiDocParameterFact(parameter)}")
    }
    for (element in definition.elements) {
        builder.append("|${uiDocElementFact(element)}")
    }
    builder.append("|${uiDocTemplateSignature(definition.template)}")
    return builder.toString()
}

// --- preview construction ---------------------------------------------------
