// 负载消费者的业务域：20 个可编辑字段 + 一个计数器动作。
// 与书籍清单同一套共同操作契约（context snapshot / action descriptors / 版本），
// 只是字段与动作不同——证明"换业务不换框架"。
package cjgui_load_app_application

import cjgui_shared_operation_core.*
import std.collection.*

public class CjguiLoadSnapshot {
    public let version: Int64
    public let count: Int64
    public let fields: ArrayList<String>
    /// 选择控件的业务值（A 类"选择"证据）：只允许 low/mid/high，由 owner 判定。
    public let level: String
    public let sliderVisible: Bool
    public let compactSlider: Bool
    /// 树当前选中节点（稳定 key）与多选集合（逗号分隔的稳定 key，排序后投影）。
    public let treeNode: String
    public let picks: ArrayList<String>
    public let bumpEnabled: Bool
    public init(version: Int64, count: Int64, fields: ArrayList<String>, level!: String = "low",
        sliderVisible!: Bool = true,
        compactSlider!: Bool = false,
        treeNode!: String = "", picks!: ArrayList<String> = ArrayList<String>(), bumpEnabled!: Bool = true) {
        this.version = version
        this.count = count
        this.fields = fields
        this.level = level
        this.sliderVisible = sliderVisible
        this.compactSlider = compactSlider
        this.treeNode = treeNode
        this.picks = picks
        this.bumpEnabled = bumpEnabled
    }
}

public class CjguiLoadDomain <: CjguiSharedOperationDomain & CjguiSharedOperationChangeDomain {
    public static let resourceId: Int64 = 9950
    public static let fieldCount: Int64 = 20
    // 数字输入的接受范围：业务事实，控制器只把它投影成提示，不复制判断。
    public static let countMinimum: Int64 = 0
    public static let countMaximum: Int64 = 999
    private var versionValue: Int64 = 1
    private var countValue: Int64 = 0
    private var bumpEnabledValue: Bool = true
    /// 受理的 count 写入总数（含捕获自写与外部/其它入口），用于 owner 修订历史。
    private var countAcceptedWrites: Int64 = 0
    public func acceptedCountWrites(): Int64 { return countAcceptedWrites }
    private var sliderVisibleValue: Bool = true
    private var compactSliderValue: Bool = false
    /// 独立映射转移计数：每次滑块布局/导航状态发生变化（可见性、紧凑度等）自增。
    /// 计数发生在**转移入口**，即使两次查询之间 A→B→A 也会各记一次。
    private var sliderTransferTransitionsValue: Int64 = 0
    private var levelValue: String = "low"
    private var treeNodeValue: String = ""
    private var picksValue = ArrayList<String>()
    private var fieldValues = ArrayList<String>()
    private let streamIdentity: String = "load_app_stream_1"
    private var changeLog = ArrayList<CjguiSharedOperationChangeEntry>()

    public init() {
        var index: Int64 = 0
        while (index < CjguiLoadDomain.fieldCount) {
            fieldValues.add("v${index}")
            index += 1
        }
    }

    /// 独立映射转移的真实历史：返回累计转移次数（不复用、不受查询影响）。
    public func sliderTransferTransitions(): Int64 { return sliderTransferTransitionsValue }

    public func snapshot(): CjguiLoadSnapshot {
        return CjguiLoadSnapshot(versionValue, countValue, fieldValues.clone(), level: levelValue,
            sliderVisible: sliderVisibleValue, compactSlider: compactSliderValue,
            treeNode: treeNodeValue, picks: picksValue.clone(), bumpEnabled: bumpEnabledValue)
    }

    public func resourceType(): String { return "load_app" }

    public func contextSnapshot(): CjguiSharedOperationContextSnapshot {
        let fields = ArrayList<CjguiSharedOperationField>()
        fields.add(CjguiSharedOperationField("count", CjguiSharedOperationValue.integer(countValue)))
        fields.add(CjguiSharedOperationField("countAcceptedWrites",
            CjguiSharedOperationValue.integer(countAcceptedWrites)))
        fields.add(CjguiSharedOperationField("bumpEnabled", CjguiSharedOperationValue.boolean(bumpEnabledValue)))
        fields.add(CjguiSharedOperationField("level", CjguiSharedOperationValue.string(levelValue)))
        fields.add(CjguiSharedOperationField("treeNode", CjguiSharedOperationValue.string(treeNodeValue)))
        fields.add(CjguiSharedOperationField("picks", CjguiSharedOperationValue.string(picksJoined())))
        var index: Int64 = 0
        while (index < CjguiLoadDomain.fieldCount) {
            fields.add(CjguiSharedOperationField("f${index}",
                CjguiSharedOperationValue.string(fieldValues[index])))
            index += 1
        }
        return CjguiSharedOperationContextSnapshot(versionValue, "负载夹具", resourceType(),
            ArrayList<CjguiSharedOperationResource>([
                CjguiSharedOperationResource(CjguiLoadDomain.resourceId, "负载", fields)
            ]), streamIdentity: streamIdentity)
    }

    public func actionDescriptors(): ArrayList<CjguiSharedOperationActionDescriptor> {
        return ArrayList<CjguiSharedOperationActionDescriptor>([
            CjguiSharedOperationActionDescriptor("BUMP", "计数加一",
                ArrayList<CjguiSharedOperationParameterDescriptor>(), 1, 1),
            CjguiSharedOperationActionDescriptor("SET_BUMP_ENABLED", "启用或暂停计数加一",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("enabled", "BOOLEAN", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("SET_TREE_NODE", "设置树节点",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("value", "STRING", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("TOGGLE_PICK", "切换多选",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("value", "STRING", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("SET_LEVEL", "设置级别",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("value", "STRING", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("SET_COUNT", "设置计数",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("value", "INTEGER", true)
                ]), 1, 1),
            CjguiSharedOperationActionDescriptor("TOGGLE_SLIDER", "显示/隐藏滑块", ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0),
            CjguiSharedOperationActionDescriptor("COMPACT_ON", "紧凑布局", ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0),
            CjguiSharedOperationActionDescriptor("COMPACT_OFF", "常规布局", ArrayList<CjguiSharedOperationParameterDescriptor>(), 0, 0),
            CjguiSharedOperationActionDescriptor("EDIT_FIELD", "编辑字段",
                ArrayList<CjguiSharedOperationParameterDescriptor>([
                    CjguiSharedOperationParameterDescriptor("fieldIndex", "INTEGER", true),
                    CjguiSharedOperationParameterDescriptor("text", "STRING", true)
                ]), 1, 1)
        ])
    }

    public func executeFromHuman(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    public func executeFromExternal(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        return execute(invocation)
    }

    private func accepted(before: Int64, reason: String): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(true, false, before, versionValue, reason)
    }

    private func rejected(before: Int64, conflict: Bool, reason: String): CjguiSharedOperationActionResult {
        return CjguiSharedOperationActionResult(false, conflict, before, versionValue, reason)
    }

    /// 显式紧凑开关（独立映射转移入口；紧凑布局经统一 owner 入口推进）。
    public func setCompactSlider(compact: Bool): Bool {
        if (compactSliderValue == compact) { return false }
        compactSliderValue = compact
        sliderTransferTransitionsValue += 1
        versionValue += 1
        return true
    }

    /// 显式可见性开关（独立映射转移入口；公开 TOGGLE_SLIDER 与装置共用）。
    public func setSliderVisible(visible: Bool): Bool {
        if (sliderVisibleValue == visible) { return false }
        sliderVisibleValue = visible
        sliderTransferTransitionsValue += 1
        versionValue += 1
        return true
    }

    private func execute(invocation: CjguiSharedOperationActionInvocation): CjguiSharedOperationActionResult {
        let before = versionValue
        if (invocation.expectedVersion != before) {
            return rejected(before, true, "version_conflict")
        }
        if (invocation.actionName == "BUMP") {
            if (!bumpEnabledValue) {
                return rejected(before, false, "bump_disabled")
            }
            countValue += 1
            countAcceptedWrites += 1
            versionValue += 1
            return accepted(before, "counted")
        }
        if (invocation.actionName == "SET_BUMP_ENABLED") {
            for (argument in invocation.arguments) {
                if (argument.name == "enabled" && argument.value.valueType == "BOOLEAN") {
                    let enabled = argument.value.booleanValue
                    if (bumpEnabledValue != enabled) {
                        bumpEnabledValue = enabled
                        versionValue += 1
                    }
                    return accepted(before, if (enabled) { "bump_enabled" } else { "bump_disabled" })
                }
            }
            return rejected(before, false, "invalid_parameters")
        }
        if (invocation.actionName == "SET_TREE_NODE") {
            var value = ""
            for (argument in invocation.arguments) {
                if (argument.name == "value" && argument.value.valueType == "STRING") {
                    value = argument.value.stringValue
                }
            }
            if (value.size == 0 || value.size > 32) {
                return rejected(before, false, "tree_node_invalid")
            }
            treeNodeValue = value
            versionValue += 1
            return accepted(before, "tree_node_set")
        }
        if (invocation.actionName == "TOGGLE_PICK") {
            var value = ""
            for (argument in invocation.arguments) {
                if (argument.name == "value" && argument.value.valueType == "STRING") {
                    value = argument.value.stringValue
                }
            }
            if (value.size == 0 || value.size > 32) {
                return rejected(before, false, "pick_invalid")
            }
            var index = 0
            var found = -1
            while (index < picksValue.size) {
                if (picksValue[index] == value) { found = index }
                index += 1
            }
            if (found >= 0) {
                picksValue.remove(at: found)
            } else {
                picksValue.add(value)
            }
            versionValue += 1
            return accepted(before, "pick_toggled")
        }
        if (invocation.actionName == "SET_LEVEL") {
            var level = ""
            for (argument in invocation.arguments) {
                if (argument.name == "value" && argument.value.valueType == "STRING") {
                    level = argument.value.stringValue
                }
            }
            if (level != "low" && level != "mid" && level != "high") {
                return rejected(before, false, "level_out_of_set")
            }
            levelValue = level
            versionValue += 1
            return accepted(before, "level_set")
        }
        if (invocation.actionName == "SET_COUNT") {
            // 数字输入的唯一写入通道：范围由 owner 判定（演示表单错误的**业务**来源，
            // 不是控件自己造状态）。越界具名拒绝，域不变。
            var value: Int64 = -1
            for (argument in invocation.arguments) {
                if (argument.name == "value" && argument.value.valueType == "INTEGER") {
                    value = argument.value.integerValue
                }
            }
            if (value < CjguiLoadDomain.countMinimum || value > CjguiLoadDomain.countMaximum) {
                return rejected(before, false, "count_out_of_range")
            }
            countValue = value
            countAcceptedWrites += 1
            versionValue += 1
            return accepted(before, "count_set")
        }
        if (invocation.actionName == "COMPACT_ON") {
            setCompactSlider(true)
            return accepted(before, "compact_on")
        }
        if (invocation.actionName == "COMPACT_OFF") {
            setCompactSlider(false)
            return accepted(before, "compact_off")
        }
        if (invocation.actionName == "TOGGLE_SLIDER") {
            // 公开动作与显式 setter 共用同一可见性转移入口：真实变化才推进
            // 转移计数与版本，不在这里复制第二套状态机写法。
            setSliderVisible(!sliderVisibleValue)
            return accepted(before, if (sliderVisibleValue) { "slider_shown" } else { "slider_hidden" })
        }
        if (invocation.actionName == "EDIT_FIELD") {
            var fieldIndex: Int64 = -1
            var text = ""
            var hasText = false
            for (argument in invocation.arguments) {
                if (argument.name == "fieldIndex" && argument.value.valueType == "INTEGER") {
                    fieldIndex = argument.value.integerValue
                }
                if (argument.name == "text" && argument.value.valueType == "STRING") {
                    text = argument.value.stringValue
                    hasText = true
                }
            }
            if (fieldIndex < 0 || fieldIndex >= CjguiLoadDomain.fieldCount || !hasText) {
                return rejected(before, false, "invalid_parameters")
            }
            if (text.size > 32) {
                return rejected(before, false, "field_too_long")
            }
            fieldValues[fieldIndex] = text
            versionValue += 1
            return accepted(before, "field_changed")
        }
        return rejected(before, false, "unknown_action")
    }

    private func picksJoined(): String {
        // ArrayList -> Array 再 join：String.join 只吃定长数组。
        var parts = ArrayList<String>()
        for (item in picksValue) { parts.add(item) }
        return String.join(parts.toArray(), delimiter: ",")
    }

    public func changesSince(sinceVersion: Int64, resourceFilter: ArrayList<Int64>,
        expectedStreamIdentity: String): CjguiSharedOperationChanges {
        let resync = (expectedStreamIdentity.size > 0 && expectedStreamIdentity != streamIdentity) ||
            sinceVersion < 0 || sinceVersion > versionValue
        return CjguiSharedOperationChanges(sinceVersion, versionValue, streamIdentity, resync,
            ArrayList<CjguiSharedOperationChangeEntry>())
    }
}
