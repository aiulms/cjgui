// 书籍清单：鸿蒙 SDK 包外消费者的业务域（与设置示例完全不同的字段/规则/布局）。
//
// 这份代码只使用 SDK 里的公开 API：共同操作契约（CjguiSharedOperationDomain /
// CjguiSharedOperationChangeDomain）与状态文件读写；不引用任何平台 native 符号。
package cjgui_reading_list_application

import cjgui_shared_operation_core.*
import std.collection.*
import std.fs.*

public class CjguiReadingSnapshot {
    public let version: Int64
    public let title: String
    public let progress: Int64
    public let finished: Bool
    public init(version: Int64, title: String, progress: Int64, finished: Bool) {
        this.version = version
        this.title = title
        this.progress = progress
        this.finished = finished
    }
}

/// 书籍状态文件：应用私有目录里的普通文本，整份校验；写入先写临时文件再原子替换，
/// 失败时旧文件与内存状态都不变（与 SDK 示例同一套有界/校验/原子写法）。
public class CjguiReadingStateStore {
    public static let format: String = "CJGUI_READING_STATE"
    public static let formatVersion: Int64 = 1
    public static let maximumBytes: Int64 = 8192
    private static let maximumTextBytes: Int64 = 256

    public var lastReason: String = "reading_state_not_loaded"

    public func load(path: String): ?CjguiReadingSnapshot {
        if (path.size == 0) {
            lastReason = "reading_state_no_path"
            return None
        }
        if (!exists(path)) {
            lastReason = "reading_state_not_found"
            return None
        }
        var payload = ""
        try (file = File(path, OpenMode.Read)) {
            let declared = file.length
            if (declared < 0 || declared > CjguiReadingStateStore.maximumBytes) {
                lastReason = "reading_state_too_large"
                return None
            }
            let chunk = Array<Byte>(1024, repeat: 0)
            let bytes = ArrayList<Byte>()
            while (true) {
                let count = file.read(chunk)
                if (count <= 0) {
                    break
                }
                if (bytes.size + count > CjguiReadingStateStore.maximumBytes) {
                    lastReason = "reading_state_too_large"
                    return None
                }
                for (index in 0..count) {
                    bytes.add(chunk[index])
                }
            }
            payload = String.fromUtf8(bytes.toArray())
        } catch (_) {
            lastReason = "reading_state_read_failed"
            return None
        }
        return decode(payload)
    }

    public func save(path: String, snapshot: CjguiReadingSnapshot): Bool {
        if (path.size == 0) {
            lastReason = "reading_state_no_path"
            return false
        }
        let payload = encode(snapshot)
        if (payload.size > CjguiReadingStateStore.maximumBytes) {
            lastReason = "reading_state_too_large"
            return false
        }
        let target = Path(path)
        try {
            let temporaryDirectory = Directory.createTemp(target.parent)
            let temporaryPath = temporaryDirectory.join("cjgui-reading-state")
            try {
                File.writeTo(temporaryPath, payload.toArray())
                rename(temporaryPath, to: target, overwrite: true)
                let _ = removeIfExists(temporaryDirectory, recursive: true)
                lastReason = "reading_state_saved"
                return true
            } catch (_) {
                try {
                    let _ = removeIfExists(temporaryDirectory, recursive: true)
                } catch (_) {}
                lastReason = "reading_state_write_failed"
                return false
            }
        } catch (_) {
            lastReason = "reading_state_temporary_failed"
            return false
        }
    }

    private func encode(snapshot: CjguiReadingSnapshot): String {
        let builder = StringBuilder()
        builder.append("${CjguiReadingStateStore.format} ${CjguiReadingStateStore.formatVersion}\n")
        builder.append("VERSION ${snapshot.version}\n")
        builder.append("TITLE ${CjguiReadingStateStore.encodeHex(snapshot.title)}\n")
        builder.append("PROGRESS ${snapshot.progress}\n")
        builder.append("FINISHED ${if (snapshot.finished) { 1 } else { 0 }}\n")
        builder.append("END\n")
        return builder.toString()
    }

    private func decode(payload: String): ?CjguiReadingSnapshot {
        let lines = payload.split("\n")
        var lineCount = lines.size
        // encode 以 "END\n" 结束：split 后末行恒为空串，按"尾行空则归一"处理，
        // 不写死行数（否则 save 写出的文件永远读不回，重开静默重置）。
        if (lineCount > 0 && lines[lineCount - 1].size == 0) {
            lineCount -= 1
        }
        // encode 的形状：format / VERSION / TITLE / PROGRESS / FINISHED / END（6 行）。
        if (lineCount != 6 || lines[5] != "END") {
            lastReason = "reading_state_shape_invalid"
            return None
        }
        if (lines[0] != "${CjguiReadingStateStore.format} ${CjguiReadingStateStore.formatVersion}") {
            lastReason = "reading_state_format_unsupported"
            return None
        }
        var version: ?Int64 = None
        var title: ?String = None
        var progress: ?Int64 = None
        var finished: ?Bool = None
        for (index in 1..5) {
            let line = lines[index]
            if (let Some(space) <- line.indexOf(" ")) {
                let key = line[0..space]
                let value = line[space + 1..line.size]
                match (key) {
                    case "VERSION" => version = CjguiReadingStateStore.parseBounded(value, 1, Int64.Max)
                    case "TITLE" => title = CjguiReadingStateStore.decodeHex(value)
                    case "PROGRESS" => progress = CjguiReadingStateStore.parseBounded(value, 0, 100)
                    case "FINISHED" =>
                        if (value == "0") {
                            finished = Some(false)
                        } else if (value == "1") {
                            finished = Some(true)
                        } else {
                            finished = None
                        }
                    case _ =>
                        lastReason = "reading_state_field_unknown"
                        return None
                }
            } else {
                lastReason = "reading_state_field_invalid"
                return None
            }
        }
        if (let Some(v) <- version) {
            if (let Some(t) <- title) {
                if (let Some(p) <- progress) {
                    if (let Some(f) <- finished) {
                        lastReason = "reading_state_loaded"
                        return Some(CjguiReadingSnapshot(v, t, p, f))
                    }
                }
            }
        }
        lastReason = "reading_state_field_missing"
        return None
    }

    private static func parseBounded(text: String, minimum: Int64, maximum: Int64): ?Int64 {
        if (text.size == 0 || text.size > 19) { return None }
        var value: Int64 = 0
        for (byte in text.toArray()) {
            if (byte < b'0' || byte > b'9') { return None }
            value = value * 10 + Int64(byte - b'0')
        }
        if (value < minimum || value > maximum) { return None }
        return Some(value)
    }

    private static func encodeHex(value: String): String {
        let digits = ["0", "1", "2", "3", "4", "5", "6", "7", "8", "9", "A", "B", "C", "D", "E", "F"]
        let result = StringBuilder()
        for (byte in value) {
            let numeric = Int64(byte)
            result.append(digits[numeric / 16])
            result.append(digits[numeric % 16])
        }
        return result.toString()
    }

    private static func decodeHex(value: String): ?String {
        if (value.size == 0 || value.size % 2 != 0 || value.size > maximumTextBytes * 2) {
            return None
        }
        let source = value.toArray()
        let bytes = ArrayList<Byte>()
        var index: Int64 = 0
        while (index < source.size) {
            if (let Some(high) <- CjguiReadingStateStore.hexNibble(source[index])) {
                if (let Some(low) <- CjguiReadingStateStore.hexNibble(source[index + 1])) {
                    bytes.add(UInt8(high * 16 + low))
                    index += 2
                    continue
                }
            }
            return None
        }
        try {
            return Some(String.fromUtf8(bytes.toArray()))
        } catch (_) {
            return None
        }
    }

    private static func hexNibble(byte: Byte): ?Int64 {
        if (byte >= b'0' && byte <= b'9') { return Some(Int64(byte - b'0')) }
        if (byte >= b'A' && byte <= b'F') { return Some(Int64(byte - b'A') + 10) }
        if (byte >= b'a' && byte <= b'f') { return Some(Int64(byte - b'a') + 10) }
        return None
    }
}

/// 唯一业务入口：人的输入与外部调用走同一条规则。
public class CjguiReadingDomain <: CjguiSharedOperationDomain & CjguiSharedOperationChangeDomain {
    public static let resourceId: Int64 = 9900
    public static let titleMaxUnits: Int64 = 24

    private var versionValue: Int64 = 1
    private var titleValue: String = "三体"
    private var progressValue: Int64 = 0
    private var finishedValue: Bool = false
    private let streamIdentity: String = "reading_list_stream_1"
    private var changeLog = ArrayList<CjguiSharedOperationChangeEntry>()
    private let statePath: Option<String>
    private let stateStore = CjguiReadingStateStore()
    public var lastPersistReason: String = "reading_state_not_configured"

    public init(persistPath!: Option<String> = None) {
        this.statePath = persistPath
        match (persistPath) {
            case Some(path) =>
                match (this.stateStore.load(path)) {
                    case Some(saved) =>
                        this.versionValue = saved.version
                        this.titleValue = saved.title
                        this.progressValue = saved.progress
                        this.finishedValue = saved.finished
                    case None => ()
                }
                this.lastPersistReason = this.stateStore.lastReason
            case None => ()
        }
    }

    public func snapshot(): CjguiReadingSnapshot {
        return CjguiReadingSnapshot(versionValue, titleValue, progressValue, finishedValue)
    }

    public func resourceType(): String { return "reading_list" }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        return CjguiSharedOperationContextSnapshot(versionValue, "书籍清单", resourceType(),
            ArrayList<CjguiSharedOperationResource>([
                CjguiSharedOperationResource(CjguiReadingDomain.resourceId, "书籍",
                    ArrayList<CjguiSharedOperationField>([
                        CjguiSharedOperationField("title", CjguiSharedOperationValue.string(titleValue)),
                        CjguiSharedOperationField("progress", CjguiSharedOperationValue.integer(progressValue)),
                        CjguiSharedOperationField("finished", CjguiSharedOperationValue.boolean(finishedValue))
                    ]))
            ]), streamIdentity: streamIdentity)
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        return ArrayList<CjguiSharedOperationActionDescriptor>([
            CjguiSharedOperationActionDescriptor("ADVANCE", "推进阅读进度",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 1, 1),
            CjguiSharedOperationActionDescriptor("EDIT_TITLE", "编辑书名",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("text", "STRING", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("SET_FINISHED", "设置读完",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("value", "BOOLEAN", true)
                ]), 1, 1)
        ])
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    public func changesSince(sinceVersion: Int64, resourceFilter: ArrayList<Int64>,
        expectedStreamIdentity: String): CjguiSharedOperationChanges {
        if ((expectedStreamIdentity.size > 0 && expectedStreamIdentity != streamIdentity) || sinceVersion < 0 ||
            sinceVersion > versionValue) {
            return CjguiSharedOperationChanges(sinceVersion, versionValue, streamIdentity, true,
                ArrayList<CjguiSharedOperationChangeEntry>())
        }
        let changes = ArrayList<CjguiSharedOperationChangeEntry>()
        for (entry in changeLog) {
            if (entry.version > sinceVersion && (resourceFilter.size == 0 ||
                resourceFilter[0] == CjguiReadingDomain.resourceId)) {
                changes.add(entry)
            }
        }
        return CjguiSharedOperationChanges(sinceVersion, versionValue, streamIdentity, false, changes)
    }

    private func execute(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = versionValue
        if (invocation.expectedVersion != before) {
            return CjguiSharedOperationActionResult(false, true, before, before, "version_conflict")
        }
        match (invocation.actionName) {
            case "ADVANCE" =>
                if (finishedValue) { return CjguiSharedOperationActionResult(false, false, before, before, "book_finished") }
                if (progressValue >= 100) {
                    return CjguiSharedOperationActionResult(false, false, before, before, "progress_complete")
                }
                progressValue = if (progressValue + 10 > 100) { 100 } else { progressValue + 10 }
                versionValue += 1
                recordChange("progress_advanced")
            case "EDIT_TITLE" =>
                let text = match (invocation.arguments.size > 0) {
                    case true => invocation.arguments[0].value.stringValue
                    case false => ""
                }
                let trimmed = readingTrim(text)
                let units = readingScalarCount(trimmed)
                if (units < 1 || units > CjguiReadingDomain.titleMaxUnits) {
                    return CjguiSharedOperationActionResult(false, false, before, before, "title_out_of_range")
                }
                titleValue = trimmed
                versionValue += 1
                recordChange("title_changed")
            case "SET_FINISHED" =>
                let next = match (invocation.arguments.size > 0) {
                    case true => invocation.arguments[0].value.booleanValue
                    case false => false
                }
                finishedValue = next
                versionValue += 1
                recordChange("finished_changed")
            case _ => return CjguiSharedOperationActionResult(false, false, before, before, "invalid_action")
        }
        return CjguiSharedOperationActionResult(true, false, before, versionValue, "applied")
    }

    private func recordChange(kind: String): Unit {
        changeLog.add(CjguiSharedOperationChangeEntry(versionValue, CjguiReadingDomain.resourceId, kind))
        match (statePath) {
            case Some(path) =>
                let _ = stateStore.save(path, snapshot())
                lastPersistReason = stateStore.lastReason
            case None => lastPersistReason = "reading_state_not_configured"
        }
    }

    private func readingTrim(value: String): String {
        var start: Int64 = 0
        var end: Int64 = value.size
        let bytes = value.toArray()
        while (start < end && bytes[start] == b' ') { start += 1 }
        while (end > start && bytes[end - 1] == b' ') { end -= 1 }
        return value[start..end]
    }

    private func readingScalarCount(value: String): Int64 {
        var count: Int64 = 0
        for (rune in value.runes()) {
            let _ = rune
            count += 1
        }
        return count
    }
}
