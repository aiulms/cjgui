package cjgui_prototype_host

import std.convert.*

/// 共享的公开版本带投影：旧单会话桥和工作区多区域桥都使用同一组字符串改写，
/// 避免各自维护逐渐漂移的解析器。`base` 由调用方会话/区域唯一决定。
func prototypeBandVersionValue(token: String): Int64 {
    return try { Int64.parse(token) } catch (_: Exception) { -1 }
}

func prototypeBandAdd(base: Int64, raw: Int64): Int64 {
    if (raw < 0) {
        return raw
    }
    return base + raw
}

func prototypeBandFirstLine(text: String, marker: String, base: Int64): String {
    if (!text.startsWith(marker)) {
        return text
    }
    let newline = match (text.indexOf("\n")) {
        case Some(value) => value
        case None => -1
    }
    let first = if (newline < 0) { text } else { text[0..newline] }
    let rest = if (newline < 0) { "" } else { text[newline..] }
    let raw = prototypeBandVersionValue(first[marker.size..])
    if (raw < 0) {
        return text
    }
    return "${marker}${prototypeBandAdd(base, raw)}${rest}"
}

/// 原子 snapshot 内的结构版本与首行 accepted structure 必须同带发布。
func prototypeBandSnapshotPayload(text: String, base: Int64): String {
    let builder = StringBuilder()
    var first = true
    for (line in text.split("\n")) {
        var rewritten = line
        for (prefix in ["ACCEPTED_STRUCTURE_VERSION ", "SNAPSHOT_STRUCTURE STRUCTURE "]) {
            if (line.startsWith(prefix)) {
                let raw = prototypeBandVersionValue(line[prefix.size..])
                if (raw >= 0) {
                    rewritten = "${prefix}${prototypeBandAdd(base, raw)}"
                }
            }
        }
        if (!first) {
            builder.append("\n")
        }
        first = false
        builder.append(rewritten)
    }
    return builder.toString()
}

/// 候选票据的 ACCEPTED_VERSION 是区域结构 accepted 版本，必须同带。
func prototypeBandCandidatePayload(text: String, base: Int64): String {
    let builder = StringBuilder()
    var first = true
    for (line in text.split("\n")) {
        var rewritten = line
        let marker = "ACCEPTED_VERSION "
        if (line.startsWith(marker)) {
            let raw = prototypeBandVersionValue(line[marker.size..])
            if (raw >= 0) {
                rewritten = "${marker}${prototypeBandAdd(base, raw)}"
            }
        }
        if (!first) {
            builder.append("\n")
        }
        first = false
        builder.append(rewritten)
    }
    return builder.toString()
}
