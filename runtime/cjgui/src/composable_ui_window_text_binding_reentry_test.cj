package cjgui

import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

private class TextBindingReentryController <: CjguiComposableUiController & CjguiComposableUiPointerCaptureVersionProvider {
    var window: ?CjguiComposableUiWindow = None
    var priorRequest: Int64 = -1
    var captureReads: Int64 = 0
    var captureRevisionDelta: Int64 = 1
    var publications: Int64 = 0
    var pendingDuringCapture: Int64 = -2
    var priorDuringCapture = "unread"
    var pointerSceneAfterCapture: ?CjguiComposableUiScene = None
    let pointerReplacementOwner = FakeTextOwner("replacement")


    public func pointerCaptureVersion(node: CjguiComposableUiLayoutNode): Int64 {
        captureReads += 1
        if (let Some(value) <- window) {
            pendingDuringCapture = value.pendingSelectionRestoreId()
            priorDuringCapture = value.selectionRestoreState(priorRequest)
            if (let Some(scene) <- pointerSceneAfterCapture) {
                let _ = value.bindRangeTextSession(9702, "pointer-replacement", pointerReplacementOwner,
                    pointerReplacementOwner, 9802, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
                let _ = value.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, 9703)
            }
        }
        return node.nodeId + captureRevisionDelta
    }

    public func uiSceneVersion(): Int64 { return 1 }
    public func buildUi(): CjguiComposableUiNode {
        return cjguiComposableVertical(9700, "binding-reentry", CjguiComposableUiStyle())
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
}

private class TextBindingReentrySource <: CjguiRangeTextSource {
    let body = FakeTextOwner("outer")
    let inner = FakeTextOwner("inner")
    let window: CjguiComposableUiWindow
    var entered = false
    var sawEmpty = false
    var nodeBefore: Int64 = -2
    var innerInstalled = false
    var innerSession: ?CjguiTextSession = None

    init(window: CjguiComposableUiWindow) { this.window = window }
    public func rangeTextVersion(): Int64 { return body.rangeTextVersion() }
    public func confirmRangeTextVersion(expectedVersion: Int64, action: () -> Bool): Bool {
        return body.confirmRangeTextVersion(expectedVersion, action)
    }
    public func rebaseRangeTextSelection(fromVersion: Int64, startByte: Int64,
        endByte: Int64): ?(Int64, Int64, Int64) {
        return body.rebaseRangeTextSelection(fromVersion, startByte, endByte)
    }
    public func rangeTextByteLength(): Int64 { return body.rangeTextByteLength() }
    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        if (!entered) {
            entered = true
            sawEmpty = window.textSession().isNone()
            nodeBefore = window.ownedTextSessionBoundNodeId()
            let nested = window.bindRangeTextSession(9702, "inner", inner, inner, 9802,
                CJGUI_COMPOSABLE_UI_TEXT_INPUT)
            innerSession = Some(nested)
            innerInstalled = window.textSession().isSome() && window.ownedTextSessionBoundNodeId() == 9702 &&
                window.textSessionMirrorText() == "inner"
        }
        return body.readRangeText(startByte, maxBytes)
    }
}

@Test
func textBindingSourceReentryPublishesOuterAfterInnerWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let original = FakeTextOwner("original")
    let old = window.bindRangeTextSession(9701, "original", original, original, 9801,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(old.isBound(), true)
    let source = TextBindingReentrySource(window)
    let outer = window.bindRangeTextSession(9703, "outer", source, source.body, 9803,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(source.entered, true)
    @Assert(source.sawEmpty, true)
    @Assert(source.nodeBefore, -1)
    @Assert(source.innerInstalled, true)
    @Assert(source.innerSession.getOrThrow().isBound(), true)
    @Assert(old.isBound(), false)
    @Assert(outer.isBound(), true)
    @Assert(refEq(window.textSession().getOrThrow(), outer), true)
    @Assert(window.ownedTextSessionBoundNodeId(), 9703)
    @Assert(window.textSessionMirrorText(), "outer")
}

@When[os == "macOS"]
@Test
func selectionRestoreSettlementRejectsStaleRequestWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let source = FakeTextOwner("original")
    let session = window.bindRangeTextSession(9701, "restore-source", source, source, 9801,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(session.isBound(), true)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)

    let first = window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 1, 2)
    @Assert(first > 0, true)
    @Assert(window.selectionRestoreState(first), "pending")
    @Assert(window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 1, 2), first)

    let second = window.requestTextSelectionRestore(9701, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT, "original", 3, 4)
    @Assert(second > first, true)
    @Assert(window.selectionRestoreState(first), "superseded")
    @Assert(window.pendingSelectionRestoreId(), second)
    @Assert(window.cancelSelectionRestoreForAuthorFocus(first), false)
    @Assert(window.selectionRestoreState(second), "pending")

    @Assert(window.cancelSelectionRestoreForAuthorFocus(second), true)
    @Assert(window.selectionRestoreState(second), "human_selection_superseded")
    @Assert(window.pendingSelectionRestoreId(), -1)
    @Assert(window.cancelSelectionRestoreForAuthorFocus(second), false)
    @Assert(window.textSessionMirrorText(), "original")
}

@When[os == "macOS"]
@Test
func mappedSelectionRestoreCapturesAfterRetiringPredecessorWithoutWindow(): Unit {
    let controller = TextBindingReentryController()
    let window = CjguiComposableUiWindow(controller)
    let source = FakeTextOwner("original")
    let nodeId: Int64 = 9701
    let resource: Int64 = 9801
    let kind = CJGUI_COMPOSABLE_UI_TEXT_INPUT
    let session = window.bindRangeTextSession(nodeId, "mapped-restore", source, source, resource, kind)
    @Assert(session.isBound(), true)
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let field = cjguiComposableTextInput(nodeId, "mapped-restore", "Document", "original", resource, CjguiComposableUiStyle())
    let scene = CjguiComposableUiScene(1, bounds, ArrayList<CjguiComposableUiLayoutNode>([
        CjguiComposableUiLayoutNode(field, bounds, bounds)]))
    // Use the existing input-only fixture. An absent target sets the fixture
    // scene without dispatching a hover event or invoking application code.
    @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, nodeId + 1), false)
    let ticket = window.freezeAcceptedSelection(nodeId).getOrThrow()
    let first = window.requestTextSelectionRestore(nodeId, resource, kind, "original", 1, 2)
    @Assert(first > 0, true)
    @Assert(window.selectionRestoreState(first), "pending")
    controller.window = Some(window)
    controller.priorRequest = first
    try {
        let refused = window.requestAcceptedSelectionRestore(ticket, 3, 4, -1, 4,
            { => controller.publications += 1 })
        @Assert(refused, -1)
        @Assert(controller.captureReads, 0)
        @Assert(window.pendingSelectionRestoreId(), first)
        let current = window.requestAcceptedSelectionRestore(ticket, 3, 4, 3, 4,
            { => controller.publications += 1 })
        @Assert(current > first, true)
        @Assert(controller.captureReads, 1)
        @Assert(controller.pendingDuringCapture, -1)
        @Assert(controller.priorDuringCapture, "superseded")
        @Assert(window.pendingSelectionRestoreId(), current)

        // A capture revision change is observed by the actual pump before it
        // can arm a new native installation from that expired source mapping.
        controller.captureRevisionDelta = 2
        window.pumpPendingSelectionRestore()
        @Assert(controller.captureReads, 2)
        @Assert(controller.pendingDuringCapture, current)
        @Assert(window.selectionRestoreState(current), "source_mapping_superseded")
        @Assert(window.pendingSelectionRestoreId(), -1)
        @Assert(controller.publications, 0)
        @Assert(source.writeCalls, 0)
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    } finally {
        controller.window = None
    }
}

@Test
func delayedSourceAndPresentationTerminalsKeepTheNewCompositionWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let owner = FakeTextOwner("abc")
    let session = window.bindRangeTextSession(9701, "input", owner, owner, 9801, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    session.setSelection16(0, 2)
    @Assert(session.updateComposition("A", 0, 2, 0, 1, 1, compositionId: 41).accepted, true)
    session.cancelComposition(compositionId: 41)
    @Assert(session.updateComposition("B", 0, 2, 0, 1, 1, compositionId: 42).accepted, true)
    let refused = window.textSessionCompositionStaleRefusalCount()
    @Assert(window.compositionProbe().testRouteLateOwnedCompositionPhase(2u32, 41), false)
    @Assert(window.compositionProbe().testRouteLateOwnedCompositionPhase(3u32, 41), false)
    @Assert(window.compositionProbe().testRouteLatePresentationCompositionPhase(2u32, 41, 42), false)
    @Assert(window.compositionProbe().testRouteLatePresentationCompositionPhase(3u32, 41, 42), false)
    @Assert(window.textSessionCompositionStaleRefusalCount(), refused + 4)
    @Assert(session.compositionIdValue(), 42)
    @Assert(session.compositionText(), "B")
    @Assert(owner.writeCalls, 0)
    @Assert(owner.text(), "abc")
    @Assert(window.isRefusedRangeTextRecoveryPending(), false)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

@Test
func pointerAccessReadsSceneAndBindingAfterOwnerCallbackWithoutWindow(): Unit {
    let controller = TextBindingReentryController()
    let window = CjguiComposableUiWindow(controller)
    controller.window = Some(window)
    try {
        let previous = FakeTextOwner("original")
        let old = window.bindRangeTextSession(9701, "pointer-original", previous, previous, 9801,
            CJGUI_COMPOSABLE_UI_TEXT_INPUT)
        let bounds = CjguiComposableUiRect(0, 0, 240, 80)
        let field = cjguiComposableTextInput(9701, "pointer-original", "Original", "original", 9801,
            CjguiComposableUiStyle())
        let original = CjguiComposableUiLayoutNode(field, bounds, bounds)
        let accepted = CjguiComposableUiScene(41, bounds, ArrayList<CjguiComposableUiLayoutNode>([original]))
        @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(accepted, 43u32, 9703), false)
        let replacement = cjguiComposableTextInput(9702, "pointer-replacement", "Replacement", "replacement", 9802,
            CjguiComposableUiStyle())
        controller.pointerSceneAfterCapture = Some(CjguiComposableUiScene(42, bounds,
            ArrayList<CjguiComposableUiLayoutNode>([CjguiComposableUiLayoutNode(replacement, bounds, bounds)])))

        let (version, scene, binding) = window.pointerProbe().testReadPointerStateAfterOwnerCallback(original)
        @Assert(controller.captureReads, 1)
        @Assert(version, 9702)
        @Assert(scene, 42)
        @Assert(binding, 9702)
        @Assert(old.isBound(), false)
        @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    } finally {
        controller.window = None
    }
}

@Test
func ownedSelectionSubmissionsRetainThenSupersedeWithoutWindow(): Unit {
    let controller = TextBindingReentryController()
    let window = CjguiComposableUiWindow(controller)
    let body = String.fromUtf8(Array<Byte>(1200, repeat: 97u8))
    let source = FakeTextOwner(body)
    let session = window.bindRangeTextSession(9701, "selection-submission", source, source, 9801,
        CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(session.isBound(), true)
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let field = cjguiComposableTextInput(9701, "selection-submission", "Document", body, 9801,
        CjguiComposableUiStyle())
    let scene = CjguiComposableUiScene(1, bounds, ArrayList<CjguiComposableUiLayoutNode>([
        CjguiComposableUiLayoutNode(field, bounds, bounds)]))
    @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, 9703), false)
    let ticket = window.freezeAcceptedSelection(9701).getOrThrow()
    let first = window.submitAcceptedSelection(ticket, 1, 2, 1, 2, { => controller.publications += 1 })
    let firstId = match (first) { case CjguiSelectionSubmission.Retained(id) => id; case _ => -1 }
    @Assert(firstId > 0, true)
    @Assert(window.selectionRestoreState(firstId), "pending")

    let second = window.submitAcceptedSourceSelection(ticket, 4, 6, 4, 6, { => controller.publications += 1 })
    let secondId = match (second) { case CjguiSelectionSubmission.Retained(id) => id; case _ => -1 }
    @Assert(secondId > firstId, true)
    @Assert(window.selectionRestoreState(firstId), "superseded")
    @Assert(window.pendingSelectionRestoreId(), secondId)
    @Assert(window.selectionRestoreState(secondId), "pending")
    @Assert(controller.publications, 0)
    @Assert(source.writeCalls, 0)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

private func capturedSidebandFixture(binding: UInt64): InternalRendererPumpResult {
    return InternalRendererPumpResult(CJGUI_INTERNAL_RENDERER_OK, 51u32, 0u32, 0u32, 0u32,
        9701u64, 1u64, 9801, UInt32(CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT),
        0, 0, 0.0, 0.0, 0.0, 0.0, false, 0, 0u32, -1, 0, -1, 0, 0u64, binding,
        0u64, 0u64, 0u64, 0u64, -1, 0u64, 0u64)
}

@Test
func capturedRangeWithoutClaimRefusesOnlyCurrentBindingWithoutWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let source = FakeTextOwner("body")
    let session = window.bindRangeTextSession(9701, "captured-sideband", source, source, 9801,
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let node = cjguiComposableMultilineTextInput(9701, "captured-sideband", "Document", "body", 9801,
        CjguiComposableUiStyle())
    let scene = CjguiComposableUiScene(1, bounds, ArrayList<CjguiComposableUiLayoutNode>([
        CjguiComposableUiLayoutNode(node, bounds, bounds)]))
    @Assert(window.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, 9703), false)
    let binding = window.freezeAcceptedSelection(9701).getOrThrow().bindingEpoch

    @Assert(window.pointerProbe().testRouteCapturedSidebandWithoutWindow(capturedSidebandFixture(binding + 1u64)), false)
    @Assert(window.textSessionRangeDecisionCount(), 0)
    @Assert(window.isRefusedRangeTextRecoveryPending(), false)
    @Assert(session.awaitingCalibration(), false)

    @Assert(window.pointerProbe().testRouteCapturedSidebandWithoutWindow(capturedSidebandFixture(binding)), false)
    @Assert(window.textSessionRangeDecisionCount(), 1)
    @Assert(window.textSessionRefusedCount(), 1)
    @Assert(window.textSessionLastDecision().getOrThrow().reason, "installed_range_sideband_invalid")
    @Assert(window.isRefusedRangeTextRecoveryPending(), true)
    @Assert(session.awaitingCalibration(), true)
    @Assert(source.writeCalls, 0)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
}

private class PlainNavigationReentryOwner <: CjguiRangeTextSource & CjguiRangeTextEditSink &
    CjguiRangeTextSelectionOwner {
    let body = FakeTextOwner("unchanged body")
    var selectionWrites: Int64 = 0
    var selectionReservations: Int64 = 0
    var readsBeforeRebind: Int64 = 0
    var selectionChangeCalls: Int64 = 0
    var rebind: ?(CjguiComposableUiWindow, PlainNavigationReentryOwner, Int64, CjguiComposableUiScene) = None
    var entered = false

    public func rangeTextVersion(): Int64 { return body.rangeTextVersion() }
    public func rangeTextByteLength(): Int64 { return body.rangeTextByteLength() }

    public func readRangeText(startByte: Int64, maxBytes: Int64): CjguiRangeTextSlice {
        return body.readRangeText(startByte, maxBytes)
    }

    public func confirmRangeTextVersion(expectedVersion: Int64, action: () -> Bool): Bool {
        return body.confirmRangeTextVersion(expectedVersion, action)
    }

    public func rebaseRangeTextSelection(fromVersion: Int64, startByte: Int64,
        endByte: Int64): ?(Int64, Int64, Int64) {
        return body.rebaseRangeTextSelection(fromVersion, startByte, endByte)
    }

    public func applyRangeTextEdit(baseVersion: Int64, startByte: Int64, endByte: Int64,
        inserted: String): CjguiRangeTextEditOutcome {
        return body.applyRangeTextEdit(baseVersion, startByte, endByte, inserted)
    }

    public func sourceSelectionSnapshot(): CjguiSourceSelectionSnapshot {
        if (let Some((host, replacement, node, scene)) <- rebind) {
            readsBeforeRebind -= 1
            if (readsBeforeRebind == 0) {
                // Clear first so callbacks while retiring this session cannot
                // replay the replacement. This is the real owner read seam.
                rebind = None
                entered = true
                let _ = host.bindRangeTextSession(node, "plain-new", replacement, replacement, 9890,
                    CJGUI_COMPOSABLE_UI_TEXT_INPUT)
                let _ = host.interactionProbe().testApplyHoverIntentWithoutWindow(scene, 43u32, node + 100)
            }
        }
        return CjguiSourceSelectionSnapshot(body.ver, 1, 0, 0)
    }

    public func setSourceSelection(version: Int64, anchorByte: Int64, focusByte: Int64): Bool {
        selectionWrites += 1
        return false
    }

    public func reserveSourceSelection(version: Int64, expectedRevision: Int64,
        anchorByte: Int64, focusByte: Int64, decision: CjguiSelectionDecision): Int64 {
        selectionReservations += 1
        return -1
    }

    public func settleSourceSelection(revision: Int64): Unit {}
}

private func plainNavigationReentryScene(node: Int64, version: Int64): CjguiComposableUiScene {
    let bounds = CjguiComposableUiRect(0, 0, 240, 80)
    let field = cjguiComposableTextInput(node, "plain-test", "Document", "unchanged body", 9890,
        CjguiComposableUiStyle())
    return CjguiComposableUiScene(version, bounds, ArrayList<CjguiComposableUiLayoutNode>([
        CjguiComposableUiLayoutNode(field, bounds, bounds)]))
}

private func plainNavigationRefusal(outcome: CjguiPlainIntentDisposition): String {
    return match (outcome) {
        case Refused(reason) => reason
        case NeedPrepare(reason) => "prepare:" + reason
        case _ => "unexpected_outcome"
    }
}

private func checkPlainNavigationReentry(ownerRead: Int64, replacementNode: Int64, outcome: String): Unit {
    let host = CjguiComposableUiWindow(TextBindingReentryController())
    let original = PlainNavigationReentryOwner()
    let replacement = PlainNavigationReentryOwner()
    let old = host.bindRangeTextSession(9720, "plain-old", original, original, 9890, CJGUI_COMPOSABLE_UI_TEXT_INPUT)
    @Assert(host.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(host.interactionProbe().testApplyHoverIntentWithoutWindow(plainNavigationReentryScene(9720, 1), 43u32, 9820), false)
    // The target exists and matches the accepted mirror. With no active
    // reentry the public path reaches native geometry and names its lack of
    // a native session. No refresh or AppKit window is needed for this case.
    @Assert(plainNavigationRefusal(host.handlePlainHorizontalIntent(false, false)), "unavailable")

    original.readsBeforeRebind = ownerRead
    original.rebind = Some((host, replacement, replacementNode, plainNavigationReentryScene(replacementNode, 2)))
    @Assert(plainNavigationRefusal(host.handlePlainHorizontalIntent(false, false)), outcome)
    @Assert(original.entered, true)
    @Assert(old.isBound(), false)
    @Assert(host.ownedTextSessionBoundNodeId(), replacementNode)
    @Assert(host.textSessionMirrorText(), "unchanged body")
    @Assert(host.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(host.textSessionRangeDecisionCount(), 0)
    @Assert(original.body.writeCalls, 0)
    @Assert(original.selectionWrites, 0)
    @Assert(original.selectionReservations, 0)
    @Assert(replacement.body.writeCalls, 0)
    @Assert(replacement.selectionWrites, 0)
    @Assert(replacement.selectionReservations, 0)
}

@When[os == "macOS"]
@Test
func plainNavigationRefusesSameNodeRebindDuringSemanticValidationWithoutWindow(): Unit {
    // Reads 1/2 freeze the original ticket and range. Read 3 validates that
    // frozen ticket and must reject after its owner synchronously rebinds.
    checkPlainNavigationReentry(3, 9720, "selection_ticket_stale")
}

@When[os == "macOS"]
@Test
func plainNavigationReadsLiveNodeAfterAcceptedTicketCallbackWithoutWindow(): Unit {
    // Read 4 belongs to freezeAcceptedSelection. Its callback leaves only
    // the new node in the accepted scene, with the same mirror. Using the
    // earlier node would reject text_binding_stale without querying native.
    checkPlainNavigationReentry(4, 9721, "unavailable")
}

@When[os == "macOS"]
@Test
func ownerSelectionBootstrapKeepsOriginalInitialFocusWithoutNativeWindow(): Unit {
    let window = CjguiComposableUiWindow(TextBindingReentryController())
    let owner = PlainNavigationReentryOwner()
    let node: Int64 = 9760
    let resource: Int64 = 9761
    let bound = window.bindRangeTextSession(node, "owner-selection-preflight", owner, owner, resource,
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(bound.isBound(), true)
    @Assert(window.performTextOwnerSelectionChange({ =>
        owner.selectionChangeCalls += 1
        return (true, 1, 1)
    }), true)
    @Assert(owner.selectionChangeCalls, 1)
    @Assert(window.requestInitialOwnedTextFocusRestore(), true)
    @Assert(window.performTextOwnerSelectionChange({ =>
        owner.selectionChangeCalls += 1
        return (true, 1, 1)
    }), false)
    @Assert(owner.selectionChangeCalls, 1)
    @Assert(window.beginDeferredTextInput().isNone(), true)
    @Assert(window.submitDeferredTextInput(1u64), false)
    @Assert(window.locateAcceptedMultilineRange(node, resource, 1, "unchanged body", 0, 1), "window_unavailable")
    @Assert(window.restoreAcceptedMultilineSelection(node, resource, 1, "unchanged body", 0, 1), "window_unavailable")

    window.releaseTextSession()
    @Assert(bound.isBound(), false)
    let replacement = window.bindRangeTextSession(node, "owner-selection-rebound", owner, owner, resource,
        CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    @Assert(replacement.isBound(), true)
    @Assert(window.performTextOwnerSelectionChange({ =>
        owner.selectionChangeCalls += 1
        return (true, 1, 1)
    }), true)
    @Assert(owner.selectionChangeCalls, 2)
    @Assert(window.testSessionToken(), CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN)
    @Assert(owner.body.writeCalls, 0)
    @Assert(owner.selectionReservations, 0)
}
