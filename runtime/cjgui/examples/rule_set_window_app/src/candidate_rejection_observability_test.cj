// Window-level contract for a rejected scene candidate.
//
// The framework refuses an invalid candidate (for example two declarations
// sharing one numeric node id) and keeps the previously accepted scene live.
// That rejection must stay diagnosable through window progress: an external
// operator driving the window has to be able to tell why the visible scene did
// not follow its change without a diagnostic build. This test pins the concrete
// reason, the retained scene, and the recovery once the declaration is fixed.
package cjgui_rule_set_window_app

import cjgui.*
import cjgui_rule_set_application.*
import cjgui_shared_operation_core.*
import std.collection.*
import std.unittest.*
import std.unittest.testmacro.*

// The window accepts a scene on ordinary host turns (a retained candidate or an
// image/drawable preparation may span several of them), so tests request the
// refresh and pump until the accepted scene reaches the target and no refresh
// remains pending. The earlier synchronous-return assertions are not part of
// the current contract.
//
// Cleanup closes the window, not the Host: Host.close() calls the process-global
// stopApplicationLoop, and creating another native window in the same test
// process after that stop aborts the renderer bridge (runtime lifecycle defect
// in this frozen tree). The Host owns no external connection in these tests.
private func pumpRejectSceneAccepted(host: CjguiMacosApplicationHost, window: CjguiComposableUiWindow,
    atLeast!: Int64 = 1): Bool {
    let _ = window.refresh()
    var turns: Int64 = 0
    while (turns < 128) {
        let progress = window.windowProgress()
        if (progress.acceptedSceneVersion >= atLeast && progress.pendingRefreshReason == "none") {
            return true
        }
        if (!host.isOpen()) {
            break
        }
        let _ = host.pumpOneTurn()
        turns += 1
    }
    let progress = window.windowProgress()
    return progress.acceptedSceneVersion >= atLeast && progress.pendingRefreshReason == "none"
}

private func pumpRejectNextScene(host: CjguiMacosApplicationHost, window: CjguiComposableUiWindow): Bool {
    return pumpRejectSceneAccepted(host, window, atLeast: window.windowProgress().acceptedSceneVersion + 1)
}

private class CjguiRejectingSceneController <: CjguiComposableUiController {
    private var versionValue: Int64 = 1
    // When set, the second declaration reuses the first one's node id.
    public var duplicateNodeId: Bool = false
    // Ordinary content of the second declaration, used to prove the window is
    // fully working again after a rejection.
    public var secondLabel: String = "第二"

    public func bump(): Unit {
        versionValue += 1
    }

    public func uiSceneVersion(): Int64 {
        return versionValue
    }

    public func buildUi(): CjguiComposableUiNode {
        let root = cjguiComposableVertical(1, "reject-root", CjguiComposableUiStyle())
        root.add(cjguiComposableButton(2, "reject-first", "第一", "REJECT_FIRST", -1,
            CjguiComposableUiStyle(fixedHeight: 30)))
        root.add(cjguiComposableButton(if (duplicateNodeId) { 2 } else { 3 }, "reject-second", secondLabel,
            "REJECT_SECOND", -1, CjguiComposableUiStyle(fixedHeight: 30)))
        return root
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
@Test
func rejectedCandidateKeepsLiveSceneAndPublishesItsReason(): Unit {
    let controller = CjguiRejectingSceneController()
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Rejected candidate", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let accepted = window.windowProjection()
    @Assert(accepted.acceptedSceneVersion > 0, true)
    @Assert(accepted.lastNativeFailure, "none")

    // A duplicate declaration is rejected; the accepted scene must not move.
    controller.duplicateNodeId = true
    controller.bump()
    @Assert(window.refreshIfNeeded(), false)
    let rejected = window.windowProjection()
    @Assert(rejected.lastNativeFailure, "duplicate_node_id")
    @Assert(rejected.pendingRefreshReason, "refresh_duplicate_node_id")
    @Assert(rejected.acceptedSceneVersion, accepted.acceptedSceneVersion)
    @Assert(rejected.submittedSceneVersion, accepted.submittedSceneVersion)

    // Fixing the declaration recovers in the same session, without a restart.
    // The repaired declaration is identical to the accepted scene again, so the
    // window legitimately republishes it without a new native scene version.
    controller.duplicateNodeId = false
    controller.bump()
    @Assert(pumpRejectSceneAccepted(host, window, atLeast: accepted.acceptedSceneVersion), true)
    let recovered = window.windowProjection()
    @Assert(recovered.lastNativeFailure, "none")
    @Assert(recovered.pendingRefreshReason, "none")
    @Assert(recovered.acceptedSceneVersion, accepted.acceptedSceneVersion)
    @Assert(window.isOpen(), true)

    // A real content change after the rejection must still reach the window.
    controller.secondLabel = "第二（已恢复）"
    controller.bump()
    @Assert(pumpRejectNextScene(host, window), true)
    let functioning = window.windowProjection()
    @Assert(functioning.lastNativeFailure, "none")
    @Assert(functioning.acceptedSceneVersion > accepted.acceptedSceneVersion, true)
    } finally {
        window.close()
    }
}

// --- rejected scene with a generated candidate ------------------------------
//
// A generated structure is only published when the window's scene transaction
// accepts it. When the scene is rejected (here: a duplicate declaration in the
// handwritten half of the same scene), the candidate must be rolled back: the
// accepted structure, its version and the accepted editor stay operable, and a
// later legal structure can still be committed.

private class CjguiGeneratedRejectionSceneController <: CjguiComposableUiController &
    CjguiComposableUiSceneRefreshParticipant {
    private let region: CjguiRuleSetGeneratedRegion
    private var versionValue: Int64 = 1
    // When set, the second declaration reuses the first one's node id.
    public var duplicateNodeId: Bool = false

    public init(domain: CjguiRuleSetEditingDomain) {
        this.region = CjguiRuleSetGeneratedRegion(domain)
        this.versionValue = 1
    }

    public func generatedRegion(): CjguiRuleSetGeneratedRegion {
        return region
    }

    public func bump(): Unit {
        versionValue += 1
    }

    public func uiSceneVersion(): Int64 {
        return versionValue + region.revision()
    }

    public func buildUi(): CjguiComposableUiNode {
        let theme = CjguiComposableUiTheme.beaconDark()
        let root = cjguiComposableVertical(1, "gen-reject-root", CjguiComposableUiStyle(gap: 4))
        root.add(cjguiComposableButton(2, "gen-reject-anchor", "锚点", "GEN_ANCHOR", -1,
            CjguiComposableUiStyle(fixedHeight: 30)))
        root.add(cjguiComposableButton(if (duplicateNodeId) { 2 } else { 3 }, "gen-reject-second", "第二",
            "GEN_SECOND", -1, CjguiComposableUiStyle(fixedHeight: 30)))
        root.add(region.buildSection(theme, CjguiComposableUiStyle()))
        return root
    }

    public func beginSceneRefresh(): Bool {
        return region.beginSceneRefresh()
    }

    public func prepareSceneRefresh(): Bool {
        return region.prepareSceneRefresh()
    }

    public func candidateSceneCommands(): ArrayList<CjguiComposableUiCommand> {
        return ArrayList<CjguiComposableUiCommand>()
    }

    public func commitSceneRefresh(): Unit {
        region.commitSceneRefresh()
    }

    public func rollbackSceneRefresh(): Unit {
        region.rollbackSceneRefresh()
    }

    public func applyUiEvent(event: CjguiComposableUiEvent): CjguiComposableUiDispatchResult {
        return region.handleEvent(event)
    }

    public func rejectUiEvent(eventKind: Int64, nodeId: Int64): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(false)
    }

    public func requestWindowClose(): CjguiComposableUiDispatchResult {
        return CjguiComposableUiDispatchResult(true, shouldClose: true)
    }
}

private let GEN_REJECT_S1: String = """
GENERATED_UI_STRUCTURE 1
NODE 0 panel vertical
NODE 1 nameField textInput field=label
END
"""

private let GEN_REJECT_S2: String = """
GENERATED_UI_STRUCTURE 1
NODE 0 panel2 vertical
NODE 1 note label
PROPERTY 1 note text 第二版
NODE 1 nameField textInput field=label
END
"""

@Test
func rejectedSceneRollsBackGeneratedCandidateAndKeepsEditor(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("回滚续写", true, 7, "cache", "gen-reject-create").applied, true)
    let recordId = domain.selectedRecordId()
    @Assert(recordId >= 0, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Rejected generated candidate", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()

    // First structure is accepted normally.
    @Assert(region.submitStructure(GEN_REJECT_S1, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 1)
    let acceptedBefore = window.windowProjection()
    let nodeBefore = region.acceptedNodeIdForKey("nameField")
    @Assert(nodeBefore > 0, true)

    // The next candidate is received while the scene itself becomes invalid.
    @Assert(region.submitStructure(GEN_REJECT_S2, 1).candidateAccepted, true)
    controller.duplicateNodeId = true
    controller.bump()
    @Assert(window.refreshIfNeeded(), false)
    let rejected = window.windowProjection()
    @Assert(rejected.lastNativeFailure, "duplicate_node_id")
    @Assert(rejected.acceptedSceneVersion, acceptedBefore.acceptedSceneVersion)
    // The generated candidate was rolled back with the scene: nothing was
    // published, and its identities are gone.
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.acceptedNodeIdForKey("nameField"), nodeBefore)
    @Assert(region.acceptedNodeIdForKey("note"), -1)

    // The old accepted editor still writes the owner it was rendered for.
    let bounds = CjguiComposableUiRect(0, 0, 200, 26)
    let editor = CjguiComposableUiLayoutNode(
        cjguiComposableTextInput(nodeBefore, "gen-reject-nameField", "规则名称", "",
            CjguiRuleSetEditingDomain.formLabelResourceId, CjguiComposableUiStyle(fixedHeight: 26),
            fieldId: "label", operationActionName: "EDIT_DRAFT_TEXT", operationResourceId: recordId,
            displayValueRole: "draft"),
        bounds, bounds)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(editor, 28, "回滚后仍可写", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
        "回滚后仍可写")

    // Recovery: a repaired scene republishes the accepted structure, and a
    // fresh candidate can then be committed with the same identity.
    controller.duplicateNodeId = false
    controller.bump()
    @Assert(pumpRejectSceneAccepted(host, window, atLeast: acceptedBefore.acceptedSceneVersion), true)
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.submitStructure(GEN_REJECT_S2, 1).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 2)
    @Assert(region.acceptedNodeIdForKey("nameField"), nodeBefore)
    @Assert(window.windowProjection().lastNativeFailure, "none")
    } finally {
        window.close()
    }
}

// Candidate OWNERSHIP at the application provider (package A1): the token is
// allocated before the payload is decoded, so a malformed submit and a
// structure-version conflict are attributable to their own attempt, and two
// submitters that share a base version stay distinguishable.
@Test
func generatedCandidateTicketsArePerAttemptInTheApplicationProvider(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("票据归属", true, 7, "cache", "gen-ticket-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Candidate tickets", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()

    // (a) A payload that never becomes a structure still owns an attempt.
    let malformed = region.submitStructure("GENERATED_UI_STRUCTURE 1\nNODE 0 broken", 0)
    @Assert(malformed.accepted, false)
    @Assert(malformed.candidateToken > 0, true)
    let malformedTicket = region.candidateTicketPayload(malformed.candidateToken)
    @Assert(malformedTicket.contains("TERMINAL_STATE REJECTED"), true)
    @Assert(malformedTicket.contains("REASON malformed_node"), true)

    // (b) A structure-version conflict is also THIS attempt's rejection.
    let conflict = region.submitStructure(GEN_REJECT_S1, 7)
    @Assert(conflict.accepted, false)
    @Assert(conflict.candidateToken > malformed.candidateToken, true)
    let conflictTicket = region.candidateTicketPayload(conflict.candidateToken)
    @Assert(conflictTicket.contains("REASON structure_version_conflict"), true)
    @Assert(conflictTicket.contains("TERMINAL_STATE REJECTED"), true)

    // (c) Two submits against the SAME base version: the first is superseded,
    // never accepted, and the second becomes the accepted one only after the
    // scene transaction commits.
    let first = region.submitStructure(GEN_REJECT_S1, 0)
    let second = region.submitStructure(GEN_REJECT_S2, 0)
    @Assert(first.candidateAccepted, true)
    @Assert(second.candidateAccepted, true)
    @Assert(second.candidateToken > first.candidateToken, true)
    @Assert(first.receipt != second.receipt, true)
    let firstTicket = region.candidateTicketPayload(first.candidateToken)
    @Assert(firstTicket.contains("TERMINAL_STATE SUPERSEDED"), true)
    @Assert(firstTicket.contains("TERMINAL_STATE ACCEPTED"), false)
    @Assert(region.acceptedStructureVersion(), 0)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 1)
    let secondTicket = region.candidateTicketPayload(second.candidateToken)
    @Assert(secondTicket.contains("TERMINAL_STATE ACCEPTED"), true)
    @Assert(secondTicket.contains("CURRENT_ACCEPTED_TOKEN ${second.candidateToken}"), true)

    // (d) Accepted-then-replaced is an observation, not a rewrite: the earlier
    // ticket stays ACCEPTED while the endpoint reports a newer accepted token.
    let third = region.submitStructure(GEN_REJECT_S1, 1)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 2)
    let replacedTicket = region.candidateTicketPayload(second.candidateToken)
    @Assert(replacedTicket.contains("TERMINAL_STATE ACCEPTED"), true)
    @Assert(replacedTicket.contains("ACCEPTED_VERSION 1"), true)
    @Assert(replacedTicket.contains("CURRENT_ACCEPTED_TOKEN ${third.candidateToken}"), true)
    } finally {
        window.close()
    }
}

// §16.6 startup-load order. The first document load used to fail when native
// superseded the scene carrier that was carrying the document candidate (the
// first-frame pipelines / static layout basis settling while the candidate was
// at native promote): the provider rejected the candidate terminally even though
// nothing had judged its content, and the application fell back to the default
// seed. The RULES provider must keep such a candidate pending with the SAME
// token so the next ordinary scene transaction re-carries it, and the document
// ticket the startup wait reads must stay PENDING, never REJECTED. A genuine
// refusal still terminates. No window: the provider's own transaction hooks are
// exercised exactly as the window calls them.
@Test
func transportSupersededCarrierKeepsRulesDocumentCandidatePending(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("载入顺序", true, 7, "cache", "gen-superseded-create").applied, true)
    let region = CjguiRuleSetGeneratedRegion(domain)
    let theme = CjguiComposableUiTheme.beaconDark()
    let bodyStyle = CjguiComposableUiStyle()

    let submitted = region.submitStructure(GEN_REJECT_S1, 0)
    @Assert(submitted.candidateAccepted, true)
    let token = submitted.candidateToken
    @Assert(token > 0, true)
    @Assert(region.uiDocumentTicket(token).terminalState, "PENDING")

    // Scene transaction 1 carries the candidate through build/prepare and is
    // then cancelled by native as a transport supersession.
    @Assert(region.beginSceneRefresh(), true)
    let _ = region.buildSection(theme, bodyStyle)
    @Assert(region.prepareSceneRefresh(), true)
    region.rollbackSceneRefresh("native_source_superseded")
    // Nothing judged the content: same token, still pending, nothing accepted.
    let afterSupersede = region.uiDocumentTicket(token)
    @Assert(afterSupersede.terminalState, "PENDING")
    @Assert(afterSupersede.reason, "")
    @Assert(region.acceptedStructureVersion(), 0)
    @Assert(region.candidateStructureVersion(), 1)
    @Assert(region.statusText().contains("场景重载"), true)
    @Assert(region.statusText().contains("${token}"), true)

    // Scene transaction 2 re-carries the SAME candidate; no resubmission.
    @Assert(region.beginSceneRefresh(), true)
    let _ = region.buildSection(theme, bodyStyle)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    let accepted = region.uiDocumentTicket(token)
    @Assert(accepted.terminalState, "ACCEPTED")
    @Assert(accepted.acceptedVersion, 1)
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.candidateStructureVersion(), 0)
    @Assert(region.acceptedNodeIdForKey("nameField") > 0, true)

    // A genuine refusal of a later candidate still settles its ticket as
    // REJECTED and leaves the accepted structure untouched.
    let refused = region.submitStructure(GEN_REJECT_S2, 1)
    @Assert(refused.candidateAccepted, true)
    @Assert(region.beginSceneRefresh(), true)
    let _ = region.buildSection(theme, bodyStyle)
    @Assert(region.prepareSceneRefresh(), true)
    region.rollbackSceneRefresh("owner_or_view_changed")
    let refusedTicket = region.uiDocumentTicket(refused.candidateToken)
    @Assert(refusedTicket.terminalState, "REJECTED")
    @Assert(refusedTicket.sceneState, "scene_rejected:owner_or_view_changed")
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.candidateStructureVersion(), 0)
    @Assert(region.acceptedNodeIdForKey("note"), -1)
    @Assert(region.statusText().contains("场景拒绝"), true)
}

/// The accepted layout node for one declared key of the generated region.
private func ruleStyleNodeBounds(window: CjguiComposableUiWindow, region: CjguiRuleSetGeneratedRegion,
    key: String): CjguiComposableUiRect {
    let nodeId = region.acceptedNodeIdForKey(key)
    if (nodeId <= 0) {
        return CjguiComposableUiRect(0, 0, 0, 0)
    }
    for (node in window.acceptedSceneNodes()) {
        if (node.nodeId == nodeId) {
            return node.bounds
        }
    }
    return CjguiComposableUiRect(0, 0, 0, 0)
}

// The framework's shared style vocabulary must change the geometry the RULE
// consumer really accepts: growth consumes the row's slack, a declared font size
// changes the measured height, and a property the presentation would ignore is
// refused at registration instead of being silently dropped.
@Test
func generatedStyleVocabularyReachesTheRuleConsumerGeometry(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("样式验收", true, 7, "cache", "gen-style-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated style geometry", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()

    let row = """
GENERATED_UI_STRUCTURE 1
NODE 0 styleRow horizontal
PROPERTY 0 styleRow gap 0
NODE 1 first label
PROPERTY 1 first text 固定
PROPERTY 1 first fixedWidth 40
NODE 1 second label
PROPERTY 1 second text 生长
PROPERTY 1 second growX 1
END
"""
    @Assert(region.submitStructure(row, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let first = ruleStyleNodeBounds(window, region, "first")
    let second = ruleStyleNodeBounds(window, region, "second")
    @Assert(first.width, 40)
    @Assert(second.width > first.width, true)
    @Assert(second.x > first.x, true)

    // A declared font size changes the measured height of the same label.
    let small = """
GENERATED_UI_STRUCTURE 1
NODE 0 smallRoot vertical
NODE 1 smallNote label
PROPERTY 1 smallNote text 小字号
PROPERTY 1 smallNote fontSize 12
END
"""
    let large = """
GENERATED_UI_STRUCTURE 1
NODE 0 largeRoot vertical
NODE 1 largeNote label
PROPERTY 1 largeNote text 大字号
PROPERTY 1 largeNote fontSize 24
END
"""
    @Assert(region.submitStructure(small, 1).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let smallHeight = ruleStyleNodeBounds(window, region, "smallNote").height
    @Assert(region.submitStructure(large, 2).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let largeHeight = ruleStyleNodeBounds(window, region, "largeNote").height
    @Assert(smallHeight > 0, true)
    @Assert(largeHeight > smallHeight, true)

    // The capability the application publishes is the SAME declaration the
    // renderer consumes: a leaf that never applies padding cannot publish it.
    let catalog = CjguiRuleSetGeneratedRegion.buildCatalog(domain)[0]
    let labelSpec = match (catalog.componentFor("label")) {
        case Some(value) => value
        case None => CjguiGeneratedUiComponentSpec("missing",
            ArrayList<CjguiGeneratedUiPropertySpec>(), false)
    }
    if (labelSpec.kind == "label") {
        var paddingPublished = false
        var fontSizePublished = false
        for (property in labelSpec.properties) {
            if (property.name == "padding") { paddingPublished = true }
            if (property.name == "fontSize") { fontSizePublished = true }
        }
        @Assert(fontSizePublished, true)
        @Assert(paddingPublished, false)
    } else {
        @Assert(false, true)
    }
    } finally {
        window.close()
    }
}

/// Reads one `<LABEL> <value>` non-negative number out of an observation payload.
private func observationField(payload: String, label: String): Int64 {
    for (line in payload.split("\n")) {
        let parts = line.split(" ")
        if (parts.size >= 2 && parts[0] == label) {
            let text = parts[1]
            if (text.size == 0) { continue }
            var parsed: Int64 = 0
            var ok = true
            for (byte in text.toArray()) {
                if (byte < 48 || byte > 57) { ok = false; break }
                parsed = parsed * 10 + Int64(byte - 48)
            }
            if (ok) { return parsed }
        }
    }
    return -1
}

// The observation source separates a REBIND from a re-layout: a structure
// change that keeps every key/target binding must not claim BINDINGS, while the
// same declared key pointing at a different owner field must.
@Test
func generatedObservationSeparatesRebindFromRelayout(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("换绑观测", true, 7, "cache", "gen-rebind-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated rebind observation", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()
    // The same wiring the application performs: the accepted-instance
    // projection (and therefore the binding/geometry/instance revisions) needs
    // the window whose accepted scene carries the generated nodes.
    region.attachWindow(window)

    let s1 = """
GENERATED_UI_STRUCTURE 1
NODE 0 panel vertical
NODE 1 nameField textInput field=label
END
"""
    @Assert(region.submitStructure(s1, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let baseline = region.snapshotPayload()
    let streamEpoch = observationField(baseline, "STREAM_EPOCH")
    let baselineCursor = observationField(baseline, "CURSOR")
    @Assert(streamEpoch > 0, true)
    @Assert(baselineCursor >= 0, true)

    // Re-layout: same key, same owner binding, one added label.
    let s2 = """
GENERATED_UI_STRUCTURE 1
NODE 0 panel vertical
NODE 1 hint label
PROPERTY 1 hint text 仅重排
NODE 1 nameField textInput field=label
END
"""
    @Assert(region.submitStructure(s2, 1).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let relayout = region.changesPayload(streamEpoch, baselineCursor)
    @Assert(relayout.contains("STRUCTURE"), true)
    @Assert(relayout.contains("BINDINGS"), false)
    let relayoutCursor = observationField(relayout, "CURRENT")
    @Assert(relayoutCursor > baselineCursor, true)

    // Rebind: the SAME declared key now writes a different owner field.
    let s3 = """
GENERATED_UI_STRUCTURE 1
NODE 0 panel vertical
NODE 1 hint label
PROPERTY 1 hint text 仅重排
NODE 1 nameField textInput field=excludedType
END
"""
    @Assert(region.submitStructure(s3, 2).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let rebind = region.changesPayload(streamEpoch, relayoutCursor)
    @Assert(rebind.contains("BINDINGS"), true)
    @Assert(rebind.contains("STRUCTURE"), true)
    } finally {
        window.close()
    }
}

/// Bounded history on the REAL application: once the tracker's history floor
/// moves past a cursor, that cursor must be answered with RESYNC_REQUIRED and no
/// fabricated increment.
@Test
func generatedObservationTruncatedHistoryAsksForResync(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("截断观测", true, 7, "cache", "gen-history-create").applied, true)
    // A two-entry history makes truncation reachable with three real changes.
    let region = CjguiRuleSetGeneratedRegion(domain, observationHistoryLimit: 2)
    let baseline = region.snapshotPayload()
    let streamEpoch = observationField(baseline, "STREAM_EPOCH")
    let baselineCursor = observationField(baseline, "CURSOR")
    @Assert(streamEpoch > 0, true)

    // Three real submission attempts: each one moves the candidate state and is
    // observed, so the two-entry history must drop the oldest cursors.
    var cursor = baselineCursor
    var round = 0
    while (round < 3) {
        // A payload that never becomes a structure: the attempt still moves the
        // candidate state, which is what the observation records.
        let _ = region.submitStructure("GENERATED_UI_STRUCTURE 1\nNODE 0 x\n", 99)
        let observed = region.changesPayload(streamEpoch, cursor)
        let current = observationField(observed, "CURRENT")
        @Assert(current > cursor, true)
        @Assert(observed.contains("RESYNC_REQUIRED 0"), true)
        cursor = current
        round += 1
    }
    @Assert(cursor > baselineCursor, true)

    // The cursor from before the truncation is no longer serviceable.
    let truncated = region.changesPayload(streamEpoch, baselineCursor)
    @Assert(truncated.contains("RESYNC_REQUIRED 1"), true)
    @Assert(truncated.contains("CHANGE "), false)
}

/// One application image declaration, from the public discovery text down to the
/// accepted geometry: an unknown key and a stale version are refused as a whole,
/// and swapping the declaration version moves the observation revision while the
/// old accepted interface stays usable.
@Test
func generatedImageDeclarationDrivesDiscoveryAndSwap(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let region = CjguiRuleSetGeneratedRegion(domain)

    // Discovery publishes the logical identity/type/version/name and never the
    // application's raster path.
    let described = region.capabilitiesPayload()
    @Assert(described.contains("IMAGE_RESOURCE rule-set-beacon PNG 1 规则面板图标"), true)
    @Assert(described.contains("composable-beacon.png"), false)

    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated image declaration", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let live = controller.generatedRegion()
    live.attachWindow(window)

    let imageStructure = """
GENERATED_UI_STRUCTURE 1
NODE 0 imageRoot vertical
NODE 1 icon image
PROPERTY 1 icon resource rule-set-beacon
PROPERTY 1 icon resourceVersion 1
PROPERTY 1 icon fixedWidth 48
PROPERTY 1 icon fixedHeight 48
END
"""
    // Wrong version and unknown key are refused with distinct public reasons.
    let wrongVersion = live.submitStructure("""
GENERATED_UI_STRUCTURE 1
NODE 0 imageRoot vertical
NODE 1 icon image
PROPERTY 1 icon resource rule-set-beacon
PROPERTY 1 icon resourceVersion 7
END
""", 0)
    @Assert(wrongVersion.candidateAccepted, false)
    @Assert(wrongVersion.reason, "image_resource_version_mismatch")
    let unknownKey = live.submitStructure("""
GENERATED_UI_STRUCTURE 1
NODE 0 imageRoot vertical
NODE 1 icon image
PROPERTY 1 icon resource not-registered
PROPERTY 1 icon resourceVersion 1
END
""", 0)
    @Assert(unknownKey.candidateAccepted, false)
    @Assert(unknownKey.reason, "image_resource_not_registered")
    @Assert(live.acceptedStructureVersion(), 0)

    @Assert(live.submitStructure(imageStructure, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(live.acceptedStructureVersion(), 1)
    let iconNodeId = live.acceptedNodeIdForKey("icon")
    @Assert(iconNodeId > 0, true)
    // The public accepted-instance projection (the region's own holder + the
    // attached window) names the logical resource, never the raster path.
    let instances = live.acceptedInstancesPayload()
    @Assert(instances.contains("INSTANCE icon "), true)
    @Assert(instances.contains("kind=image"), true)
    @Assert(instances.contains("resource=rule-set-beacon"), true)
    @Assert(instances.contains("resource_version=1"), true)
    @Assert(instances.contains("composable-beacon.png"), false)

    // Swapping the declaration version moves the observed revision and withdraws
    // the old reference; the accepted scene keeps the resource it accepted.
    let sender = live.snapshotPayload()
    let epoch = observationField(sender, "STREAM_EPOCH")
    let cursor = observationField(sender, "CURSOR")
    @Assert(observationField(sender, "RESOURCE_REVISION") > 0, true)
    @Assert(live.setBeaconVersion(2), true)
    let changes = live.changesPayload(epoch, cursor)
    @Assert(changes.contains("RESOURCES"), true)
    @Assert(live.beaconResource().rasterPath, "composable-beacon-coral.png")
    @Assert(live.beaconResource().version, 2)

    // A candidate that still references the withdrawn version is refused.
    let staleReference = live.submitStructure(imageStructure, 1)
    @Assert(staleReference.candidateAccepted, false)
    @Assert(staleReference.reason, "image_resource_version_mismatch")
    let current = live.snapshotPayload()
    @Assert(observationField(current, "RESOURCE_REVISION") != observationField(sender, "RESOURCE_REVISION"), true)
    // The accepted image state did not silently change with the declaration.
    @Assert(live.acceptedStructureVersion(), 1)
    } finally {
        window.close()
    }
}

/// The DRAFT_HEX token of one published field line, so a test can prove a
/// non-target draft did not move.
private func fieldDraftToken(fields: String, fieldId: String): String {
    for (line in fields.split("\n")) {
        let parts = line.split(" ")
        if (parts.size >= 2 && parts[0] == "FIELD" && parts[1] == fieldId) {
            var index = 0
            while (index < parts.size) {
                if (parts[index] == "DRAFT_HEX" && index + 1 < parts.size) {
                    return parts[index + 1]
                }
                index += 1
            }
        }
    }
    return ""
}

/// A real declaration swap must NOT empty the accepted generated interface. After
/// the application redeclares the same key at v2 and an ORDINARY refresh runs
/// (with no structure resubmission), the accepted image instance, its version,
/// the sampled resource state and the field editor stay addressable, and the
/// human's unapplied draft survives. A legal v2 candidate is then accepted with
/// the same draft; the withdrawn v1 reference stays refused.
@Test
func generatedAcceptedInterfaceKeepsEditingAcrossDeclarationSwap(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("换版连续", true, 7, "cache", "gen-continuity-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated declaration swap", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()
    region.attachWindow(window)

    let v1 = """
GENERATED_UI_STRUCTURE 1
NODE 0 continuityRoot vertical
NODE 1 beacon image
PROPERTY 1 beacon resource rule-set-beacon
PROPERTY 1 beacon resourceVersion 1
PROPERTY 1 beacon fixedWidth 48
PROPERTY 1 beacon fixedHeight 48
NODE 1 nameEditor textInput field=label
PROPERTY 1 nameEditor label 规则名称编辑
END
"""
    @Assert(region.submitStructure(v1, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 1)
    let acceptedV1 = region.acceptedInstancesPayload()
    @Assert(acceptedV1.contains("kind=image"), true)
    @Assert(acceptedV1.contains("resource_version=1"), true)
    @Assert(acceptedV1.contains("kind=textInput"), true)
    // The accepted reference publishes a real preparation state, not a path.
    @Assert(acceptedV1.contains("resource=rule-set-beacon resource_version=1 resource_state="), true)
    @Assert(acceptedV1.contains("resource=rule-set-beacon resource_version=1 resource_state=-"), false)
    @Assert(acceptedV1.contains("composable-beacon.png"), false)

    // A human draft that was NOT applied.
    let recordId = domain.selectedRecordId()
    let draftVersion = domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formLabelResourceId).draftFieldVersion
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string("label")))
    arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string("换版草稿")))
    arguments.add(CjguiSharedOperationActionArgument("expectedDraftVersion",
        CjguiSharedOperationValue.integer(draftVersion)))
    @Assert(domain.executeFromHuman(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        domain.version(), ArrayList<Int64>([recordId]), arguments)).applied, true)
    let draftToken = fieldDraftToken(region.fieldsPayload(), "label")
    @Assert(draftToken.size > 0, true)

    // The application's own swap: the catalog only has v2 from here on.
    let beforeSwap = region.snapshotPayload()
    @Assert(region.setBeaconVersion(2), true)
    @Assert(region.capabilitiesPayload().contains("IMAGE_RESOURCE rule-set-beacon PNG 2"), true)
    // An ORDINARY refresh, with NO structure resubmission.
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 1)
    let afterSwap = region.acceptedInstancesPayload()
    @Assert(afterSwap.contains("kind=image"), true)
    @Assert(afterSwap.contains("resource=rule-set-beacon"), true)
    @Assert(afterSwap.contains("resource_version=1"), true)
    @Assert(afterSwap.contains("kind=textInput"), true)
    @Assert(fieldDraftToken(region.fieldsPayload(), "label"), draftToken)
    // The declaration change and the sampled resource state are observable.
    let afterSnapshot = region.snapshotPayload()
    @Assert(observationField(afterSnapshot, "RESOURCE_REVISION") !=
        observationField(beforeSwap, "RESOURCE_REVISION"), true)
    @Assert(observationField(afterSnapshot, "IMAGE_RESOURCE_STATE_REVISION") > 0, true)

    // The withdrawn v1 reference is refused; the legal v2 candidate is accepted.
    let withdrawn = region.submitStructure(v1, 1)
    @Assert(withdrawn.candidateAccepted, false)
    @Assert(withdrawn.reason, "image_resource_version_mismatch")
    let v2 = """
GENERATED_UI_STRUCTURE 1
NODE 0 continuityRoot vertical
NODE 1 beacon image
PROPERTY 1 beacon resource rule-set-beacon
PROPERTY 1 beacon resourceVersion 2
PROPERTY 1 beacon fixedWidth 48
PROPERTY 1 beacon fixedHeight 48
NODE 1 nameEditor textInput field=label
PROPERTY 1 nameEditor label 规则名称编辑
END
"""
    @Assert(region.submitStructure(v2, 1).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 2)
    let acceptedV2 = region.acceptedInstancesPayload()
    @Assert(acceptedV2.contains("resource_version=2"), true)
    @Assert(acceptedV2.contains("kind=textInput"), true)
    @Assert(fieldDraftToken(region.fieldsPayload(), "label"), draftToken)
    } finally {
        window.close()
    }
}

/// ONE named paint role drives the handwritten helper, the generated action node
/// and (through the shared context) the registered composite. Switching the
/// application's appearance repaints them together and preserves the human's
/// draft, focus, selection and the accepted image binding.
@Test
func sharedNamedStyleDrivesGeneratedPaintAndKeepsEditing(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("主题连续", true, 7, "cache", "gen-theme-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated named style", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()
    region.attachWindow(window)

    // Discovery publishes the named style and its interaction paint.
    let described = region.capabilitiesPayload()
    @Assert(described.contains("STYLE rule_primary_action "), true)
    @Assert(described.contains("STYLE_STATE rule_primary_action normal["), true)

    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 themeRoot vertical
NODE 1 themeBeacon image
PROPERTY 1 themeBeacon resource rule-set-beacon
PROPERTY 1 themeBeacon resourceVersion 1
PROPERTY 1 themeBeacon fixedWidth 40
PROPERTY 1 themeBeacon fixedHeight 40
NODE 1 themeAction action action=APPLY_DRAFT
PROPERTY 1 themeAction label 应用
PROPERTY 1 themeAction style rule_primary_action
NODE 1 themeEditor textInput field=label
PROPERTY 1 themeEditor label 规则名称编辑
END
"""
    @Assert(region.submitStructure(structure, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(region.acceptedStructureVersion(), 1)
    let actionNodeId = region.acceptedNodeIdForKey("themeAction")
    @Assert(actionNodeId > 0, true)
    let namedOption = region.namedStyle("rule_primary_action")
    @Assert(namedOption.isSome(), true)
    let named = match (namedOption) {
        case Some(value) => value
        case None => CjguiComposableUiNamedStyle("", CjguiComposableUiStyle())
    }
    var actionPaint = ""
    var actionResolved = ""
    for (node in window.acceptedSceneNodes()) {
        if (node.nodeId == actionNodeId) {
            // `declaredStyle` is the immutable declared paint; `style` is the paint
            // resolved for the current interaction state. The DECLARED paint must be
            // exactly the application's named style; the resolved one may carry an
            // interaction overlay.
            actionPaint = sharedPaintSignature(node.declaredStyle)
            actionResolved = sharedPaintSignature(node.style)
            @Assert(node.interactionStyle.hover.background.isSome(), true)
            @Assert(actionPaint, sharedPaintSignature(named.base))
            @Assert(node.style.background.red, node.declaredStyle.background.red)
        }
    }
    @Assert(actionPaint.size > 0, true)

    // A human draft that was NOT applied, with focus and selection.
    let recordId = domain.selectedRecordId()
    let draftVersion = domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formLabelResourceId).draftFieldVersion
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string("label")))
    arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string("主题草稿")))
    arguments.add(CjguiSharedOperationActionArgument("expectedDraftVersion",
        CjguiSharedOperationValue.integer(draftVersion)))
    @Assert(domain.executeFromHuman(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        domain.version(), ArrayList<Int64>([recordId]), arguments)).applied, true)
    let draftToken = fieldDraftToken(region.fieldsPayload(), "label")
    let identityBefore = region.acceptedNodeIdForKey("themeEditor")
    let imageBefore = region.acceptedInstancesPayload()

    // The application's own appearance switch retargets the named style.
    @Assert(region.setAccentAppearance(true), true)
    @Assert(region.capabilitiesPayload().contains("STYLE rule_primary_action "), true)
    @Assert(pumpRejectNextScene(host, window), true)

    // Paint changed on the SAME accepted structure, geometry and identity. A
    // paint-only accepted change reaches the window's resolved projection on a
    // following ordinary turn (the semantic scene version alone is not the whole
    // paint fact), so wait for the resolved style to move.
    var switchedPaint = ""
    var switchedResolved = ""
    var paintTurns: Int64 = 0
    while (paintTurns < 128) {
        for (node in window.acceptedSceneNodes()) {
            if (node.nodeId == actionNodeId) {
                switchedPaint = sharedPaintSignature(node.declaredStyle)
                switchedResolved = sharedPaintSignature(node.style)
            }
        }
        if (switchedResolved.size > 0 && switchedResolved != actionResolved) { break }
        let _ = host.pumpOneTurn()
        paintTurns += 1
    }
    @Assert(switchedPaint.size > 0, true)
    // The declared paint followed the application's named style, and the resolved
    // paint of the SAME identity really changed.
    @Assert(switchedPaint, sharedPaintSignature(CjguiRuleSetGeneratedRegion.accentStyle(true).base))
    @Assert(switchedResolved != actionResolved, true)
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.acceptedNodeIdForKey("themeEditor"), identityBefore)
    @Assert(fieldDraftToken(region.fieldsPayload(), "label"), draftToken)
    let imageAfter = region.acceptedInstancesPayload()
    @Assert(imageAfter.contains("resource_version=1"), true)
    @Assert(imageAfter.contains("kind=textInput"), true)
    // A color-only change moves no layout: the accepted instance bounds are equal.
    @Assert(instanceBoundsText(imageBefore, "themeEditor"), instanceBoundsText(imageAfter, "themeEditor"))
    @Assert(instanceBoundsText(imageBefore, "themeBeacon"), instanceBoundsText(imageAfter, "themeBeacon"))
    } finally {
        window.close()
    }
}

/// The full paint of one style, so a theme switch is compared on everything that
/// may change and not on the background alone.
private func sharedPaintSignature(style: CjguiComposableUiStyle): String {
    return "${cjguiComposableUiColorToken(style.background)}|${cjguiComposableUiColorToken(style.border)}|" +
        "${cjguiComposableUiColorToken(style.textColor)}|${style.borderWidth}"
}

/// The accepted `bounds=` text of one declared key, so a paint-only change can be
/// proven not to move layout.
private func instanceBoundsText(payload: String, key: String): String {
    for (line in payload.split("\n")) {
        let parts = line.split(" ")
        if (parts.size >= 2 && parts[0] == "INSTANCE" && parts[1] == key) {
            for (part in parts) {
                if (part.startsWith("bounds=")) {
                    return part
                }
            }
        }
    }
    return ""
}

/// The STYLES section is really generated and really re-read: a definition
/// change is observed as STYLES and the client reads the concrete new paint, a
/// withdrawal removes the name while the section stays a real (possibly empty)
/// directory, and a stale cursor serializes nothing.
@Test
func stylesSectionPublishesUpdateRemovalAndEmptyDirectory(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    let region = CjguiRuleSetGeneratedRegion(domain)
    let snapshot = region.snapshotPayload()
    let epoch = observationField(snapshot, "STREAM_EPOCH")
    let cursor = observationField(snapshot, "CURSOR")
    @Assert(epoch > 0, true)

    // The two variants share a background; the border and interaction paint
    // differ, so the border token is the discriminating one.
    let lightToken = cjguiComposableUiColorToken(CjguiRuleSetGeneratedRegion.accentStyle(false).base.border)
    let darkToken = cjguiComposableUiColorToken(CjguiRuleSetGeneratedRegion.accentStyle(true).base.border)
    @Assert(lightToken != darkToken, true)

    let baseline = region.sectionPayload("STYLES", cursor)
    @Assert(baseline.contains("SNAPSHOT_REVISION_CHANGED 0"), true)
    @Assert(baseline.contains("SNAPSHOT_STYLE "), true)
    @Assert(baseline.contains("STYLE rule_primary_action "), true)
    @Assert(baseline.contains("border=${lightToken}"), true)
    @Assert(baseline.contains("STYLE_REVISION "), true)

    // A stale cursor serializes NO section.
    let stale = region.sectionPayload("STYLES", cursor + 99)
    @Assert(stale.contains("SNAPSHOT_REVISION_CHANGED 1"), true)
    @Assert(stale.contains("SNAPSHOT_STYLE"), false)

    // A real definition change: observed as STYLES, then re-read concretely.
    @Assert(region.setAccentAppearance(true), true)
    let changes = region.changesPayload(epoch, cursor)
    @Assert(changes.contains("STYLES"), true)
    let updatedCursor = observationField(changes, "CURRENT")
    @Assert(updatedCursor > cursor, true)
    let updated = region.sectionPayload("STYLES", updatedCursor)
    @Assert(updated.contains("SNAPSHOT_REVISION_CHANGED 0"), true)
    @Assert(updated.contains("border=${darkToken}"), true)
    @Assert(updated.contains("border=${lightToken}"), false)

    // Withdrawal: the name disappears, the section stays a real directory.
    @Assert(region.withdrawNamedStyle("rule_primary_action"), true)
    let removedChanges = region.changesPayload(epoch, updatedCursor)
    @Assert(removedChanges.contains("STYLES"), true)
    let removedCursor = observationField(removedChanges, "CURRENT")
    let removed = region.sectionPayload("STYLES", removedCursor)
    @Assert(removed.contains("SNAPSHOT_REVISION_CHANGED 0"), true)
    @Assert(removed.contains("STYLE rule_primary_action"), false)
    @Assert(removed.contains("STYLE_REVISION "), true)

    // Re-registering publishes the name again for fresh candidates.
    @Assert(region.setAccentAppearance(true), false)
    @Assert(region.withdrawNamedStyle("rule_primary_action"), false)
}

/// Owner progress and structure-candidate progress are separate facts: an
/// ordinary business write makes the owner projection pending until the window
/// accepts a scene built from it, and no structure candidate is involved.
@Test
func generatedObservationSeparatesOwnerProgressFromCandidatePending(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("进度观测", true, 7, "cache", "gen-progress-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated owner progress", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()
    region.attachWindow(window)

    let structural = """
GENERATED_UI_STRUCTURE 1
NODE 0 progressRoot vertical
NODE 1 nameField textInput field=label
END
"""
    @Assert(region.submitStructure(structural, 0).candidateAccepted, true)
    @Assert(pumpRejectNextScene(host, window), true)
    let settled = region.snapshotPayload()
    @Assert(observationField(settled, "OWNER_PENDING_SCENE"), 0)
    @Assert(observationField(settled, "STRUCTURE_CANDIDATE_PENDING"), 0)

    // An ordinary business write with NO structure candidate: the owner value is
    // new, the accepted scene is still the old projection, so owner progress is
    // pending while the structure candidate stays idle.
    let recordId = domain.selectedRecordId()
    let draftVersion = domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formLabelResourceId).draftFieldVersion
    let arguments = ArrayList<CjguiSharedOperationActionArgument>()
    arguments.add(CjguiSharedOperationActionArgument("fieldId", CjguiSharedOperationValue.string("label")))
    arguments.add(CjguiSharedOperationActionArgument("text", CjguiSharedOperationValue.string("进度已写入")))
    arguments.add(CjguiSharedOperationActionArgument("expectedDraftVersion",
        CjguiSharedOperationValue.integer(draftVersion)))
    let edit = domain.executeFromHuman(CjguiSharedOperationActionInvocation("EDIT_DRAFT_TEXT",
        domain.version(), ArrayList<Int64>([recordId]), arguments))
    @Assert(edit.applied, true)
    let pending = region.snapshotPayload()
    @Assert(observationField(pending, "OWNER_PENDING_SCENE"), 1)
    @Assert(observationField(pending, "STRUCTURE_CANDIDATE_PENDING"), 0)
    @Assert(observationField(pending, "OWNER_FIELD_REVISION") !=
        observationField(settled, "OWNER_FIELD_REVISION"), true)

    // The window accepts a scene built from the new projection: pending clears.
    controller.bump()
    @Assert(pumpRejectNextScene(host, window), true)
    let accepted = region.snapshotPayload()
    @Assert(observationField(accepted, "OWNER_PENDING_SCENE"), 0)
    @Assert(observationField(accepted, "STRUCTURE_CANDIDATE_PENDING"), 0)

    // A structure candidate is pending on its own, without pretending an owner
    // projection changed.
    @Assert(region.submitStructure(structural, 1).candidateAccepted, true)
    let candidatePending = region.snapshotPayload()
    @Assert(observationField(candidatePending, "STRUCTURE_CANDIDATE_PENDING"), 1)
    @Assert(observationField(candidatePending, "OWNER_PENDING_SCENE"), 0)
    @Assert(pumpRejectNextScene(host, window), true)
    @Assert(observationField(region.snapshotPayload(), "STRUCTURE_CANDIDATE_PENDING"), 0)
    } finally {
        window.close()
    }
}

/// A guarded section read performs only the work it is asked for: a stale cursor
/// serializes nothing, and a valid request serializes exactly one section. The
/// accepted-instance enumeration (the O(n) source sample) is reported separately
/// so bandwidth reduction is never presented as zero CPU work.
@Test
func generatedSectionReadsDoOnlyTheRequestedWork(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("工作量观测", true, 7, "cache", "gen-work-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let host = CjguiMacosApplicationHost(controller,
        configuration: CjguiMacosApplicationWindowConfiguration("Generated section reads", 980u32, 620u32))
    let window = host.window()
    @Assert(host.start(), true)
    try {
    @Assert(pumpRejectSceneAccepted(host, window), true)
    let region = controller.generatedRegion()
    region.attachWindow(window)

    region.testResetWorkCounts()
    let baseline = region.snapshotPayload()
    @Assert(region.testWorkCounts(), "counts=fields:1 structure:1 instances:1 samples:1")
    let cursor = observationField(baseline, "CURSOR")

    // A cursor that no longer matches serializes NOTHING.
    region.testResetWorkCounts()
    let stale = region.sectionPayload("FIELDS", cursor + 99)
    @Assert(stale.contains("SNAPSHOT_REVISION_CHANGED 1"), true)
    @Assert(region.testWorkCounts(), "counts=fields:0 structure:0 instances:0 samples:1")

    // A valid FIELDS request serializes only FIELDS.
    region.testResetWorkCounts()
    let fields = region.sectionPayload("FIELDS", cursor)
    @Assert(fields.contains("SNAPSHOT_FIELD"), true)
    @Assert(region.testWorkCounts(), "counts=fields:1 structure:0 instances:0 samples:1")

    // A valid INSTANCES request serializes only INSTANCES.
    region.testResetWorkCounts()
    let _ = region.sectionPayload("INSTANCES", cursor)
    @Assert(region.testWorkCounts(), "counts=fields:0 structure:0 instances:1 samples:1")

    // The section response carries its own provenance.
    @Assert(fields.contains("SECTION FIELDS"), true)
    @Assert(observationField(fields, "STREAM_EPOCH") > 0, true)
    } finally {
        window.close()
    }
}

// The generated declaration and the handwritten tree reach the SAME layout
// engine. This drives the public generated-region transaction directly so the
// layout contract is checked without depending on a native window turn.
private func generatedLayoutTextNode(scene: CjguiComposableUiScene,
    value: String): CjguiComposableUiLayoutNode {
    for (node in scene.nodes()) {
        if (node.value == value) {
            return node
        }
    }
    return CjguiComposableUiLayoutNode.missing()
}

private func buildGeneratedLayoutScene(controller: CjguiGeneratedRejectionSceneController,
    region: CjguiRuleSetGeneratedRegion): CjguiComposableUiScene {
    @Assert(region.beginSceneRefresh(), true)
    let root = controller.buildUi()
    let scene = CjguiComposableUiLayoutEngine.layout(root, CjguiComposableUiRect(0, 0, 900, 600),
        controller.uiSceneVersion())
    @Assert(scene.layoutError(), "")
    return scene
}

@Test
func generatedLayoutPrimitivesReachAcceptedGeometryAndKeepField(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("布局验收", true, 7, "cache", "gen-layout-create").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()

    let first = """
GENERATED_UI_STRUCTURE 1
NODE 0 layoutRoot vertical
PROPERTY 0 layoutRoot gap 0
NODE 1 tags wrap
PROPERTY 1 tags fixedWidth 200
PROPERTY 1 tags gap 10
PROPERTY 1 tags rowGap 12
NODE 2 tagA label
PROPERTY 2 tagA text A
PROPERTY 2 tagA fixedWidth 80
PROPERTY 2 tagA fixedHeight 20
NODE 2 tagB label
PROPERTY 2 tagB text B
PROPERTY 2 tagB fixedWidth 80
PROPERTY 2 tagB fixedHeight 20
NODE 2 tagC label
PROPERTY 2 tagC text C
PROPERTY 2 tagC fixedWidth 80
PROPERTY 2 tagC fixedHeight 20
NODE 1 card stack
PROPERTY 1 card fixedWidth 160
PROPERTY 1 card fixedHeight 90
NODE 2 photo aspectRatio
PROPERTY 2 photo fixedWidth 160
NODE 3 beacon image
PROPERTY 3 beacon resource rule-set-beacon
PROPERTY 3 beacon resourceVersion 1
NODE 2 badge label
PROPERTY 2 badge text LIVE
PROPERTY 2 badge fixedWidth 40
PROPERTY 2 badge fixedHeight 20
PROPERTY 2 badge alignX end
NODE 1 formRow horizontal
PROPERTY 1 formRow fixedWidth 200
PROPERTY 1 formRow gap 0
NODE 2 left label
PROPERTY 2 left text L
PROPERTY 2 left fixedWidth 40
PROPERTY 2 left fixedHeight 20
NODE 2 gap spacer
PROPERTY 2 gap axis horizontal
PROPERTY 2 gap weight 1
NODE 2 right label
PROPERTY 2 right text R
PROPERTY 2 right fixedWidth 40
PROPERTY 2 right fixedHeight 20
NODE 1 nameField textInput field=label
END
"""
    let firstSubmit = region.submitStructure(first, 0)
    @Assert(firstSubmit.reason, "")
    @Assert(firstSubmit.candidateAccepted, true)
    let firstScene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructureVersion(), 1)

    let tagA = generatedLayoutTextNode(firstScene, "A")
    let tagC = generatedLayoutTextNode(firstScene, "C")
    @Assert(tagC.bounds.y > tagA.bounds.y, true)
    let live = generatedLayoutTextNode(firstScene, "LIVE")
    var cardX: Int64 = -1
    var cardY: Int64 = -1
    for (node in firstScene.nodes()) {
        if (cardX < 0 && node.nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL && node.bounds.width == 160 &&
            node.bounds.height == 90) {
            cardX = node.bounds.x
            cardY = node.bounds.y
        }
    }
    @Assert(cardX >= 0, true)
    @Assert(live.bounds.x - cardX, 120)
    @Assert(live.bounds.y - cardY, 0)
    let left = generatedLayoutTextNode(firstScene, "L")
    let right = generatedLayoutTextNode(firstScene, "R")
    @Assert(right.bounds.x > left.bounds.x + left.bounds.width, true)
    var aspectCount: Int64 = 0
    var imageCount: Int64 = 0
    for (node in firstScene.nodes()) {
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_VERTICAL && node.bounds.width == 160 &&
            node.bounds.height == 90) {
            aspectCount += 1
        }
        if (node.nodeKind == CJGUI_COMPOSABLE_UI_IMAGE && node.bounds.width == 160 &&
            node.bounds.height == 90) {
            imageCount += 1
        }
    }
    @Assert(aspectCount >= 2, true)
    @Assert(imageCount, 1)

    let nameBefore = region.acceptedNodeIdForKey("nameField")
    @Assert(nameBefore > 0, true)
    let bounds = CjguiComposableUiRect(0, 0, 200, 26)
    let editor = CjguiComposableUiLayoutNode(
        cjguiComposableTextInput(nameBefore, "gen-layout-nameField", "规则名称", "",
            CjguiRuleSetEditingDomain.formLabelResourceId, CjguiComposableUiStyle(fixedHeight: 26),
            fieldId: "label", operationActionName: "EDIT_DRAFT_TEXT", operationResourceId: domain.selectedRecordId(),
            displayValueRole: "draft"),
        bounds, bounds)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(editor, 28, "布局续写", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
        "布局续写")

    // Same keys, changed layout parameters: the bound field keeps its accepted
    // identity and draft, while the wrap/row geometry really changes.
    let second = """
GENERATED_UI_STRUCTURE 1
NODE 0 layoutRoot vertical
PROPERTY 0 layoutRoot gap 0
NODE 1 nameField textInput field=label
NODE 1 tags wrap
PROPERTY 1 tags fixedWidth 120
PROPERTY 1 tags gap 10
PROPERTY 1 tags rowGap 12
NODE 2 tagA label
PROPERTY 2 tagA text A
PROPERTY 2 tagA fixedWidth 80
PROPERTY 2 tagA fixedHeight 20
NODE 2 tagB label
PROPERTY 2 tagB text B
PROPERTY 2 tagB fixedWidth 80
PROPERTY 2 tagB fixedHeight 20
NODE 2 tagC label
PROPERTY 2 tagC text C
PROPERTY 2 tagC fixedWidth 80
PROPERTY 2 tagC fixedHeight 20
NODE 1 card stack
PROPERTY 1 card fixedWidth 160
PROPERTY 1 card fixedHeight 90
NODE 2 photo aspectRatio
PROPERTY 2 photo aspectWidth 16
PROPERTY 2 photo aspectHeight 9
PROPERTY 2 photo fixedWidth 160
NODE 3 beacon image
PROPERTY 3 beacon resource rule-set-beacon
PROPERTY 3 beacon resourceVersion 1
NODE 2 badge label
PROPERTY 2 badge text LIVE
PROPERTY 2 badge fixedWidth 40
PROPERTY 2 badge fixedHeight 20
PROPERTY 2 badge alignX end
NODE 1 formRow horizontal
PROPERTY 1 formRow fixedWidth 160
PROPERTY 1 formRow gap 0
NODE 2 left label
PROPERTY 2 left text L
PROPERTY 2 left fixedWidth 40
PROPERTY 2 left fixedHeight 20
NODE 2 gap spacer
PROPERTY 2 gap axis horizontal
PROPERTY 2 gap weight 1
NODE 2 right label
PROPERTY 2 right text R
PROPERTY 2 right fixedWidth 40
PROPERTY 2 right fixedHeight 20
END
"""
    let secondSubmit = region.submitStructure(second, 1)
    @Assert(secondSubmit.reason, "")
    @Assert(secondSubmit.candidateAccepted, true)
    let secondScene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructureVersion(), 2)
    @Assert(region.acceptedNodeIdForKey("nameField"), nameBefore)
    let secondLeft = generatedLayoutTextNode(secondScene, "L")
    let secondRight = generatedLayoutTextNode(secondScene, "R")
    @Assert(secondRight.bounds.x - secondLeft.bounds.x - secondLeft.bounds.width, 80)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
        "布局续写")

    // Editing after the layout change still reaches the SAME accepted field.
    let continuedEditor = CjguiComposableUiLayoutNode(
        cjguiComposableTextInput(nameBefore, "gen-layout-nameField", "规则名称", "",
            CjguiRuleSetEditingDomain.formLabelResourceId, CjguiComposableUiStyle(fixedHeight: 26),
            fieldId: "label", operationActionName: "EDIT_DRAFT_TEXT", operationResourceId: domain.selectedRecordId(),
            displayValueRole: "draft"),
        bounds, bounds)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(continuedEditor, 28, "布局续写2", 0, 0, 2)).didApply,
        true)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
        "布局续写2")

    let invalid = """
GENERATED_UI_STRUCTURE 1
NODE 0 layoutRoot vertical
NODE 1 badAspect aspectRatio
PROPERTY 1 badAspect aspectWidth 0
PROPERTY 1 badAspect aspectHeight 9
NODE 2 badLabel label
PROPERTY 2 badLabel text invalid
END
"""
    let rejected = region.submitStructure(invalid, 2)
    @Assert(rejected.candidateAccepted, false)
    @Assert(region.acceptedStructureVersion(), 2)
    @Assert(region.acceptedNodeIdForKey("nameField"), nameBefore)
    @Assert(domain.formSnapshot().fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText,
        "布局续写2")
}

/// The new field/status compositions reach the SAME accepted generated
/// structure: numeric step/preset elements, status text, progress geometry and
/// a stable-key choice are all built by the public builders.
@Test
func generatedFieldFeedbackAndChoiceUseSharedBuilders(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("生成反馈", true, 10, "cache", "gen-feedback").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
PROPERTY 0 root gap 4
NODE 1 retentionEdit retentionIntegerEdit
NODE 1 status ruleStatus
PROPERTY 1 status kind error
PROPERTY 1 status text 保存失败，请检查后重试
NODE 1 progress ruleProgress
PROPERTY 1 progress value 3
PROPERTY 1 progress total 10
PROPERTY 1 progress label 外部状态 3 / 10
PROPERTY 1 progress trackWidth 160
NODE 1 choice detailLayoutChoice
PROPERTY 1 choice selected compact
END
"""
    let submitted = region.submitStructure(structure, 0)
    @Assert(submitted.candidateAccepted, true)
    let scene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(scene.layoutError(), "")

    let editId = region.acceptedCompositeElementNodeId("retentionEdit", "edit")
    let downId = region.acceptedCompositeElementNodeId("retentionEdit", "decrement")
    let upId = region.acceptedCompositeElementNodeId("retentionEdit", "increment")
    let presetId = region.acceptedCompositeElementNodeId("retentionEdit", "preset")
    @Assert(editId > 0, true)
    @Assert(downId > 0, true)
    @Assert(upId > 0, true)
    @Assert(presetId > 0, true)
    // The generated adapter routes action elements through GENERATED_ACTION;
    // the declared owner action remains the composite binding, not the visible
    // button token.
    @Assert(scene.nodeForId(downId).actionName, "GENERATED_ACTION")
    @Assert(scene.nodeForId(upId).actionName, "GENERATED_ACTION")
    let downBinding = region.acceptedCompositeElement("retentionEdit", "decrement")
    let upBinding = region.acceptedCompositeElement("retentionEdit", "increment")
    @Assert(downBinding.isSome(), true)
    @Assert(upBinding.isSome(), true)
    @Assert(region.handleEvent(CjguiComposableUiEvent(scene.nodeForId(downId),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, scene.version)).didApply, true)
    @Assert(domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "9")
    @Assert(generatedLayoutTextNode(scene, "[错误]").value, "[错误]")
    @Assert(generatedLayoutTextNode(scene, "保存失败，请检查后重试").value, "保存失败，请检查后重试")

    let fillId = region.acceptedCompositeElementNodeId("progress", "fill")
    @Assert(fillId > 0, true)
    @Assert(scene.nodeForId(fillId).bounds.width, 48)
    let compactId = region.acceptedCompositeElementNodeId("choice", "compact")
    @Assert(compactId > 0, true)
    @Assert(scene.nodeForId(compactId).ownerInteractionState, CjguiComposableUiInteractionState.SELECTED)

    // An invalid declaration is still rejected by the existing candidate
    // transaction and leaves this accepted interface/version untouched.
    let invalid = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 bad ruleStatus
PROPERTY 1 bad unknownProperty 1
END
"""
    let rejected = region.submitStructure(invalid, 1)
    @Assert(rejected.candidateAccepted, false)
    @Assert(region.acceptedStructureVersion(), 1)
    @Assert(region.acceptedNodeIdForKey("progress") > 0, true)
}

@Test
func generatedPresetAndReorderKeepOwnerDraftAndBindings(): Unit {
    let domain = CjguiRuleSetEditingDomain.newWithRetentionRange(minimum: 1, maximum: 100)
    @Assert(domain.createRecordFromHuman("预设重排", true, 10, "cache", "gen-preset-reorder").applied, true)
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let first = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
PROPERTY 0 root gap 4
NODE 1 retentionEdit retentionIntegerEdit
NODE 1 status ruleStatus
PROPERTY 1 status kind info
PROPERTY 1 status text 外部状态
NODE 1 progress ruleProgress
PROPERTY 1 progress value 1
PROPERTY 1 progress total 4
PROPERTY 1 progress label 外部状态 1 / 4
PROPERTY 1 progress trackWidth 160
NODE 1 choice detailLayoutChoice
PROPERTY 1 choice selected standard
END
"""
    @Assert(region.submitStructure(first, 0).candidateAccepted, true)
    let scene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(scene.layoutError(), "")

    // The preset button is a generated action element carrying the owner writer.
    // Activating it writes the declared max preset through the owner, not a
    // second value store.
    let presetId = region.acceptedCompositeElementNodeId("retentionEdit", "preset")
    @Assert(presetId > 0, true)
    @Assert(scene.nodeForId(presetId).isEnabled, true)
    let presetEvent = region.handleEvent(CjguiComposableUiEvent(scene.nodeForId(presetId),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, scene.version))
    @Assert(presetEvent.didApply, true)
    @Assert(domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "100")

    // The owner refuses + at the declared maximum and leaves the stored draft
    // at 100. The component does not clamp or silently write 101.
    let upId = region.acceptedCompositeElementNodeId("retentionEdit", "increment")
    @Assert(upId > 0, true)
    let rejectedStep = region.handleEvent(CjguiComposableUiEvent(scene.nodeForId(upId),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, scene.version))
    @Assert(rejectedStep.didApply, false)
    @Assert(domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "100")

    // Same keys/values, different declaration order: the accepted candidate
    // rebuilds bindings and keeps the owner draft. Continuing with the new
    // increment/decrement node ids still writes the same owner field.
    let reordered = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
PROPERTY 0 root gap 4
NODE 1 choice detailLayoutChoice
PROPERTY 1 choice selected standard
NODE 1 progress ruleProgress
PROPERTY 1 progress value 1
PROPERTY 1 progress total 4
PROPERTY 1 progress label 外部状态 1 / 4
PROPERTY 1 progress trackWidth 160
NODE 1 status ruleStatus
PROPERTY 1 status kind info
PROPERTY 1 status text 外部状态
NODE 1 retentionEdit retentionIntegerEdit
END
"""
    @Assert(region.submitStructure(reordered, 1).candidateAccepted, true)
    let reorderedScene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructureVersion(), 2)
    @Assert(domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "100")
    let reorderedDown = region.acceptedCompositeElementNodeId("retentionEdit", "decrement")
    @Assert(reorderedDown > 0, true)
    @Assert(region.handleEvent(CjguiComposableUiEvent(reorderedScene.nodeForId(reorderedDown),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, reorderedScene.version)).didApply, true)
    @Assert(domain.formSnapshot().fieldForResourceId(
        CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "99")
}

/// Scoped external field reads use the ACCEPTED instance table: an instance
/// answers with its own owner's projection, and unknown keys / unbound owners
/// are refused rather than answered with the selected record (the unscoped
/// legacy payload must not stand in for a per-instance read).
@Test
func generatedScopedFieldReadsFollowTheAcceptedInstanceOwner(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("作用域读", true, 12, "cache", "gen-scoped").applied, true)
    let recordId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 retentionEdit retentionIntegerEdit
END
"""
    @Assert(region.submitStructure(structure, 0).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.instanceOwnerResourceId("retentionEdit"), recordId)
    let scoped = region.fieldsPayload("retentionEdit")
    @Assert(scoped.contains("FIELD retentionCount "), true)
    @Assert(region.fieldsPayloadForOwner(recordId).contains("FIELD retentionCount "), true)
    // Unknown instance, unknown owner and an ambiguous/unbound owner are empty.
    @Assert(region.fieldsPayload("noSuchInstance"), "")
    @Assert(region.instanceOwnerResourceId("noSuchInstance"), -1)
    @Assert(region.fieldsPayloadForOwner(recordId + 999), "")
    // The scoped payload is the OWNER's projection: a draft edit shows up there.
    @Assert(domain.editTextFromHuman(CjguiRuleSetEditingDomain.formRetentionResourceId, "17", 2, 2).applied, true)
    @Assert(region.fieldsPayload("retentionEdit").contains("DRAFT_HEX 3137"), true)
    // Selecting another record does not make the old instance borrow the new
    // selected projection: it keeps serving ITS accepted owner's own draft,
    // addressed without moving the selection.
    @Assert(domain.createRecordFromHuman("另一个", true, 20, "temp", "gen-scoped-2").applied, true)
    @Assert(domain.selectedRecordId() != recordId, true)
    @Assert(region.fieldsPayload("retentionEdit").contains("DRAFT_HEX 3137"), true)
    @Assert(region.fieldsPayloadForOwner(recordId).contains("DRAFT_HEX 3137"), true)
    @Assert(region.fieldsPayload("retentionEdit") != region.fieldsPayload(), true)
}

@Test
func generatedScopedReadsServeEachBoundOwnerWithoutSelectingIt(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "two-1").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 9, "cache", "two-2").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    // Two declared instances; each key NAMES its owner (rule<id>), so both bind
    // their own record instead of the currently selected one.
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 rule${aId} retentionIntegerEdit
NODE 1 rule${bId} retentionIntegerEdit
END
"""
    @Assert(region.submitStructure(structure, 0).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.instanceOwnerResourceId("rule${aId}"), aId)
    @Assert(region.instanceOwnerResourceId("rule${bId}"), bId)
    // The human keeps editing B; A keeps its OWN draft.
    @Assert(domain.editTextFromHuman(CjguiRuleSetEditingDomain.formRetentionResourceId, "11", 2, 2).applied, true)
    let versionBefore = domain.contextSnapshot().version
    @Assert(region.fieldsPayload("rule${aId}").contains("DRAFT_HEX 37"), true)     // "7"
    @Assert(region.fieldsPayload("rule${bId}").contains("DRAFT_HEX 3131"), true)  // "11"
    // An external write to A (while B stays selected) lands on A only.
    @Assert(domain.editTextForCollectionItemFromHuman(aId,
        CjguiRuleSetEditingDomain.formRetentionResourceId, "15", 2, 2).applied, true)
    @Assert(region.fieldsPayload("rule${aId}").contains("DRAFT_HEX 3135"), true)  // "15"
    @Assert(region.fieldsPayloadForOwner(aId).contains("DRAFT_HEX 3135"), true)
    @Assert(region.fieldsPayload("rule${bId}").contains("DRAFT_HEX 3131"), true)
    @Assert(domain.selectedRecordId(), bId)
    // The read itself changed nothing: selection, version and B's focus survive.
    @Assert(domain.contextSnapshot().version > versionBefore, true)  // A's write only
    let bSnapshot = domain.formSnapshotForRecord(bId).getOrThrow()
    @Assert(bSnapshot.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "11")
    // A deleted owner has no snapshot: the instance read is a named refusal
    // (deleting A selects it first, so this also shows the owner is gone, not
    // merely unselected).
    @Assert(domain.selectRecordFromHuman(aId).applied, true)
    // The owner refuses deleting a record with an unapplied draft; A's own
    // draft is cancelled first (the correct owner contract, not a workaround).
    let deleteBase = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(domain.cancelDraftForCollectionItemFromHuman(aId, deleteBase.draftVersion,
        deleteBase.baseAppliedConfigVersion).applied, true)
    @Assert(domain.deleteSelectedCollectionItemFromHuman().applied, true)
    @Assert(region.fieldsPayload("rule${aId}"), "")
}

@Test
func rulesScopedFormReportsOwnerVersionsAndRecordActions(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "scoped-feedback-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", false, 9, "temp", "scoped-feedback-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 rule${aId} retentionIntegerEdit
NODE 1 rule${bId} retentionIntegerEdit
END
"""
    @Assert(region.submitStructure(structure, 0).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    let retentionId = CjguiRuleSetEditingDomain.formRetentionResourceId
    @Assert(domain.editTextForCollectionItemFromHuman(bId, retentionId, "100", 3, 3).applied, true)
    let (snapshot, _) = domain.formStateForRecord(bId).getOrThrow()
    let payload = region.fieldsPayload("rule${bId}")
    @Assert(payload.contains("FORM_STATE KNOWN 1 CONSISTENT 1 VERSION ${snapshot.contextVersion} " +
        "DRAFT_VERSION ${snapshot.draftVersion} APPLIED_VERSION ${snapshot.appliedConfigVersion} CAN_APPLY 0"), true)
    @Assert(payload.contains("FIELD retentionCount ${retentionId} DRAFT_HEX 313030 APPLIED_HEX 39"), true)
    @Assert(payload.contains("ACTION_STATE APPLY_DRAFT AVAILABLE 0 " +
        "REASON_HEX 726574656E74696F6E5F636F756E745F6F75745F6F665F72616E6765 TARGET ${bId} STATE_VERSION ${snapshot.contextVersion}"), true)
    @Assert(payload.contains("ACTION_STATE SET_DETAIL_LAYOUT_"), false)
    @Assert(payload.contains("FOCUS unknown"), true)
    @Assert(region.capabilitiesPayload().contains("ACTION SET_DETAIL_LAYOUT_STANDARD"), true)
    let other = region.fieldsPayload("rule${aId}")
    @Assert(other.contains("CAN_APPLY 1"), true)
    @Assert(other.contains("FIELD retentionCount ${retentionId} DRAFT_HEX 37 APPLIED_HEX 37"), true)
    @Assert(region.fieldsPayload("rule999999"), "")
    @Assert(domain.version(), snapshot.contextVersion)

    let refused = domain.executeFromExternal(CjguiSharedOperationActionInvocation("APPLY_DRAFT",
        snapshot.contextVersion, ArrayList<Int64>([bId]), ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("expectedDraftVersion",
                CjguiSharedOperationValue.integer(snapshot.draftVersion))
        ])))
    @Assert(refused.applied, false)
    @Assert(refused.reason, "invalid_draft")
    let after = region.fieldsPayload("rule${bId}")
    @Assert(after.contains("FIELD retentionCount ${retentionId} DRAFT_HEX 313030 APPLIED_HEX 39"), true)
    @Assert(after.contains("VALIDATION_STATE invalid VALIDATION_MESSAGE_HEX 726574656E74696F6E5F636F756E745F6F75745F6F665F72616E6765"), true)
}

@Test
func rulesScopedValidationUsesCurrentOwnerFactBeforeErrorIsShown(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("有效名称", true, 7, "cache", "validation-fact").applied, true)
    let owner = domain.selectedRecordId()
    let labelId = CjguiRuleSetEditingDomain.formLabelResourceId
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let instance = "rule${owner}"
    @Assert(region.submitStructure("GENERATED_UI_STRUCTURE 1\nNODE 0 root vertical\n" +
        "NODE 1 ${instance} retentionIntegerEdit\nEND\n", 0).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()

    @Assert(domain.editTextForCollectionItemFromHuman(owner, labelId, "", 0, 0).applied, true)
    let beforeApply = domain.formSnapshotForRecord(owner).getOrThrow()
    @Assert(beforeApply.fieldForResourceId(labelId).validationError, "")
    @Assert(beforeApply.canApply, false)
    let labelLine = rulesLabelFieldLine(region.fieldsPayload(instance))
    @Assert(labelLine.contains("DRAFT_HEX - APPLIED_HEX "), true)
    @Assert(labelLine.contains(" ERROR none "), true)
    @Assert(labelLine.contains("VALIDATION_STATE invalid VALIDATION_MESSAGE_HEX " +
        "72756C655F6C6162656C5F7265717569726564 VALIDATION_VERSION ${beforeApply.contextVersion}"), true)
    @Assert(domain.formSnapshotForRecord(owner).getOrThrow().fieldForResourceId(labelId).validationError, "")

    let refused = domain.executeFromExternal(CjguiSharedOperationActionInvocation("APPLY_DRAFT",
        beforeApply.contextVersion, ArrayList<Int64>([owner]), ArrayList<CjguiSharedOperationActionArgument>([
            CjguiSharedOperationActionArgument("expectedDraftVersion",
                CjguiSharedOperationValue.integer(beforeApply.draftVersion))
        ])))
    @Assert(refused.applied, false)
    @Assert(refused.reason, "invalid_draft")
    let afterRefusal = domain.formSnapshotForRecord(owner).getOrThrow()
    @Assert(afterRefusal.appliedConfigVersion, beforeApply.appliedConfigVersion)
    @Assert(afterRefusal.fieldForResourceId(labelId).appliedValue.displayText(), "有效名称")
    @Assert(afterRefusal.fieldForResourceId(labelId).validationError, "rule_label_required")

    @Assert(domain.editTextForCollectionItemFromHuman(owner, labelId, "修正名称", 0, 0).applied, true)
    let repaired = domain.formSnapshotForRecord(owner).getOrThrow()
    @Assert(repaired.fieldForResourceId(labelId).validationError, "")
    @Assert(repaired.canApply, true)
    let repairedLabelLine = rulesLabelFieldLine(region.fieldsPayload(instance))
    @Assert(repairedLabelLine.contains("VALIDATION_STATE valid VALIDATION_MESSAGE_HEX - " +
        "VALIDATION_VERSION ${repaired.contextVersion}"), true)
    @Assert(domain.applyDraftForCollectionItemFromHuman(owner, repaired.draftVersion,
        repaired.baseAppliedConfigVersion).applied, true)
    @Assert(domain.snapshot().recordById(owner).label, "修正名称")
}

@Test
func generatedValidationKeepsLegacyIssuesAndLeavesUnevaluatedFieldsUnknown(): Unit {
    let catalog = CjguiGeneratedUiCapabilityCatalog()
    @Assert(catalog.registerField(CjguiGeneratedUiFieldSpec("label", "名称", "TEXT", 1)), true)
    @Assert(catalog.registerField(CjguiGeneratedUiFieldSpec("notes", "备注", "TEXT", 2)), true)
    let declarations = CjguiSharedFormBinding(ArrayList<CjguiSharedFormFieldDescriptor>([
        CjguiSharedFormFieldDescriptor(1, "label", "名称", "TEXT"),
        CjguiSharedFormFieldDescriptor(2, "notes", "备注", "TEXT")
    ]))
    let fields = ArrayList<CjguiSharedFormFieldProjection>([
        CjguiSharedFormFieldProjection(1, "label", CjguiSharedOperationValue.string("原名"), "", "", 0, false, 0, 0),
        CjguiSharedFormFieldProjection(2, "notes", CjguiSharedOperationValue.string(""), "?", "bad_note", 0, false, 0, 0)
    ])
    let snapshot = CjguiSharedFormSnapshot(1, 0, 0, 0, fields, false, "")
    let feedback = CjguiGeneratedUiFormFeedback(snapshot, declarations, 5,
        HashMap<String, CjguiSharedAvailability>(), HashMap<String, CjguiSharedAvailability>())
    let payload = cjguiGeneratedUiFormFeedbackPayload(catalog, feedback, None)
    let labelLine = rulesLabelFieldLine(payload)
    @Assert(labelLine.contains(" ERROR none "), true)
    @Assert(labelLine.contains("VALIDATION_STATE unknown VALIDATION_MESSAGE_HEX - VALIDATION_VERSION -1"), true)
    @Assert(payload.contains("VALIDATION_STATE invalid VALIDATION_MESSAGE_HEX 6261645F6E6F7465 VALIDATION_VERSION 1"), true)
}

private func rulesLabelFieldLine(payload: String): String {
    for (line in payload.split("\n")) {
        if (line.startsWith("FIELD label ")) { return line }
    }
    return ""
}

@Test
func rulesOwnerFieldsDistinguishAmbiguousFromMissing(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "owner-field-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 9, "cache", "owner-field-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 rule${aId} retentionIntegerEdit
NODE 1 rule${bId} retentionIntegerEdit
NODE 1 retentionEdit retentionIntegerEdit
END
"""
    @Assert(region.submitStructure(structure, 0).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    let authorization = CjguiSharedOperationExternalAuthorization("scoped read test", "scoped-read-test",
        ArrayList<CjguiSharedOperationExternalActionScope>([
            CjguiSharedOperationExternalActionScope("GET_GENERATED_UI", ArrayList<Int64>(), true)
        ]))
    let connection = CjguiSharedOperationExternalConnection(domain, authorization)
    let _ = connection.enableGeneratedUiProvider(region)
    let prefix = "PROTOCOL CJGUI_SHARED_OPERATION/2\nAUTH scoped-read-test\nGET_GENERATED_UI_FIELDS "
    @Assert(connection.dispatchPayload(prefix + "OWNER ${aId}").contains("KIND GENERATED_UI_FIELDS"), true)
    @Assert(connection.dispatchPayload(prefix + "OWNER 999999").contains("ERROR unknown_owner"), true)
    @Assert(connection.dispatchPayload(prefix + "OWNER ${bId}").contains("ERROR ambiguous_owner"), true)
    @Assert(connection.dispatchPayload(prefix + "INSTANCE rule${bId}").contains("KIND GENERATED_UI_FIELDS"), true)
    @Assert(connection.dispatchPayload(prefix + "INSTANCE notAccepted").contains("ERROR unknown_instance"), true)
    let limited = CjguiSharedOperationExternalConnection(domain,
        CjguiSharedOperationExternalAuthorization("one owner", "scoped-read-test",
            ArrayList<CjguiSharedOperationExternalActionScope>([
                CjguiSharedOperationExternalActionScope("GET_GENERATED_UI", ArrayList<Int64>([aId]), false)
            ])))
    let _ = limited.enableGeneratedUiProvider(region)
    @Assert(limited.dispatchPayload(prefix + "OWNER ${bId}").contains("ERROR unauthorized_resource"), true)
    @Assert(limited.dispatchPayload(prefix + "INSTANCE rule${bId}").contains("ERROR unauthorized_resource"), true)
    @Assert(region.fieldsPayload("rule${bId}", authorizedOwner: aId), "")

    let withoutExtra = structure.replace("NODE 1 retentionEdit retentionIntegerEdit\n", "")
    @Assert(region.submitStructure(withoutExtra, 1).candidateAccepted, true)
    let _ = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(connection.dispatchPayload(prefix + "INSTANCE retentionEdit").contains("ERROR unknown_instance"), true)
    @Assert(connection.dispatchPayload(prefix + "OWNER ${bId}").contains("KIND GENERATED_UI_FIELDS"), true)
}

@Test
func ruleDefinitionMultilineUsesAcceptedTextSlotAndOriginalOwner(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "multiline-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", false, 9, "temp", "multiline-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let text = """
GENERATED_UI_STRUCTURE 2
COMPOSITION notesCard 16 6
CELEMENT notes field field=notes argument=text label=备注
CELEMENT enabled field field=enabled argument=value
CELEMENT apply action action=APPLY_DRAFT label=应用
CTEMPLATE 0 root vertical gap=4
CTEMPLATE 1 editor element element=notes presentation=text height=70
CTEMPLATE 1 toggle element element=enabled presentation=text
CTEMPLATE 1 commit element element=apply presentation=text
COMPOSITION_END notesCard
NODE 0 board vertical
NODE 1 rule${aId} notesCard
NODE 1 rule${bId} notesCard
END
"""
    @Assert(region.submitStructure(text, 0).candidateAccepted, true)
    let original = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    let old = ruleDefinitionNotesNode(original, bId)
    @Assert(old.nodeKind, CJGUI_COMPOSABLE_UI_TEXT_INPUT)

    let multiline = text.replace("element=notes presentation=text", "element=notes presentation=multiline")
    let candidate = region.submitStructure(multiline, 1)
    println("RULES_MULTILINE_CANDIDATE reason=${candidate.reason}")
    @Assert(candidate.candidateAccepted, true)
    let installed = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructurePayload().contains("element=notes presentation=multiline"), true)
    let left = ruleDefinitionNotesNode(installed, aId)
    let right = ruleDefinitionNotesNode(installed, bId)
    @Assert(left.nodeKind, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    @Assert(right.nodeKind, CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT)
    @Assert(right.nodeId, old.nodeId)
    @Assert(right.operationActionName, old.operationActionName)
    @Assert(right.semanticLabel, "备注")
    @Assert(right.tabInsertsText, false)
    let business = domain.contextSnapshot().version
    @Assert(region.handleEvent(CjguiComposableUiEvent(old,
        CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "迟到", 6, 6, installed.version)).didApply, false)
    @Assert(domain.contextSnapshot().version, business)
    @Assert(region.handleEvent(CjguiComposableUiEvent(right,
        CJGUI_COMPOSABLE_UI_EVENT_TEXT_CHANGED, "甲\n乙", 7, 7, installed.version)).didApply, true)
    let fieldId = CjguiRuleSetEditingDomain.formNotesResourceId
    let aField = domain.formSnapshotForRecord(aId).getOrThrow().fieldForResourceId(fieldId)
    let bField = domain.formSnapshotForRecord(bId).getOrThrow().fieldForResourceId(fieldId)
    @Assert(aField.draftText, "")
    @Assert(bField.draftText, "甲\n乙")
    @Assert(bField.appliedValue.displayText(), "")
    let draftVersion = domain.contextSnapshot().version
    let acceptedDefinition = region.acceptedStructurePayload()
    for (element in ["enabled", "apply", "missing"]) {
        let invalid = text.replace("element=notes presentation=text",
            "element=${element} presentation=multiline")
        let rejected = region.submitStructure(invalid, 2)
        @Assert(rejected.candidateAccepted, false)
        @Assert(rejected.reason.contains("composition_multiline_requires_text_field:") ||
            rejected.reason.contains("composition_unknown_element:"), true)
        @Assert(region.acceptedStructurePayload(), acceptedDefinition)
        @Assert(domain.contextSnapshot().version, draftVersion)
    }
}

private func ruleDefinitionNotesNode(scene: CjguiComposableUiScene, owner: Int64): CjguiComposableUiLayoutNode {
    for (node in scene.nodes()) {
        if (node.fieldId == "notes" && node.operationResourceId == owner) { return node }
    }
    throw IllegalStateException("generated notes slot missing for owner ${owner}")
}

/// Named instances (`rule<recordId>`) must project and act on THEIR OWN owner:
/// with B selected and A/B holding different drafts, A's generated control
/// shows A's value, A's step button writes A, and availability/errors come from
/// each instance's own snapshot - never the selected object. A stale event for
/// a deleted owner is refused by name and cannot fall onto another record.
@Test
func namedInstanceControlsProjectAndActOnTheirOwnOwner(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 80, "cache", "owner-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 40, "cache", "owner-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiGeneratedRejectionSceneController(domain)
    let region = controller.generatedRegion()
    let structure = """
GENERATED_UI_STRUCTURE 1
NODE 0 root vertical
NODE 1 rule${aId} retentionIntegerEdit
NODE 1 rule${bId} retentionIntegerEdit
END
"""
    let submitted = region.submitStructure(structure, 0)
    @Assert(submitted.reason, "")
    @Assert(submitted.candidateAccepted, true)
    let scene = buildGeneratedLayoutScene(controller, region)
    @Assert(region.prepareSceneRefresh(), true)
    region.commitSceneRefresh()
    @Assert(region.acceptedStructureVersion(), 1)

    // DISPLAY: each accepted instance's edit element carries its own owner's
    // draft, not the selected record's.
    let aEdit = region.acceptedCompositeElement("rule${aId}", "edit").getOrThrow()
    let bEdit = region.acceptedCompositeElement("rule${bId}", "edit").getOrThrow()
    @Assert(aEdit.draftText, "80")
    @Assert(bEdit.draftText, "40")
    @Assert(aEdit.ownerTargetResourceId, aId)
    @Assert(bEdit.ownerTargetResourceId, bId)

    // AVAILABILITY: an invalid draft on B blocks only B's apply; A keeps its
    // own verdict from its own snapshot.
    @Assert(domain.editTextForCollectionItemFromHuman(bId,
        CjguiRuleSetEditingDomain.formRetentionResourceId, "100", 3, 3).applied, true)
    let aApply = region.actionAvailability("APPLY_DRAFT", "rule${aId}")
    let bApply = region.actionAvailability("APPLY_DRAFT", "rule${bId}")
    @Assert(aApply.known && aApply.isAvailable, true)
    @Assert(aApply.ownerResourceId, aId)
    @Assert(bApply.known && !bApply.isAvailable, true)
    @Assert(bApply.ownerResourceId, bId)

    // ACTION: activating A's step-down writes A only; B's whole projection
    // (draft, label, versions) is unchanged.
    let aDownId = region.acceptedCompositeElementNodeId("rule${aId}", "decrement")
    @Assert(aDownId > 0, true)
    let bVersionBefore = domain.formSnapshotForRecord(bId).getOrThrow().contextVersion
    let dispatched = region.handleEvent(CjguiComposableUiEvent(scene.nodeForId(aDownId),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, scene.version))
    @Assert(dispatched.didApply, true)
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "79")
    let bAfter = domain.formSnapshotForRecord(bId).getOrThrow()
    @Assert(bAfter.fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "100")
    @Assert(bAfter.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
    @Assert(domain.selectedRecordId(), bId)

    // STALE TARGET: after A is deleted, an event for A's old accepted button is
    // refused (no write) and B's facts stay intact. (A's draft is cancelled
    // first: the owner refuses deleting a record with an unapplied draft.)
    @Assert(domain.selectRecordFromHuman(aId).applied, true)
    let aSnapshotForDelete = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(domain.cancelDraftForCollectionItemFromHuman(aId, aSnapshotForDelete.draftVersion,
        aSnapshotForDelete.baseAppliedConfigVersion).applied, true)
    @Assert(domain.deleteSelectedCollectionItemFromHuman().applied, true)
    @Assert(domain.selectRecordFromHuman(bId).applied, true)
    let stale = region.handleEvent(CjguiComposableUiEvent(scene.nodeForId(aDownId),
        CJGUI_COMPOSABLE_UI_EVENT_ACTIVATE, "", 0, 0, scene.version))
    @Assert(stale.didApply, false)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formRetentionResourceId).draftText, "100")
}

private func recordEditorRouteScene(controller: CjguiRuleSetComposableController): CjguiComposableUiScene {
    let root = controller.buildUi()
    let rect = CjguiComposableUiRect(0, 0, 980, 620)
    let registry = CjguiComposableUiIdentityRegistry()
    if (!registry.beginCandidate()) {
        return CjguiComposableUiLayoutEngine.layout(root, rect, 1)
    }
    let _ = registry.resolveCandidate(root)
    let _ = registry.replaceCandidateRoot(root)
    let scene = CjguiComposableUiLayoutEngine.layoutWithMetrics(root, rect, 1,
        CjguiComposableUiFallbackTextMeasurer(), identityRegistry: Some(registry)).scene
    let _ = registry.prepareCandidate()
    return scene
}

private func recordEditorRouteNode(scene: CjguiComposableUiScene,
    semanticId: String): CjguiComposableUiLayoutNode {
    for (node in scene.nodes()) {
        if (node.semanticId == semanticId) {
            return node
        }
    }
    return CjguiComposableUiLayoutNode(
        cjguiComposableSpacer(-1, "record-editor-route-missing"), CjguiComposableUiRect(0, 0, 0, 0),
        CjguiComposableUiRect(0, 0, 0, 0))
}

/// The record editor opened for card A must show and write A's own draft while
/// card B stays selected, even though the runtime identity registry remaps the
/// dialog field's declared node id. Apply/Cancel carry A as their declared owner
/// too; a deleted owner is refused by name and never redirected to B.
@Test
func recordEditorRoutesByDeclaredOwnerNotEncodedNodeId(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "owner-route-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 9, "cache", "owner-route-b").applied, true)
    let bId = domain.selectedRecordId()
    @Assert(aId != bId, true)
    let controller = CjguiRuleSetComposableController(domain)
    let openEdit = CjguiComposableUiLayoutNode(
        cjguiComposableButton(117001, "rule-card-edit-${aId}", "编辑", "OPEN_RULE_CARD_EDIT", aId,
            CjguiComposableUiStyle(fixedHeight: 26)), CjguiComposableUiRect(0, 0, 80, 26),
        CjguiComposableUiRect(0, 0, 80, 26))
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(openEdit, 27, "", 0, 0, 1)).didApply, true)
    let scene = recordEditorRouteScene(controller)
    let nameNode = recordEditorRouteNode(scene, "rule-card-editor-name-${aId}")
    @Assert(nameNode.nodeId > 0, true)
    // The declared numeric id is not what the event path sees after the legal
    // identity remap, so decoding the id cannot tell A from B.
    @Assert(nameNode.nodeId != 400000016, true)
    @Assert(nameNode.operationActionName, "EDIT_DRAFT_TEXT")
    @Assert(nameNode.operationResourceId, aId)
    @Assert(nameNode.value, "甲")
    @Assert(domain.selectedRecordId(), bId)
    // A real text event on the remapped node writes A only.
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(nameNode, 28, "甲改", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲改")
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
    // Boolean and note edits on the SAME remapped dialog write A only, and B's
    // field versions stay untouched.
    let notesNode = recordEditorRouteNode(scene, "rule-card-dialog-field-notes")
    let enabledNode = recordEditorRouteNode(scene, "rule-card-dialog-field-enabled")
    @Assert(notesNode.nodeId > 0 && enabledNode.nodeId > 0, true)
    @Assert(notesNode.value, "")
    @Assert(enabledNode.value, "true")
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(notesNode, 28, "甲备注", 0, 0, 1)).didApply, true)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(enabledNode, 29, "false", 0, 0, 1)).didApply, true)
    let dirtyA = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(dirtyA.fieldForResourceId(CjguiRuleSetEditingDomain.formNotesResourceId).draftText, "甲备注")
    @Assert(dirtyA.fieldForResourceId(CjguiRuleSetEditingDomain.formEnabledResourceId).draftText, "false")
    @Assert(dirtyA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftFieldVersion > 0, true)
    let cleanB = domain.formSnapshotForRecord(bId).getOrThrow()
    @Assert(cleanB.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftFieldVersion, 0)
    @Assert(cleanB.fieldForResourceId(CjguiRuleSetEditingDomain.formNotesResourceId).draftText, "")
    // Apply declares A directly and commits only A's draft.
    let applyScene = recordEditorRouteScene(controller)
    let applyNode = recordEditorRouteNode(applyScene, "rule-card-dialog-apply")
    @Assert(applyNode.operationResourceId, aId)
    // The public projection publishes the same owner: TARGETS is the card's
    // resource, not the rule-set form resource, and the command INVOKES the
    // domain action.
    let projection = CjguiComposableUiWindowProjectionBuilder.fromScene(controller.buildUi(), applyScene)
    var applyTargets = ""
    var applyInvokes = ""
    for (relation in projection.relations) {
        if (relation.sourceId == "rule-card-dialog-apply") {
            if (relation.relation == "TARGETS") {
                applyTargets = relation.targetId
            }
            if (relation.relation == "INVOKES") {
                applyInvokes = relation.targetId
            }
        }
    }
    @Assert(applyTargets, "resource${aId}")
    @Assert(applyInvokes, "APPLY_DRAFT")
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(applyNode, 27, "", 0, 0, 1)).didApply, true)
    let afterApplyA = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(afterApplyA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲改")
    @Assert(afterApplyA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).validationError, "")
    @Assert(afterApplyA.fieldForResourceId(CjguiRuleSetEditingDomain.formNotesResourceId).appliedValue.stringValue, "甲备注")
    @Assert(afterApplyA.fieldForResourceId(CjguiRuleSetEditingDomain.formEnabledResourceId).appliedValue.booleanValue, false)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
    // Cancel also travels with the owner: A's dirty draft is discarded, B stays.
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(openEdit, 27, "", 0, 0, 1)).didApply, true)
    let cancelScene = recordEditorRouteScene(controller)
    let cancelName = recordEditorRouteNode(cancelScene, "rule-card-editor-name-${aId}")
    @Assert(cancelName.value, "甲改")
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(cancelName, 28, "甲再度", 0, 0, 1)).didApply, true)
    let cancelNode = recordEditorRouteNode(cancelScene, "rule-card-dialog-cancel")
    @Assert(cancelNode.operationResourceId, aId)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(cancelNode, 27, "", 0, 0, 1)).didApply, true)
    let afterCancelA = domain.formSnapshotForRecord(aId).getOrThrow()
    @Assert(afterCancelA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲改")
    @Assert(afterCancelA.fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).validationError, "")
    @Assert(afterCancelA.fieldForResourceId(CjguiRuleSetEditingDomain.formNotesResourceId).draftText, "甲备注")
    @Assert(afterCancelA.fieldForResourceId(CjguiRuleSetEditingDomain.formEnabledResourceId).appliedValue.booleanValue, false)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
    // Stale owner: delete A while its editor is open, then the old field node is
    // refused by name (no write, no redirect) and B's draft is untouched.
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(openEdit, 27, "", 0, 0, 1)).didApply, true)
    let staleScene = recordEditorRouteScene(controller)
    let staleName = recordEditorRouteNode(staleScene, "rule-card-editor-name-${aId}")
    @Assert(domain.selectRecordFromHuman(aId).applied, true)
    @Assert(domain.deleteSelectedCollectionItemFromHuman().applied, true)
    @Assert(!domain.hasRecord(aId), true)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(staleName, 28, "幽灵", 0, 0, 1)).didApply, false)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
}

/// Owner metadata is a contract, not a hint. A declared owner that names no
/// live record, or a declared field resource outside the bound form, must be
/// refused by name and must not be repaired by falling back to the selection or
/// to an encoded node id. No owner moves in that case.
@Test
func recordEditorRefusesInvalidOrMismatchedOwnerMetadata(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "guard-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 9, "cache", "guard-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiRuleSetComposableController(domain)
    let openEdit = CjguiComposableUiLayoutNode(
        cjguiComposableButton(118001, "rule-card-edit-${aId}", "编辑", "OPEN_RULE_CARD_EDIT", aId,
            CjguiComposableUiStyle(fixedHeight: 26)), CjguiComposableUiRect(0, 0, 80, 26),
        CjguiComposableUiRect(0, 0, 80, 26))
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(openEdit, 27, "", 0, 0, 1)).didApply, true)
    let beforeA = domain.draftVersionForCollectionItem(aId)
    let beforeB = domain.draftVersionForCollectionItem(bId)
    let beforeAppliedA = domain.baseAppliedVersionForCollectionItem(aId)
    // The field resource is real, the declared owner is not. The node id uses
    // the old numeric dialog encoding for A on purpose: under the former
    // routing this event wrote A, so only the declared metadata can refuse it.
    let unknownOwner = CjguiComposableUiLayoutNode(
        cjguiComposableTextInput(400000000 + aId * 16, "owner-route-unknown-owner", "名称", "入侵",
            CjguiRuleSetEditingDomain.formLabelResourceId, CjguiComposableUiStyle(), fieldId: "label",
            operationActionName: "EDIT_DRAFT_TEXT", operationResourceId: aId + 100000),
        CjguiComposableUiRect(0, 0, 120, 26), CjguiComposableUiRect(0, 0, 120, 26))
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(unknownOwner, 28, "入侵", 0, 0, 1)).didApply, false)
    // The owner is live, the declared field resource is outside the bound form.
    let mismatchedField = CjguiComposableUiLayoutNode(
        cjguiComposableTextInput(990202, "owner-route-mismatched-field", "名称", "入侵", 990999,
            CjguiComposableUiStyle(), fieldId: "label", operationActionName: "EDIT_DRAFT_TEXT",
            operationResourceId: aId),
        CjguiComposableUiRect(0, 0, 120, 26), CjguiComposableUiRect(0, 0, 120, 26))
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(mismatchedField, 28, "入侵", 0, 0, 1)).didApply, false)
    // Apply with the same invalid owner is refused too; no owner is committed.
    let invalidApply = CjguiComposableUiLayoutNode(
        cjguiComposableButton(990203, "owner-route-invalid-apply", "应用草稿", "APPLY", aId + 100000,
            CjguiComposableUiStyle(fixedHeight: 26), operationActionName: "APPLY_DRAFT",
            operationResourceId: aId + 100000),
        CjguiComposableUiRect(0, 0, 96, 26), CjguiComposableUiRect(0, 0, 96, 26))
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(invalidApply, 27, "", 0, 0, 1)).didApply, false)
    @Assert(domain.draftVersionForCollectionItem(aId), beforeA)
    @Assert(domain.draftVersionForCollectionItem(bId), beforeB)
    @Assert(domain.baseAppliedVersionForCollectionItem(aId), beforeAppliedA)
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲")
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙")
}

/// The selected record's ordinary detail page and its public-detail page keep
/// writing the selected owner through the declared metadata, so the dialog
/// routing change does not trade away the page paths.
@Test
func selectedDetailPagesRouteByDeclaredOwnerNotEncodedNodeId(): Unit {
    let domain = CjguiRuleSetEditingDomain.newUntitled()
    @Assert(domain.createRecordFromHuman("甲", true, 7, "cache", "page-route-a").applied, true)
    let aId = domain.selectedRecordId()
    @Assert(domain.createRecordFromHuman("乙", true, 9, "cache", "page-route-b").applied, true)
    let bId = domain.selectedRecordId()
    let controller = CjguiRuleSetComposableController(domain)
    let scene = recordEditorRouteScene(controller)
    let pageLabel = recordEditorRouteNode(scene, "field-label")
    @Assert(pageLabel.nodeId > 0, true)
    @Assert(pageLabel.operationResourceId, bId)
    @Assert(pageLabel.value, "乙")
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(pageLabel, 28, "乙页", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙页")
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲")
    // The public-detail page is a tab page; select it through the SAME public
    // tab state, then read its own editor.
    @Assert(controller.requestDetailPage("publicDetail"), true)
    let publicScene = recordEditorRouteScene(controller)
    let publicLabel = recordEditorRouteNode(publicScene, "public-detail-label")
    @Assert(publicLabel.nodeId > 0, true)
    @Assert(publicLabel.operationResourceId, bId)
    // The public page reads the SAME owner draft the page edit just produced.
    @Assert(publicLabel.value, "乙页")
    // Its own Apply/Cancel publish that owner too. This page builds its buttons
    // through localPresentationButton, a different helper from the dialog, and
    // the reported defect was exactly this projection targeting the rule-set
    // form resource 8000 instead of the card.
    // TARGETS is the owner relation this page previously got wrong. The page
    // buttons are presented through localPresentationButton, which carries no
    // operationActionName, so INVOKES stays a dialog-only relation here; their
    // action names are dispatched by actionName and were never the defect.
    let publicProjection = CjguiComposableUiWindowProjectionBuilder.fromScene(controller.buildUi(), publicScene)
    var publicApplyTargets = ""
    var publicCancelTargets = ""
    for (relation in publicProjection.relations) {
        if (relation.sourceId == "public-detail-apply" && relation.relation == "TARGETS") {
            publicApplyTargets = relation.targetId
        }
        if (relation.sourceId == "public-detail-cancel" && relation.relation == "TARGETS") {
            publicCancelTargets = relation.targetId
        }
    }
    @Assert(publicApplyTargets, "resource${bId}")
    @Assert(publicCancelTargets, "resource${bId}")
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(publicLabel, 28, "乙公开", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙公开")
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲")
    // The detail page's own Apply declares the selected owner and commits it.
    var detailApply = CjguiComposableUiLayoutNode(cjguiComposableSpacer(-1, "detail-apply-missing"),
        CjguiComposableUiRect(0, 0, 0, 0), CjguiComposableUiRect(0, 0, 0, 0))
    for (node in publicScene.nodes()) {
        if (node.actionName == "APPLY" && node.operationResourceId == bId &&
            node.nodeId >= 300000000 && node.nodeId < 400000000) {
            detailApply = node
        }
    }
    @Assert(detailApply.nodeId > 0, true)
    @Assert(controller.applyUiEvent(CjguiComposableUiEvent(detailApply, 27, "", 0, 0, 1)).didApply, true)
    @Assert(domain.formSnapshotForRecord(bId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "乙公开")
    @Assert(domain.formSnapshotForRecord(aId).getOrThrow()
        .fieldForResourceId(CjguiRuleSetEditingDomain.formLabelResourceId).draftText, "甲")
}
