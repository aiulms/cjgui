// 负载消费者的界面控制器：1000 行虚拟集合 + 20 个编辑字段 + 4 张图片 + 计数动作。
// 只使用 SDK 公开组件/样式/事件 API；没有另造编辑状态机（owner 在 domain）。
package cjgui_load_app_application

import cjgui.*
import cjgui_shared_operation_core.*
import cjgui_ohos_transport.*
import std.collection.*
import std.convert.*
import std.time.*
import std.env.*

/// 树数据源（夹具）：两个分组、每组两个叶子。业务只提供结构；展开态与选择由框架控件持有。
class CjguiLoadTreeSource <: CjguiComposableUiTreeDataSource {
    public func childCount(parentKey: String): Int64 {
        return 2
    }
    public func childAt(parentKey: String, index: Int64): CjguiComposableUiTreeNode {
        if (parentKey.size == 0) {
            if (index == 0) { return CjguiComposableUiTreeNode("fiction", "小说类", 1, true) }
            return CjguiComposableUiTreeNode("science", "科学类", 2, true)
        }
        if (parentKey == "fiction") {
            if (index == 0) { return CjguiComposableUiTreeNode("fiction-0", "三体", 3, false) }
            return CjguiComposableUiTreeNode("fiction-1", "球状闪电", 4, false)
        }
        if (index == 0) { return CjguiComposableUiTreeNode("science-0", "时间简史", 5, false) }
        return CjguiComposableUiTreeNode("science-1", "宇宙的琴弦", 6, false)
    }
}

public class CjguiLoadRowSource <: CjguiComposableUiVariableHeightListSource {
    // 行样式同样跟随系统外观：集合的估计行高与行内固定高度必须与文字一起缩放，
    // 否则放大字号后行会被自己的 fixedHeight 裁掉（这正是系统字号最常见的问题）。
    private var appearance: CjguiLoadAppearance
    private var rowHeight: Int64
    public init(appearance!: CjguiLoadAppearance = CjguiLoadAppearance()) {
        this.appearance = appearance
        this.rowHeight = CjguiLoadController.scaledPoints(24, appearance.fontScale)
    }
    public func itemCount(): Int64 { return 1000 }
    public func itemAt(index: Int64): CjguiComposableUiVariableHeightListItem {
        if (index < 0 || index >= 1000) { return CjguiComposableUiVariableHeightListItem.missing() }
        return CjguiComposableUiVariableHeightListItem("row-${index}", index, "负载行 ${index}", 0,
            estimatedHeight: this.rowHeight)
    }
    public func indexForKey(key: String): Int64 {
        let bytes = key.toArray()
        if (bytes.size <= 4) { return -1 }
        var index: Int64 = 4
        var value: Int64 = 0
        while (index < bytes.size) {
            if (bytes[index] < b'0' || bytes[index] > b'9') { return -1 }
            value = value * 10 + Int64(bytes[index] - b'0')
            index += 1
        }
        return if (value >= 0 && value < 1000) { value } else { -1 }
    }
    public func measurementGeneration(): Int64 { return 0 }
    public func estimatedRowHeight(): Int64 { return this.rowHeight }
    /// 系统外观变化时由控制器推进：行内配色与估计行高一起跟随。
    public func updateAppearance(appearance: CjguiLoadAppearance): Unit {
        this.appearance = appearance
        this.rowHeight = CjguiLoadController.scaledPoints(24, appearance.fontScale)
    }
    public func buildRow(item: CjguiComposableUiVariableHeightListItem, isSelected: Bool,
        isFocused: Bool): CjguiComposableUiNode {
        let textColor = if (this.appearance.dark) {
            CjguiComposableUiColor(0.82, 0.86, 0.94, 1.0)
        } else {
            CjguiComposableUiColor(0.20, 0.24, 0.30, 1.0)
        }
        return cjguiComposableText(4000 + item.resourceId, "load-row-${item.key}", item.title,
            cjguiComposableUiStyleWithTextScale(CjguiComposableUiStyle(fixedHeight: 24, fontSize: 12.0,
                textColor: textColor), this.appearance.fontScale))
    }
}

public class CjguiLoadController <: CjguiComposableUiController &
    CjguiComposableUiPointerCaptureVersionProvider & CjguiComposableUiSliderCaptureProvider {
    public static let nodeIdTitle: Int64 = 2
    public static let nodeIdImages: Int64 = 3
    public static let nodeIdList: Int64 = 300
    public static let nodeIdListContent: Int64 = 310
    public static let nodeIdBump: Int64 = 302
    private static let nodeIdBumpActions: Int64 = 303
    private static let nodeIdBumpEnabled: Int64 = 304
    public static let nodeIdStatus: Int64 = 301
    public static let nodeIdsBaseField: Int64 = 200
    // A 类补齐（2026-11-10）：数字输入 + 表单错误提示。它们是**同一份业务事实**
    // （count）的两个投影：输入框写 SET_COUNT，提示行显示 owner 的当前校验事实。
    public static let nodeIdCountInput: Int64 = 950
    public static let nodeIdCountError: Int64 = 951
    public static let nodeIdAutoHeightProbe: Int64 = 955
    public static let nodeIdMinHeightProbe: Int64 = 956
    public static let nodeIdPlainTextProbe: Int64 = 957
    public static let nodeIdSlider: Int64 = 952
    public static let nodeIdProbeScroll: Int64 = 961
    public static let nodeIdFormScroll: Int64 = 970
    public static let nodeIdFormContent: Int64 = 971
    public static let nodeIdGrid: Int64 = 993
    public static let nodeIdPicks: Int64 = 2000
    public static let nodeIdTree: Int64 = 2100
    public static let nodeIdTreeContent: Int64 = 2101

    private let domain: CjguiLoadDomain
    // 系统外观只影响"声明"（配色与度量），不进入业务状态：同一次 buildUi 用它
    // 选出配色并按文字倍率换算盒子度量，domain 的字段/版本/提交口径完全不变。
    private var appearance: CjguiLoadAppearance
    private let listViewport = CjguiComposableUiScrollViewport()
    // 页面滚动视口（实验保留：根级滚动区的内容当前未被 accepted 投影，见 REPORT §9.24）。
    private let pageViewport = CjguiComposableUiScrollViewport()
    private let probeViewport = CjguiComposableUiScrollViewport()
    private let formViewport = CjguiComposableUiScrollViewport()
    private let listState = CjguiComposableUiVirtualListState()
    private let rows: CjguiLoadRowSource
    // 已在场景里体现的外观声明（原始打包值）。系统外观变化时它以"声明变了"的
    // 方式推进 localRevision，让窗口在下一轮正常刷新——不另开一条重建路径。
    private var appliedAppearancePacked: Int64
    private var localRevision: Int64 = 0
    private var statusText: String = "就绪"
    // 最近一次数字输入被业务拒绝时的**owner 事实**（不是控件自造状态）。
    private var countErrorMessage: String = ""
    // 选择项绑定（A 类"选择"）：控件状态归框架的 CjguiSelectFieldBinding，业务值仍归 owner。
    private var levelBindingValue: ?CjguiSelectFieldBinding = None
    // A 类"集合与导航"：树（展开/选择）与多选（集合写回 owner）。
    private let treeSource = CjguiLoadTreeSource()
    private var treeProjection: CjguiComposableUiTreeProjection
    private var treeSelection: CjguiComposableUiTreeSelection
    private let treeState = CjguiComposableUiVirtualListState()
    private let treeViewport = CjguiComposableUiScrollViewport()
    private var applySeq: Int64 = 0
    private var lastApplyUs: Int64 = 0

    public init(domain: CjguiLoadDomain, appearance!: CjguiLoadAppearance = CjguiLoadAppearance()) {
        this.domain = domain
        this.appearance = appearance
        this.rows = CjguiLoadRowSource(appearance: appearance)
        this.treeProjection = CjguiComposableUiTreeProjection(this.treeSource)
        this.treeSelection = CjguiComposableUiTreeSelection(this.treeProjection)
        // 默认展开两组，让叶子在首屏可见（展开态是控件状态，不写 owner）。
        let _ = this.treeProjection.setExpanded("fiction", true)
        let _ = this.treeProjection.setExpanded("science", true)
        this.appliedAppearancePacked = loadAppearancePacked()
    }

    /// 重新读取平台声明；只有**真的变了**才推进 revision（同一值不产生刷新）。
    /// 返回本次是否发生变化。
    private func refreshAppearance(): Bool {
        let packed = loadAppearancePacked()
        if (packed == this.appliedAppearancePacked) {
            return false
        }
        this.appliedAppearancePacked = packed
        this.appearance = loadSystemAppearance()
        this.rows.updateAppearance(this.appearance)
        this.localRevision += 1
        return true
    }

    /// 文字缩放后的整数度量（与核心 cjguiComposableUiScaledPoints 同一取整口径：
    /// 四舍五入到点、永不为 0）。集合视口与估计行高都经这里换算。
    public static func scaledPoints(value: Int64, ratio: Float64): Int64 {
        if (value <= 0) { return value }
        var scale = ratio
        if (scale.isNaN() || scale.isInf() || scale <= 0.0) { scale = 1.0 }
        if (scale < 0.8) { scale = 0.8 }
        if (scale > 2.0) { scale = 2.0 }
        let rounded = Int64(Float64(value) * scale + 0.5)
        return if (rounded < 1) { 1 } else { rounded }
    }

    public func uiSceneVersion(): Int64 {
        let _ = refreshAppearance()
        return localRevision + domain.snapshot().version
    }

    /// 选择控件的唯一绑定：选项是声明，当前值每次从 owner 重新投影。
    private func levelBinding(): CjguiSelectFieldBinding {
        match (this.levelBindingValue) {
            case Some(binding) => return binding
            case None =>
                let options = ArrayList<CjguiSelectOption>([
                    CjguiSelectOption("low", "低", "low"),
                    CjguiSelectOption("mid", "中", "mid"),
                    CjguiSelectOption("high", "高", "high")
                ])
                let binding = CjguiSelectFieldBinding("level", "load-level", "load-level", options,
                    commit: { option => option.enabled })
                this.levelBindingValue = binding
                return binding
        }
    }

    public func buildUi(): CjguiComposableUiNode {
        let _ = refreshAppearance()
        let snapshot = domain.snapshot()
        // 人点和公开写入共用已接受的 owner 选择。列表据此生成行的画面和语义。
        this.treeState.setSelectedKey(snapshot.treeNode)
        // 配色来自系统深色模式声明（frame 同源），度量来自系统文字缩放。两者都只在
        // 这里选一次，随后整棵场景沿用同一份声明，不存在"半个界面换了"的中间态。
        let dark = this.appearance.dark
        let page = this.scaledStyle(CjguiComposableUiStyle(padding: 10, gap: 6,
            background: if (dark) {
                CjguiComposableUiColor(0.06, 0.08, 0.13, 1.0)
            } else {
                CjguiComposableUiColor(0.94, 0.95, 0.97, 1.0)
            }))
        let heading = this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 30, fontSize: 18.0, fontWeight: 700,
            textColor: if (dark) {
                CjguiComposableUiColor(0.95, 0.97, 1.0, 1.0)
            } else {
                CjguiComposableUiColor(0.10, 0.13, 0.18, 1.0)
            }))
        let fieldStyle = this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 34, growX: 1, fontSize: 13.0,
            background: if (dark) {
                CjguiComposableUiColor(0.10, 0.13, 0.20, 1.0)
            } else {
                CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
            },
            border: if (dark) {
                CjguiComposableUiColor(0.30, 0.38, 0.52, 1.0)
            } else {
                CjguiComposableUiColor(0.62, 0.66, 0.72, 1.0)
            }, borderWidth: 1, cornerRadius: 6,
            textColor: if (dark) {
                CjguiComposableUiColor(0.94, 0.96, 1.0, 1.0)
            } else {
                CjguiComposableUiColor(0.12, 0.15, 0.20, 1.0)
            }))

        // 内建控件（分段选择、滑块）默认是浅色常量；框架提供了主题入口
        // （CjguiChoiceGroupStyleTheme / CjguiComposableUiSliderAppearance 都有 fromTheme），
        // 这里把本夹具的语义色组装成一份主题传下去，深色下才不会出现"白底按钮/浅灰轨道"。
        let controlTheme = CjguiComposableUiTheme(
            CjguiComposableUiStyle(padding: 10, gap: 6, background: if (dark) {
                CjguiComposableUiColor(0.06, 0.08, 0.13, 1.0)
            } else {
                CjguiComposableUiColor(0.94, 0.95, 0.97, 1.0)
            }),
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 28, growX: 1, cornerRadius: 6,
                background: if (dark) {
                    CjguiComposableUiColor(0.12, 0.15, 0.22, 1.0)
                } else {
                    CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
                }, border: if (dark) {
                    CjguiComposableUiColor(0.34, 0.40, 0.52, 1.0)
                } else {
                    CjguiComposableUiColor(0.62, 0.66, 0.72, 1.0)
                }, borderWidth: 1)),
            heading,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 26, fontSize: 13.0,
                textColor: if (dark) {
                    CjguiComposableUiColor(0.94, 0.96, 1.0, 1.0)
                } else {
                    CjguiComposableUiColor(0.16, 0.19, 0.24, 1.0)
                })),
            fieldStyle,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 32, growX: 1, fontSize: 13.0,
                background: if (dark) {
                    CjguiComposableUiColor(0.26, 0.42, 0.68, 1.0)
                } else {
                    CjguiComposableUiColor(0.24, 0.48, 0.86, 1.0)
                }, textColor: CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0))))

        let root = cjguiComposableVertical(1, "load-root", page)
        let content = root
        // 外观探针是 ArkTS 覆盖层（y≈4..30vp）；给页面留同高度的顶部间距，避免挡住
        // “计数”字段（消费者布局修正；不改框架主题/默认间距）。
        content.add(cjguiComposableVertical(990, "load-top-inset",
            CjguiComposableUiStyle(fixedHeight: 30, growX: 1)))

        // 表单滚动区（嵌套位置）：键盘弹出后，聚焦低处字段由框架 reveal 滚到
        // 被遮挡上沿之上——A 类"软键盘出现后主要操作仍可达"。根位置不能直接放
        // 滚动区（内容不投影，第 51 轮实测），所以它是竖直根的一个子节点。
        let form = cjguiComposableScrollArea(CjguiLoadController.nodeIdFormScroll, "load-form",
            this.formViewport,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 200, growX: 1, clipsContent: true,
                background: if (dark) {
                    CjguiComposableUiColor(0.08, 0.10, 0.16, 1.0)
                } else {
                    CjguiComposableUiColor(0.97, 0.98, 1.0, 1.0)
                }, border: CjguiComposableUiColor(0.5, 0.55, 0.62, 1.0), borderWidth: 1)))
        let formContent = cjguiComposableVertical(CjguiLoadController.nodeIdFormContent,
            "load-form-content", CjguiComposableUiStyle(gap: 6, growX: 1))
        form.add(formContent)
        // 数字输入：kind INTEGER_INPUT，写入走 owner 的 SET_COUNT；相同样式的文本字段
        // 走 EDIT_FIELD，两者共享同一个 owner 与版本口径。
        content.add(cjguiComposableIntegerInput(CjguiLoadController.nodeIdCountInput, "load-count-input",
            "计数（0–999）", snapshot.count.toString(), CjguiLoadDomain.resourceId, fieldStyle,
            fieldId: "count", operationActionName: "SET_COUNT", displayValueRole: "applied"))
        // 滑块（A 类"滑块"）：值来自 owner（count），拖动由指针事件换算后写 SET_COUNT。
        // 绘制用的 fill/thumb 是静态子节点（框架现状），所以本轮证据以 owner 值与状态行为准。
        if (snapshot.sliderVisible) {
            content.add(cjguiComposableSlider(CjguiLoadController.nodeIdSlider, "load-slider",
                if (snapshot.count >= CjguiLoadDomain.countMinimum && snapshot.count <= CjguiLoadDomain.countMaximum) {
                    snapshot.count
                } else {
                    CjguiLoadDomain.countMinimum
                }, CjguiLoadDomain.countMinimum, CjguiLoadDomain.countMaximum, 1,
                this.scaledStyle(CjguiComposableUiStyle(fixedHeight: if (snapshot.compactSlider) { 20 } else { 32 }, growX: 1, cornerRadius: 4,
                    background: if (dark) {
                        CjguiComposableUiColor(0.10, 0.13, 0.20, 1.0)
                    } else {
                        CjguiComposableUiColor(0.86, 0.89, 0.94, 1.0)
                    })),
                operationActionName: "SET_COUNT", fieldId: "count",
                resourceId: CjguiLoadDomain.resourceId,
                appearance: CjguiComposableUiSliderAppearance.fromTheme(controlTheme)))
        }

        // 选择（分段）：选项由框架控件管理，当前值与写入都归 owner（SET_LEVEL）。
        let level = this.levelBinding()
        level.declare(snapshot.level, enabled: true, theme: Some(controlTheme))
        // 保留同版主题的基础样式和交互态，只覆盖选中态的前景、背景。
        let levelBase = CjguiChoiceGroupStyleTheme.fromTheme(controlTheme)
        let levelInteraction = levelBase.interaction
        let levelStyle = CjguiChoiceGroupStyle(
            container: levelBase.container, button: levelBase.button,
            unmatched: levelBase.unmatched, gap: levelBase.gap, rowGap: levelBase.rowGap,
            interaction: CjguiComposableUiInteractionStyle(
                normal: levelInteraction.normal, hover: levelInteraction.hover,
                pressed: levelInteraction.pressed, focused: levelInteraction.focused,
                disabled: levelInteraction.disabled, checked: levelInteraction.checked,
                selected: CjguiComposableUiPaintStyle(
                    background: Some(if (dark) {
                        CjguiComposableUiColor(0.26, 0.42, 0.68, 1.0)
                    } else {
                        CjguiComposableUiColor(0.20, 0.41, 0.78, 1.0)
                    }),
                    border: levelInteraction.selected.border,
                    borderWidth: levelInteraction.selected.borderWidth,
                    textColor: Some(CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)))))
        // 当前 SDK 的内建级别标题使用固定灰色。让同一语义 id 的字段标题取本页的正文色。
        let levelScope = CjguiComposableUiIdentityScope("load-level")
        let levelLabelStyle = this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 18, fontSize: 12.0,
            textColor: if (dark) {
                controlTheme.body.textColor
            } else {
                CjguiComposableUiColor(0.35, 0.38, 0.44, 1.0)
            }))
        let levelOptions = level.segmentedNode("load-level", "load-level", style: Some(levelStyle))
        let levelGap: Int64 = 4
        let levelSection = cjguiComposableVertical(-1, "load-level-section",
            CjguiComposableUiStyle(gap: levelGap, growX: 1,
                fixedHeight: levelLabelStyle.fixedHeight + levelGap + levelOptions.style.fixedHeight),
            identity: Some(levelScope.local("section")))
        levelSection.add(cjguiComposableText(-1, "load-level-label", "级别（选择）", levelLabelStyle,
            identity: Some(levelScope.local("label"))))
        levelSection.add(levelOptions)
        content.add(levelSection)

        content.add(form)

        // 20 个可编辑字段：同一个 EDIT_FIELD 写入口径，字段序号作为参数。
        var fieldIndex: Int64 = 0
        while (fieldIndex < CjguiLoadDomain.fieldCount) {
            formContent.add(cjguiComposableTextInput(CjguiLoadController.nodeIdsBaseField + fieldIndex,
                "load-field-${fieldIndex}", "字段 ${fieldIndex}", snapshot.fields[fieldIndex],
                CjguiLoadDomain.resourceId, fieldStyle, fieldId: "f${fieldIndex}",
                operationActionName: "EDIT_FIELD", displayValueRole: "applied"))
            fieldIndex += 1
        }


        // 4 张图片（两个 PNG、各自唯一 key/version；路径来自平台发布的资产目录）。
        let assetDir: String = match (getVariable("CJGUI_IMAGE_FIXTURE_DIR")) {
            case Some(dir) => if (dir.size == 0) { "/data/storage/el2/base/haps/entry/files" } else { dir }
            case None => "/data/storage/el2/base/haps/entry/files"
        }
        let imageRow = cjguiComposableHorizontal(CjguiLoadController.nodeIdImages, "load-images",
            CjguiComposableUiStyle(fixedHeight: 54, gap: 8, growX: 1))
        var imageIndex: Int64 = 0
        while (imageIndex < 4) {
            let version = imageIndex % 2 + 1
            imageRow.add(cjguiComposableImage(910 + imageIndex, "load-image-${imageIndex}",
                "${assetDir}/cjgui_image_v${version}.png",
                CjguiComposableUiStyle(fixedWidth: 64, fixedHeight: 54), contentMode: 1,
                imageResourceId: "load-image-key-${imageIndex}", imageResourceVersion: 1))
            imageIndex += 1
        }
        content.add(imageRow)

        // 1000 行虚拟集合（视口 240vp、估计行高 24、overscan 2）。
        content.add(cjguiComposableVariableHeightList(CjguiLoadController.nodeIdList, "load-list",
            CjguiLoadController.nodeIdListContent, listViewport, rows, listState,
            this.rows.estimatedRowHeight(), 0, 2,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 240, growX: 1, cornerRadius: 8, clipsContent: true,
                background: if (dark) {
                    CjguiComposableUiColor(0.09, 0.11, 0.17, 1.0)
                } else {
                    CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
                },
                border: if (dark) {
                    CjguiComposableUiColor(0.28, 0.34, 0.48, 1.0)
                } else {
                    CjguiComposableUiColor(0.68, 0.72, 0.78, 1.0)
                }, borderWidth: 1))))

        let countActions = cjguiComposableHorizontal(CjguiLoadController.nodeIdBumpActions, "load-count-actions",
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 44, growX: 1, gap: 6)))
        countActions.add(cjguiComposableButton(CjguiLoadController.nodeIdBump, "load-bump", "计数加一", "BUMP",
            CjguiLoadDomain.resourceId,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 44, growX: 1, fontSize: 16.0,
                background: CjguiComposableUiColor(0.18, 0.32, 0.52, 1.0),
                textColor: CjguiComposableUiColor(0.96, 0.98, 1.0, 1.0), cornerRadius: 8)),
            enabled: snapshot.bumpEnabled, operationActionName: "BUMP",
            operationResourceId: CjguiLoadDomain.resourceId))
        countActions.add(cjguiComposableButton(CjguiLoadController.nodeIdBumpEnabled, "load-bump-enabled",
            if (snapshot.bumpEnabled) { "暂停计数加一" } else { "恢复计数加一" }, "SET_BUMP_ENABLED",
            CjguiLoadDomain.resourceId,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 44, growX: 1, fontSize: 14.0, cornerRadius: 8,
                background: controlTheme.input.background, textColor: controlTheme.input.textColor,
                border: controlTheme.input.border, borderWidth: controlTheme.input.borderWidth)),
            operationActionName: "SET_BUMP_ENABLED", operationResourceId: CjguiLoadDomain.resourceId))
        content.add(countActions)

        // 滚动区探针（仅夹具）：嵌套位置的滚动区 + 两个固定高度文本，
        // 用来区分"根级滚动区内容不投影"与"滚动区内容普遍不投影"。
        let probeScroll = cjguiComposableScrollArea(CjguiLoadController.nodeIdProbeScroll,
            "load-probe-scroll", this.probeViewport,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 64, growX: 1, clipsContent: true,
                background: if (dark) {
                    CjguiComposableUiColor(0.10, 0.13, 0.20, 1.0)
                } else {
                    CjguiComposableUiColor(0.97, 0.98, 1.0, 1.0)
                }, border: CjguiComposableUiColor(0.5, 0.55, 0.62, 1.0), borderWidth: 1)))
        let probeContent = cjguiComposableVertical(962, "load-probe-scroll-content",
            CjguiComposableUiStyle(gap: 2, growX: 1))
        probeContent.add(cjguiComposableText(963, "load-probe-scroll-a", "滚动区内一行",
            CjguiComposableUiStyle(fixedHeight: 20, fontSize: 12.0,
                textColor: CjguiComposableUiColor(0.2, 0.24, 0.3, 1.0))))
        probeContent.add(cjguiComposableText(964, "load-probe-scroll-b", "滚动区内二行",
            CjguiComposableUiStyle(fixedHeight: 20, fontSize: 12.0,
                textColor: CjguiComposableUiColor(0.2, 0.24, 0.3, 1.0))))
        probeScroll.add(probeContent)
        formContent.add(probeScroll)

        // 表格（grid）探针：只验证"表格能正常消费"（列宽/行文本/表头线/表体），
        // 不把它做成可编辑控件。
        formContent.add(cjguiComposableGrid(CjguiLoadController.nodeIdGrid, "load-grid",
            CjguiGridSpec([110, 90, 90], [
                ["书名", "进度", "读完"],
                ["三体", "40%", "否"],
                ["球状闪电", "75%", "否"]
            ]),
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 96, growX: 1, cornerRadius: 6,
                background: if (dark) {
                    CjguiComposableUiColor(0.10, 0.12, 0.18, 1.0)
                } else {
                    CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
                }, border: CjguiComposableUiColor(0.6, 0.64, 0.7, 1.0), borderWidth: 1)),
            this.scaledStyle(CjguiComposableUiStyle(fontSize: 13.0, textColor: if (dark) {
                CjguiComposableUiColor(0.94, 0.96, 1.0, 1.0)
            } else {
                CjguiComposableUiColor(0.16, 0.19, 0.24, 1.0)
            })),
            CjguiComposableUiStyle(background: CjguiComposableUiColor(0.6, 0.64, 0.7, 1.0)),
            CjguiComposableUiStyle(background: CjguiComposableUiColor(0.72, 0.76, 0.82, 1.0))))

        // 树（A 类"集合与导航"）：展开态归控件，选中把稳定 key 写回 owner（SET_TREE_NODE）。
        // 注意：网格会把子节点 id 从自身 id 顺序分配（993→1014），所以树用 2100 段，避开它。
        let treeListSource = CjguiComposableUiTreeListSource(this.treeProjection, this.treeSelection,
            { row, isSelected, _isFocused =>
                let marker = if (row.isGroup) {
                    if (row.expanded) { "▾ " } else { "▸ " }
                } else {
                    "   "
                }
                cjguiComposableButton(2102 + row.resourceId, "load-tree-${row.key}",
                    "${marker}${row.label}", "TREE_ROW:${row.key}", CjguiLoadDomain.resourceId,
                    this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 26, growX: 1, fontSize: 13.0,
                        background: if (isSelected) {
                            // 选中块随主题：深色用深蓝底配浅字（≥4.5:1），浅色保持浅蓝底配深字。
                            if (dark) {
                                CjguiComposableUiColor(0.26, 0.42, 0.68, 1.0)
                            } else {
                                CjguiComposableUiColor(0.78, 0.86, 0.98, 1.0)
                            }
                        } else if (dark) {
                            CjguiComposableUiColor(0.12, 0.15, 0.22, 1.0)
                        } else {
                            CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
                        }, textColor: if (dark) {
                            CjguiComposableUiColor(0.95, 0.97, 1.0, 1.0)
                        } else {
                            CjguiComposableUiColor(0.16, 0.19, 0.24, 1.0)
                        })))
            })
        // 同版树便捷入口没有 viewport 参数。用同一个树源和固定行列表绑定共享视口，
        // 保留树角色，让共同滚动路由把位移先交给内层。
        let tree = cjguiComposableVirtualList(CjguiLoadController.nodeIdTree, "load-tree",
            CjguiLoadController.nodeIdTreeContent, this.treeViewport, treeListSource, this.treeState, 26, 2, 2,
            this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 120, growX: 1, cornerRadius: 6,
                clipsContent: true, background: if (dark) {
                    CjguiComposableUiColor(0.09, 0.11, 0.17, 1.0)
                } else {
                    CjguiComposableUiColor(0.97, 0.98, 1.0, 1.0)
                }, border: CjguiComposableUiColor(0.66, 0.70, 0.76, 1.0), borderWidth: 1)))
        tree.semanticRole = CJGUI_COMPOSABLE_UI_SEMANTIC_TREE
        formContent.add(tree)

        // 多选探针：三行独立开关，点击切换成员并把集合写回 owner（TOGGLE_PICK）。
        let pickRow = cjguiComposableVertical(CjguiLoadController.nodeIdPicks, "load-picks",
            this.scaledStyle(CjguiComposableUiStyle(gap: 2, growX: 1)))
        let pickLabels = ["候选甲", "候选乙", "候选丙"]
        var pickIndex: Int64 = 0
        while (pickIndex < 3) {
            let key = "p${pickIndex}"
            var selected = false
            for (item in snapshot.picks) {
                if (item == key) { selected = true }
            }
            pickRow.add(cjguiComposableButton(2001 + pickIndex, "load-pick-${pickIndex}",
                "${if (selected) { "☑" } else { "☐" }} ${pickLabels[pickIndex]}", "PICK:${key}",
                CjguiLoadDomain.resourceId,
                this.scaledStyle(CjguiComposableUiStyle(fixedHeight: 28, growX: 1, fontSize: 13.0,
                    background: if (selected) {
                        // 选中块随主题：深色深蓝底配浅字，浅色浅蓝底配深字。
                        if (dark) {
                            CjguiComposableUiColor(0.26, 0.42, 0.68, 1.0)
                        } else {
                            CjguiComposableUiColor(0.78, 0.86, 0.98, 1.0)
                        }
                    } else if (dark) {
                        CjguiComposableUiColor(0.12, 0.15, 0.22, 1.0)
                    } else {
                        CjguiComposableUiColor(1.0, 1.0, 1.0, 1.0)
                    }, textColor: if (dark) {
                        CjguiComposableUiColor(0.95, 0.97, 1.0, 1.0)
                    } else {
                        CjguiComposableUiColor(0.16, 0.19, 0.24, 1.0)
                    }))))
            pickIndex += 1
        }
        formContent.add(pickRow)

        // 自动量高探针（仅夹具）：同一段文字，一个只有字号、一个带 minHeight，
        // 用来区分"鸿蒙完全不自动量高"与"只在无任何高度声明时丢失"。
        formContent.add(cjguiComposableText(CjguiLoadController.nodeIdAutoHeightProbe, "load-auto-height-probe",
            "自动高探针", CjguiComposableUiStyle(fontSize: 13.0, growX: 1,
                textColor: CjguiComposableUiColor(0.30, 0.34, 0.40, 1.0))))
        formContent.add(cjguiComposableText(CjguiLoadController.nodeIdPlainTextProbe, "load-plain-text-probe",
            "无拉伸探针", CjguiComposableUiStyle(fontSize: 13.0,
                textColor: CjguiComposableUiColor(0.30, 0.34, 0.40, 1.0))))
        formContent.add(cjguiComposableText(CjguiLoadController.nodeIdMinHeightProbe, "load-min-height-probe",
            "最小高探针", CjguiComposableUiStyle(fontSize: 13.0, growX: 1, minHeight: 18,
                textColor: CjguiComposableUiColor(0.30, 0.34, 0.40, 1.0))))
        if (this.countErrorMessage.size > 0) {
            // 校验样式取框架的**主题角色**（2026-11-10 新增）：浅色主题给深红、深色主题给亮红，
            // 应用不再自己挑色。夹具没有整套主题，只为这个角色取对应主题即可。
            let validationTheme = if (dark) {
                CjguiComposableUiTheme.beaconDark()
            } else {
                CjguiComposableUiTheme.paperLight()
            }
            formContent.add(cjguiComposableText(CjguiLoadController.nodeIdCountError, "load-count-error",
                this.countErrorMessage, cjguiComposableFormValidationStyle(validationTheme)))
        }

        return root
    }

    /// 把系统文字缩放应用到一条样式声明上（单一换算点，见核心
    /// cjguiComposableUiStyleWithTextScale）。倍率 1.0 时原样返回。
    private func scaledStyle(style: CjguiComposableUiStyle): CjguiComposableUiStyle {
        return cjguiComposableUiStyleWithTextScale(style, this.appearance.fontScale)
    }

    // ---- 公开滑块捕获协议（opt-in）----
    // 版本提供者：owner 版本，捕获期间若版本推进则协议要求重新确认。
    /// owner 修订：= 领域受理的 count 写入数 - 捕获自写数。
    /// 独立写入（外部协议、其它输入入口、按钮/输入框）会让它推进；同一合法捕获
    /// 的自写只走 intent 的输出代次，不动这个修订。
    private var captureSelfWrites: Int64 = 0
    /// 映射修订：只在真实"转移"（轨道起点/长度/手柄厚度/方向）变化时前进一次，
    /// 且不复用；发布前转移后又恢复也会各前进一次。
    private var sliderMappingRevision: Int64 = 1
    /// 已消费的领域转移计数；差异来自转移入口的真实历史（A→B→A 会 +2）。
    private var seenSliderTransitions: Int64 = 0
    private var sliderCaptureTransfer: String = ""
    private var sliderCaptureReceipt: ?CjguiComposableUiSliderCaptureReceipt = None

    public func pointerCaptureVersion(node: CjguiComposableUiLayoutNode): Int64 {
        if (node.nodeId == CjguiLoadController.nodeIdSlider) {
            // 独立受理的 count 写入推进修订；捕获自身按 intent 的写入不计入。
            return this.domain.acceptedCountWrites() - this.captureSelfWrites
        }
        return this.domain.snapshot().version
    }

    // 映射：冻结轨道几何与当前值；revision 每次调用都不同（独立导航/映射转换）。
    public func sliderCaptureMapping(node: CjguiComposableUiLayoutNode): ?CjguiComposableUiSliderCaptureMapping {
        cjguiOhosInfo("CjguiLoad", "mapping probe node=${node.nodeId}")
        if (node.nodeId != CjguiLoadController.nodeIdSlider) { return None }
        // 映射的 value 必须取**已接受的呈现值**（node.value），不能取业务草稿；
        // 外部改写所有者时，框架靠"映射值 vs 读回值"发现变化并拒绝旧捕获。
        let accepted = Int64.tryParse(node.value) ?? CjguiLoadDomain.countMinimum
        let value = if (accepted >= CjguiLoadDomain.countMinimum &&
            accepted <= CjguiLoadDomain.countMaximum) {
            accepted
        } else {
            CjguiLoadDomain.countMinimum
        }
        let thumb = cjguiSliderThumbBounds(node.bounds, value, CjguiLoadDomain.countMinimum,
            CjguiLoadDomain.countMaximum, thumbDiameter: node.pointerControlHandleThickness)
        // 契约：revision 标识一次"转移"，仅当几何或值真正变化时前进；
        // 每次查询都自增会让同一次按压被当作转移变化而拒绝。
        // 转移（transfer）只由几何声明决定：轨道起点/长度、手柄厚度、方向。
        // 手柄位置随值变化，不能算作转移变化，否则同一次按压在业务写入后
        // 就会被判成 slider_mapping_changed 而拒绝提交。
        // 转移只由几何声明决定：轨道起点/长度、手柄厚度、方向；手柄位置随值变化，不算转移。
        // 1) 责任入口维护的真实历史：领域在可见性/紧凑等转移入口累计次数，
        //    即使两次查询之间发生 A→B→A，也会各记一次并在这里各推进一次 revision。
        let transitions = this.domain.sliderTransferTransitions()
        if (transitions > this.seenSliderTransitions) {
            this.sliderMappingRevision += transitions - this.seenSliderTransitions
            this.seenSliderTransitions = transitions
        }
        // 2) 兜底：外部驱动的布局变化（surface 宽度变化）只有已接受场景可见，
        //    在查询时检测并对新转移推进一次；这不代表能观察到查询之间的隐藏 ABA。
        let transfer = "${node.bounds.x},${node.bounds.width},${node.bounds.height},${thumb.width}"
        if (transfer != this.sliderCaptureTransfer) {
            this.sliderCaptureTransfer = transfer
            this.sliderMappingRevision += 1
        }
        // 连续拖动时框架要在业务回调之后读回真实输出；没有 readback 时只能回退到
        // 已接受值，业务已写入的新值会被判成"未按意图写 owner"。
        cjguiOhosInfo("CjguiLoad",
            "mapping revision=${this.sliderMappingRevision} transitions=${this.domain.sliderTransferTransitions()} " +
                "node=${node.nodeId} height=${node.bounds.height} width=${node.bounds.width}")
        return Some(CjguiComposableUiSliderCaptureMapping(this.sliderMappingRevision,
            Float64(node.bounds.x), Float64(node.bounds.width), Float64(thumb.width),
            Float64(thumb.x), value, isVertical: false,
            outputReceipt: this.sliderCaptureReceipt,
            outputReadback: Some({=> this.domain.snapshot().count})))
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        let started = MonoTime.now()
        let snapshot = domain.snapshot()
        var applied = CjguiComposableUiDispatchResult(false)
        if (event.eventKind >= 37 && event.eventKind <= 40) {
            let hasIntent = match (event.sliderCaptureIntent) { case Some(_) => 1; case None => 0 }
            cjguiOhosInfo("CjguiLoad", "ptr kind=${event.eventKind} node=${event.node.nodeId} intent=${hasIntent} x=${event.pointerX}")
        }
        if ((event.eventKind == 37 || event.eventKind == 38 || event.eventKind == 39) &&
            event.node.nodeId == CjguiLoadController.nodeIdSlider) {
            // 先判意图有效性：已失效的意图不得写 owner、不得推进受理计数，
            // 也不得返回伪装成功（回执拒绝无法撤销已发生的业务写入）。
            if (let Some(intent) <- event.sliderCaptureIntent) {
                if (!intent.isCurrent()) {
                    cjguiOhosInfo("CjguiLoad",
                        "capture intent stale kind=${event.eventKind} node=${event.node.nodeId}; owner unchanged")
                    return CjguiComposableUiDispatchResult(false)
                }
            }
            // 滑块拖动：调用框架公开的纯函数把指针 X 换算成值，再走 owner 的 SET_COUNT。
            let bounds = event.node.bounds
            // 有捕获意图时以框架给出的 fraction 为准（含抓住手柄的偏移）；
            // 无意图时沿用功能路径的 pointerX 换算。
            let value = match (event.sliderCaptureIntent) {
                case Some(intent) =>
                    let span = CjguiLoadDomain.countMaximum - CjguiLoadDomain.countMinimum
                    let raw = Float64(CjguiLoadDomain.countMinimum) + intent.fraction() * Float64(span)
                    let rounded = Int64(raw + 0.5)
                    if (rounded < CjguiLoadDomain.countMinimum) { CjguiLoadDomain.countMinimum }
                    else if (rounded > CjguiLoadDomain.countMaximum) { CjguiLoadDomain.countMaximum }
                    else { rounded }
                case None => cjguiSliderValueForPointer(event.pointerX, bounds,
                    CjguiLoadDomain.countMinimum, CjguiLoadDomain.countMaximum, 1)
            }
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("value",
                CjguiSharedOperationValue.integer(Int64(value))))
            let written = domain.executeFromHuman(invoke("SET_COUNT", arguments, snapshot.version))
            if (event.sliderCaptureIntent.isSome() && written.applied) {
                // 捕获自写：只推进输出代次，不推进 owner 修订。
                this.captureSelfWrites += 1
            }
            this.localRevision += 1
            let elapsedUs = (MonoTime.now() - started).toNanoseconds() / 1000
            applySeq += 1
            lastApplyUs = elapsedUs
            statusText = "滑块 ${value}"
            let intentPresent = match (event.sliderCaptureIntent) {
                case Some(_) => 1
                case None => 0
            }
            // 契约：业务写入后必须用同一 value 提交意图回执，核心据此推进
            // outputGeneration；不提交会被判成未按意图写 owner 并取消捕获。
            var receiptState = "none"
            if (let Some(intent) <- event.sliderCaptureIntent) {
                cjguiOhosInfo("CjguiLoad", "commit probe kind=${event.eventKind} current=${intent.isCurrent()} value=${value}")
                match (intent.commit(value)) {
                    case Some(receipt) =>
                        this.sliderCaptureReceipt = Some(receipt)
                        receiptState = "committed"
                    case None => receiptState = "refused"
                }
            }
            cjguiOhosInfo("CjguiLoad",
                "apply seq=${applySeq} kind=${event.eventKind} node=${event.node.nodeId} us=${elapsedUs} " +
                "intent=${intentPresent} kind=${event.node.nodeKind} accepted=${written.applied} slider=${value} " +
                "receipt=${receiptState} version=${domain.snapshot().version}")
            if (receiptState == "refused") {
                // 写入已真实发生、但意图在写入与提交之间失效：不返回成功，让框架撤销捕获。
                cjguiOhosInfo("CjguiLoad", "capture receipt refused kind=${event.eventKind}; reporting not applied")
                return CjguiComposableUiDispatchResult(false)
            }
            let appliedResult = apply(written)
            cjguiOhosInfo("CjguiLoad", "dispatch result kind=${event.eventKind} didApply=${appliedResult.didApply}")
            return appliedResult
        }
        if (event.eventKind == 27 && event.node.actionName.startsWith("TREE_ROW:")) {
            let key = event.node.actionName["TREE_ROW:".size..]
            var toggled = false
            let index = this.treeProjection.indexForKey(key)
            if (index >= 0) {
                let row = this.treeProjection.rowAt(index)
                if (row.isGroup) {
                    toggled = this.treeProjection.setExpanded(key, !row.expanded)
                }
            }
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("value",
                CjguiSharedOperationValue.string(key)))
            let written = domain.executeFromHuman(invoke("SET_TREE_NODE", arguments, snapshot.version))
            if (written.applied) {
                this.treeSelection.click(key, false, false)
            }
            this.localRevision += 1
            let elapsedUs = (MonoTime.now() - started).toNanoseconds() / 1000
            applySeq += 1
            lastApplyUs = elapsedUs
            cjguiOhosInfo("CjguiLoad",
                "apply seq=${applySeq} kind=27 node=${event.node.nodeId} us=${elapsedUs} " +
                "accepted=${written.applied} tree=${key} expanded=${toggled} version=${domain.snapshot().version}")
            return apply(written)
        }
        if (event.eventKind == 27 && event.node.actionName.startsWith("PICK:")) {
            let key = event.node.actionName["PICK:".size..]
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("value",
                CjguiSharedOperationValue.string(key)))
            let written = domain.executeFromHuman(invoke("TOGGLE_PICK", arguments, snapshot.version))
            this.localRevision += 1
            let elapsedUs = (MonoTime.now() - started).toNanoseconds() / 1000
            applySeq += 1
            lastApplyUs = elapsedUs
            cjguiOhosInfo("CjguiLoad",
                "apply seq=${applySeq} kind=27 node=${event.node.nodeId} us=${elapsedUs} " +
                "accepted=${written.applied} pick=${key} version=${domain.snapshot().version}")
            return apply(written)
        }
        let levelHandled = this.levelBinding().applyUiEvent(event)
        let confirmed = this.levelBinding().takeConfirmed()
        if (levelHandled.isSome() || confirmed.isSome()) {
            var wrote = false
            if (let Some(option) <- confirmed) {
                let arguments = ArrayList<CjguiSharedOperationActionArgument>()
                arguments.add(CjguiSharedOperationActionArgument("value",
                    CjguiSharedOperationValue.string(option.value)))
                let written = domain.executeFromHuman(invoke("SET_LEVEL", arguments, snapshot.version))
                applied = apply(written)
                wrote = written.applied
                this.statusText = if (wrote) { "级别 ${option.value}" } else { "级别写入被拒" }
            } else {
                applied = CjguiComposableUiDispatchResult(false)
            }
            this.localRevision += 1
            let elapsedUs = (MonoTime.now() - started).toNanoseconds() / 1000
            applySeq += 1
            lastApplyUs = elapsedUs
            cjguiOhosInfo("CjguiLoad",
                "apply seq=${applySeq} kind=${event.eventKind} node=${event.node.nodeId} us=${elapsedUs} " +
                "accepted=${applied.didApply} wrote=${wrote} version=${domain.snapshot().version}")
            return applied
        }
        if (event.eventKind == 27 && event.node.nodeId == CjguiLoadController.nodeIdBump) {
            applied = apply(domain.executeFromHuman(invoke("BUMP", ArrayList<CjguiSharedOperationActionArgument>(), snapshot.version)))
        } else if (event.eventKind == 27 && event.node.nodeId == CjguiLoadController.nodeIdBumpEnabled) {
            let arguments = ArrayList<CjguiSharedOperationActionArgument>([
                CjguiSharedOperationActionArgument("enabled", CjguiSharedOperationValue.boolean(!snapshot.bumpEnabled))
            ])
            applied = apply(domain.executeFromHuman(invoke("SET_BUMP_ENABLED", arguments, snapshot.version)))
        } else if (event.eventKind == 28 && event.node.nodeId == CjguiLoadController.nodeIdCountInput) {
            // 数字输入：解析失败或越界都由 owner 判定（SET_COUNT 越界即具名拒绝），
            // 失败时把 owner 的拒绝原因投影成一行表单错误，域保持不变。
            var parsed: ?Int64 = None
            try {
                parsed = Some(Int64.parse(event.text))
            } catch (_: Exception) {
                parsed = None
            }
            if (let Some(value) <- parsed) {
                let arguments = ArrayList<CjguiSharedOperationActionArgument>()
                arguments.add(CjguiSharedOperationActionArgument("value",
                    CjguiSharedOperationValue.integer(value)))
                let result = domain.executeFromHuman(invoke("SET_COUNT", arguments, snapshot.version))
                applied = apply(result)
                this.countErrorMessage = if (result.applied) {
                    ""
                } else {
                    "计数需在 ${CjguiLoadDomain.countMinimum}–${CjguiLoadDomain.countMaximum} 之间（当前输入 ${value}）"
                }
            } else {
                applied = CjguiComposableUiDispatchResult(false)
                this.countErrorMessage = "请输入整数（当前输入“${event.text}”）"
            }
        } else if (event.eventKind == 28 && event.node.nodeId >= CjguiLoadController.nodeIdsBaseField &&
            event.node.nodeId < CjguiLoadController.nodeIdsBaseField + CjguiLoadDomain.fieldCount) {
            let fieldIndex = event.node.nodeId - CjguiLoadController.nodeIdsBaseField
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("fieldIndex",
                CjguiSharedOperationValue.integer(fieldIndex)))
            arguments.add(CjguiSharedOperationActionArgument("text",
                CjguiSharedOperationValue.string(event.text)))
            applied = apply(domain.executeFromHuman(invoke("EDIT_FIELD", arguments, snapshot.version)))
        } else {
            return applied
        }
        let elapsedUs = (MonoTime.now() - started).toNanoseconds() / 1000
        applySeq += 1
        lastApplyUs = elapsedUs
        statusText = "已处理 seq ${applySeq}"
        localRevision += 1
        cjguiOhosInfo("CjguiLoad",
            "apply seq=${applySeq} kind=${event.eventKind} node=${event.node.nodeId} us=${elapsedUs} " +
            "accepted=${applied.didApply} version=${domain.snapshot().version}")
        return applied
    }

    private func apply(result: CjguiSharedOperationActionResult): CjguiComposableUiDispatchResult {
        let snapshot = domain.snapshot()
        statusText = if (result.applied) { "已应用 ${result.reason} · 计数 ${snapshot.count}" }
            else { "未应用：${result.reason}" }
        localRevision += 1
        return CjguiComposableUiDispatchResult(result.applied)
    }

    private func invoke(action: String, arguments: ArrayList<CjguiSharedOperationActionArgument>,
        expectedVersion: Int64): CjguiSharedOperationActionInvocation {
        return CjguiSharedOperationActionInvocation(action, expectedVersion,
            ArrayList<Int64>([CjguiLoadDomain.resourceId]), arguments)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        cjguiOhosWarn("CjguiLoad", "reject kind=${eventKind} node=${nodeId}")
        statusText = "输入未应用：事件 ${eventKind} 的原控件已刷新（节点 ${nodeId}）"
        localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}
