// Plain hand-written Windows starter: two text fields, two actions and one
// visible status line. Everything visible is declared here and owned by this
// controller; the starter does not open the public operation listener, does not
// mount a runtime generated region and does not depend on an example business
// library. The window host comes from the common factory, so the same source is
// platform-neutral except for the labels.
package __CJGUI_APP_NAME__

import cjgui.*
import std.collection.*
import std.env.*

private func starterHex(bytes: Array<UInt8>): String {
    let digits = "0123456789abcdef".toArray()
    let output = ArrayList<UInt8>()
    for (byte in bytes) {
        let value = UInt64(byte)
        output.add(digits[Int64(value / 16u64)])
        output.add(digits[Int64(value % 16u64)])
    }
    return String.fromUtf8(output.toArray())
}

private let NODE_NOTE_A: Int64 = 6
private let NODE_NOTE_B: Int64 = 7
private let NODE_MERGE: Int64 = 8
private let NODE_CLEAR: Int64 = 9
private let NODE_STATUS: Int64 = 10

class WindowsStarterController <: CjguiComposableUiController {
    private var noteA: String = "选中这段文字再输入替换"
    private var noteB: String = ""
    private var count: Int64 = 0
    private var revision: Int64 = 1
    private var status: String = "字段、按钮与状态都由本 controller 持有。"

    public func uiSceneVersion(): Int64 { return revision }

    // Read-only accessors for the closing line; the rendered status uses the
    // same state, so the receipt and the window cannot disagree.
    public func snapshotA(): String { return noteA }
    public func snapshotCount(): Int64 { return count }

    // One owner receipt per accepted action; the external readback is exactly
    // the state this controller renders, not a second copy.
    private func receipt(): Unit {
        getStdOut().writeln("CJGUI_APP_OWNER a_hex=${starterHex(noteA.toArray())} " +
            "b_hex=${starterHex(noteB.toArray())} count=${count} revision=${revision}")
        getStdOut().flush()
    }

    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.beaconDark()
        let input = CjguiComposableUiStyle(fixedHeight: 36, background: theme.input.background,
            border: theme.input.border, textColor: theme.input.textColor, pointerInteractive: true)
        let primary = CjguiComposableUiStyle(fixedHeight: 34, background: theme.primaryAction.background,
            textColor: theme.primaryAction.textColor, pointerInteractive: true)
        let secondary = CjguiComposableUiStyle(fixedHeight: 34, background: theme.secondaryAction.background,
            textColor: theme.secondaryAction.textColor, pointerInteractive: true)
        let root = cjguiComposableVertical(1, "starter-root",
            CjguiComposableUiStyle(padding: 18, gap: 10, background: theme.page.background))
        root.add(cjguiComposableText(2, "starter-title", "Windows 手写界面起始应用",
            CjguiComposableUiStyle(fixedHeight: 34, fontSize: 22.0, fontWeight: 700,
                textColor: theme.heading.textColor)))
        root.add(cjguiComposableText(3, "starter-subtitle",
            "两个字段、两个动作和一行状态；不启动公开操作监听，也没有生成区域。",
            CjguiComposableUiStyle(fixedHeight: 24, fontSize: 13.0, textColor: theme.body.textColor,
                textMaxLines: 1, textOverflow: "ellipsis")))
        root.add(cjguiComposableTextInput(NODE_NOTE_A, "starter-note-a", "字段 A", noteA, 0, input,
            fieldId: "noteA", operationActionName: "EDIT_TEXT", displayValueRole: "local",
            interactionStyle: theme.inputInteraction))
        root.add(cjguiComposableTextInput(NODE_NOTE_B, "starter-note-b", "字段 B", noteB, 0, input,
            fieldId: "noteB", operationActionName: "EDIT_TEXT", displayValueRole: "local",
            interactionStyle: theme.inputInteraction))
        let actions = cjguiComposableHorizontal(4, "starter-actions", CjguiComposableUiStyle(gap: 10))
        actions.add(cjguiComposableButton(NODE_MERGE, "starter-merge", "合并到状态", "STARTER_MERGE", 0,
            primary, interactionStyle: theme.primaryActionInteraction))
        actions.add(cjguiComposableButton(NODE_CLEAR, "starter-clear", "清空字段 B", "STARTER_CLEAR", 0,
            secondary, interactionStyle: theme.secondaryActionInteraction))
        root.add(actions)
        root.add(cjguiComposableText(NODE_STATUS, "starter-status", "${status}｜合并 ${count} 次",
            CjguiComposableUiStyle(fixedHeight: 26, fontSize: 14.0, textColor: theme.body.textColor,
                textMaxLines: 2, textOverflow: "ellipsis")))
        return root
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        if (event.eventKind == 28) {
            if (event.node.nodeId == NODE_NOTE_A) {
                noteA = event.text
                revision += 1
                receipt()
                return CjguiComposableUiDispatchResult(true)
            }
            if (event.node.nodeId == NODE_NOTE_B) {
                noteB = event.text
                revision += 1
                receipt()
                return CjguiComposableUiDispatchResult(true)
            }
            return CjguiComposableUiDispatchResult(false)
        }
        if (event.eventKind == 27 && event.node.actionName == "STARTER_MERGE") {
            count += 1
            status = noteA + " 与 " + noteB + " 已合并"
            revision += 1
            receipt()
            return CjguiComposableUiDispatchResult(true)
        }
        if (event.eventKind == 27 && event.node.actionName == "STARTER_CLEAR") {
            noteB = ""
            status = "字段 B 已清空"
            revision += 1
            receipt()
            return CjguiComposableUiDispatchResult(true)
        }
        return CjguiComposableUiDispatchResult(false)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        let _ = eventKind
        let _ = nodeId
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

main(args: Array<String>): Int64 {
    if (args.size != 0) { return 2 }
    let controller = WindowsStarterController()
    let host = cjguiCreatePlatformApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("CJGUI Windows 手写界面", 760u32, 520u32))
    if (!host.start()) {
        host.close()
        return 1
    }
    println("CJGUI_APP_READY")
    getStdOut().flush()
    // Focus field A once after the first accepted scene; the pump loop never
    // re-focuses, so a later focus change is a real user action.
    var acceptedReady = false
    while (host.isOpen() && !acceptedReady) {
        let _ = host.pumpOneTurn()
        acceptedReady = host.window().acceptedNodeCount() > 0
    }
    if (acceptedReady && host.window().focusAcceptedNodeById(NODE_NOTE_A)) {
        println("CJGUI_APP_FOCUS node=${NODE_NOTE_A}")
        getStdOut().flush()
    }
    while (host.isOpen()) {
        let _ = host.pumpOneTurn()
    }
    println("CJGUI_APP_CLOSED a_hex=${starterHex(controller.snapshotA().toArray())} " +
        "count=${controller.snapshotCount()}")
    getStdOut().flush()
    host.close()
    return 0
}
