/// Thin Windows mixed-form consumer: the handwritten section and the runtime
/// generated region share one notification-threshold owner, one field
/// declaration set and one action set. External clients use the public
/// generated-UI protocol; this application only wires the existing adapters.
package __CJGUI_APP_NAME__

import cjgui.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.env.*

private let MIXED_TEXT_NODE: Int64 = 20
private let MIXED_ENABLED_NODE: Int64 = 21
private let MIXED_APPLY_NODE: Int64 = 22
private let MIXED_CLOSE_NODE: Int64 = 23
private let MIXED_GENERATED_HOST_NODE: Int64 = 30
private let MIXED_SCROLL_NODE: Int64 = 40
private let MIXED_NOTE_NODE: Int64 = 24

private func mixedHex(text: String): String {
    return CjguiSharedOperationFrame.encodeUtf8Hex(text)
}

// 应用把共享 owner 的拒绝码翻成与标签同一单位的中文提示；规则本身仍只有
// 业务模块中的一处（例如备注按 UTF-8 字节限制 8）。
func mixedRejectText(reason: String): String {
    return match (reason) {
        case "note_too_long" => "备注最多 8 字节（note_too_long）"
        case "invalid_channel" => "通道不能为空且最多 32 字节（invalid_channel）"
        case "threshold_out_of_range" => "阈值需在 1–100 之间（threshold_out_of_range）"
        case _ => reason
    }
}

class MixedFormController <: CjguiComposableUiController & CjguiComposableUiSceneRefreshParticipant {
    private let domain: CjguiNotificationThresholdDomain
    public let form: CjguiGeneratedUiFormBinding
    private let generated: CjguiGeneratedUiWindowRegion
    private var localRevision: Int64 = 1
    private var status: String = "手写区域与运行时生成区域共用同一草稿；生成结构来自公共协议。"
    private var windowValue: ?CjguiComposableUiWindow = None

    init(domain: CjguiNotificationThresholdDomain) {
        this.domain = domain
        this.form = CjguiGeneratedUiFormBinding(domain, CjguiNotificationThresholdDomain.resourceId)
        this.generated = CjguiGeneratedUiWindowRegion(form.capabilityCatalog(), form, "windows-mixed-generated")
    }

    public func bindWindow(window: CjguiComposableUiWindow): Unit {
        windowValue = Some(window)
        generated.attachWindow(window)
    }

    // 一个窗口同时只拥有一个范围会话：手写区每个文本输入在**获得焦点时**换绑，
    // 与生成区字段编辑同一规则（幂等 memo 避免重复聚焦重建组合态/选区）。
    private var boundRangeNodeId: Int64 = -1
    // 窄窗时整页在同一个滚动视口内；窗口只做视口测量，内容高度由声明决定。
    private let scrollViewport = CjguiComposableUiScrollViewport()

    private func bindRangeSessionForFocusedNode(nodeId: Int64): Unit {
        if (nodeId == boundRangeNodeId) { return }
        let window = match (windowValue) {
            case Some(value) => value
            case None => return
        }
        if (nodeId == MIXED_TEXT_NODE) {
            let session = CjguiGeneratedFieldRangeSession(form, "deliveryChannel")
            let _ = window.bindRangeTextSession(MIXED_TEXT_NODE, "mixed-channel", session, session, 9101,
                CJGUI_COMPOSABLE_UI_TEXT_INPUT)
            boundRangeNodeId = nodeId
        } else if (nodeId == MIXED_NOTE_NODE) {
            let session = CjguiGeneratedFieldRangeSession(form, "deliveryNote")
            let _ = window.bindRangeTextSession(MIXED_NOTE_NODE, "mixed-note", session, session, 9104,
                CJGUI_COMPOSABLE_UI_TEXT_INPUT)
            boundRangeNodeId = nodeId
        }
    }

    public func generatedUiRegion(): CjguiGeneratedUiWindowRegion {
        return generated
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        return ArrayList<CjguiComposableUiCommand>()
    }

    public func uiSceneVersion(): Int64 {
        let draft = domain.draftSnapshot()
        let current = domain.notificationSnapshot()
        return localRevision + draft.draftVersion * 1000003 + current.version * 7919 + generated.revision()
    }

    public func beginSceneRefresh(): Bool { return generated.beginSceneRefresh() }
    public func prepareSceneRefresh(): Bool { return generated.prepareSceneRefresh() }
    public func commitSceneRefresh(): Unit { generated.commitSceneRefresh() }
    public func rollbackSceneRefresh(): Unit { generated.rollbackSceneRefresh() }
    public func disposeSceneRefreshResources(): Unit { generated.disposeSceneRefreshResources() }

    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.beaconDark()
        let draft = domain.draftSnapshot()
        let current = domain.notificationSnapshot()
        let channelField = form.fieldSpec("deliveryChannel").getOrThrow()
        let enabledField = form.fieldSpec("isEnabled").getOrThrow()
        let noteField = form.fieldSpec("deliveryNote").getOrThrow()
        let draftChannel = draft.fieldForResourceId(channelField.resourceId).draftText
        let draftEnabled = draft.fieldForResourceId(enabledField.resourceId).draftText == "true"
        let draftNote = draft.fieldForResourceId(noteField.resourceId).draftText
        let inputStyle = CjguiComposableUiStyle(fixedHeight: 36, background: theme.input.background,
            border: theme.input.border, textColor: theme.input.textColor, pointerInteractive: true)
        let root = cjguiComposableVertical(1, "mixed-root",
            CjguiComposableUiStyle(padding: 18, gap: 10, growX: 1, background: theme.page.background))
        root.add(cjguiComposableText(2, "mixed-title", "Windows 手写 + 运行时生成表单",
            CjguiComposableUiStyle(fixedHeight: 34, fontSize: 24.0, fontWeight: 700, textColor: theme.heading.textColor)))
        root.add(cjguiComposableText(3, "mixed-subtitle",
            "上方为手写控件，下方生成区域由外部客户端按 catalog 提交；字段、按钮与草稿均属于同一 owner。",
            CjguiComposableUiStyle(fixedHeight: 24, fontSize: 13.0, textColor: theme.body.textColor,
                textMaxLines: 1, textOverflow: "ellipsis")))
        root.add(cjguiComposableText(4, "mixed-handwritten-heading", "手写区域",
            CjguiComposableUiStyle(fixedHeight: 26, fontSize: 16.0, fontWeight: 600, textColor: theme.heading.textColor)))
        root.add(cjguiComposableTextInput(MIXED_TEXT_NODE, "mixed-channel", channelField.label,
            draftChannel, channelField.resourceId, inputStyle, fieldId: channelField.fieldId,
            operationActionName: channelField.writeActionName,
            operationResourceId: CjguiNotificationThresholdDomain.resourceId, displayValueRole: "draft",
            interactionStyle: theme.inputInteraction))
        root.add(cjguiComposableBooleanInput(MIXED_ENABLED_NODE, "mixed-enabled", enabledField.label,
            draftEnabled, enabledField.resourceId,
            CjguiComposableUiStyle(fixedHeight: 30, background: theme.input.background,
                border: theme.input.border, textColor: theme.input.textColor, pointerInteractive: true),
            fieldId: enabledField.fieldId, operationActionName: enabledField.writeActionName,
            operationResourceId: CjguiNotificationThresholdDomain.resourceId, displayValueRole: "draft"))
        root.add(cjguiComposableText(25, "mixed-note-caption", "备注（应用侧新增字段，≤8 字节）",
            CjguiComposableUiStyle(fixedHeight: 20, fontSize: 12.0, textColor: theme.body.textColor)))
        root.add(cjguiComposableTextInput(MIXED_NOTE_NODE, "mixed-note", noteField.label, draftNote,
            noteField.resourceId, inputStyle, fieldId: noteField.fieldId,
            operationActionName: noteField.writeActionName,
            operationResourceId: CjguiNotificationThresholdDomain.resourceId, displayValueRole: "draft",
            interactionStyle: theme.inputInteraction))
        let actions = cjguiComposableHorizontal(10, "mixed-handwritten-actions",
            CjguiComposableUiStyle(fixedHeight: 38, gap: 10))
        actions.add(cjguiComposableButton(MIXED_APPLY_NODE, "mixed-apply", "应用草稿", "APPLY_DRAFT",
            CjguiNotificationThresholdDomain.resourceId,
            CjguiComposableUiStyle(fixedWidth: 112, fixedHeight: 34,
                background: theme.primaryAction.background, textColor: theme.primaryAction.textColor),
            enabled: form.actionAvailable("APPLY_DRAFT"), operationActionName: "APPLY_DRAFT",
            interactionStyle: theme.primaryActionInteraction))
        actions.add(cjguiComposableButton(MIXED_CLOSE_NODE, "mixed-close", "关闭", "CLOSE",
            CjguiNotificationThresholdDomain.resourceId,
            CjguiComposableUiStyle(fixedWidth: 76, fixedHeight: 34, background: theme.card.background,
                border: theme.card.border, textColor: theme.body.textColor),
            interactionStyle: theme.cardInteraction))
        root.add(actions)
        root.add(cjguiComposableText(11, "mixed-generated-heading", "运行时生成区域",
            CjguiComposableUiStyle(fixedHeight: 26, fontSize: 16.0, fontWeight: 600, textColor: theme.heading.textColor)))
        // 滚动内容的高度由声明决定，不再靠 growY 撑满视口：生成区给一个有界最小高度，
        // 内容多时页面整体滚动。
        let generatedHost = cjguiComposableVertical(MIXED_GENERATED_HOST_NODE, "mixed-generated-host",
            CjguiComposableUiStyle(minHeight: 420, padding: 12, gap: 8, cornerRadius: 10,
                background: theme.card.background, border: theme.card.border))
        generatedHost.add(generated.buildNode())
        root.add(generatedHost)
        let scroller = cjguiComposableScrollArea(MIXED_SCROLL_NODE, "mixed-scroll", scrollViewport,
            CjguiComposableUiStyle(growX: 1, growY: 1))
        scroller.add(root)
        // Status/validation is a viewport row, not the last item of the scroll
        // content: both initial context and an Apply rejection stay visible
        // without shrinking the generated region or forcing the user to scroll
        // to the bottom. The content above keeps its own bounded scroll.
        let validation = domain.draftValidationMessage()
        let statusNode = cjguiComposableText(12, "mixed-status",
            "${status}${if (validation.isEmpty()) { "" } else { "｜草稿未通过：" + validation }} · " +
            "草稿 v${draft.draftVersion} / 已应用 v${draft.appliedConfigVersion} / " +
            "上下文 v${current.version} / 结构 v${generated.acceptedStructureVersion()}",
            CjguiComposableUiStyle(fixedHeight: 44, fontSize: 12.0, textColor: theme.body.textColor,
                textMaxLines: 2, textOverflow: "ellipsis"))
        let page = cjguiComposableVertical(50, "mixed-page",
            CjguiComposableUiStyle(growX: 1, growY: 1, gap: 0))
        page.add(scroller)
        page.add(statusNode)
        let host = cjguiComposableLayerHost(100, "mixed-layer-host", CjguiComposableUiStyle(growX: 1, growY: 1))
        host.add(page)
        return host
    }

    private func applyDraft(): Bool {
        let result = form.executeAction("APPLY_DRAFT", "mixed-handwritten-apply")
        let applied = domain.draftSnapshot()
        status = if (result.applied) {
            "手写按钮已应用草稿 v${applied.appliedConfigVersion}"
        } else {
            "应用被拒：${mixedRejectText(result.reason)}"
        }
        localRevision += 1
        println("CJGUI_APP_APPLY applied=${result.applied} reason=${result.reason} " +
            "version=${applied.contextVersion} applied_version=${applied.appliedConfigVersion} " +
            "status=${mixedHex(status)}")
        getStdOut().flush()
        return result.applied
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == CJGUI_COMPOSABLE_UI_EVENT_FOCUS) {
            bindRangeSessionForFocusedNode(event.node.nodeId)
        }
        let generatedResult = generated.handleEvent(event)
        if (generatedResult.didApply) {
            return generatedResult
        }
        if (let Some(window) <- windowValue) {
            let formResult = form.handleFormEvent(event, window)
            if (formResult.didApply) {
                return formResult
            }
        }
        if (event.eventKind == 27 && event.node.nodeId == MIXED_APPLY_NODE) {
            return CjguiComposableUiDispatchResult(applyDraft())
        }
        if (event.eventKind == 27 && event.node.nodeId == MIXED_CLOSE_NODE) {
            return CjguiComposableUiDispatchResult(true, shouldClose: true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        status = "输入未应用：事件 ${eventKind} 的原控件已刷新或移除（节点 ${nodeId}）"
        localRevision += 1
        return CjguiComposableUiDispatchResult(false)
    }
}

private func mixedAuthorization(): CjguiSharedOperationExternalAuthorization {
    let all = ArrayList<Int64>()
    return CjguiSharedOperationExternalAuthorization(
        "Windows 混合表单公开客户端",
        "windows-mixed-form-client-20261112",
        ArrayList<CjguiSharedOperationExternalActionScope>([
            CjguiSharedOperationExternalActionScope("GET_CONTEXT", all, true),
            CjguiSharedOperationExternalActionScope("GET_CHANGES", all, true),
            CjguiSharedOperationExternalActionScope("GET_GENERATED_UI", all, true),
            CjguiSharedOperationExternalActionScope("SUBMIT_GENERATED_UI", all, true),
            CjguiSharedOperationExternalActionScope("EDIT_DRAFT_TEXT", all, true),
            CjguiSharedOperationExternalActionScope("EDIT_DRAFT_BOOLEAN", all, true),
            CjguiSharedOperationExternalActionScope("APPLY_DRAFT", all, true),
            CjguiSharedOperationExternalActionScope("CANCEL_DRAFT", all, true)
        ])
    )
}

main(args: Array<String>): Int64 {
    if (args.size != 0) { return 2 }
    let domain = CjguiNotificationThresholdDomain()
    let controller = MixedFormController(domain)
    let host = cjguiCreatePlatformApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Windows 混合表单", 940u32, 800u32))
    let window = host.window()
    controller.bindWindow(window)
    let connection = CjguiSharedOperationExternalConnection(domain, mixedAuthorization(), domain, window)
    if (!connection.enableWindowProgressReads(window) ||
        !connection.enableGeneratedUiProvider(controller.generatedUiRegion()) ||
        !host.attachExternalConnection(connection) || !host.start()) {
        host.close()
        return 1
    }
    let _ = window.requestInitialOwnedTextFocusRestore()
    println("CJGUI_APP_READY")
    if (let Some(info) <- connection.connectionInfo()) {
        println("CJGUI_APP_DESCRIPTOR ${info.descriptorPath}")
        println("CJGUI_APP_PROTOCOL ${info.protocol}")
    } else {
        println("CJGUI_APP_DESCRIPTOR unavailable")
    }
    getStdOut().flush()
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
    }
    let snapshot = domain.notificationSnapshot()
    let draft = domain.draftSnapshot()
    println("CJGUI_APP_CLOSED version=${snapshot.version} draft_version=${draft.draftVersion} " +
        "channel_hex=${mixedHex(snapshot.channel)} enabled=${snapshot.enabled} threshold=${snapshot.threshold}")
    getStdOut().flush()
    host.close()
    return 0
}
