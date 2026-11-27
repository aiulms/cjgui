// 书籍清单的界面控制器：只依赖 SDK 公开的组件/样式/事件 API。
//
// 布局与设置示例不同：横向标题栏 + 两列信息 + 有界滚动列表；业务字段是
// 书名/进度/读完，动作是 ADVANCE，三者都由同一个 owner 执行。
package cjgui_reading_list_application

import cjgui.*
import cjgui_shared_operation_core.*
import cjgui_ohos_transport.cjguiOhosInfo
import std.time.*
import std.collection.*

public class CjguiReadingController <: CjguiComposableUiController {
    public static let nodeIdTitle: Int64 = 101
    public static let nodeIdAdvance: Int64 = 102
    public static let nodeIdFinished: Int64 = 103
    public static let nodeIdStatus: Int64 = 104
    public static let nodeIdList: Int64 = 105

    private let domain: CjguiReadingDomain
    private let listViewport = CjguiComposableUiScrollViewport()
    private var localRevision: Int64 = 0
    private var statusText: String = "就绪"

    public init(domain: CjguiReadingDomain) {
        this.domain = domain
    }

    public func uiSceneVersion(): Int64 {
        return localRevision + domain.snapshot().version
    }

    public func buildUi(): CjguiComposableUiNode {
        let snapshot = domain.snapshot()
        let page = CjguiComposableUiStyle(padding: 12, gap: 8,
            background: CjguiComposableUiColor(0.10, 0.08, 0.06, 1.0))
        let heading = CjguiComposableUiStyle(fixedHeight: 34, fontSize: 22.0, fontWeight: 700,
            textColor: CjguiComposableUiColor(1.0, 0.90, 0.72, 1.0))
        let body = CjguiComposableUiStyle(fixedHeight: 26, fontSize: 15.0,
            textColor: CjguiComposableUiColor(0.96, 0.94, 0.90, 1.0))
        let field = CjguiComposableUiStyle(fixedHeight: 48, growX: 1, fontSize: 18.0,
            background: CjguiComposableUiColor(0.16, 0.13, 0.10, 1.0),
            border: CjguiComposableUiColor(0.45, 0.36, 0.24, 1.0), borderWidth: 1,
            cornerRadius: 10, textColor: CjguiComposableUiColor(1.0, 0.97, 0.92, 1.0))
        let action = CjguiComposableUiStyle(fixedWidth: 132, fixedHeight: 48, fontSize: 17.0,
            background: CjguiComposableUiColor(0.42, 0.26, 0.10, 1.0),
            border: CjguiComposableUiColor(0.72, 0.50, 0.22, 1.0), borderWidth: 1,
            cornerRadius: 10, textColor: CjguiComposableUiColor(1.0, 0.96, 0.88, 1.0))

        let root = cjguiComposableVertical(1, "reading-root", page)
        let header = cjguiComposableHorizontal(2, "reading-header",
            CjguiComposableUiStyle(fixedHeight: 34, gap: 10))
        header.add(cjguiComposableText(3, "reading-title", "书籍清单", heading))
        header.add(cjguiComposableText(4, "reading-range", "进度 ${snapshot.progress}%",
            CjguiComposableUiStyle(fixedHeight: 34, fontSize: 16.0,
                textColor: CjguiComposableUiColor(0.86, 0.78, 0.62, 1.0))))
        root.add(header)
        root.add(cjguiComposableTextInput(CjguiReadingController.nodeIdTitle, "reading-field-title",
            "书名", snapshot.title, CjguiReadingDomain.resourceId, field,
            fieldId: "title", operationActionName: "EDIT_TITLE", displayValueRole: "applied"))
        let actionRow = cjguiComposableHorizontal(5, "reading-action-row",
            CjguiComposableUiStyle(fixedHeight: 48, gap: 10))
        actionRow.add(cjguiComposableButton(CjguiReadingController.nodeIdAdvance, "reading-advance",
            "推进 10%", "ADVANCE", CjguiReadingDomain.resourceId, action,
            enabled: !snapshot.finished && snapshot.progress < 100))
        actionRow.add(cjguiComposableBooleanInput(CjguiReadingController.nodeIdFinished, "reading-finished",
            "读完", snapshot.finished, CjguiReadingDomain.resourceId,
            CjguiComposableUiStyle(fixedHeight: 48, growX: 1, fontSize: 16.0,
                textColor: CjguiComposableUiColor(0.96, 0.94, 0.90, 1.0)),
            fieldId: "finished", operationActionName: "SET_FINISHED", displayValueRole: "applied"))
        root.add(actionRow)
        root.add(cjguiComposableText(CjguiReadingController.nodeIdStatus, "reading-status", statusText,
            CjguiComposableUiStyle(fixedHeight: 24, fontSize: 13.0,
                textColor: CjguiComposableUiColor(0.80, 0.74, 0.64, 1.0))))
        // 不同的呈现：有界滚动列表（12 行静态书目摘要），与设置示例的卡片/表格布局区分。
        let list = cjguiComposableScrollArea(CjguiReadingController.nodeIdList, "reading-list", listViewport,
            CjguiComposableUiStyle(fixedHeight: 220, growX: 1, cornerRadius: 10, clipsContent: true,
                background: CjguiComposableUiColor(0.14, 0.11, 0.09, 1.0),
                border: CjguiComposableUiColor(0.40, 0.32, 0.20, 1.0), borderWidth: 1))
        let content = cjguiComposableVertical(6, "reading-list-content",
            CjguiComposableUiStyle(padding: 8, gap: 4, growX: 1))
        var index: Int64 = 0
        while (index < 12) {
            content.add(cjguiComposableText(7 + index, "reading-row-${index}",
                "第 ${index + 1} 本 · 待读清单示例条目", body))
            index += 1
        }
        list.add(content)
        root.add(list)
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        // 输入延迟诊断：应用内处理耗时（微秒）与得到的业务版本；只读诊断，不影响业务。
        let applyStarted = MonoTime.now()
        let snapshot = domain.snapshot()
        if (event.eventKind == 27 && event.node.nodeId == CjguiReadingController.nodeIdAdvance) {
            let applied = apply(domain.executeFromHuman(invoke("ADVANCE", ArrayList<CjguiSharedOperationActionArgument>(), snapshot.version)))
            let elapsed = (MonoTime.now() - applyStarted).toNanoseconds() / 1000
            cjguiOhosInfo("CjguiReading", "apply kind=27 us=${elapsed} version=${domain.snapshot().version}")
            return applied
        }
        if (event.eventKind == 27) {
            if (event.node.nodeId == CjguiReadingController.nodeIdAdvance) {
                return apply(domain.executeFromHuman(invoke("ADVANCE", ArrayList<CjguiSharedOperationActionArgument>(), snapshot.version)))
            }
        }
        if (event.eventKind == 28 && event.node.nodeId == CjguiReadingController.nodeIdTitle) {
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string(event.text)))
            return apply(domain.executeFromHuman(invoke("EDIT_TITLE", arguments, snapshot.version)))
        }
        if (event.eventKind == 29 && event.node.nodeId == CjguiReadingController.nodeIdFinished) {
            let arguments = ArrayList<CjguiSharedOperationActionArgument>()
            arguments.add(CjguiSharedOperationActionArgument("value",
                CjguiSharedOperationValue.boolean(event.text == "true")))
            return apply(domain.executeFromHuman(invoke("SET_FINISHED", arguments, snapshot.version)))
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        statusText = "输入未应用：事件 ${eventKind} 的原控件已刷新（节点 ${nodeId}）"
        localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    private func invoke(action: String, arguments: ArrayList<CjguiSharedOperationActionArgument>,
        expectedVersion: Int64): CjguiSharedOperationActionInvocation {
        return CjguiSharedOperationActionInvocation(action, expectedVersion,
            ArrayList<Int64>([CjguiReadingDomain.resourceId]), arguments)
    }

    private func apply(result: CjguiSharedOperationActionResult): CjguiComposableUiDispatchResult {
        if (result.applied) {
            statusText = "已应用 ${result.reason} · 进度 ${domain.snapshot().progress}%"
        } else {
            statusText = "未应用：${result.reason}"
        }
        localRevision += 1
        return CjguiComposableUiDispatchResult(result.applied)
    }
}
