package cjgui

import cjgui_shared_operation_core.*
import std.env.*

/// Owned-text range-edit routing, captured selection-transfer authorization,
/// captured installed-range settlement and source-composition phase routing,
/// extracted from `CjguiComposableUiWindow`.
///
/// The window stays the single owner of every mutable scalar it declares. Each
/// helper below receives the exact values it may read and returns a small plan
/// that the host applies at its original point in the sequence (accepted
/// counters, last-decision shadow, held settlement, refused-proxy recovery
/// scheduling, debug traces). Nothing here registers a callback or allocates a
/// closure, so a routing decision cannot outlive the window state that produced
/// it.

// -------------------------------------------------------------------------
// Owned range edits (eventKind 51).
// -------------------------------------------------------------------------

/// Read-only window facts for one owned range edit. `surface` names the
/// declared source session; the preview identity names the presentation TEXT
/// surface the same session may also be installed on.
struct CjguiRangeEditRoutingFacts {
    let session: ?CjguiTextSession
    let bindingEpoch: UInt64
    let surface: CjguiOwnedTextSurface
    let previewNodeId: Int64
    let previewResourceId: Int64
    let presentationCompositionActive: Bool
    let modalTrace: Bool
    let deliversDelta: Bool

    init(session: ?CjguiTextSession, bindingEpoch: UInt64, surface: CjguiOwnedTextSurface,
        previewNodeId: Int64, previewResourceId: Int64, presentationCompositionActive: Bool,
        modalTrace: Bool, deliversDelta: Bool) {
        this.session = session
        this.bindingEpoch = bindingEpoch
        this.surface = surface
        this.previewNodeId = previewNodeId
        this.previewResourceId = previewResourceId
        this.presentationCompositionActive = presentationCompositionActive
        this.modalTrace = modalTrace
        this.deliversDelta = deliversDelta
    }
}

/// What the host still owns after routing. `dispatch` is the owner-facing
/// answer (`None` hands the event back to the owner dispatcher), `decision` is
/// the exact session edit whose counters and last-decision shadow the host
/// publishes, and `scheduleRecovery` requests the bounded proxy rollback.
struct CjguiRangeEditRoutingPlan {
    let dispatch: Option<CjguiComposableUiDispatchResult>
    let enterTrace: ?String
    let decision: ?CjguiTextSessionEdit
    let decisionTrace: ?String
    let scheduleRecovery: Bool

    init(dispatch: Option<CjguiComposableUiDispatchResult>, enterTrace!: ?String = None,
        decision!: ?CjguiTextSessionEdit = None, decisionTrace!: ?String = None,
        scheduleRecovery!: Bool = false) {
        this.dispatch = dispatch
        this.enterTrace = enterTrace
        this.decision = decision
        this.decisionTrace = decisionTrace
        this.scheduleRecovery = scheduleRecovery
    }
}

/// Decide one ordinary range intent against the window's declared session.
/// Presentation edits map through the owner provider, macOS source edits must
/// have been captured before mutation, and every other delivery keeps the
/// legacy direct range path with its bounded rollback request.
func cjguiRouteOwnedTextSessionRangeEdit(nativeEvent: InternalRendererPumpResult,
    continuation: CjguiComposableUiLayoutNode, eventText: String, facts: CjguiRangeEditRoutingFacts,
    provider: ?CjguiComposableUiCompositionRangeProvider): CjguiRangeEditRoutingPlan {
    let rangeTrace = getVariable("CJGUI_RANGE_ROUTE_TRACE").isSome()
    if (rangeTrace && nativeEvent.eventKind == 51u32) {
        println("CJGUI_RANGE_ENTER epoch=${nativeEvent.bindingEpoch}/${facts.bindingEpoch} " +
            "node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
            "owned=${facts.surface.nodeId}:${facts.surface.resourceId}:${facts.surface.nodeKind} " +
            "bound=${facts.session.isSome()} cont=${continuation.nodeId}:${continuation.resourceId}")
    }
    if (nativeEvent.eventKind != 51u32) {
        return CjguiRangeEditRoutingPlan(None)
    }
    var enterTrace: ?String = None
    if (facts.modalTrace) {
        enterTrace = Some("event_scene=${nativeEvent.projectionVersion} captured_binding=${nativeEvent.bindingEpoch} " +
            "node=${nativeEvent.nodeId} text_hex=${CjguiSharedOperationFrame.encodeUtf8Hex(eventText)}")
    }
    if (nativeEvent.bindingEpoch != 0u64 && nativeEvent.bindingEpoch != facts.bindingEpoch) {
        return CjguiRangeEditRoutingPlan(Some(CjguiComposableUiDispatchResult(false)),
            enterTrace: enterTrace)
    }
    let session = match (facts.session) {
        case Some(owned) => owned
        case None =>
            if (nativeEvent.bindingEpoch != 0u64) {
                return CjguiRangeEditRoutingPlan(Some(CjguiComposableUiDispatchResult(false)),
                    enterTrace: enterTrace)
            }
            return CjguiRangeEditRoutingPlan(None, enterTrace: enterTrace)
    }
    if (nativeEvent.bindingEpoch != 0u64 &&
        (Int64(nativeEvent.nodeId) != facts.surface.nodeId ||
        nativeEvent.resourceId != facts.surface.resourceId ||
        Int64(nativeEvent.nodeKind) != facts.surface.nodeKind)) {
        return CjguiRangeEditRoutingPlan(Some(CjguiComposableUiDispatchResult(false)),
            enterTrace: enterTrace)
    }
    let presentationSurface = continuation.nodeId == facts.previewNodeId &&
        continuation.resourceId == facts.previewResourceId &&
        continuation.nodeKind == CJGUI_COMPOSABLE_UI_TEXT
    if (!presentationSurface &&
        (continuation.nodeId != facts.surface.nodeId ||
        continuation.resourceId != facts.surface.resourceId)) {
        return CjguiRangeEditRoutingPlan(None, enterTrace: enterTrace)
    }
    if (rangeTrace) {
        println("CJGUI_RANGE_ROUTE event=${nativeEvent.eventKind} node=${nativeEvent.nodeId}:${nativeEvent.resourceId}:${nativeEvent.nodeKind} " +
            "owned=${facts.surface.nodeId}:${facts.surface.resourceId}:${facts.surface.nodeKind} " +
            "epoch=${nativeEvent.bindingEpoch}/${facts.bindingEpoch} sel=${nativeEvent.selectionStart}:${nativeEvent.selectionEnd} " +
            "text=${eventText} presentation=${presentationSurface} pending_native=${session.needsNativeSelectionRestore()}")
    }
    // 组字期间直接输入让位给 marked 提交路径：会话返回具名 `composition_busy`，
    // 不产生第二个正文写入者，也不吞掉用户已经看到的 preedit。
    var scheduleRecovery = false
    let decision = if (presentationSurface) {
        if (facts.presentationCompositionActive) {
            let snapshot = session.mirrorSnapshot()
            CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
                snapshot.mirrorRevision, snapshot.contextEpoch, "composition_busy")
        } else {
            let mapped = match (provider) {
                case Some(mapper) => mapper.prepareCompositionSourceRange(continuation,
                    Int64(nativeEvent.selectionStart), Int64(nativeEvent.selectionEnd),
                    Int64(nativeEvent.projectionVersion))
                case None => CjguiMappedCompositionRange(None, reason: "visual_mapper_missing")
            }
            match (mapped.prepared) {
                case Some(prepared) => prepared.replace(eventText, sourceProxyChanged: false)
                case None =>
                    let snapshot = session.mirrorSnapshot()
                    CjguiTextSessionEdit(-1, -1, false, snapshot.contentVersion,
                        snapshot.mirrorRevision, snapshot.contextEpoch,
                        if (mapped.reason == "") { "visual_range_refused" } else { mapped.reason })
            }
        }
    } else if (internalRendererInstalledRangeSupported() && facts.deliversDelta &&
        continuation.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT) {
        // Every macOS owned source range must be captured before mutation.
        // An unclaimed legacy callback cannot borrow the current mirror's
        // coordinates, even if it arrived while the scene still matches.
        // Text equality is NOT a source proof: a pending restore that happens to carry the same
        // body still has no captured input identity, so this must keep refusing. Retention, when
        // needed, belongs to the capture/bounded-retention mechanism with the original input id,
        // proxy/binding generation, content version, coordinate basis and FIFO predecessor.
        session.refuseCapturedInstalledRange()
    } else {
        let legacy = session.replaceRange16(Int64(nativeEvent.selectionStart),
            Int64(nativeEvent.selectionEnd), eventText)
        // Direct range delivery has no installed-range claim: this decision
        // is the only proof that the native proxy moved without an accepted
        // owner write. Schedule the same bounded rollback used by claimed
        // inputs; otherwise the session stays locked after an owner refusal
        // (including a concurrent external write) and every later key is
        // refused with recalibration_required.
        scheduleRecovery = !legacy.accepted && legacy.proxyRecoveryRequired &&
            legacy.reason != "composition_busy"
        legacy
    }
    if (decision.ticket >= 0) {
        let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
    }
    if (rangeTrace) {
        println("CJGUI_RANGE_DECISION accepted=${decision.accepted} reason=${decision.reason} " +
            "version=${decision.versionAfter}")
    }
    var decisionTrace: ?String = None
    if (facts.modalTrace) {
        decisionTrace = Some("applied=${decision.accepted} reason=[${decision.reason}] " +
            "version=${decision.versionAfter}")
    }
    return CjguiRangeEditRoutingPlan(Some(CjguiComposableUiDispatchResult(decision.accepted)),
        enterTrace: enterTrace, decision: Some(decision), decisionTrace: decisionTrace,
        scheduleRecovery: scheduleRecovery)
}

// -------------------------------------------------------------------------
// Captured selection-transfer input (one authorized A-to-B install).
// -------------------------------------------------------------------------

/// Outcome of authorizing one captured selection-transfer input. `Refused`
/// carries the session's own refusal decision and the identity the host must
/// publish with it; `Authorized` carries the exact frozen choice the owner
/// accepted, so the host can submit it against the same live snapshot.
enum CjguiSelectionTransferInputPlan {
    | TransferRefused(CjguiTextSessionEdit, UInt64, UInt64)
    | TransferAuthorized(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionInputProof,
        CjguiOwnerSelectionChoice, ?CjguiComposableUiInstalledSelectionInputProvider)
}

/// Freeze the owner choice for one captured transfer input. Every refusal is
/// the session's own named refusal; nothing here writes text or borrows
/// coordinates from the current mirror.
func cjguiAuthorizeCapturedSelectionTransferInput(claim: InternalRendererInstalledRangeClaim,
    context: CjguiSelectionTransferProofContext, session: CjguiTextSession, inputId: UInt64,
    provider: ?CjguiComposableUiInstalledSelectionInputProvider): CjguiSelectionTransferInputPlan {
    let proof = context.proof(claim, inputId)
    if (proof.isNone()) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, context.candidate.transferId, inputId)
    }
    let captured = proof.getOrThrow()
    let snapshot = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None =>
            let rejected = session.refuseCapturedInstalledRange()
            return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId,
                captured.inputId)
    }
    if (snapshot.documentId.size == 0 || snapshot.sessionEpoch <= 0 || snapshot.version < 0 ||
        snapshot.revision < 0 || snapshot.anchorByte < 0 || snapshot.focusByte < 0) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId, captured.inputId)
    }
    let ownerChoice = match (provider) {
        case Some(owner) =>
            match (owner.authorizeInstalledSelectionInput(captured)) {
                case Some(value) => value
                case None =>
                    getStdOut().writeln("CJGUI_SELECTION_INPUT_REFUSED stage=owner_authorization " +
                        "transfer=${captured.transferId} source_version=${captured.sourceOwnerVersion} " +
                        "owner_version=${snapshot.version} node=${captured.targetNodeId}")
                    let rejected = session.refuseCapturedInstalledRange()
                    return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId,
                        captured.inputId)
        }
        case None => CjguiOwnerSelectionChoice(snapshot.documentId, snapshot.sessionEpoch,
            snapshot.version, captured.targetProjectionVersion, session.contextEpochValue(), snapshot.revision,
            Int64(captured.inputId), snapshot.anchorByte, snapshot.focusByte)
    }
    let liveTicket = session.freezeSelectionTicket()
    if (ownerChoice.documentId != snapshot.documentId || ownerChoice.sessionEpoch != snapshot.sessionEpoch ||
        ownerChoice.contentVersion != snapshot.version ||
        ownerChoice.choiceId == 0 || ownerChoice.contextEpoch != session.contextEpochValue() ||
        ownerChoice.selectionRevision != snapshot.revision || ownerChoice.anchorByte != snapshot.anchorByte ||
        ownerChoice.focusByte != snapshot.focusByte || ownerChoice.contentVersion != liveTicket.sourceVersion ||
        ownerChoice.contextEpoch != session.contextEpochValue() ||
        ownerChoice.selectionRevision != liveTicket.selectionRevision ||
        ownerChoice.anchorByte < 0 || ownerChoice.focusByte < 0) {
        let rejected = session.refuseCapturedInstalledRange()
        return CjguiSelectionTransferInputPlan.TransferRefused(rejected, captured.transferId, captured.inputId)
    }
    return CjguiSelectionTransferInputPlan.TransferAuthorized(snapshot, captured, ownerChoice, provider)
}

/// The owner choice is still current: the live source snapshot names the same
/// document, epoch, version, revision and bytes, and the owner (when it
/// arbitrates) still recognizes the choice id.
func cjguiSelectionChoiceIsCurrent(session: CjguiTextSession, choice: CjguiOwnerSelectionChoice,
    provider: ?CjguiComposableUiInstalledSelectionInputProvider): Bool {
    let now = session.sourceSelectionSnapshot()
    let snapshotMatches = match (now) {
        case Some(value) => value.documentId == choice.documentId &&
            value.sessionEpoch == choice.sessionEpoch && value.version == choice.contentVersion &&
            value.revision == choice.selectionRevision && value.anchorByte == choice.anchorByte &&
            value.focusByte == choice.focusByte && session.contextEpochValue() == choice.contextEpoch
        case None => false
    }
    let providerMatches = match (provider) {
        case Some(owner) => owner.installedSelectionChoiceIsCurrent(choice)
        case None => true
    }
    return snapshotMatches && providerMatches
}

// -------------------------------------------------------------------------
// Captured installed ranges (claimed source delivery).
// -------------------------------------------------------------------------

/// The decision a claimed installed range produced, plus the owner version the
/// claim was read against so the host can emit the same trace line.
struct CjguiCapturedInstalledRangePlan {
    let decision: ?CjguiTextSessionEdit
    let expectedOwnerVersion: Int64

    init(decision: ?CjguiTextSessionEdit, expectedOwnerVersion!: Int64 = -1) {
        this.decision = decision
        this.expectedOwnerVersion = expectedOwnerVersion
    }
}

/// An owned event whose sideband is invalid or already released is still an
/// owned event: the session refuses it by name, and no coordinates from the
/// current mirror are interpreted or replayed.
func cjguiRefuseSidebandOnlyCapturedRange(nativeEvent: InternalRendererPumpResult, session: CjguiTextSession,
    bindingEpoch: UInt64, surface: CjguiOwnedTextSurface): ?CjguiTextSessionEdit {
    if (nativeEvent.bindingEpoch != bindingEpoch || Int64(nativeEvent.nodeId) != surface.nodeId ||
        nativeEvent.resourceId != surface.resourceId) {
        return None
    }
    let decision = session.refuseCapturedInstalledRange()
    let _ = session.acknowledge(decision.ticket, decision.contextEpoch)
    return Some(decision)
}

/// Settle one claim that still has to prove it names this exact window, binding
/// and accepted source node. A claim from another identity is acknowledged
/// false without touching the mirror; a matching one submits exactly once.
func cjguiSettleCapturedInstalledRange(claim: InternalRendererInstalledRangeClaim, session: CjguiTextSession,
    scene: CjguiComposableUiScene, sessionToken: UInt64, bindingEpoch: UInt64,
    surface: CjguiOwnedTextSurface, installedGeneration: UInt64,
    windowInstance: UInt64): CjguiCapturedInstalledRangePlan {
    let current = scene.nodeForId(surface.nodeId)
    let sameBinding = claim.raw.rendererSessionGeneration == installedGeneration &&
        claim.raw.windowInstanceToken == windowInstance &&
        claim.raw.bindingEpoch == bindingEpoch &&
        claim.raw.nodeId == UInt64(surface.nodeId) &&
        claim.raw.resourceId == surface.resourceId &&
        current.nodeId == surface.nodeId && current.resourceId == surface.resourceId &&
        current.nodeKind == CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT && current.isEnabled
    if (!sameBinding) {
        let _ = internalRendererAckInstalledRange(sessionToken, claim, false, session.contentVersion())
        return CjguiCapturedInstalledRangePlan(None)
    }
    let expectedOwnerVersion = session.installedRangeExpectedVersion()
    let decision = if (claim.raw.flags != 0u32) { session.refuseCapturedInstalledRange() } else {
        session.submitInstalledRange16(claim.input, claim.replacement, actualPostBody: Some(claim.postBody))
    }
    // Preserve the exact accepted/rejected owner decision until native ACK
    // succeeds. Retrying this settlement never submits the edit again.
    if (decision.ticket >= 0) { let _ = session.acknowledge(decision.ticket, decision.contextEpoch) }
    return CjguiCapturedInstalledRangePlan(Some(decision), expectedOwnerVersion: expectedOwnerVersion)
}

/// The owner-side trace line for one settled claim. The host still owns the
/// trace phase bracket and the ACK flag, which only its held settlement knows.
func cjguiInstalledRangeTraceLine(claim: InternalRendererInstalledRangeClaim, decision: CjguiTextSessionEdit,
    expectedOwnerVersion: Int64, ack: Int32): String {
    let localStart = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.start16)
    let localEnd = cjguiUtf16OffsetToUtf8(claim.input.preBody, claim.input.end16)
    let start = if (let Some(b) <- localStart) { claim.input.basis.sourceStart + b } else { -1 }
    let end = if (let Some(b) <- localEnd) { claim.input.basis.sourceStart + b } else { -1 }
    return "CJGUI_INSTALLED_RANGE seq=${claim.raw.seq} previous=${claim.raw.previousSeq} nonce=${claim.raw.nonce} binding=${claim.raw.bindingEpoch} proxy=${claim.raw.proxyGeneration} base=${claim.raw.ownerVersion} owner_before=${expectedOwnerVersion} source=[${start},${end}) insert_bytes=${cjguiUtf8Length(claim.replacement)} accepted=${decision.accepted} version=${decision.versionAfter} ticket=${decision.ticket} ack=${ack} reason=${decision.reason}"
}

// -------------------------------------------------------------------------
// Source composition phases (kind 52 terminal successor handoff).
// -------------------------------------------------------------------------

/// Admit one source-composition phase into the successor handoff: only the
/// declared multiline owner, focused on the same identity, with no owner
/// handoff already in flight, may sign a successor. Pure: nothing is read
/// back, retired or cleared here.
func cjguiSourceCompositionPhaseAdmitted(session: CjguiTextSession, event: InternalRendererPumpResult,
    surface: CjguiOwnedTextSurface, isWindowOpen: Bool, closeStopsNewOwnerWork: Bool,
    handoffActive: Bool, focusedNodeId: Int64, focusedResourceId: Int64,
    focusedNodeKind: Int64): Bool {
    if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || !isWindowOpen ||
        closeStopsNewOwnerWork || handoffActive ||
        focusedNodeId != surface.nodeId || focusedResourceId != surface.resourceId ||
        focusedNodeKind != surface.nodeKind ||
        session.compositionIdValue() != Int64(event.compositionId)) { return false }
    return true
}

/// The accepted pre-phase state a successor may be sealed against: the same
/// source choice, body, binding and semantic ticket the published completion
/// already describes.
func cjguiSourceCompositionHandoffBefore(session: CjguiTextSession, event: InternalRendererPumpResult,
    completion: ?CjguiInstalledSelectionCompletion, lastPublished: ?CjguiInstalledSelectionCompletion,
    acceptedTransferId: UInt64, sessionToken: UInt64, windowInstanceToken: UInt64):
    ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion) {
    let before = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return None
    }
    // A drag can advance the source choice without reinstalling its proxy.
    // The private installation is still only a lease for that actual A.
    // Native independently checks this terminal's frozen body and choice.
    let a = match (if (completion.isSome()) { completion } else { lastPublished }) {
        case Some(value) => value
        case None => return None
    }
    let installed = a.sourceSelection
    let context = session.contextEpochValue()
    let mirror = session.mirrorSnapshot()
    if (before.documentId.isEmpty() || before.sessionEpoch <= 0 || context <= 0 ||
        before.version != session.compositionBaseVersionValue() || before.version != session.contentVersion() ||
        before.anchorByte < 0 || before.focusByte < 0 || !mirror.prepared ||
        mirror.contentVersion != before.version || mirror.sourceVersion != before.version ||
        installed.documentId != before.documentId || installed.sessionEpoch != before.sessionEpoch ||
        installed.viewGeneration != before.viewGeneration || installed.version != before.version ||
        installed.revision > before.revision || a.semantic.contextEpoch != context ||
        a.semantic.mirrorRevision != mirror.mirrorRevision || a.targetBody != mirror.text ||
        a.windowSession != sessionToken || a.windowInstanceToken != windowInstanceToken ||
        a.targetBindingEpoch != event.bindingEpoch || a.targetNodeId != Int64(event.nodeId) ||
        a.targetResourceId != event.resourceId || a.targetNodeKind != Int64(event.nodeKind) ||
        acceptedTransferId != a.transferId) { return None }
    return Some((before, a))
}

/// What the host must do with one source composition terminal. `Finish` keeps
/// the unchanged/accepted-without-install distinction, `Refused` names the
/// owner boundary decision that has to be traced before the same finish, and
/// `Successor` carries the exact accepted state to seal.
enum CjguiSourceCompositionSettlement {
    | SettleIgnored
    | SettleFinish(Bool)
    | SettleRefused(String)
    | SettleSuccessor(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion,
        CjguiSourceSelectionSnapshot, Int64)
}

/// Decide whether this terminal may install a successor source range. Every
/// refusal names why the accepted result cannot be signed, so the host traces
/// and finishes without install instead of retrying a write.
func cjguiSettleSourceCompositionSuccessor(session: CjguiTextSession, event: InternalRendererPumpResult,
    receipt: CjguiTextSessionEdit, acknowledged: Bool, beforeVersion: Int64,
    source: ?(CjguiSourceSelectionSnapshot, CjguiInstalledSelectionCompletion), isWindowOpen: Bool,
    closeStopsNewOwnerWork: Bool, handoffActive: Bool, bindingEpoch: UInt64): CjguiSourceCompositionSettlement {
    if (Int64(event.nodeKind) != CJGUI_COMPOSABLE_UI_MULTILINE_TEXT_INPUT || event.compositionId == 0u64) {
        return CjguiSourceCompositionSettlement.SettleIgnored
    }
    if (!receipt.accepted || (receipt.ticket >= 0 && !acknowledged) || event.bindingEpoch != bindingEpoch ||
        receipt.contextEpoch != session.contextEpochValue() || receipt.versionAfter != session.contentVersion() ||
        !isWindowOpen || closeStopsNewOwnerWork) {
        return CjguiSourceCompositionSettlement.SettleFinish(false)
    }
    if (receipt.versionAfter == beforeVersion) {
        return CjguiSourceCompositionSettlement.SettleFinish(true)
    }
    let (before, installation) = match (source) {
        case Some(value) => value
        case None => return CjguiSourceCompositionSettlement.SettleRefused(
            "source_composition_before_install_unavailable")
    }
    let target = match (session.sourceSelectionSnapshot()) {
        case Some(value) => value
        case None => return CjguiSourceCompositionSettlement.SettleFinish(false)
    }
    if (handoffActive || beforeVersion == Int64.Max || receipt.versionAfter != beforeVersion + 1 ||
        receipt.ticket < 0 || receipt.mirrorRevision != session.mirrorRevisionValue() ||
        session.awaitingCalibration() || target.documentId != before.documentId ||
        target.sessionEpoch != before.sessionEpoch || target.viewGeneration != before.viewGeneration ||
        target.version != receipt.versionAfter || target.anchorByte < 0 || target.focusByte < 0) {
        return CjguiSourceCompositionSettlement.SettleRefused("source_composition_accepted_result_superseded")
    }
    return CjguiSourceCompositionSettlement.SettleSuccessor(before, installation, target, receipt.ticket)
}

// -------------------------------------------------------------------------
// Presentation TEXT surface adoption.
// -------------------------------------------------------------------------

/// The accepted scene node a presentation surface probe resolved, plus whether
/// the caller may adopt it at all. The node is returned for the host's own
/// focus bookmark refresh; an unadmitted probe is not used.
struct CjguiPresentationSurfaceProbe {
    let admitted: Bool
    let node: CjguiComposableUiLayoutNode

    init(admitted: Bool, node: CjguiComposableUiLayoutNode) {
        this.admitted = admitted
        this.node = node
    }
}

/// Resolve and validate the visible TEXT node a caller wants to adopt as a
/// presentation surface of the existing source session. Adoption requires the
/// exact accepted identity and value, pointer interaction, a bound session and
/// an open window; anything else leaves the current surface untouched.
func cjguiProbePresentationSurface(scene: CjguiComposableUiScene, hasSession: Bool, isWindowOpen: Bool,
    nodeId: Int64, resourceId: Int64, sceneVersion: Int64, value: String, start16: Int64,
    end16: Int64): CjguiPresentationSurfaceProbe {
    let node = scene.resolvePointerTarget(nodeId, resourceId, CJGUI_COMPOSABLE_UI_TEXT, sceneVersion)
    if (!hasSession || !isWindowOpen || sceneVersion != scene.version ||
        start16 < 0 || end16 < start16) {
        return CjguiPresentationSurfaceProbe(false, node)
    }
    if (node.nodeId != nodeId || node.nodeKind != CJGUI_COMPOSABLE_UI_TEXT ||
        node.value != value || !node.style.pointerInteractive) {
        return CjguiPresentationSurfaceProbe(false, node)
    }
    return CjguiPresentationSurfaceProbe(true, node)
}

/// What adopting one presentation TEXT surface still requires: the exact
/// selection native confirmed for the visible proxy, whether the accepted
/// focus shadow must follow it, whether the binding identity changes, and
/// whether a source handoff has to be armed for this scene.
struct CjguiPresentationSurfacePlan {
    let restored: Bool
    let selectionStart: Int64
    let selectionEnd: Int64
    let focusShadow: Bool
    let rebind: Bool
    let prepareHandoff: Bool

    init(restored: Bool, selectionStart!: Int64 = -1, selectionEnd!: Int64 = -1,
        focusShadow!: Bool = false, rebind!: Bool = false, prepareHandoff!: Bool = false) {
        this.restored = restored
        this.selectionStart = selectionStart
        this.selectionEnd = selectionEnd
        this.focusShadow = focusShadow
        this.rebind = rebind
        this.prepareHandoff = prepareHandoff
    }
}

/// Install the visible selection against this exact accepted node/value and
/// read it back before ownership changes. A rejected or short restore installs
/// nothing, so the host must leave the previous surface untouched.
func cjguiPlanPresentationSurfaceAdoption(sessionToken: UInt64, nodeId: Int64, resourceId: Int64,
    sceneVersion: Int64, value: String, start16: Int64, end16: Int64, focusedNodeId: Int64,
    focusedResourceId: Int64, focusedNodeKind: Int64, previewNodeId: Int64,
    previewResourceId: Int64, deliversDelta: Bool): CjguiPresentationSurfacePlan {
    let restored = internalRendererRestoreComposableSelection(sessionToken, nodeId, resourceId,
        CJGUI_COMPOSABLE_UI_TEXT, sceneVersion, value, start16, end16)
    if (restored[0] != CJGUI_INTERNAL_RENDERER_OK || restored[1] != start16 ||
        restored[2] != end16) {
        return CjguiPresentationSurfacePlan(false)
    }
    return CjguiPresentationSurfacePlan(true, selectionStart: restored[1], selectionEnd: restored[2],
        focusShadow: focusedNodeId == nodeId && focusedResourceId == resourceId &&
            focusedNodeKind == CJGUI_COMPOSABLE_UI_TEXT,
        rebind: previewNodeId != nodeId || previewResourceId != resourceId,
        prepareHandoff: internalRendererInstalledRangeSupported() && deliversDelta)
}
