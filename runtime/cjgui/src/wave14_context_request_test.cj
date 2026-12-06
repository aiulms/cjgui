// Wave 14B D05 framework evidence for U3.2/U3.3.
//
// The live native window is never opened. These cases exercise the same
// package entry points the real pump uses:
//  * `testRouteContextMenuWithoutWindow` publishes a request from a captured
//    pointer event against an accepted fixture scene;
//  * `declareRestoredContextMenuCommand` is the consumer signal that the hit
//    was mapped and the selection installed; it may adopt the off-caret ticket;
//  * the history handoff state machine is driven directly so the one-shot,
//    versioned and stale/unavailable outcomes are deterministic without native.
package cjgui

import std.collection.ArrayList

import std.unittest.*
import std.unittest.testmacro.*

private let WAVE14_CONTEXT_INPUT: Int64 = 9801
private let WAVE14_CONTEXT_PARAGRAPH: Int64 = 1002
private let WAVE14_CONTEXT_SECOND_PARAGRAPH: Int64 = 1004
private let WAVE14_CONTEXT_BUTTON: Int64 = 1003
private let WAVE14_CONTEXT_SCOPE = "wave14-editor"

/// Owner-side source/sink/selection seam. It stores bytes exactly like the
/// production document service so the session can freeze real tickets.
private class Wave14ContextTextOwner <: CjguiRangeTextSource & CjguiRangeTextEditSink &
    CjguiRangeTextSelectionOwner {
    var data: Array<Byte>
    var versionValue: Int64 = 1
    var revisionValue: Int64 = 1
    var anchorByteValue: Int64 = 0
    var focusByteValue: Int64 = 0
    var selectionWrites: Int64 = 0
    var readCalls: Int64 = 0

    init(text: String) {
        this.data = text.toArray()
    }

    public func rangeTextVersion(): Int64 { return this.versionValue }
    public func confirmRangeTextVersion(expectedVersion: Int64, action: () -> Bool): Bool {
        if (this.versionValue != expectedVersion) { return false }
        return action()
    }
    public func rebaseRangeTextSelection(fromVersion: Int64, startByte: Int64,
        endByte: Int64): ?(Int64, Int64, Int64) {
        return None
    }
    public func rangeTextByteLength(): Int64 { return this.data.size }
    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        this.readCalls += 1
        var start = if (startByte < 0) { 0 } else { startByte }
        if (start > this.data.size) { start = this.data.size }
        let cap = Int64(this.data.size - start)
        let take = if (maxBytes < cap) { maxBytes } else { cap }
        return CjguiRangeTextSlice(startByte, start, String.fromUtf8(this.data.slice(start, take)),
            this.versionValue, Int64(this.data.size), true, "")
    }
    public func applyRangeTextEdit(baseVersion: Int64, startByte: Int64, endByte: Int64,
        inserted: String): CjguiRangeTextEditOutcome {
        if (baseVersion != this.versionValue || startByte < 0 || endByte < startByte ||
            endByte > this.data.size) {
            return CjguiRangeTextEditOutcome.conflict(this.versionValue, "version_conflict")
        }
        let head = this.data.slice(0, startByte)
        let tail = this.data.slice(endByte, this.data.size - endByte)
        let merged = ArrayList<Byte>()
        merged.add(all: head.toArray())
        merged.add(all: inserted.toArray())
        merged.add(all: tail.toArray())
        this.data = merged.toArray()
        this.versionValue += 1
        return CjguiRangeTextEditOutcome.accepted(baseVersion, this.versionValue)
    }
    public func sourceSelectionSnapshot(): CjguiSourceSelectionSnapshot {
        return CjguiSourceSelectionSnapshot(this.versionValue, this.revisionValue,
            this.anchorByteValue, this.focusByteValue, documentId: "wave14-document",
            sessionEpoch: 7, viewGeneration: 3)
    }
    public func setSourceSelection(version: Int64, anchorByte: Int64, focusByte: Int64): Bool {
        this.selectionWrites += 1
        if (version != this.versionValue || anchorByte < 0 || focusByte < 0 ||
            anchorByte > this.data.size || focusByte > this.data.size) { return false }
        this.anchorByteValue = anchorByte
        this.focusByteValue = focusByte
        this.revisionValue += 1
        return true
    }
    public func reserveSourceSelection(version: Int64, expectedRevision: Int64,
        anchorByte: Int64, focusByte: Int64, decision: CjguiSelectionDecision): Int64 {
        return -1
    }
    public func settleSourceSelection(revision: Int64): Unit {}
}

private class Wave14ContextRequestController <: CjguiComposableUiController &
    CjguiComposableUiContextMenuRequestHandler {
    var window: ?CjguiComposableUiWindow = None
    var lastRequest: ?CjguiComposableUiContextMenuRequest = None
    var requests: Int64 = 0
    var ended: Int64 = 0
    var lastEndReason: String = ""
    var onRequest: () -> Bool = { => true }

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(1, "wave14-context-request", CjguiComposableUiStyle())
    }
    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }
    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
    public func requestContextMenu(request: CjguiComposableUiContextMenuRequest): Bool {
        this.requests += 1
        this.lastRequest = Some(request)
        return this.onRequest()
    }
    public func contextMenuRequestEnded(requestId: Int64, reason: String): Unit {
        this.ended += 1
        this.lastEndReason = reason
    }
}

private func wave14ContextScene(version: Int64): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 600, 400)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    nodes.add(CjguiComposableUiLayoutNode(
        cjguiComposableMultilineTextInput(WAVE14_CONTEXT_INPUT, "wave14-body", "Document",
            "one two three", -1, CjguiComposableUiStyle()),
        bounds, bounds, inputScopeId: WAVE14_CONTEXT_SCOPE))
    nodes.add(CjguiComposableUiLayoutNode(
        cjguiComposableText(WAVE14_CONTEXT_PARAGRAPH, "wave14-block-two", "two",
            CjguiComposableUiStyle(pointerInteractive: true)),
        bounds, bounds, inputScopeId: WAVE14_CONTEXT_SCOPE))
    nodes.add(CjguiComposableUiLayoutNode(
        cjguiComposableText(WAVE14_CONTEXT_SECOND_PARAGRAPH, "wave14-block-four", "four",
            CjguiComposableUiStyle(pointerInteractive: true)),
        bounds, bounds, inputScopeId: WAVE14_CONTEXT_SCOPE))
    nodes.add(CjguiComposableUiLayoutNode(
        cjguiComposableButton(WAVE14_CONTEXT_BUTTON, "wave14-command", "Command",
            "WAVE14_ACTIVATE", -1, CjguiComposableUiStyle()),
        bounds, bounds, inputScopeId: WAVE14_CONTEXT_SCOPE))
    return CjguiComposableUiScene(version, bounds, nodes)
}

private func wave14ContextMenuEvent(nodeId: Int64, nodeKind: Int64, sceneVersion: Int64,
    x: Int64, y: Int64): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK,
        CJGUI_INTERNAL_RENDERER_EVENT_HUMAN_COMPOSABLE_CONTEXT_MENU_REQUEST, 0u32, 0u32, 0u32,
        UInt64(nodeId), UInt64(sceneVersion), -1, UInt32(nodeKind), x, y,
        0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, 0, 0, 0u64, 0u64, 0u64,
        0u64, 0u64, 0u64, -1, 0u64, 0u64)
}

private func wave14ContextCommand(id: String, nodeId: Int64): CjguiComposableUiCommand {
    return CjguiComposableUiCommand(id, CjguiComposableUiNodeReference.manual(nodeId), id,
        "wave14-context", 0, true, false, focusScopeId: WAVE14_CONTEXT_SCOPE)
}

private func wave14ContextBoundSession(window: CjguiComposableUiWindow,
    owner: Wave14ContextTextOwner): CjguiTextSession {
    return window.bindRangeTextSession(WAVE14_CONTEXT_INPUT, "wave14-body", owner, owner, -1,
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
}

private func wave14ContextIntentState(intent: CjguiContextRestoreIntent): String {
    return cjguiContextRestoreIntentStateCode(intent.state())
}

@Test
func Wave14ContextRequestOffCaretHitAdoptsGuardedTicket(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    @Assert(session.isBound(), true)
    // The caret lives in paragraph 1; the request hits paragraph 2.
    session.setSelection16(0, 3)
    let scene = wave14ContextScene(7)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_PARAGRAPH, CJGUI_COMPOSABLE_UI_TEXT, 7, 35, 46)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        @Assert(request.nodeId, WAVE14_CONTEXT_PARAGRAPH)
        @Assert(request.nodeKind, CJGUI_COMPOSABLE_UI_TEXT)
        @Assert(request.resourceId, -1)
        @Assert(request.hostLocalX, 35)
        @Assert(request.hostLocalY, 46)
        @Assert(request.projectionVersion, 7)
        // Off-caret: the request carries the captured hit but no ticket yet.
        @Assert(request.selectionTicket.isNone(), true)
        // The consumer maps the captured point and installs "two" [4,7).
        session.setSelection16(4, 7)
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_PARAGRAPH), 931), true)
        // Adoption is request-owned and one-shot; a second row still sees it.
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.redo", WAVE14_CONTEXT_PARAGRAPH), 932), true)
        // A foreign request identity never borrows the adopted ticket.
        @Assert(window.declareRestoredContextMenuCommand(request.requestId + 99,
            wave14ContextCommand("wave14.context.other", WAVE14_CONTEXT_PARAGRAPH), 933), false)
        println("WAVE14_CONTEXT_REQUEST off_caret=adopted node=${request.nodeId} " +
            "host=${request.hostLocalX},${request.hostLocalY} selection=${session.selection16()[0]},${session.selection16()[1]} " +
            "requests=${controller.requests}")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestOffCaretStaleSelectionAndRebindRefused(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(0, 3)
    let scene = wave14ContextScene(7)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_PARAGRAPH, CJGUI_COMPOSABLE_UI_TEXT, 7, 35, 46)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        session.setSelection16(4, 7)
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_PARAGRAPH), 931), true)
        // A later selection change makes the adopted ticket stale.
        session.setSelection16(8, 8)
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.redo", WAVE14_CONTEXT_PARAGRAPH), 932), false)

        // A fresh request adopts the new hit ...
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let second = controller.lastRequest.getOrThrow()
        @Assert(second.requestId > request.requestId, true)
        @Assert(second.selectionTicket.isNone(), true)
        session.setSelection16(4, 7)
        @Assert(window.declareRestoredContextMenuCommand(second.requestId,
            wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_PARAGRAPH), 931), true)

        // ... and a retired/unbound owner retires it without adoption. (A
        // real rebind is covered by the pure guard as `session_rebound` and
        // `binding_changed`; rebinding through an unopened window would touch
        // native retirement counters that require a live session.)
        session.invalidate()
        @Assert(window.declareRestoredContextMenuCommand(second.requestId,
            wave14ContextCommand("wave14.context.redo", WAVE14_CONTEXT_PARAGRAPH), 932), false)
        println("WAVE14_CONTEXT_REQUEST stale=selection_rejected unbound=session_rejected " +
            "requests=${controller.requests}")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestNonTextHitKeepsExistingBehavior(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(0, 3)
    let scene = wave14ContextScene(9)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_BUTTON, CJGUI_COMPOSABLE_UI_BUTTON, 9, 12, 13)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        @Assert(request.nodeId, WAVE14_CONTEXT_BUTTON)
        @Assert(request.nodeKind, CJGUI_COMPOSABLE_UI_BUTTON)
        @Assert(request.selectionTicket.isNone(), true)
        // No off-caret adoption exists for a non-text target.
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_BUTTON), 931), false)
        // The ordinary request-local declaration is unchanged for non-text.
        @Assert(window.declareContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.custom", WAVE14_CONTEXT_BUTTON)), true)
        println("WAVE14_CONTEXT_REQUEST non_text=unchanged node=${request.nodeId}")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestBoundTicketStaysProtected(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(0, 3)
    let scene = wave14ContextScene(11)
    // Target the bound input surface itself: this is the existing frozen
    // ticket path used by the context 全选 handoff.
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_INPUT, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT, 11, 20, 21)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        @Assert(request.selectionTicket.isSome(), true)
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.select-all", WAVE14_CONTEXT_INPUT), 931), true)
        // The request's own ticket remains authoritative: changing the
        // selection refuses a later declaration instead of adopting a new one.
        session.setSelection16(4, 7)
        @Assert(window.declareRestoredContextMenuCommand(request.requestId,
            wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_INPUT), 932), false)
        println("WAVE14_CONTEXT_REQUEST bound_ticket=protected request=${request.requestId}")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestTextHitGuardNamesStaleInputs(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(4, 7)
    let scene = wave14ContextScene(13)
    let node = scene.nodeForId(WAVE14_CONTEXT_PARAGRAPH)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_PARAGRAPH, CJGUI_COMPOSABLE_UI_TEXT, 13, 35, 46)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        let accepted = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(session), Some(session), request.bindingEpoch, 4, 7)
        @Assert(accepted.adopted(), true)
        @Assert(accepted.ticket.getOrThrow().anchor16, 4)
        @Assert(accepted.ticket.getOrThrow().focus16, 7)

        let keyboard = cjguiAdoptContextTextHitTicket("keyboard", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(session), Some(session), request.bindingEpoch, 4, 7)
        @Assert(keyboard.reasonCode(), "not_pointer_origin")

        let notText = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            WAVE14_CONTEXT_INPUT, -1, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT,
            node.identityKey, node.value, node, Some(session), Some(session),
            request.bindingEpoch, 4, 7)
        @Assert(notText.reasonCode(), "not_text_target")

        let regressed = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 12, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(session), Some(session), request.bindingEpoch, 4, 7)
        @Assert(regressed.reasonCode(), "scene_regressed")

        let changed = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, "different", node,
            Some(session), Some(session), request.bindingEpoch, 4, 7)
        @Assert(changed.reasonCode(), "target_changed")

        let noSession = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            None, Some(session), request.bindingEpoch, 4, 7)
        @Assert(noSession.reasonCode(), "session_rebound")

        let otherOwner = Wave14ContextTextOwner("one two three")
        let otherSession = CjguiTextSession(CjguiRangeTextWindow(WAVE14_CONTEXT_INPUT, "wave14-other",
            otherOwner, otherOwner))
        otherSession.bind()
        let rebound = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(otherSession), Some(session), request.bindingEpoch, 4, 7)
        @Assert(rebound.reasonCode(), "session_rebound")

        let rebinding = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue(),
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(session), Some(session), request.bindingEpoch + 1u64, 4, 7)
        @Assert(rebinding.reasonCode(), "binding_changed")

        let documentChanged = cjguiAdoptContextTextHitTicket("pointer", request.requestId,
            request.projectionVersion, 13, request.bindingEpoch, session.contextEpochValue() + 1,
            node.nodeId, node.resourceId, node.nodeKind, node.identityKey, node.value, node,
            Some(session), Some(session), request.bindingEpoch, 4, 7)
        @Assert(documentChanged.reasonCode(), "document_changed")
        println("WAVE14_CONTEXT_REQUEST guard=named_refusals context=${session.contextEpochValue()} " +
            "binding=${request.bindingEpoch} scene=13")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestHistoryIntentDispatchesExactlyOnce(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(4, 7)
    let scene = wave14ContextScene(15)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_PARAGRAPH, CJGUI_COMPOSABLE_UI_TEXT, 15, 35, 46)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        let ticket = session.freezeSelectionTicket()
        let before = owner.sourceSelectionSnapshot()
        let intent = CjguiContextRestoreIntent(request.requestId, "wave14.context.undo", 15,
            request.bindingEpoch, ticket, before)
        @Assert(intent.start(session), "")
        @Assert(wave14ContextIntentState(intent), "registered")
        @Assert(intent.awaitRestore(), true)
        @Assert(intent.awaitRestore(), false)
        intent.dismiss(314)
        @Assert(wave14ContextIntentState(intent), "awaiting_installation")
        intent.observeRestoreState("pending")
        @Assert(wave14ContextIntentState(intent), "awaiting_installation")
        intent.observeRestoreState("installed")
        @Assert(wave14ContextIntentState(intent), "ready")
        @Assert(intent.admit(session, request.bindingEpoch, 15, 314, 314,
            ticket.contextEpoch, before), "")
        @Assert(wave14ContextIntentState(intent), "dispatching")
        @Assert(intent.admissionCount(), 1)
        // Reentrant duplicate observation never admits a second dispatch.
        @Assert(intent.admit(session, request.bindingEpoch, 15, 314, 314,
            ticket.contextEpoch, before), "restored_command_duplicate")
        @Assert(intent.admissionCount(), 1)
        intent.settle(true, "")
        @Assert(wave14ContextIntentState(intent), "consumed")
        @Assert(intent.applicationCount(), 1)
        @Assert(intent.admit(session, request.bindingEpoch, 15, 314, 314,
            ticket.contextEpoch, before), "restored_command_duplicate")
        @Assert(intent.applicationCount(), 1)
        println("WAVE14_CONTEXT_REQUEST history=once admissions=${intent.admissionCount()} " +
            "applications=${intent.applicationCount()} state=${wave14ContextIntentState(intent)}")
        // A second start on one intent is an explicit named refusal.
        let duplicateStart = CjguiContextRestoreIntent(request.requestId, "wave14.context.redo", 15,
            request.bindingEpoch, ticket, before)
        @Assert(duplicateStart.start(session), "")
        @Assert(duplicateStart.start(session), "restore_intent_already_started")
        @Assert(wave14ContextIntentState(duplicateStart), "unavailable")
    } finally {
        controller.window = None
    }
}

@Test
func Wave14ContextRequestHistoryIntentStaleAndUnavailable(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    session.setSelection16(4, 7)
    let scene = wave14ContextScene(17)
    let event = wave14ContextMenuEvent(WAVE14_CONTEXT_PARAGRAPH, CJGUI_COMPOSABLE_UI_TEXT, 17, 35, 46)
    try {
        @Assert(window.commandProbe().testRouteContextMenuWithoutWindow(scene, event), true)
        let request = controller.lastRequest.getOrThrow()
        let ticket = session.freezeSelectionTicket()
        let before = owner.sourceSelectionSnapshot()
        let changed = CjguiSourceSelectionSnapshot(before.version, before.revision + 1,
            before.anchorByte + 1, before.focusByte + 1, documentId: before.documentId,
            sessionEpoch: before.sessionEpoch, viewGeneration: before.viewGeneration)

        // The installed selection is not the one frozen at registration.
        let stale = CjguiContextRestoreIntent(request.requestId, "wave14.context.undo", 17,
            request.bindingEpoch, ticket, before)
        @Assert(stale.start(session), "")
        stale.dismiss(315)
        stale.observeRestoreState("installed")
        @Assert(stale.admit(session, request.bindingEpoch, 17, 315, 315,
            ticket.contextEpoch, changed), "source_selection_changed")
        @Assert(wave14ContextIntentState(stale), "stale")
        @Assert(stale.applicationCount(), 0)

        // A restore that never queues is explicitly unavailable.
        let unavailable = CjguiContextRestoreIntent(request.requestId, "wave14.context.redo", 17,
            request.bindingEpoch, ticket, before)
        @Assert(unavailable.start(session), "")
        unavailable.dismiss(-1)
        @Assert(wave14ContextIntentState(unavailable), "unavailable")
        @Assert(unavailable.outcome(), "menu_restore_unavailable")
        unavailable.observeRestoreState("installed")
        @Assert(wave14ContextIntentState(unavailable), "unavailable")
        @Assert(unavailable.admit(session, request.bindingEpoch, 17, 315, 315,
            ticket.contextEpoch, before), "menu_restore_unavailable")

        // A terminal non-installed restore state is named, not swallowed.
        let aborted = CjguiContextRestoreIntent(request.requestId, "wave14.context.undo", 17,
            request.bindingEpoch, ticket, before)
        @Assert(aborted.start(session), "")
        aborted.dismiss(316)
        aborted.observeRestoreState("aborted")
        @Assert(wave14ContextIntentState(aborted), "unavailable")
        @Assert(aborted.outcome(), "restore_aborted")

        // Rapid close / supersession cancels a handoff that never dispatched.
        let cancelled = CjguiContextRestoreIntent(request.requestId, "wave14.context.undo", 17,
            request.bindingEpoch, ticket, before)
        @Assert(cancelled.start(session), "")
        @Assert(cancelled.awaitRestore(), true)
        cancelled.cancel("menu_superseded")
        @Assert(wave14ContextIntentState(cancelled), "unavailable")
        @Assert(cancelled.outcome(), "cancelled:menu_superseded")
        @Assert(cancelled.admit(session, request.bindingEpoch, 17, 315, 315,
            ticket.contextEpoch, before), "cancelled:menu_superseded")
        @Assert(cancelled.applicationCount(), 0)

        // A changed selection retires the ticket before the handoff starts.
        let staleStart = CjguiContextRestoreIntent(request.requestId, "wave14.context.redo", 17,
            request.bindingEpoch, ticket, before)
        session.setSelection16(8, 8)
        @Assert(staleStart.start(session), "selection_ticket_stale")
        @Assert(wave14ContextIntentState(staleStart), "stale")
        println("WAVE14_CONTEXT_REQUEST history=stale_unavailable_cancelled")
    } finally {
        controller.window = None
    }
}
private func wave14ContextInstallReceipt(restoreId: Int64, renderer: UInt64,
    binding: UInt64, target: CjguiComposableUiLayoutNode, scene: Int64,
    source: CjguiTextSelectionTicket, session: CjguiTextSession): CjguiInstalledSelectionCompletion {
    var candidate = CjguiInternalSelectionTransferCandidate()
    candidate.transferId = 24u64
    candidate.sourceRendererSessionGeneration = 1u64
    candidate.sourceWindowInstanceToken = 1u64
    candidate.sourceContextEpoch = UInt64(source.contextEpoch)
    candidate.sourceMirrorRevision = UInt64(source.mirrorRevision)
    candidate.sourceOwnerVersion = source.contentVersion
    candidate.targetNodeId = UInt64(target.nodeId)
    candidate.targetResourceId = target.resourceId
    candidate.targetNodeKind = UInt32(target.nodeKind)
    candidate.targetSceneVersion = UInt64(scene)
    candidate.targetProjectionVersion = UInt64(scene)
    candidate.targetAnchor16 = 4u32
    candidate.targetFocus16 = 4u32
    var receipt = CjguiInternalSelectionTransferReceipt()
    receipt.transferId = candidate.transferId
    receipt.nodeId = candidate.targetNodeId
    receipt.resourceId = candidate.targetResourceId
    receipt.nodeKind = candidate.targetNodeKind
    receipt.sceneVersion = candidate.targetSceneVersion
    receipt.projectionVersion = candidate.targetProjectionVersion
    receipt.bindingEpoch = binding
    receipt.proxyGeneration = 5u64
    receipt.selectionRevision = 5u64
    receipt.selectionStart16 = 4u32
    receipt.selectionEnd16 = 4u32
    receipt.firstResponder = 1u8
    return CjguiInstalledSelectionCompletion(restoreId, renderer, session.sourceSelectionSnapshot().getOrThrow(),
        session.freezeSelectionTicket(), candidate, receipt, session.mirrorText(), target.value,
        sourceSemantic: Some(source))
}

private class Wave14ContextInstallObservation {
    var completion: ?CjguiInstalledSelectionCompletion = None
    var publishInstalled: () -> Unit = { => () }
    var declared: Bool = false
    var applies: Int64 = 0
}

private func wave14ContextParkAcrossBinding(authorize: Bool): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    let owner = Wave14ContextTextOwner("one two three")
    let session = wave14ContextBoundSession(window, owner)
    let probe = window.commandProbe()
    let binding = probe.testContextMenuBinding()
    let contextMenu = probe.testContextMenuState()
    binding.adoptSelectionReceipt(5u64, CjguiPresentationTextSurface(1003, -1, 11))
    session.setSelection16(8, 8)
    let scene = wave14ContextScene(11)
    let target = scene.nodeForId(WAVE14_CONTEXT_PARAGRAPH)
    let observation = Wave14ContextInstallObservation()
    controller.onRequest = { =>
        let request = controller.lastRequest.getOrThrow()
        let source = session.freezeSelectionTicket()
        let ticket = CjguiAcceptedSelectionTicket(binding.nativeEpoch, source,
            scene.version, target.nodeId, target.resourceId, target.nodeKind, target.value)
        let installed = contextMenu.parkedTextHitPublication(ticket, { => observation.completion }, { =>
            observation.declared = window.declareRestoredContextMenuCommand(request.requestId,
                wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_PARAGRAPH), 931)
        })
        session.setSelection16(4, 4)
        binding.adoptSelectionReceipt(6u64, CjguiPresentationTextSurface(target.nodeId, target.resourceId, 11))
        if (authorize) {
            observation.completion = Some(wave14ContextInstallReceipt(4, probe.testContextRendererSession(), 6u64, target,
                scene.version, source, session))
        }
        installed()
        observation.declared
    }
    let event = wave14ContextMenuEvent(target.nodeId, target.nodeKind, scene.version, 35, 46)
    @Assert(probe.testRouteContextMenuWithoutWindow(scene, event), authorize)
    @Assert(controller.requests, 1)
    @Assert(observation.declared, authorize)
    @Assert(contextMenu.commandCount(), if (authorize) { 1 } else { 0 })
    controller.onRequest = { => true }
}

@Test
func Wave14ContextRequestParkAdvancesBindingAndDeclaresMenu(): Unit {
    wave14ContextParkAcrossBinding(true)
}

@Test
func Wave14ContextRequestForeignBindingCannotDeclareMenu(): Unit {
    wave14ContextParkAcrossBinding(false)
}

private func wave14OrdinaryContextInstall(receiptBinding: UInt64, sourceRevisionOffset: Int64,
    expectedRows: Int64): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    let owner = Wave14ContextTextOwner("one two three")
    owner.revisionValue = 2
    let session = wave14ContextBoundSession(window, owner)
    let probe = window.commandProbe()
    let binding = probe.testContextMenuBinding()
    let contextMenu = probe.testContextMenuState()
    let base = wave14ContextScene(11)
    let nodes = ArrayList<CjguiComposableUiLayoutNode>()
    for (node in base.nodes()) {
        if (node.nodeId != 1003) { nodes.add(node) }
    }
    let sourceParagraph = cjguiComposableText(1003, "wave14-block-three", "three",
        CjguiComposableUiStyle(pointerInteractive: true))
    nodes.add(CjguiComposableUiLayoutNode(sourceParagraph, base.viewport, base.viewport,
        inputScopeId: WAVE14_CONTEXT_SCOPE))
    let scene = CjguiComposableUiScene(base.version, base.viewport, nodes)
    let target = scene.nodeForId(WAVE14_CONTEXT_PARAGRAPH)
    binding.adoptSelectionReceipt(4u64, CjguiPresentationTextSurface(1003, -1, scene.version))
    session.setSelection16(8, 8)
    @Assert(session.freezeSelectionTicket().selectionRevision, 3)
    @Assert(binding.nativeEpoch, 4u64)

    let transfer = CjguiWindowSelectionTransfer()
    let publication = CjguiSelectionCompletionPublication()
    let renderer = probe.testContextRendererSession()
    let observation = Wave14ContextInstallObservation()
    controller.onRequest = { =>
        let request = controller.lastRequest.getOrThrow()
        @Assert(request.selectionTicket.isNone(), true)
        let source = session.freezeSelectionTicket()
        let ticket = CjguiAcceptedSelectionTicket(binding.nativeEpoch, source,
            scene.version, target.nodeId, target.resourceId, target.nodeKind, target.value)
        let capturedTicket = CjguiTextSelectionTicket(source.contextEpoch, source.mirrorRevision,
            source.contentVersion, source.sourceVersion, source.selectionRevision + sourceRevisionOffset)
        let captured = CjguiAcceptedSelectionTicket(binding.nativeEpoch, capturedTicket,
            scene.version, target.nodeId, target.resourceId, target.nodeKind, target.value)

        // Supply the native capture at the boundary. The ordinary preparation
        // path must preserve the source ticket before the owner installs B.
        var candidate = CjguiInternalSelectionTransferCandidate()
        candidate.transferId = 24u64
        candidate.sourceRendererSessionGeneration = 1u64
        candidate.sourceWindowInstanceToken = 1u64
        candidate.sourceBindingEpoch = 4u64
        candidate.sourceNodeId = 1003u64
        candidate.sourceContextEpoch = UInt64(source.contextEpoch)
        candidate.sourceMirrorRevision = UInt64(source.mirrorRevision)
        candidate.sourceOwnerVersion = source.contentVersion
        candidate.targetNodeId = UInt64(target.nodeId)
        candidate.targetResourceId = target.resourceId
        candidate.targetNodeKind = UInt32(target.nodeKind)
        candidate.targetSceneVersion = UInt64(scene.version)
        candidate.targetProjectionVersion = UInt64(scene.version)
        candidate.targetAnchor16 = 2u32
        candidate.targetFocus16 = 2u32
        transfer.recordPreparedOrdinaryTransfer(candidate, "three", captured, None)

        observation.publishInstalled = contextMenu.parkedTextHitPublication(ticket, { => observation.completion }, { =>
            observation.declared = window.declareRestoredContextMenuCommand(request.requestId,
                wave14ContextCommand("wave14.context.undo", WAVE14_CONTEXT_PARAGRAPH), 931)
        })
        true
    }
    let event = wave14ContextMenuEvent(target.nodeId, target.nodeKind, scene.version, 35, 46)
    @Assert(probe.testRouteContextMenuWithoutWindow(scene, event), true)
    @Assert(controller.requests, 1)
    @Assert(contextMenu.commandCount(), 0)

    session.setSelection16(6, 6)
    binding.adoptSelectionReceipt(5u64, CjguiPresentationTextSurface(target.nodeId, target.resourceId, scene.version))
    let installedTicket = session.freezeSelectionTicket()
    @Assert(installedTicket.selectionRevision, 4)
    @Assert(binding.nativeEpoch, 5u64)
    let proof = transfer.prepared().getOrThrow()
    let candidate = proof.candidate
    var receipt = CjguiInternalSelectionTransferReceipt()
    receipt.transferId = candidate.transferId
    receipt.nodeId = candidate.targetNodeId
    receipt.resourceId = candidate.targetResourceId
    receipt.nodeKind = candidate.targetNodeKind
    receipt.sceneVersion = candidate.targetSceneVersion
    receipt.projectionVersion = candidate.targetProjectionVersion
    receipt.bindingEpoch = receiptBinding
    receipt.proxyGeneration = 5u64
    receipt.selectionRevision = 4u64
    receipt.selectionStart16 = 2u32
    receipt.selectionEnd16 = 2u32
    receipt.firstResponder = 1u8
    proof.activate(receipt)
    let selected = session.sourceSelectionSnapshot().getOrThrow()
    let completion = CjguiInstalledSelectionCompletion(4, renderer, selected, installedTicket,
        candidate, proof.receipt, proof.sourceBody, proof.currentTargetBody, sourceSemantic: proof.sourceSemantic)
    // A foreign receipt can be well-formed for its own binding, but cannot
    // authorize this pending request. Deliver it to the same adoption guard.
    @Assert(publication.record(completion, selected, installedTicket, receiptBinding, renderer), true)
    observation.completion = publication.current(selected, installedTicket, receiptBinding, renderer)
    @Assert(observation.completion.isSome(), true)
    @Assert(contextMenu.commandCount(), 0)
    observation.publishInstalled()
    @Assert(contextMenu.commandCount(), expectedRows)
    @Assert(observation.declared, expectedRows > 0)
    @Assert(contextMenu.contextMenuRequestMatches(controller.lastRequest.getOrThrow()), expectedRows > 0)
    controller.onRequest = { => true }
}

@Test
func Wave14ContextRequestOrdinaryInstallAdoptsPreInstallTicket(): Unit {
    wave14OrdinaryContextInstall(5u64, 0, 1)
}

@Test
func Wave14ContextRequestOrdinaryInstallRefusesForeignBinding(): Unit {
    wave14OrdinaryContextInstall(6u64, 0, 0)
}

@Test
func Wave14ContextRequestOrdinaryInstallRefusesWrongSourceRevision(): Unit {
    wave14OrdinaryContextInstall(5u64, 1, 0)
}

@Test
func Wave14ContextRequestInstalledHistoryWaitsForCloseAndAppliesOnce(): Unit {
    let controller = Wave14ContextRequestController()
    let window = CjguiComposableUiWindow(controller)
    let session = wave14ContextBoundSession(window, Wave14ContextTextOwner("one two three"))
    session.setSelection16(4, 4)
    let probe = window.commandProbe()
    let contextMenu = probe.testContextMenuState()
    let binding = probe.testContextMenuBinding()
    binding.adoptSelectionReceipt(25u64, CjguiPresentationTextSurface(WAVE14_CONTEXT_PARAGRAPH, -1, 78))
    let base = wave14ContextScene(78)
    let target = base.nodeForId(WAVE14_CONTEXT_PARAGRAPH)
    let event = wave14ContextMenuEvent(target.nodeId, target.nodeKind, base.version, 35, 46)
    @Assert(probe.testRouteContextMenuWithoutWindow(base, event), true)
    let request = controller.lastRequest.getOrThrow()
    let before = session.sourceSelectionSnapshot().getOrThrow()
    let ticket = session.freezeSelectionTicket()
    let intent = CjguiContextRestoreIntent(request.requestId, "wave14.context.undo", 78, 25u64, ticket, before)
    @Assert(intent.start(session), "")
    let observation = Wave14ContextInstallObservation()
    let command = CjguiRestoredContextMenuCommand(request, "wave14.context.undo", 0u64, before, ticket, intent,
        { => observation.applies += 1; true })
    command.noteRestoreId(18)
    intent.observeRestoreState("installed")
    contextMenu.trackRestoredCommand(command)
    let returned = CjguiContextMenuReturnReceipt(18, probe.testContextRendererSession(), 25u64,
        ticket.contextEpoch, before, target.nodeId, target.resourceId, target.nodeKind, target.value)
    let bounds = base.viewport
    let withMenu = base.nodes()
    let layer = CjguiComposableUiNode(930, "menu", CJGUI_COMPOSABLE_UI_TEXT, "", "", "", -1,
        CjguiComposableUiStyle(), layerId: request.layerId)
    withMenu.add(CjguiComposableUiLayoutNode(layer, bounds, bounds))
    probe.testSetContextInputScene(CjguiComposableUiScene(78, bounds, withMenu))
    let handoff = window.testContextOwnerHandoff()
    @Assert(contextMenu.dispatchInstalledCommand(command, session, before, returned, handoff), false)
    @Assert(contextMenu.hasRestoredCommand(), true)
    @Assert(observation.applies, 0)
    probe.testSetContextInputScene(wave14ContextScene(79))
    @Assert(contextMenu.dispatchInstalledCommand(command, session, before, returned, handoff), true)
    @Assert(contextMenu.dispatchInstalledCommand(command, session, before, returned, handoff), false)
    @Assert(observation.applies, 1)

    let moved = CjguiSourceSelectionSnapshot(before.version, before.revision + 1, before.anchorByte + 1,
        before.focusByte + 1, documentId: before.documentId, sessionEpoch: before.sessionEpoch,
        viewGeneration: before.viewGeneration)
    let invalidReturns = [
        CjguiContextMenuReturnReceipt(18, probe.testContextRendererSession() + 1u64, 25u64,
            ticket.contextEpoch, before, target.nodeId, target.resourceId, target.nodeKind, target.value),
        CjguiContextMenuReturnReceipt(18, probe.testContextRendererSession(), 25u64,
            ticket.contextEpoch, moved, target.nodeId, target.resourceId, target.nodeKind, target.value),
        CjguiContextMenuReturnReceipt(18, probe.testContextRendererSession(), 25u64,
            ticket.contextEpoch, before, target.nodeId + 1, target.resourceId, target.nodeKind, target.value)
    ]
    for (invalid in invalidReturns) {
        let rejected = CjguiContextRestoreIntent(request.requestId, "wave14.context.redo", 78, 25u64, ticket, before)
        @Assert(rejected.start(session), "")
        let next = CjguiRestoredContextMenuCommand(request, "wave14.context.redo", 0u64, before, ticket, rejected,
            { => observation.applies += 1; true })
        next.noteRestoreId(18)
        rejected.observeRestoreState("installed")
        contextMenu.trackRestoredCommand(next)
        @Assert(contextMenu.dispatchInstalledCommand(next, session, before, invalid, handoff), false)
        @Assert(contextMenu.hasRestoredCommand(), false)
        @Assert(rejected.outcome(), "cancelled:text_return_receipt_mismatch")
    }
    @Assert(observation.applies, 1)

}
