package cjgui

import std.collection.*

/// Test support for running the existing modal and return-focus entry points
/// against a controlled accepted scene. Only package-test entry points create
/// this fixture; no window stores one.
class CjguiWindowModalFocusFixture {
    private let nativeLifetime: CjguiWindowNativeLifetime
    private let scenes: CjguiWindowScenePublication
    private let projectedFocus: CjguiWindowFocusState
    private let focusPublication: CjguiWindowFocusPublication
    private let identityRegistry: CjguiComposableUiIdentityRegistry
    private let layerFocus: CjguiWindowLayerFocus
    private let modalReturns: CjguiWindowModalReturn
    private let modalFocus: CjguiWindowModalFocus
    private let selectionRestoration: CjguiWindowSelectionRestoreLifecycle
    private let selectionRestore: CjguiWindowSelectionRestoreState
    private let textBinding: CjguiWindowTextBinding
    private let focusRequests: CjguiWindowFocusRequests
    private let preparation: CjguiWindowPreparationState
    private let candidateCancellation: CjguiWindowCandidateCancellation

    init(nativeLifetime: CjguiWindowNativeLifetime, scenes: CjguiWindowScenePublication,
        projectedFocus: CjguiWindowFocusState, focusPublication: CjguiWindowFocusPublication,
        identityRegistry: CjguiComposableUiIdentityRegistry, layerFocus: CjguiWindowLayerFocus,
        modalReturns: CjguiWindowModalReturn, modalFocus: CjguiWindowModalFocus,
        selectionRestoration: CjguiWindowSelectionRestoreLifecycle, selectionRestore: CjguiWindowSelectionRestoreState,
        textBinding: CjguiWindowTextBinding, focusRequests: CjguiWindowFocusRequests,
        preparation: CjguiWindowPreparationState, candidateCancellation: CjguiWindowCandidateCancellation) {
        this.nativeLifetime = nativeLifetime
        this.scenes = scenes
        this.projectedFocus = projectedFocus
        this.focusPublication = focusPublication
        this.identityRegistry = identityRegistry
        this.layerFocus = layerFocus
        this.modalReturns = modalReturns
        this.modalFocus = modalFocus
        this.selectionRestoration = selectionRestoration
        this.selectionRestore = selectionRestore
        this.textBinding = textBinding
        this.focusRequests = focusRequests
        this.preparation = preparation
        this.candidateCancellation = candidateCancellation
    }

    private func manualReturnState(nodeId: Int64): String {
        return modalFocus.returnPositionState(
            identityRegistry.acceptedNodeIdForReference(CjguiComposableUiNodeReference.manual(nodeId)))
    }

    // Package-only fixture for the public return-target query. The bookmark
    // is produced by the same accepted-focus path used by real input; the
    // replacement scene models an intervening accepted owner/identity change.
    func testEditingReturnAfterAcceptedScene(original: CjguiComposableUiLayoutNode,
        replacement: ?CjguiComposableUiLayoutNode, newSession!: Bool = false): Bool {
        nativeLifetime.publishWindowIdentity("editing-return-original")
        projectedFocus.setFixtureNodeId(original.nodeId)
        projectedFocus.recordSelection(2, 2)
        focusPublication.refreshPageFocusBookmark(original)
        projectedFocus.setFixtureNodeId(99999)
        let rows = ArrayList<CjguiComposableUiLayoutNode>()
        if (let Some(node) <- replacement) { rows.add(node) }
        scenes.setFixtureInput(CjguiComposableUiScene(2, CjguiComposableUiRect(0, 0, 400, 200), rows))
        if (newSession) { nativeLifetime.publishWindowIdentity("editing-return-reopened") }
        return focusPublication.editingFocusReference().isSome()
    }

    // Package-only: drive public focus bookmarks through a real accepted identity
    // mapping and then the next modal candidate; no native focus is fabricated.
    func testScopedFocusReturnCandidate(editing: Bool): String {
        let root = cjguiComposableVertical(400, "scoped-return-root", CjguiComposableUiStyle())
        let field = CjguiComposableUiNode(-1, "scoped-return-field", CJGUI_COMPOSABLE_UI_TEXT_INPUT,
            "Name", "Scoped", "", 1041, CjguiComposableUiStyle(), fieldId: "name",
            identity: Some(CjguiComposableUiIdentityScope("scoped-return").local("field")))
        root.add(field)
        if (!identityRegistry.beginCandidate()) { return "fixture_begin" }
        let first = identityRegistry.resolveCandidate(root)
        if (first.size > 0 || !identityRegistry.prepareCandidate()) { return "fixture_identity" }
        identityRegistry.commitCandidate()
        if (field.nodeId < CJGUI_COMPOSABLE_UI_FIRST_SCOPED_NODE_ID) { return "fixture_not_scoped" }
        let rect = CjguiComposableUiRect(0, 0, 220, 36)
        let layout = CjguiComposableUiLayoutNode(field, rect, rect)
        scenes.setFixtureInput(CjguiComposableUiScene(1, rect, ArrayList<CjguiComposableUiLayoutNode>([layout])))
        nativeLifetime.publishWindowIdentity("scoped-return-session")
        projectedFocus.setFixtureNodeId(field.nodeId)
        focusPublication.refreshPageFocusBookmark(layout)
        let target = if (editing) { focusPublication.editingFocusReference() } else { focusPublication.focusedNodeReference() }
        if (target.isNone()) { return "fixture_reference_missing" }
        root.add(cjguiComposableDialogLayerWithReference(401, "scoped-return-dialog", "scoped-return-dialog",
            "scoped-return-root", target.getOrThrow(), CjguiComposableUiStyle()))
        if (!identityRegistry.beginCandidate()) { return "fixture_second_begin" }
        let resolved = identityRegistry.resolveCandidate(root)
        if (resolved.size == 0) { let _ = identityRegistry.prepareCandidate() }
        let issue = identityRegistry.lastIssue()
        identityRegistry.rollbackCandidate()
        return issue
    }

    // Package-only: the dialog opened before an ordinary input ever supplied a
    // selection bookmark. Scalar focus coordinates are deliberately NOT proof.
    func testInitialLayerFocusPreservesReturnBookmark(nested!: Bool = false, observePreExit!: Bool = false,
        observedTarget!: Int64 = 401, preExitRefusal!: String = ""): ArrayList<String> {
        let facts = ArrayList<String>()
        let field = cjguiComposableTextInput(401, "return-field", "name", "Package", 1,
            CjguiComposableUiStyle(), fieldId: "name")
        let query = cjguiComposableTextInput(403, "layer-query", "query", "", -1, CjguiComposableUiStyle())
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect, inputScopeId: if (nested) { "parent-dialog" } else { "" }),
            CjguiComposableUiLayoutNode(query, rect, rect, inputScopeId: "return-dialog")])
        scenes.setFixtureInput(CjguiComposableUiScene(1, rect, nodes))
        if (nested) { layerFocus.setModalForTest("parent-dialog", layerFocus.restoreNodeId()) }
        modalReturns.rememberTextBookmark(Some(CjguiComposableUiPageFocusBookmark(0, "", 401, 1,
            CJGUI_COMPOSABLE_UI_TEXT_INPUT, 3, 5, 7, windowSession: nativeLifetime.windowIdentity,
            semanticId: "return-field", semanticIncarnation: 0, fieldId: "name", modalBody: "Package")))
        let intent = modalFocus.prepareCandidateLayerFocus(nodes[1], CjguiComposableUiScene(2, rect, nodes), 17u64).getOrThrow()
        scenes.setFixtureInput(CjguiComposableUiScene(2, rect, nodes))
        let wire = intent.wire(17u64)
        let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
        facts.add(modalFocus.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
        facts.add(modalReturns.textBookmark().isSome().toString())
        layerFocus.setModalForTest("return-dialog", 401)
        if (observePreExit) {
            if (preExitRefusal.size > 0) { modalFocus.abandonCandidateModalReturn(preExitRefusal) }
            facts.add(this.manualReturnState(observedTarget))
            return facts
        }
        let root = cjguiComposableVertical(1, "return-root", CjguiComposableUiStyle())
        if (nested) {
            let parent = cjguiComposableDialogLayerWithReference(81, "parent-dialog", "parent-dialog",
                "return-root", CjguiComposableUiNodeReference.manual(999), CjguiComposableUiStyle())
            parent.add(field); root.add(parent)
            layerFocus.seedAcceptedLayerForTest("parent-dialog", 999)
            layerFocus.seedAcceptedLayerForTest("return-dialog", 401)
        } else { root.add(field) }
        let returned = modalFocus.prepareCandidateModalReturn(root, CjguiComposableUiScene(3, rect, nodes), 18u64)
        facts.add(returned.isSome().toString())
        if (let Some(value) <- returned) { facts.add("${value.start}:${value.end}") }
        return facts
    }

    func testAcceptFocusLayersWithoutWindow(root: CjguiComposableUiNode, scene: CjguiComposableUiScene): String {
        if (nativeLifetime.isOpen || nativeLifetime.sessionToken != CJGUI_INTERNAL_RENDERER_INVALID_SESSION_TOKEN) {
            return "fixture_native_window_present"
        }
        scenes.setFixtureInput(scene)
        scenes.publishRendered(root, scene)
        modalFocus.updateAcceptedLayers(root)
        return layerFocus.modalLayerId()
    }

    func testNontextLayerFocusCandidate(): ArrayList<String> {
        let facts = ArrayList<String>()
        let field = cjguiComposableButton(401, "focus-return-button", "继续", "CONTINUE", 1, CjguiComposableUiStyle())
        let root = cjguiComposableVertical(1, "focus-return-test", CjguiComposableUiStyle())
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        nodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        scenes.setFixtureInput(CjguiComposableUiScene(1, rect, nodes))
        layerFocus.setModalForTest("return-dialog", 401)
        let candidate = modalFocus.prepareCandidateModalReturn(root, CjguiComposableUiScene(2, rect, nodes), 17u64)
        facts.add(candidate.isSome().toString())
        if (let Some(intent) <- candidate) {
            facts.add(intent.focusMode.toString())
            let wire = intent.wire(17u64)
            facts.add(wire[7].toString()); facts.add(wire[8].toString())
            facts.add(intent.semantic.isSome().toString())
            facts.add(modalFocus.candidateIsCurrent(intent).toString())
            scenes.setFixtureInput(CjguiComposableUiScene(2, rect, nodes))
            let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
            facts.add(modalFocus.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            facts.add(modalReturns.carrier().isNone().toString())
            facts.add(modalReturns.outcome())
            let next = modalFocus.prepareCandidateLayerFocus(nodes[0], CjguiComposableUiScene(3, rect, nodes), 18u64)
            facts.add(match (next) { case Some(value) => (value.request != intent.request).toString(); case None => "false" })
        }
        return facts
    }

    // The production prepare/receipt seam while a panel's old accepted layer
    // is still present. A receipt is synthesized only in this package test;
    // native focus and business input are covered by the normal consumer.
    func testModalConfirmationClosingCandidate(withBookmark!: Bool = false,
        complete!: Bool = false, cancel!: Bool = false): ArrayList<String> {
        let field = cjguiComposableTextInput(9901, "return-body", "Endpoint", "abcdef", 9123,
            CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 32))
        let rect = CjguiComposableUiRect(0, 0, 400, 200)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect)])
        if (complete) {
            let intent = match (modalReturns.carrier()) {
                case Some(value) => value; case None => return ArrayList<String>(["missing"])
            }
            if (cancel) {
                selectionRestoration.terminateModalCandidate(intent, "candidate_cancelled_test")
                return ArrayList<String>([this.manualReturnState(9901)])
            }
            scenes.setFixtureInput(CjguiComposableUiScene(3, rect, nodes))
            let wire = intent.wire(17u64)
            let receipt = Array<UInt64>(19, {i => if (i < 16) { wire[i] } else if (i == 17) { 1u64 } else { 0u64 }})
            let finished = modalFocus.finishCandidateModalReturn(intent, CJGUI_INTERNAL_RENDERER_OK, receipt)
            layerFocus.setModalForTest("", layerFocus.restoreNodeId())
            layerFocus.clearAcceptedLayersForTest()
            return ArrayList<String>([finished.toString(),
                this.manualReturnState(9901)])
        }
        let layer = "search-panel-modal-return-confirmation"
        let query = cjguiComposableTextInput(9902, "return-query", "Query", "", -1, CjguiComposableUiStyle())
        let openNodes = ArrayList<CjguiComposableUiLayoutNode>(nodes)
        openNodes.add(CjguiComposableUiLayoutNode(query, rect, rect, inputScopeId: layer))
        scenes.setFixtureInput(CjguiComposableUiScene(2, rect, openNodes))
        layerFocus.setModalForTest(layer, 9901)
        layerFocus.clearAcceptedLayersForTest()
        layerFocus.seedAcceptedLayerForTest(layer, 9901)
        modalReturns.seedTestOutcome(9902, "focused")
        modalReturns.resetCarrier()
        modalReturns.rememberTextBookmark(if (withBookmark) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 9901, 9123, CJGUI_COMPOSABLE_UI_TEXT_INPUT,
                2, 4, 1, windowSession: nativeLifetime.windowIdentity, semanticId: "return-body",
                semanticIncarnation: 0, modalBody: "abcdef"))
        } else { None })
        let root = cjguiComposableVertical(1, "return-root", CjguiComposableUiStyle())
        root.add(field)
        let prepared = modalFocus.prepareCandidateModalReturn(root, CjguiComposableUiScene(3, rect, nodes), 17u64)
        return ArrayList<String>([
            match (prepared) { case Some(value) => value.focusMode.toString(); case None => "none" },
            this.manualReturnState(9901),
            match (prepared) { case Some(value) => "${value.start}:${value.end}:${value.semantic.isSome()}"; case None => "none" }])
    }

    // Package-only protocol regression. Focus admission uses the existing
    // finite test seam; restoreModalReturnPosition and takeConfirmed remain
    // the production producer/consumer. Native focus itself needs GUI evidence.
    func testModalReturnConfirmationState(withBookmark!: Bool = false,
        body!: String = "abcdef", sourceSurface!: Bool = false): ArrayList<String> {
        let field = if (sourceSurface) {
            cjguiComposableMultilineTextInput(9901, "return-body", "Endpoint", body, 9123,
                CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 80))
        } else {
            cjguiComposableTextInput(9901, "return-body", "Endpoint", body, 9123,
                CjguiComposableUiStyle(fixedWidth: 320, fixedHeight: 32))
        }
        let rect = CjguiComposableUiRect(0, 0, 400, 200)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>([
            CjguiComposableUiLayoutNode(field, rect, rect)])
        scenes.setFixtureInput(CjguiComposableUiScene(2, rect, nodes))
        modalReturns.resetCarrier()
        modalReturns.rememberTextBookmark(if (withBookmark) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 9901, 9123, field.nodeKind,
                2, 4, 1, windowSession: nativeLifetime.windowIdentity, semanticId: "return-body",
                semanticIncarnation: 0, modalBody: "abcdef"))
        } else { None })
        textBinding.recordRangeDeltaDeliveryEnabled(sourceSurface)
        focusRequests.setNativeTestStatuses(ArrayList<Int32>([CJGUI_INTERNAL_RENDERER_OK]))
        let restored = modalFocus.restoreModalReturnPosition(9901)
        return ArrayList<String>([restored.toString(),
            this.manualReturnState(9901),
            modalReturns.restoreId().toString(), focusRequests.nativeTestCalls().toString()])
    }

    func testOrdinaryModalReturnWithoutBookmark(targetChanged!: Bool = false, localTarget!: Bool = false): ArrayList<String> {
        let facts = ArrayList<String>()
        let root = cjguiComposableVertical(1, "return-test", CjguiComposableUiStyle())
        let field = cjguiComposableTextInput(401, "return-field", "name", "Package", if (localTarget) { -1 } else { 1 },
            CjguiComposableUiStyle(), fieldId: "name")
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let oldNodes = ArrayList<CjguiComposableUiLayoutNode>()
        oldNodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        scenes.setFixtureInput(CjguiComposableUiScene(1, rect, oldNodes))
        let nextNodes = ArrayList<CjguiComposableUiLayoutNode>()
        let next = if (targetChanged) {
            cjguiComposableTextInput(401, "return-field", "name", "Other", 2,
                CjguiComposableUiStyle(), fieldId: "name")
        } else { field }
        nextNodes.add(CjguiComposableUiLayoutNode(next, rect, rect))
        layerFocus.setModalForTest("return-dialog", 401)
        modalReturns.seedTestOutcome(401, "pending")
        modalReturns.rememberTextBookmark(if (localTarget) {
            Some(CjguiComposableUiPageFocusBookmark(0, "", 401, -1, CJGUI_COMPOSABLE_UI_TEXT_INPUT,
                3, 5, 7, windowSession: nativeLifetime.windowIdentity, semanticId: "return-field", semanticIncarnation: 0,
                fieldId: "name", modalBody: "Package"))
        } else { None })
        modalReturns.resetCarrier()
        projectedFocus.recordSelection(3, 5)
        let intent = modalFocus.prepareCandidateModalReturn(root, CjguiComposableUiScene(2, rect, nextNodes), 17u64)
        facts.add(if (intent.isSome()) { "present" } else { "none" })
        facts.add(match (intent) { case Some(value) => value.refusal; case None => "none" })
        facts.add(modalReturns.outcome())
        facts.add(modalReturns.carrier().isSome().toString())
        facts.add(modalReturns.restoreId().toString())
        facts.add("${projectedFocus.selectionStart}:${projectedFocus.selectionEnd}")
        if (let Some(value) <- intent) {
            if (value.refusal.size > 0) { selectionRestoration.terminateModalCandidate(value, value.refusal) }
        }
        facts.add(modalReturns.outcome())
        if (localTarget) {
            facts.add(match (intent) { case Some(value) => value.wire(17u64)[5].toString(); case None => "missing" })
        }
        return facts
    }

    // Read-only assertion of the real candidate/receipt retirement path.
    func testHasModalReturnCarrier(): Bool { return modalReturns.carrier().isSome() }

    // Package-only, no native window: retire real unsubmitted candidate objects
    // through the production cancellation path, then change the binding. The
    // native modal fixture separately proves the AppKit installation receipt.
    func testModalReturnCarrierRebuild(rebind!: Bool = true, checkUnsettled!: Bool = false): ArrayList<String> {
        let facts = ArrayList<String>()
        let root = cjguiComposableVertical(1, "return-test", CjguiComposableUiStyle())
        let field = cjguiComposableTextInput(401, "return-field", "name", "邮件", 1,
            CjguiComposableUiStyle(), fieldId: "name")
        root.add(field)
        let rect = CjguiComposableUiRect(0, 0, 400, 40)
        let nodes = ArrayList<CjguiComposableUiLayoutNode>()
        nodes.add(CjguiComposableUiLayoutNode(field, rect, rect))
        scenes.setFixtureInput(CjguiComposableUiScene(1, rect, nodes))
        layerFocus.setModalForTest("return-dialog", 401)
        modalReturns.seedTestOutcome(401, "pending")
        modalReturns.rememberTextBookmark(Some(CjguiComposableUiPageFocusBookmark(0, "", 401, 1,
            CJGUI_COMPOSABLE_UI_TEXT_INPUT, 0, 2, 2, windowSession: nativeLifetime.windowIdentity,
            semanticId: "return-field", semanticIncarnation: 0, fieldId: "name", modalBody: "邮件")))
        var firstRequest: Int64 = -1
        var previous: ?CjguiCandidateModalReturn = None
        for (version in 2..4) {
            let scene = CjguiComposableUiScene(version, rect, nodes)
            let candidate = CjguiComposableUiPreparedCandidate(None, root, scene, scenes.input,
                version, 0, InternalRendererViewportResult(0i32, 400u32, 40u32, 0u64, 0u64),
                ArrayList<CjguiComposableUiCommand>(), ArrayList<CjguiComposableUiDataTransferBinding>(),
                "opaque", 0u32, 0, nativeLifetime.sessionToken, textBinding.nativeEpoch, (-1, -1, -1), nodes, nodes,
                CjguiComposableUiNativeInputScopeTable(), None, ArrayList<CjguiStaticLayoutViewportBasis>())
            let intent = modalFocus.prepareCandidateModalReturn(root, scene, candidate.preparationId).getOrThrow()
            if (firstRequest < 0) { firstRequest = intent.request }
            facts.add((intent.request == firstRequest).toString())
            facts.add("${intent.start}:${intent.end}")
            candidate.modalReturn = Some(intent); preparation.retainNativeCandidate(candidate)
            candidateCancellation.cancel("accepted_input")
            facts.add(modalReturns.outcome())
            previous = Some(intent)
        }
        if (rebind) { textBinding.advanceNativeEpoch() }
        let changed = modalFocus.prepareCandidateModalReturn(root, CjguiComposableUiScene(4, rect, nodes),
            CjguiComposableUiPreparationIdAllocator.allocate()).getOrThrow()
        if (checkUnsettled) {
            modalReturns.retireTerminalCarrier(changed, selectionRestore)
            facts.add(modalReturns.carrier().isSome().toString())
            // A result can be recorded before a retained restore ACK reaches
            // its terminal; that result alone must not release the carrier.
            modalReturns.updateTestOutcome("settlement_pending")
            modalReturns.retireTerminalCarrier(changed, selectionRestore)
            facts.add(modalReturns.carrier().isSome().toString())
            modalReturns.updateTestOutcome("pending")
        }
        if (!rebind) {
            let old = previous.getOrThrow()
            let oldWords = old.wire(old.preparation)
            let oldReceipt = Array<UInt64>(19, { i => if (i < 16) { oldWords[i] } else if (i == 17) { 1u64 } else { 0u64 } })
            scenes.setFixtureInput(CjguiComposableUiScene(4, rect, nodes))
            facts.add(modalFocus.finishCandidateModalReturn(old, CJGUI_INTERNAL_RENDERER_OK, oldReceipt).toString())
            facts.add(modalReturns.outcome())
            let words = changed.wire(changed.preparation)
            let receipt = Array<UInt64>(19, { i => if (i < 16) { words[i] } else if (i == 17) { 1u64 } else { 0u64 } })
            facts.add(modalFocus.finishCandidateModalReturn(changed, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            facts.add(modalFocus.finishCandidateModalReturn(changed, CJGUI_INTERNAL_RENDERER_OK, receipt).toString())
            selectionRestoration.terminateModalCandidate(old, "old_carrier_cancel")
            selectionRestoration.terminateModalCandidate(changed, "late_cancel")
            facts.add(modalReturns.outcome())
            facts.add("${projectedFocus.selectionStart}:${projectedFocus.selectionEnd}")
            return facts
        }
        facts.add(changed.refusal)
        selectionRestoration.terminateModalCandidate(changed, changed.refusal)
        facts.add(modalReturns.outcome())
        return facts
    }

    // Package-only regression probe: coordinate and prepare one closing return
    // for an already-bound owned session, then reject the candidate through the
    // production terminal path. The caller owns the source/session setup and
    // observes owner selection writes around this call.
    func testOwnedModalReturnRejectedCandidateFacts(root: CjguiComposableUiNode,
        oldScene: CjguiComposableUiScene, newScene: CjguiComposableUiScene,
        nodeId: Int64): ArrayList<String> {
        let facts = ArrayList<String>()
        scenes.setFixtureInput(oldScene)
        layerFocus.setModalForTest("return-dialog", nodeId)
        modalReturns.seedTestOutcome(nodeId, "pending")
        modalReturns.resetCarrier()
        let session = match (textBinding.session) { case Some(value) => value; case None => return facts }
        selectionRestoration.coordinateOwnedModalReturnSelection(root, newScene)
        let basis = session.freezeSelectionTicket()
        let target = newScene.nodeForId(nodeId)
        facts.add((session.mirrorText() == target.value).toString())
        let selection = session.selection16()
        facts.add("${selection[0]}:${selection[1]}")
        facts.add(session.selectionCoordinatesMatchMirror().toString())
        let intent = modalFocus.prepareCandidateModalReturn(root, newScene, 17u64)
        if (let Some(value) <- intent) {
            facts.add("${value.start}:${value.end}")
            facts.add(value.refusal)
            facts.add(value.semantic.isSome().toString())
            facts.add(session.selectionTicketMatches(basis).toString())
            selectionRestoration.terminateModalCandidate(value, "test_candidate_rejected")
            facts.add(modalReturns.outcome())
        } else {
            facts.add("none"); facts.add("no_intent"); facts.add("false")
            facts.add(session.selectionTicketMatches(basis).toString())
            facts.add(modalReturns.outcome())
        }
        return facts
    }
}
